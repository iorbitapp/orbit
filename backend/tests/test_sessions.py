from __future__ import annotations

import uuid

from tests.conftest import API, create_session


def test_new_account_has_initial_photons(account):
    assert account["available"] == 500


def test_session_hold_moves_available_to_held(client, account):
    response = create_session(client, account)
    assert response.status_code == 201, response.text
    body = response.json()
    assert body["status"] == "ACTIVE"
    assert body["hold_amount"] == 100

    account_body = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert account_body["available"] == 400
    assert account_body["held"] == 100

    ledger = client.get(f"{API}/photon/ledger", headers=account["headers"]).json()
    hold = next(item for item in ledger["items"] if item["type"] == "TASK_HOLD")
    assert hold["amount"] == -100  # 展示符号：封存为负
    assert hold["signed_amount"] == -100
    assert hold["available_before"] == 500
    assert hold["available_after"] == 400
    assert hold["held_after"] == 100


def test_session_creation_is_idempotent(client, account):
    key = f"sess-{uuid.uuid4()}"
    first = create_session(client, account, key=key)
    second = create_session(client, account, key=key)
    assert first.status_code == 201
    assert second.status_code == 201
    assert first.json()["session_id"] == second.json()["session_id"]

    account_body = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert account_body["available"] == 400
    assert account_body["held"] == 100


def test_insufficient_balance_is_rejected(client, account):
    from app.db.session import SessionLocal
    from app.modules.ledger.models import PhotonAccount
    import uuid as _uuid

    with SessionLocal() as db:
        row = db.get(PhotonAccount, _uuid.UUID(account["user_id"]))
        row.available = 50
        db.commit()

    response = create_session(client, account, hold=100)
    assert response.status_code == 403
    assert response.json()["error"]["code"] == "INSUFFICIENT_PHOTONS"

    account_body = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert account_body["available"] == 50
    assert account_body["held"] == 0


def test_second_active_session_conflicts(client, account):
    assert create_session(client, account).status_code == 201
    response = create_session(client, account)
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "CONFLICT"


def test_settle_without_violation_returns_hold(client, account):
    session = create_session(client, account).json()
    response = client.post(
        f"{API}/sessions/{session['session_id']}/settle",
        headers=account["headers"],
        json={"idempotency_key": f"settle-{uuid.uuid4()}"},
    )
    assert response.status_code == 200, response.text
    result = response.json()
    assert result["status"] == "SETTLED"
    assert result["D"] == 0
    assert result["R"] == 100

    account_body = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert account_body["available"] == 500
    assert account_body["held"] == 0
    assert account_body["total_deducted"] == 0
