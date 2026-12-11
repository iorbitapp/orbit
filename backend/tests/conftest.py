from __future__ import annotations

import os
import tempfile
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

_TMP = Path(tempfile.mkdtemp(prefix="orbit-tests-"))
os.environ["ORBIT_DATABASE_URL"] = f"sqlite+pysqlite:///{_TMP / 'test.db'}"
os.environ["ORBIT_AUTO_CREATE_TABLES"] = "true"
os.environ["ORBIT_DEBUG"] = "true"
os.environ["ORBIT_ALLOW_TEST_PROVIDERS"] = "true"
os.environ["ORBIT_SMS_PROVIDER"] = "test"
os.environ["ORBIT_IDENTITY_PROVIDER"] = "test"
os.environ["ORBIT_SUBSCRIPTION_PROVIDER"] = "test"
os.environ["ORBIT_PAYMENT_MODE"] = "test"
os.environ["ORBIT_IDENTITY_HASH_KEY"] = "test-only-identity-hash-key-not-for-production"

from fastapi.testclient import TestClient  # noqa: E402

from app.db.session import Base, engine  # noqa: E402
from app.main import app  # noqa: E402

API = "/api/v1"


@pytest.fixture(scope="session")
def client():
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def account(client: TestClient) -> dict:
    response = client.post(
        f"{API}/account/anonymous",
        json={
            "device_id": "test-device",
            "consent_accepted": True,
            "adult_confirmed": True,
        },
    )
    assert response.status_code == 201, response.text
    body = response.json()
    return {
        "token": body["access_token"],
        "headers": {"Authorization": f"Bearer {body['access_token']}"},
        "user_id": body["user_id"],
        "available": body["available"],
    }


def create_session(client: TestClient, account: dict, *, hold: int = 100, key: str | None = None):
    return client.post(
        f"{API}/sessions",
        headers=account["headers"],
        json={
            "mode": "light",
            "duration_sec": 1800,
            "hold_amount": hold,
            "target_apps": ["com.demo.shortvideo"],
            "whitelist_apps": ["com.demo.im"],
            "rule_version": "rv-default",
            "idempotency_key": key or f"sess-{uuid.uuid4()}",
        },
    )


def make_event(*, offset_sec: int = 5, duration: int = 40, category="short_video"):
    start = datetime.now(timezone.utc) + timedelta(seconds=offset_sec)
    return {
        "event_id": str(uuid.uuid4()),
        "category": category,
        "app_token": "com.demo.shortvideo",
        "start_at": start.isoformat(),
        "end_at": (start + timedelta(seconds=duration)).isoformat(),
        "source": "usage_stats",
        "quality": "normal",
        "confidence": 0.95,
    }
