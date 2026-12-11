from __future__ import annotations

import uuid

from tests.conftest import API, create_session, make_event


def _upload(client, account, session_id, events):
    return client.post(
        f"{API}/sessions/{session_id}/events:batch",
        headers=account["headers"],
        json={"events": events},
    )


def _settle(client, account, session_id, **body):
    return client.post(
        f"{API}/sessions/{session_id}/settle",
        headers=account["headers"],
        json={"idempotency_key": f"settle-{uuid.uuid4()}", **body},
    )


def test_violation_is_deducted_and_rest_returned(client, account):
    session = create_session(client, account).json()
    event = make_event(duration=40)
    upload = _upload(client, account, session["session_id"], [event])
    assert upload.status_code == 200, upload.text
    assert upload.json()["accepted"] == 1

    result = _settle(client, account, session["session_id"]).json()
    # 短视频 10% * 100 = 10，未超过单次封顶 15
    assert result["D"] == 10
    assert result["R"] == 90
    assert result["deductions"][0]["event_id"] == event["event_id"]

    balance = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert balance["available"] == 990
    assert balance["held"] == 0
    assert balance["total_deducted"] == 10


def test_duplicate_event_upload_only_counts_once(client, account):
    session = create_session(client, account).json()
    event = make_event()
    _upload(client, account, session["session_id"], [event])
    second = _upload(client, account, session["session_id"], [event]).json()
    assert second["accepted"] == 0
    assert second["duplicates"] == 1

    result = _settle(client, account, session["session_id"]).json()
    assert result["D"] == 10


def test_touch_filter_and_whitelist_are_exempt(client, account):
    session = create_session(client, account).json()
    touch = make_event(duration=1)
    whitelisted = make_event(duration=120)
    whitelisted["app_token"] = "com.demo.im"
    _upload(client, account, session["session_id"], [touch, whitelisted])

    result = _settle(client, account, session["session_id"]).json()
    assert result["D"] == 0
    assert result["R"] == 100


def test_protected_settlement_never_deducts(client, account):
    session = create_session(client, account).json()
    _upload(client, account, session["session_id"], [make_event(duration=300)])

    result = _settle(
        client, account, session["session_id"], protected_reason="PROTECTED_PERMISSION"
    ).json()
    assert result["status"] == "PROTECTED"
    assert result["D"] == 0
    assert result["R"] == 100

    balance = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert balance["available"] == 1000
    assert balance["total_deducted"] == 0


def test_repeated_settle_returns_same_result_without_new_entries(client, account):
    session = create_session(client, account).json()
    _upload(client, account, session["session_id"], [make_event()])

    key = f"settle-{uuid.uuid4()}"
    first = client.post(
        f"{API}/sessions/{session['session_id']}/settle",
        headers=account["headers"],
        json={"idempotency_key": key},
    ).json()
    second = client.post(
        f"{API}/sessions/{session['session_id']}/settle",
        headers=account["headers"],
        json={"idempotency_key": key},
    ).json()
    assert first["D"] == second["D"]

    ledger = client.get(
        f"{API}/photon/ledger?page=1&page_size=100", headers=account["headers"]
    ).json()
    types = [item["type"] for item in ledger["items"]]
    assert types.count("VIOLATION_DEDUCT") == 1
    assert types.count("TASK_RELEASE") == 1


def test_appeal_correction_appends_credit_and_keeps_original_entry(client, account):
    session = create_session(client, account).json()
    event = make_event()
    _upload(client, account, session["session_id"], [event])
    _settle(client, account, session["session_id"])

    appeal = client.post(
        f"{API}/events/{event['event_id']}/appeals",
        headers=account["headers"],
        json={"reason": "误触", "note": "手滑点开", "appeal_key": f"ap-{uuid.uuid4()}"},
    )
    assert appeal.status_code == 201, appeal.text
    appeal_id = appeal.json()["appeal_id"]

    resolved = client.post(
        f"{API}/appeals/{appeal_id}/resolve",
        headers={"X-Admin-Token": "dev-admin"},
        json={"decision": "corrected", "note": "撤销该笔扣除"},
    )
    assert resolved.status_code == 200, resolved.text
    assert resolved.json()["status"] == "corrected"

    balance = client.get(f"{API}/photon/account", headers=account["headers"]).json()
    assert balance["available"] == 1000

    ledger = client.get(
        f"{API}/photon/ledger?page=1&page_size=100", headers=account["headers"]
    ).json()
    types = [item["type"] for item in ledger["items"]]
    assert types.count("VIOLATION_DEDUCT") == 1
    assert types.count("CORRECTION_CREDIT") == 1


def test_events_rejected_after_settlement(client, account):
    session = create_session(client, account).json()
    _settle(client, account, session["session_id"])
    response = _upload(client, account, session["session_id"], [make_event()])
    assert response.status_code == 409
