from __future__ import annotations

import uuid

from tests.conftest import API


def _create(client, account, *, duration_sec, hold):
    return client.post(
        f"{API}/sessions",
        headers=account["headers"],
        json={
            "mode": "light",
            "duration_sec": duration_sec,
            "hold_amount": hold,
            "rule_version": "rv-default",
            "idempotency_key": f"price-{uuid.uuid4()}",
        },
    )


def test_hold_is_calculated_from_duration(client, account):
    """100 积分/10 分钟，15 分钟预扣 150；客户端传的金额不参与最终扣款。"""
    response = _create(client, account, duration_sec=900, hold=1)
    assert response.status_code == 201, response.text
    assert response.json()["hold_amount"] == 150
    balance = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert balance["available"] == 350
    assert balance["held"] == 150


def test_insufficient_balance_returns_recharge_details(client, account):
    from app.db.session import SessionLocal
    from app.modules.ledger.models import PhotonAccount

    with SessionLocal() as db:
        row = db.get(PhotonAccount, uuid.UUID(account["user_id"]))
        row.available = 20
        db.commit()

    response = _create(client, account, duration_sec=900, hold=150)
    assert response.status_code == 403
    body = response.json()["error"]
    assert body["code"] == "INSUFFICIENT_PHOTONS"
    assert body["details"]["required"] == 150
    assert body["details"]["available"] == 20
    assert body["details"]["shortfall"] == 130
    assert body["details"]["action"] == "RECHARGE"


def test_member_monthly_grant_is_idempotent(client, account):
    before = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert before["available"] == 500

    verify = client.post(
        f"{API}/subscriptions/google-play/verify",
        headers=account["headers"],
        json={
            "product_id": "orbit_pro_monthly",
            "purchase_token": "TEST-ACTIVE-monthly-grant",
        },
    )
    assert verify.status_code == 200, verify.text
    assert verify.json()["plan"] == "pro"
    assert verify.json()["monthly_photons"] == 5000

    after = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert after["available"] == 5500
    assert after["plan"] == "pro"
    assert after["monthly_granted"] is True

    again = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert again["available"] == 5500

    ledger = client.get(f"{API}/photon/ledger", headers=account["headers"]).json()
    grants = [x for x in ledger["items"] if x["type"] == "MEMBER_MONTHLY_GRANT"]
    assert len(grants) == 1
    assert grants[0]["amount"] == 5000
