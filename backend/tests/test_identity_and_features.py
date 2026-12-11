from __future__ import annotations

import uuid

from fastapi.testclient import TestClient
from sqlalchemy import select

from app.db.session import SessionLocal
from app.modules.subscriptions.models import Subscription
from app.modules.users.identity_models import PhoneIdentity, RealNameVerification
from tests.conftest import API, create_session, make_event


def _code(client: TestClient, path: str, phone: str, headers: dict | None = None) -> dict:
    response = client.post(f"{API}{path}", json={"phone": phone}, headers=headers or {})
    assert response.status_code == 201, response.text
    body = response.json()
    assert body["test_mode"] is True
    return body


def _bind(client: TestClient, account: dict, phone: str) -> dict:
    challenge = _code(client, "/account/phone/code", phone, account["headers"])
    response = client.post(
        f"{API}/account/phone/bind",
        headers=account["headers"],
        json={"request_id": challenge["request_id"], "code": challenge["test_code"]},
    )
    assert response.status_code == 200, response.text
    return response.json()


def test_anonymous_account_requires_privacy_and_adult_confirmation(client):
    response = client.post(f"{API}/account/anonymous", json={"device_id": "no-consent"})
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "CONSENT_REQUIRED"


def test_phone_binding_preserves_account_and_stores_only_hash_and_mask(client, account):
    bound = _bind(client, account, "13800000001")
    assert bound["phone_bound"] is True
    assert "13800000001" not in bound["phone_mask"]

    profile = client.get(f"{API}/account", headers=account["headers"]).json()
    assert profile["user_id"] == account["user_id"]
    assert profile["account_type"] == "registered"
    assert profile["phone_bound"] is True

    with SessionLocal() as db:
        phone = db.execute(
            select(PhoneIdentity).where(
                PhoneIdentity.user_id == uuid.UUID(account["user_id"])
            )
        ).scalar_one()
        assert len(phone.phone_hash) == 64
        assert phone.phone_hash != "13800000001"


def test_phone_login_recovers_same_account_and_new_phone_requires_consent(client, account):
    _bind(client, account, "13800000002")
    challenge = _code(client, "/auth/phone/code", "13800000002")
    response = client.post(
        f"{API}/auth/phone/login",
        json={
            "request_id": challenge["request_id"],
            "code": challenge["test_code"],
            "device_id": "new-device",
        },
    )
    assert response.status_code == 200, response.text
    assert response.json()["user_id"] == account["user_id"]
    assert response.json()["created"] is False

    new_challenge = _code(client, "/auth/phone/code", "13800000003")
    rejected = client.post(
        f"{API}/auth/phone/login",
        json={
            "request_id": new_challenge["request_id"],
            "code": new_challenge["test_code"],
        },
    )
    assert rejected.status_code == 422
    accepted = client.post(
        f"{API}/auth/phone/login",
        json={
            "request_id": new_challenge["request_id"],
            "code": new_challenge["test_code"],
            "consent_accepted": True,
            "adult_confirmed": True,
        },
    )
    assert accepted.status_code == 200, accepted.text
    assert accepted.json()["created"] is True
    assert accepted.json()["available"] == 1000


def test_wrong_sms_code_is_rejected_and_consumed_code_cannot_be_reused(client, account):
    challenge = _code(client, "/account/phone/code", "13800000004", account["headers"])
    wrong = client.post(
        f"{API}/account/phone/bind",
        headers=account["headers"],
        json={"request_id": challenge["request_id"], "code": "000000"},
    )
    assert wrong.status_code == 422
    correct = client.post(
        f"{API}/account/phone/bind",
        headers=account["headers"],
        json={"request_id": challenge["request_id"], "code": challenge["test_code"]},
    )
    assert correct.status_code == 200
    second = client.post(
        f"{API}/account/phone/bind",
        headers=account["headers"],
        json={"request_id": challenge["request_id"], "code": challenge["test_code"]},
    )
    assert second.status_code == 422
    assert second.json()["error"]["code"] == "SMS_CODE_EXPIRED"


def test_real_name_consent_masking_and_minor_protection(client, account):
    _bind(client, account, "13800000006")
    denied = client.post(
        f"{API}/account/real-name",
        headers=account["headers"],
        json={"name": "测试用户", "id_number": "TEST-ADULT"},
    )
    assert denied.status_code == 422
    verified = client.post(
        f"{API}/account/real-name",
        headers=account["headers"],
        json={
            "name": "测试用户",
            "id_number": "TEST-ADULT",
            "consent_accepted": True,
        },
    )
    assert verified.status_code == 201, verified.text
    assert verified.json()["status"] == "verified"
    assert verified.json()["test_mode"] is True
    assert verified.json()["name_mask"] != "测试用户"
    with SessionLocal() as db:
        row = db.execute(
            select(RealNameVerification).where(
                RealNameVerification.user_id == uuid.UUID(account["user_id"])
            )
        ).scalar_one()
        assert row.name_mask == "测*"
        assert not hasattr(row, "id_number")


