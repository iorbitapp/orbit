from __future__ import annotations

from collections import defaultdict
from datetime import date, datetime, time, timedelta
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.core.errors import ApiError
from app.db.session import ensure_aware, get_db, utcnow
from app.modules.ledger.models import PhotonLedger
from app.modules.sessions.models import FocusEvent, FocusSession
from app.modules.subscriptions.service import current_subscription
from app.modules.users.models import User

router = APIRouter(tags=["records"])


@router.get("/records/daily")
def daily_records(
    days: int = Query(default=7, ge=1, le=90),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """按日汇总任务与扣除，统计口径直接由会话/账本计算，不冗余存计数器。"""
    end = utcnow()
    start = datetime.combine(end.date() - timedelta(days=days - 1), time.min, tzinfo=end.tzinfo)

    rows = db.execute(
        select(FocusSession).where(
            FocusSession.user_id == user.user_id, FocusSession.created_at >= start
        )
    ).scalars()

    buckets: dict[date, dict[str, Any]] = defaultdict(
        lambda: {
            "focus_duration_sec": 0,
            "sessions": 0,
            "completed": 0,
            "protected": 0,
            "deducted_photons": 0,
        }
    )
    for session in rows:
        key = session.created_at.date()
        bucket = buckets[key]
        bucket["sessions"] += 1
        if session.status == "SETTLED":
            bucket["completed"] += 1
            bucket["focus_duration_sec"] += session.duration_sec
            result = session.result or {}
            bucket["deducted_photons"] += int(result.get("D", 0)) + int(result.get("X", 0))
        elif session.status == "PROTECTED":
            bucket["protected"] += 1
            bucket["focus_duration_sec"] += session.duration_sec

    items = []
    for offset in range(days):
        day = (start + timedelta(days=offset)).date()
        bucket = buckets.get(day, {})
        items.append(
            {
                "date": day.isoformat(),
                "focus_duration_sec": bucket.get("focus_duration_sec", 0),
                "sessions": bucket.get("sessions", 0),
                "completed": bucket.get("completed", 0),
                "protected": bucket.get("protected", 0),
                "deducted_photons": bucket.get("deducted_photons", 0),
            }
        )
    return {"items": items, "metric_version": "mv-1"}


def _focus_summary(rows: list[FocusSession], timezone: ZoneInfo) -> dict[str, Any]:
    terminal = [row for row in rows if row.status in ("SETTLED", "PROTECTED", "CANCELLED")]
    completed = [row for row in rows if row.status in ("SETTLED", "PROTECTED")]
    return {
        "total_sessions": len(rows),
        "completed_sessions": len(completed),
        "protected_sessions": sum(row.status == "PROTECTED" for row in rows),
        "completion_rate": round(len(completed) / len(terminal), 4) if terminal else 0.0,
        "focus_duration_sec": sum(row.duration_sec for row in completed),
        "deducted_photons": sum(
            int((row.result or {}).get("D", 0)) + int((row.result or {}).get("X", 0))
            for row in completed
        ),
    }


@router.get("/records/insights")
def deep_insights(
    days: int = Query(default=30, ge=7, le=90),
    timezone_name: str = Query(default="Asia/Shanghai", alias="timezone"),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """深度统计由原始任务与事件计算，避免冗余计数器与账本产生分歧。"""
    try:
        timezone = ZoneInfo(timezone_name)
    except ZoneInfoNotFoundError as exc:
        raise ApiError("VALIDATION", 422, "时区不合法") from exc
    if days > 30 and not current_subscription(db, user)["active"]:
        raise ApiError("SUBSCRIPTION_REQUIRED", 403, "90 天深度统计需要有效 Pro 订阅")

    now = utcnow()
    local_today = now.astimezone(timezone).date()
    local_start = datetime.combine(
        local_today - timedelta(days=days - 1), time.min, tzinfo=timezone
    )
    start = local_start.astimezone(ZoneInfo("UTC"))
    previous_start = start - timedelta(days=days)
    rows = list(
        db.execute(
            select(FocusSession).where(
                FocusSession.user_id == user.user_id,
                FocusSession.start_at >= previous_start,
                FocusSession.start_at < start + timedelta(days=days),
            )
        ).scalars()
    )
    current_rows = [row for row in rows if ensure_aware(row.start_at) >= start]
    previous_rows = [row for row in rows if ensure_aware(row.start_at) < start]
    current_ids = [row.session_id for row in current_rows]
    events = (
        list(
            db.execute(
                select(FocusEvent).where(FocusEvent.session_id.in_(current_ids))
            ).scalars()
        )
        if current_ids
        else []
    )

    category_buckets: dict[str, dict[str, Any]] = defaultdict(
        lambda: {"event_count": 0, "duration_sec": 0, "deducted_photons": 0}
    )
    for event in events:
        if event.deducted_amount <= 0:
            continue
        bucket = category_buckets[event.category]
        bucket["event_count"] += 1
        bucket["duration_sec"] += int(
            (ensure_aware(event.end_at) - ensure_aware(event.start_at)).total_seconds()
        )
        if event.verdict == "deductible":
            bucket["deducted_photons"] += event.deducted_amount

    focused_days = {
        ensure_aware(row.start_at).astimezone(timezone).date()
        for row in current_rows
        if row.status in ("SETTLED", "PROTECTED")
    }
    cursor = local_today if local_today in focused_days else local_today - timedelta(days=1)
    streak = 0
    while cursor in focused_days:
        streak += 1
        cursor -= timedelta(days=1)

    hours: dict[int, int] = defaultdict(int)
    for row in current_rows:
        if row.status in ("SETTLED", "PROTECTED"):
            hour = ensure_aware(row.start_at).astimezone(timezone).hour
            hours[hour] += row.duration_sec
    best_hours = [
        {"hour": hour, "focus_duration_sec": seconds}
        for hour, seconds in sorted(hours.items(), key=lambda item: item[1], reverse=True)[:3]
    ]
    correction_rows = (
        list(
            db.execute(
                select(PhotonLedger).where(
                    PhotonLedger.user_id == user.user_id,
                    PhotonLedger.type == "CORRECTION_CREDIT",
                    PhotonLedger.session_id.in_(current_ids),
                )
            ).scalars()
        )
        if current_ids
        else []
    )
    corrections = sum(entry.amount for entry in correction_rows)

    summary = _focus_summary(current_rows, timezone)
    previous = _focus_summary(previous_rows, timezone)
    summary["returned_corrections"] = corrections
    summary["net_deducted_photons"] = max(0, summary["deducted_photons"] - corrections)
    previous_focus = previous["focus_duration_sec"]
    trend_pct = (
        round((summary["focus_duration_sec"] - previous_focus) / previous_focus * 100, 1)
        if previous_focus
        else None
    )
    return {
        "range": {"days": days, "timezone": timezone_name, "start_date": local_start.date()},
        "summary": summary,
        "streak_days": streak,
        "best_focus_hours": best_hours,
        "by_category": [
            {"category": category, **values}
            for category, values in sorted(category_buckets.items())
        ],
        "trend": {
            "previous_focus_duration_sec": previous_focus,
            "focus_change_pct": trend_pct,
            "previous_completion_rate": previous["completion_rate"],
        },
        "metric_version": "mv-2",
    }
