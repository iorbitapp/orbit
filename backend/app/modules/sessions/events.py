from __future__ import annotations

import uuid
from datetime import datetime, timedelta
from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.db.session import ensure_aware
from app.modules.sessions.models import FocusEvent, FocusSession

CATEGORIES = ("short_video", "social", "whitelist", "system")


def ingest_events(
    db: Session, session: FocusSession, events: list[dict[str, Any]]
) -> dict[str, Any]:
    if session.status not in ("ACTIVE", "EXIT_CONFIRM"):
        raise ApiError("CONFLICT", 409, "任务已结束，不能继续上报事件")

    snapshot = session.rule_snapshot or {}
    config = snapshot.get("config", {})
    whitelist = set(snapshot.get("whitelist_apps", []))
    touch_threshold = float(config.get("touch_threshold_sec", 3))
    agg_window = int(config.get("aggregation_window_sec", 60))
    confidence_threshold = float(config.get("confidence_threshold", 0.5))
    grace = int(config.get("event_grace_window_sec", 120))

    accepted: list[str] = []
    duplicates: list[str] = []
    protected = 0
    lower_bound = ensure_aware(session.start_at) - timedelta(seconds=grace)
    upper_bound = ensure_aware(session.planned_end_at) + timedelta(seconds=grace)

    for raw in events:
        if raw["category"] not in CATEGORIES:
            raise ApiError("VALIDATION", 422, "事件类别不合法")

        event_id: uuid.UUID = raw["event_id"]
        if db.get(FocusEvent, event_id) is not None:
            duplicates.append(str(event_id))
            continue

        start_at: datetime = ensure_aware(raw["start_at"])
        end_at: datetime = ensure_aware(raw["end_at"])
        if end_at < start_at:
            raise ApiError("VALIDATION", 422, "事件结束时间早于开始时间")

        bucket = int(start_at.timestamp() // max(agg_window, 1))
        dedup_key = f"{session.session_id}:{raw['app_token']}:{raw['category']}:{bucket}"
        if db.execute(
            select(FocusEvent).where(FocusEvent.dedup_key == dedup_key)
        ).scalar_one_or_none() is not None:
            duplicates.append(str(event_id))
            continue

        verdict, reason = "deductible", None
        if raw["category"] == "system" or raw["app_token"] in whitelist:
            verdict, reason = "exempt", "WHITELIST_OR_SYSTEM"
        elif (end_at - start_at).total_seconds() < touch_threshold:
            verdict, reason = "exempt", "TOUCH_FILTERED"
        elif raw.get("quality", "normal") != "normal" or float(
            raw.get("confidence", 1.0)
        ) < confidence_threshold:
            verdict, reason = "protected", "PROTECTED_LOW_CONFIDENCE"
        elif start_at < lower_bound or end_at > upper_bound:
            verdict, reason = "protected", "PROTECTED_OUT_OF_WINDOW"

        if verdict == "protected":
            protected += 1

        db.add(
            FocusEvent(
                event_id=event_id,
                user_id=session.user_id,
                session_id=session.session_id,
                category=raw["category"],
                app_token=raw["app_token"],
                start_at=start_at,
                end_at=end_at,
                source=raw.get("source", "usage_stats"),
                quality=raw.get("quality", "normal"),
                confidence=float(raw.get("confidence", 1.0)),
                dedup_key=dedup_key,
                verdict=verdict,
                reason_code=reason,
                rule_version=session.rule_version,
            )
        )
        accepted.append(str(event_id))

    db.commit()
    return {
        "accepted": len(accepted),
        "duplicates": len(duplicates),
        "protected": protected,
        "items": accepted,
    }


def mark_protected(db: Session, session: FocusSession, reason: str) -> FocusSession:
    """权限撤回/监测失效：只记录原因，结算时按保护规则全额返还。"""
    if session.status not in ("ACTIVE", "EXIT_CONFIRM"):
        raise ApiError("CONFLICT", 409, "任务当前状态不支持保护标记")
    session.protection_reason = reason
    db.commit()
    db.refresh(session)
    return session
