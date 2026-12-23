from __future__ import annotations

import uuid

from fastapi.testclient import TestClient

API = "/api/v1"


def test_relax_config_public(client: TestClient):
    r = client.get(f"{API}/relax/config")
    assert r.status_code == 200, r.text
    body = r.json()
    assert body["version"] == "relax-v3"
    assert body["max_timer_sec"] == 3600
    assert body["timer_step_sec"] == 60
    assert 3600 in body["timer_options_sec"]
    assert any(p["id"] == "478" for p in body["patterns"])
    assert body["patterns"][0]["inhale_sec"] == 4
    noises = {n["id"] for n in body["noises"]}
    assert {"wind", "ocean", "rain", "stream", "campfire"}.issubset(noises)
    assert len(body["noises"]) >= 5
    assets = {n["id"]: n["asset"] for n in body["noises"]}
    assert assets["wind"] == "wind.pcm"
    assert assets["stream"] == "stream.pcm"


def test_relax_config_requires_no_auth(client: TestClient):
    # 配置公开：无 token 也能拿到，支持冷启动离线缓存
    r = client.get(f"{API}/relax/config")
    assert r.status_code == 200


def test_relax_record_and_stats(client: TestClient, account: dict):
    h = account["headers"]
    key = str(uuid.uuid4())
    payload = {
        "pattern_id": "478",
        "noise_id": "rain",
        "planned_sec": 300,
        "actual_sec": 285,
        "cycles": 4,
        "completed": True,
        "idempotency_key": key,
    }
    r = client.post(f"{API}/relax/sessions", headers=h, json=payload)
    assert r.status_code == 201, r.text
    body = r.json()
    assert body["created"] is True
    assert body["actual_sec"] == 285

    # 同一 idempotency_key 重传不重复写入
    r2 = client.post(f"{API}/relax/sessions", headers=h, json=payload)
    assert r2.status_code == 201
    assert r2.json()["created"] is False
    assert r2.json()["record_id"] == body["record_id"]

    stats = client.get(f"{API}/relax/stats", headers=h)
    assert stats.status_code == 200
    s = stats.json()
    assert s["total_sessions"] == 1
    assert s["total_sec"] == 285
    assert s["completed_sessions"] == 1
    assert s["streak_days"] >= 1
    assert s["by_pattern"].get("478") == 1
    assert len(s["last_7_days"]) == 7


def test_relax_record_requires_auth(client: TestClient):
    r = client.post(
        f"{API}/relax/sessions",
        json={
            "pattern_id": "even",
            "planned_sec": 60,
            "actual_sec": 60,
            "cycles": 1,
            "idempotency_key": str(uuid.uuid4()),
        },
    )
    assert r.status_code == 401


def test_relax_stats_empty(client: TestClient, account: dict):
    s = client.get(f"{API}/relax/stats", headers=account["headers"])
    assert s.status_code == 200
    body = s.json()
    assert body["total_sessions"] == 0
    assert body["total_sec"] == 0
    assert body["streak_days"] == 0
