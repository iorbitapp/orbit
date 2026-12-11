from __future__ import annotations

import base64
import hashlib
import hmac
import json
import time
import uuid
from datetime import datetime, timedelta, timezone

import pytest
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi.testclient import TestClient
from sqlalchemy import select

from app.core.config import get_settings
from app.db.session import SessionLocal
from app.modules.payments.models import BankCardBinding
from tests.conftest import API


def _verified_account(client: TestClient, account: dict, id_number: str = "TEST-ADULT") -> dict:
    challenge = client.post(
        f"{API}/account/phone/code",
        headers=account["headers"],
        json={"phone": f"139{uuid.uuid4().int % 100_000_000:08d}"},
    ).json()
    bound = client.post(
        f"{API}/account/phone/bind",
        headers=account["headers"],
        json={"request_id": challenge["request_id"], "code": challenge["test_code"]},
    )
    assert bound.status_code == 200
    verified = client.post(
        f"{API}/account/real-name",
        headers=account["headers"],
        json={"name": "支付测试", "id_number": id_number, "consent_accepted": True},
    )
    assert verified.status_code == 201
    return account


def _create_order(
    client: TestClient,
    account: dict,
    *,
    method: str = "alipay",
    product_id: str = "photon_100",
    card_binding_id: str | None = None,
) -> dict:
    response = client.post(
        f"{API}/payments/orders",
        headers=account["headers"],
        json={
            "product_id": product_id,
            "method": method,
            "idempotency_key": f"recharge-{uuid.uuid4()}",
            "consent_accepted": True,
            "card_binding_id": card_binding_id,
        },
    )
    assert response.status_code == 201, response.text
    return response.json()


def _available(client: TestClient, account: dict) -> int:
    return client.get(f"{API}/photon/account", headers=account["headers"]).json()["available"]


def _rsa_files(tmp_path):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    private_path = tmp_path / f"{uuid.uuid4()}-private.pem"
    public_path = tmp_path / f"{uuid.uuid4()}-public.pem"
    private_path.write_bytes(
        key.private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption(),
        )
    )
    public_path.write_bytes(
        key.public_key().public_bytes(
            serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo
        )
    )
    return key, str(private_path), str(public_path)


def _sign(key, content: bytes) -> str:
    return base64.b64encode(key.sign(content, padding.PKCS1v15(), hashes.SHA256())).decode()


def test_recharge_requires_verified_adult_and_uses_server_products(client, account):
    catalog = client.get(f"{API}/payments/products", headers=account["headers"])
    assert catalog.status_code == 200
    assert catalog.json()["test_mode"] is True
    assert [p["amount_cents"] for p in catalog.json()["products"]] == [100, 500, 1000]
    denied = client.post(
        f"{API}/payments/orders",
        headers=account["headers"],
        json={
            "product_id": "photon_100",
            "method": "alipay",
            "idempotency_key": "unverified-payment",
        },
    )
    assert denied.status_code == 403
    _verified_account(client, account, "TEST-MINOR")
    assert denied.json()["error"]["code"] == "REAL_NAME_REQUIRED"
    minor = client.post(
        f"{API}/payments/orders",
        headers=account["headers"],
        json={
            "product_id": "photon_100",
            "method": "alipay",
            "idempotency_key": "minor-payment",
        },
    )
    assert minor.status_code == 403
    assert minor.json()["error"]["code"] == "MINOR_PROTECTED"


def test_alipay_test_order_credit_is_idempotent(client, account):
    _verified_account(client, account)
    before = _available(client, account)
    created = _create_order(client, account)
    order = created["order"]
    assert order["amount_cents"] == 100
    assert order["photon_amount"] == 100
    assert created["test_mode"] is True
    assert created["payment_url"] is None

    confirmed = client.post(
        f"{API}/payments/orders/{order['order_id']}/test-confirm", headers=account["headers"]
    )
    assert confirmed.status_code == 200, confirmed.text
    assert confirmed.json()["order"]["status"] == "paid"
    assert _available(client, account) == before + 100
    replay = client.post(
        f"{API}/payments/orders/{order['order_id']}/test-confirm", headers=account["headers"]
    )
    assert replay.status_code == 200
    assert _available(client, account) == before + 100
    ledger = client.get(
        f"{API}/photon/ledger?type=RECHARGE_CREDIT", headers=account["headers"]
    ).json()["items"]
    assert len(ledger) == 1