def test_verified_minor_cannot_start_punitive_session(client, account):
    _bind(client, account, "13800000007")
    response = client.post(
        f"{API}/account/real-name",
        headers=account["headers"],
        json={
            "name": "测试少年",
            "id_number": "TEST-MINOR",
            "consent_accepted": True,
        },
    )
    assert response.json()["is_minor"] is True
    assert create_session(client, account).status_code == 403


def test_subscription_verification_is_account_bound_and_does_not_store_token(client, account):
    initial = client.get(f"{API}/subscriptions/current", headers=account["headers"]).json()
    assert initial["plan"] == "free"
    assert client.get(
        f"{API}/records/insights?days=90", headers=account["headers"]
    ).status_code == 403
    token = f"TEST-ACTIVE-{uuid.uuid4()}"
    verified = client.post(
        f"{API}/subscriptions/google-play/verify",
        headers=account["headers"],
        json={"product_id": "orbit_pro_monthly", "purchase_token": token},
    )
    assert verified.status_code == 200, verified.text
    assert verified.json()["plan"] == "pro"
    assert verified.json()["test_mode"] is True
    assert client.get(
        f"{API}/records/insights?days=90", headers=account["headers"]
    ).status_code == 200
    with SessionLocal() as db:
        rows = db.execute(select(Subscription)).scalars().all()
        matching = [row for row in rows if row.user_id == uuid.UUID(account["user_id"])]
        assert len(matching) == 1
        assert matching[0].purchase_token_hash != token


def test_experiments_are_stable_and_deep_insights_use_events(client, account):
    first = client.get(f"{API}/experiments/assignments", headers=account["headers"])
    second = client.get(f"{API}/experiments/assignments", headers=account["headers"])
    assert first.status_code == 200
    assert [(x["experiment_key"], x["variant"]) for x in first.json()["items"]] == [
        (x["experiment_key"], x["variant"]) for x in second.json()["items"]
    ]

    session = create_session(client, account).json()
    event = make_event(duration=40)
    uploaded = client.post(
        f"{API}/sessions/{session['session_id']}/events:batch",
        headers=account["headers"],
        json={"events": [event]},
    )
    assert uploaded.status_code == 200
    settled = client.post(
        f"{API}/sessions/{session['session_id']}/settle",
        headers=account["headers"],
        json={"idempotency_key": f"settle-{uuid.uuid4()}"},
    )
    assert settled.status_code == 200
    insights = client.get(
        f"{API}/records/insights?days=7&timezone=UTC", headers=account["headers"]
    )
    assert insights.status_code == 200, insights.text
    body = insights.json()
    assert body["summary"]["completed_sessions"] == 1
    assert body["summary"]["net_deducted_photons"] == 10
    assert body["by_category"][0]["category"] == "short_video"
    assert body["by_category"][0]["event_count"] == 1


def test_ops_queue_requires_auth_and_exposes_review_audit(client, account):
    session = create_session(client, account).json()
    event = make_event()
    client.post(
        f"{API}/sessions/{session['session_id']}/events:batch",
        headers=account["headers"],
        json={"events": [event]},
    )
    client.post(
        f"{API}/sessions/{session['session_id']}/settle",
        headers=account["headers"],
        json={"idempotency_key": f"settle-{uuid.uuid4()}"},
    )
    appeal = client.post(
        f"{API}/events/{event['event_id']}/appeals",
        headers=account["headers"],
        json={"reason": "误触", "note": "测试复核", "appeal_key": f"ap-{uuid.uuid4()}"},
    ).json()
    assert client.get(f"{API}/ops/appeals").status_code == 403
    admin = {"X-Admin-Token": "dev-admin", "X-Admin-Actor": "pytest-reviewer"}
    queue = client.get(f"{API}/ops/appeals?status=submitted", headers=admin)
    assert queue.status_code == 200
    assert any(row["appeal_id"] == appeal["appeal_id"] for row in queue.json()["items"])
    resolved = client.post(
        f"{API}/appeals/{appeal['appeal_id']}/resolve",
        headers=admin,
        json={"decision": "corrected", "note": "证据不足，返还"},
    )
    assert resolved.status_code == 200
    detail = client.get(f"{API}/ops/appeals/{appeal['appeal_id']}", headers=admin).json()
    assert detail["reviews"][0]["reviewer"] == "pytest-reviewer"
    assert detail["reviews"][0]["to_status"] == "corrected"
    assert client.get("/ops/appeals").status_code == 200
