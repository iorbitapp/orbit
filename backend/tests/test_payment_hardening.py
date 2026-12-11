from __future__ import annotations

import base64
import json
import time
import uuid
from datetime import datetime, timezone

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi.testclient import TestClient
from sqlalchemy import select

from app.core.config import get_settings
from app.db.session import SessionLocal
from app.modules.payments import service
from app.modules.payments.models import PaymentOrder
from app.modules.payments.providers import _PLATFORM_CERTS, PaymentResult, WechatProvider
from tests.conftest import API


def _verified(client: TestClient, account: dict) -> None:
    challenge = client.post(
        f"{API}/account/phone/code",
        headers=account["headers"],
        json={"phone": f"138{uuid.uuid4().int % 100_000_000:08d}"},
    ).json()
    client.post(
        f"{API}/account/phone/bind",
        headers=account["headers"],
        json={"request_id": challenge["request_id"], "code": challenge["test_code"]},
    )
    response = client.post(
        f"{API}/account/real-name",
        headers=account["headers"],
        json={"name": "加固测试", "id_number": "TEST-ADULT", "consent_accepted": True},
    )
    assert response.status_code == 201, response.text


def _order(client: TestClient, account: dict, method: str = "alipay") -> dict:
    response = client.post(
        f"{API}/payments/orders",
        headers=account["headers"],
        json={
            "product_id": "photon_100",
            "method": method,
            "idempotency_key": f"harden-{uuid.uuid4()}",
            "consent_accepted": True,
        },
    )
    assert response.status_code == 201, response.text
    return response.json()["order"]


def _available(client: TestClient, account: dict) -> int:
    return client.get(f"{API}/photon/account", headers=account["headers"]).json()["available"]


def test_production_without_credentials_returns_503_and_writes_no_order(
    client: TestClient, account: dict, monkeypatch
):
    settings = get_settings()
    monkeypatch.setattr(settings, "payment_mode", "production")
    monkeypatch.setattr(settings, "allow_test_providers", False)
    # 绕开实名前置，单独验证“凭据缺失不落单”这条红线。
    monkeypatch.setattr(service, "_assert_eligible", lambda db, user: None)
    monkeypatch.setattr(service, "_accept_payment_consent", lambda db, user, accepted: None)
    key = f"no-creds-{uuid.uuid4()}"
    response = client.post(
        f"{API}/payments/orders",
        headers=account["headers"],
        json={
            "product_id": "photon_100",
            "method": "alipay",
            "idempotency_key": key,
            "consent_accepted": True,
        },
    )
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "PAYMENT_NOT_CONFIGURED"
    with SessionLocal() as db:
        stored = db.execute(
            select(PaymentOrder).where(PaymentOrder.idempotency_key == key)
        ).scalar_one_or_none()
    assert stored is None


def test_terminal_order_rejects_late_paid_notification(
    client: TestClient, account: dict, monkeypatch
):
    _verified(client, account)
    order = _order(client, account)
    with SessionLocal() as db:
        stored = db.get(PaymentOrder, uuid.UUID(order["order_id"]))
        stored.status = "expired"
        db.commit()
    monkeypatch.setattr(service, "_test_mode", lambda: True)
    response = client.post(
        f"{API}/payments/orders/{order['order_id']}/test-confirm", headers=account["headers"]
    )
    assert response.status_code == 400
    assert _available(client, account) == account["available"]


def test_polling_throttles_provider_query(client: TestClient, account: dict, monkeypatch):
    _verified(client, account)
    order = _order(client, account)
    calls = []

    class _Provider:
        def query(self, order_no: str):
            calls.append(order_no)
            return None

    monkeypatch.setattr(service, "payment_provider", lambda method: _Provider())
    first = client.get(f"{API}/payments/orders/{order['order_id']}", headers=account["headers"])
    second = client.get(f"{API}/payments/orders/{order['order_id']}", headers=account["headers"])
    assert first.status_code == second.status_code == 200
    assert calls == [order["order_no"]]