def test_hosted_card_binding_payment_and_unbind(client, account):
    _verified_account(client, account)
    started = client.post(
        f"{API}/payments/cards/bindings",
        headers=account["headers"],
        json={"consent_accepted": True},
    )
    assert started.status_code == 201, started.text
    binding_id = started.json()["binding_id"]
    bound = client.post(
        f"{API}/payments/cards/bindings/{binding_id}/test-confirm", headers=account["headers"]
    )
    assert bound.status_code == 200
    assert bound.json()["last4"] == "4242"
    cards = client.get(f"{API}/payments/cards", headers=account["headers"]).json()["items"]
    assert len(cards) == 1

    before = _available(client, account)
    created = _create_order(
        client,
        account,
        method="card",
        product_id="photon_500",
        card_binding_id=binding_id,
    )
    client.post(
        f"{API}/payments/orders/{created['order']['order_id']}/test-confirm",
        headers=account["headers"],
    )
    assert _available(client, account) == before + 500
    removed = client.delete(f"{API}/payments/cards/{binding_id}", headers=account["headers"])
    assert removed.status_code == 200
    assert client.get(f"{API}/payments/cards", headers=account["headers"]).json()["items"] == []


def test_alipay_signed_callback_rejects_amount_tampering_and_replay(client, account, monkeypatch, tmp_path):
    _verified_account(client, account)
    created = _create_order(client, account)
    order = created["order"]
    key, private_path, public_path = _rsa_files(tmp_path)
    settings = get_settings()
    monkeypatch.setattr(settings, "alipay_app_id", "test-alipay-app")
    monkeypatch.setattr(settings, "alipay_seller_id", "test-seller")
    monkeypatch.setattr(settings, "alipay_private_key_file", private_path)
    monkeypatch.setattr(settings, "alipay_public_key_file", public_path)

    def notify(amount: str, trade_no: str):
        form = {
            "app_id": "test-alipay-app",
            "seller_id": "test-seller",
            "out_trade_no": order["order_no"],
            "trade_no": trade_no,
            "trade_status": "TRADE_SUCCESS",
            "total_amount": amount,
            "notify_id": "alipay-notify-1",
            "timestamp": datetime.now(timezone(timedelta(hours=8))).strftime("%Y-%m-%d %H:%M:%S"),
            "sign_type": "RSA2",
        }
        content = "&".join(
            f"{key}={form[key]}" for key in sorted(form) if key != "sign_type"
        )
        form["sign"] = _sign(key, content.encode())
        return client.post(f"{API}/payments/alipay/notify", data=form)

    before = _available(client, account)
    tampered = notify("9.99", "ALIPAY-TAMPER")
    assert tampered.status_code == 400
    assert _available(client, account) == before
    valid = notify("1.00", "ALIPAY-VALID")
    assert valid.status_code == 200, valid.text
    assert valid.text == "success"
    assert _available(client, account) == before + 100
    assert notify("1.00", "ALIPAY-VALID").status_code == 200
    assert _available(client, account) == before + 100


def test_wechat_v3_signed_encrypted_callback_credits_once(client, account, monkeypatch, tmp_path):
    _verified_account(client, account)
    created = _create_order(client, account, method="wechat", product_id="photon_500")
    order = created["order"]
    platform_key, merchant_private, platform_public = _rsa_files(tmp_path)
    settings = get_settings()
    monkeypatch.setattr(settings, "wechat_app_id", "wx-test-app")
    monkeypatch.setattr(settings, "wechat_mch_id", "1900000109")
    monkeypatch.setattr(settings, "wechat_private_key_file", merchant_private)
    monkeypatch.setattr(settings, "wechat_platform_public_key_file", platform_public)
    monkeypatch.setattr(settings, "wechat_platform_serial_no", "PLATFORM-SERIAL")
    monkeypatch.setattr(settings, "wechat_api_v3_key", "0123456789abcdef0123456789abcdef")

    payment = {
        "appid": "wx-test-app",
        "mchid": "1900000109",
        "out_trade_no": order["order_no"],
        "transaction_id": "WECHAT-TRANSACTION-1",
        "trade_state": "SUCCESS",
        "amount": {"total": 500, "currency": "CNY"},
    }
    nonce = b"testnonce123"
    encrypted = AESGCM(b"0123456789abcdef0123456789abcdef").encrypt(
        nonce, json.dumps(payment, separators=(",", ":")).encode(), b"transaction"
    )
    envelope = {
        "id": "wechat-event-1",
        "resource": {
            "nonce": nonce.decode(),
            "associated_data": "transaction",
            "ciphertext": base64.b64encode(encrypted).decode(),
        },
    }
    raw = json.dumps(envelope, separators=(",", ":")).encode()
    timestamp = str(int(time.time()))
    callback_nonce = "callback-nonce"
    signature = _sign(
        platform_key,
        f"{timestamp}\n{callback_nonce}\n".encode() + raw + b"\n",
    )
    headers = {
        "Wechatpay-Timestamp": timestamp,
        "Wechatpay-Nonce": callback_nonce,
        "Wechatpay-Signature": signature,
        "Wechatpay-Serial": "PLATFORM-SERIAL",
        "Content-Type": "application/json",
    }
    before = _available(client, account)
    response = client.post(f"{API}/payments/wechat/notify", content=raw, headers=headers)
    assert response.status_code == 200, response.text
    assert _available(client, account) == before + 500
    assert client.post(f"{API}/payments/wechat/notify", content=raw, headers=headers).status_code == 200
    assert _available(client, account) == before + 500


def test_card_hmac_callbacks_bind_and_pay(client, account, monkeypatch):
    _verified_account(client, account)
    settings = get_settings()
    monkeypatch.setattr(settings, "card_provider_webhook_secret", "card-webhook-secret")
    started = client.post(
        f"{API}/payments/cards/bindings",
        headers=account["headers"],
        json={"consent_accepted": True},
    ).json()
    with SessionLocal() as db:
        reference = db.execute(
            select(BankCardBinding).where(
                BankCardBinding.binding_id == uuid.UUID(started["binding_id"])
            )
        ).scalar_one().provider_reference

    def callback(data: dict):
        raw = json.dumps(data, separators=(",", ":")).encode()
        timestamp = str(int(time.time()))
        signature = hmac.new(
            b"card-webhook-secret", timestamp.encode() + b"\n" + raw, hashlib.sha256
        ).hexdigest()
        return client.post(
            f"{API}/payments/card/notify",
            content=raw,
            headers={
                "X-Orbit-Timestamp": timestamp,
                "X-Orbit-Signature": signature,
                "Content-Type": "application/json",
            },
        )

    bound = callback(
        {
            "event_id": "card-event-bind",
            "event_type": "card_binding",
            "status": "bound",
            "binding_id": reference,
            "bank_name": "托管测试银行",
            "card_type": "debit",
            "last4": "1888",
        }
    )
    assert bound.status_code == 200, bound.text
    created = _create_order(
        client,
        account,
        method="card",
        card_binding_id=started["binding_id"],
    )
    before = _available(client, account)
    paid = callback(
        {
            "event_id": "card-event-paid",
            "event_type": "payment_succeeded",
            "status": "succeeded",
            "binding_id": reference,
            "order_no": created["order"]["order_no"],
            "amount_cents": 100,
            "transaction_id": "CARD-TRANSACTION-1",
        }
    )
    assert paid.status_code == 200, paid.text
    assert _available(client, account) == before + 100
    forged = client.post(
        f"{API}/payments/card/notify",
        content=b"{}",
        headers={"X-Orbit-Timestamp": str(int(time.time())), "X-Orbit-Signature": "bad"},
    )
    assert forged.status_code == 400