def test_reconcile_credits_once_through_ops_cron(client: TestClient, account: dict, monkeypatch):
    _verified(client, account)
    order = _order(client, account)
    settings = get_settings()
    monkeypatch.setattr(service, "payment_provider", lambda method: _QueryProvider(order))
    response = client.post(
        f"{API}/ops/payments/reconcile", headers={"X-Admin-Token": settings.admin_token}
    )
    assert response.status_code == 200, response.text
    assert response.json()["paid"] >= 1
    assert _available(client, account) == account["available"] + 100

    # 第二次反查不应再入账（订单已是终态）。
    second = client.post(
        f"{API}/ops/payments/reconcile", headers={"X-Admin-Token": settings.admin_token}
    )
    assert second.status_code == 200
    assert _available(client, account) == account["available"] + 100


class _QueryProvider:
    def __init__(self, order: dict) -> None:
        self.order = order

    def query(self, order_no: str):
        if order_no != self.order["order_no"]:
            return None
        return PaymentResult(
            order_no=order_no,
            amount_cents=self.order["amount_cents"],
            provider_trade_no=f"RECONCILE-{order_no}",
            event_id=f"reconcile-{order_no}",
            paid_at=datetime.now(timezone.utc),
        )


def test_catalog_hides_unconfigured_provider(client: TestClient, account: dict, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "payment_mode", "production")
    monkeypatch.setattr(settings, "allow_test_providers", False)
    monkeypatch.setattr(settings, "card_provider_enabled", False)
    response = client.get(f"{API}/payments/products", headers=account["headers"])
    assert response.status_code == 200, response.text
    body = response.json()
    assert {item["method"]: item["enabled"] for item in body["methods"]} == {
        "alipay": False,
        "wechat": False,
        "card": False,
    }


def test_wechat_unknown_serial_refreshes_platform_certificate(monkeypatch, tmp_path):
    platform_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    new_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    settings = get_settings()
    serial = f"OLD-{uuid.uuid4().hex[:8]}"
    new_serial = f"NEW-{uuid.uuid4().hex[:8]}"
    old_pem = tmp_path / f"{serial}.pem"
    old_pem.write_bytes(
        platform_key.public_key().public_bytes(
            serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo
        )
    )
    monkeypatch.setattr(settings, "wechat_platform_cert_dir", str(tmp_path))
    monkeypatch.setattr(settings, "wechat_platform_public_key_file", None)
    monkeypatch.setattr(settings, "wechat_platform_serial_no", None)
    monkeypatch.setattr(settings, "wechat_app_id", "wx-test")
    monkeypatch.setattr(settings, "wechat_mch_id", "1900000109")
    monkeypatch.setattr(settings, "wechat_api_v3_key", "0123456789abcdef0123456789abcdef")
    _PLATFORM_CERTS.clear()

    def fake_download(self):
        _PLATFORM_CERTS[new_serial] = new_key.public_key()

    monkeypatch.setattr(WechatProvider, "_download_platform_certs", fake_download)
    payment = {
        "appid": "wx-test",
        "mchid": "1900000109",
        "out_trade_no": "ORD-1",
        "transaction_id": "TX-1",
        "trade_state": "SUCCESS",
        "amount": {"total": 100, "currency": "CNY"},
    }
    nonce = b"resource-nonce"
    ciphertext = AESGCM(settings.wechat_api_v3_key.encode()).encrypt(
        nonce, json.dumps(payment).encode(), b"transaction"
    )
    raw = json.dumps(
        {
            "id": "evt-1",
            "resource": {
                "nonce": nonce.decode(),
                "associated_data": "transaction",
                "ciphertext": base64.b64encode(ciphertext).decode(),
            },
        }
    ).encode()
    timestamp = str(int(time.time()))
    callback_nonce = "callback-nonce"
    signature = base64.b64encode(
        new_key.sign(
            f"{timestamp}\n{callback_nonce}\n".encode() + raw + b"\n",
            padding.PKCS1v15(),
            hashes.SHA256(),
        )
    ).decode()
    result = WechatProvider().parse_callback(
        {
            "Wechatpay-Serial": new_serial,
            "Wechatpay-Timestamp": timestamp,
            "Wechatpay-Nonce": callback_nonce,
            "Wechatpay-Signature": signature,
        },
        raw,
    )
    assert result.order_no == "ORD-1"
    assert result.amount_cents == 100
