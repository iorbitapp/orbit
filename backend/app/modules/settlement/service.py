from __future__ import annotations

import uuid
from datetime import datetime, time, timedelta
from typing import Any

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.db.session import utcnow
from app.modules.ledger.models import PhotonAccount, PhotonLedger
from app.modules.ledger.service import lock_account, post_entry
from app.modules.sessions.models import FocusEvent, FocusSession
from app.modules.settlement.models import SettlementIntent


def _merge_events(events: list[FocusEvent], window_sec: int) -> list[list[FocusEvent]]:
    """同一应用同类别的连续使用合并为一次事件，避免按页面切换重复计费。"""
    groups: list[list[FocusEvent]] = []
    for event in sorted(events, key=lambda e: e.start_at):
        if not groups:
            groups.append([event])
            continue
        last_group = groups[-1]
        last = last_group[-1]
        same_app = last.app_token == event.app_token and last.category == event.category
        within_window = (event.start_at - last.end_at) <= timedelta(seconds=window_sec)
        if same_app and within_window:
            last_group.append(event)
        else:
            groups.append([event])
    return groups


def _today_deducted(db: Session, user_id: uuid.UUID) -> int:
    day_start = datetime.combine(utcnow().date(), time.min, tzinfo=utcnow().tzinfo)
    total = db.execute(
        select(func.coalesce(func.sum(PhotonLedger.amount), 0)).where(
            PhotonLedger.user_id == user_id,
            PhotonLedger.type == "VIOLATION_DEDUCT",
            PhotonLedger.created_at >= day_start,
        )
    ).scalar_one()
    return int(total)


def settle_session(
    db: Session,
    session: FocusSession,
    *,
    idempotency_key: str,
    exit_requested: bool,
    protected_reason: str | None,
) -> dict[str, Any]:
    intent = db.execute(
        select(SettlementIntent).where(SettlementIntent.idempotency_key == idempotency_key)
    ).scalar_one_or_none()
    if intent is not None:
        if intent.session_id != session.session_id:
            raise ApiError("IDEMPOTENCY_CONFLICT", 409, "幂等键已用于其他任务")
        if intent.result is not None:
            return intent.result

    locked = db.execute(
        select(FocusSession)
        .where(FocusSession.session_id == session.session_id)
        .with_for_update()
    ).scalar_one()

    if locked.status == "SETTLED" and locked.result is not None:
        return locked.result
    if locked.status == "PROTECTED" and locked.result is not None:
        return locked.result
    if locked.status not in ("ACTIVE", "EXIT_CONFIRM"):
        raise ApiError("CONFLICT", 409, "任务当前状态不可结算")

    account = lock_account(db, locked.user_id)
    snapshot = locked.rule_snapshot or {}
    config = snapshot.get("config", {})
    hold = locked.hold_amount
    is_protected = bool(protected_reason or locked.protection_reason)
    if protected_reason and not locked.protection_reason:
        locked.protection_reason = protected_reason

    cap_once = int(hold * float(config.get("cap_once_pct", 0.15)))
    cap_daily = int(hold * float(config.get("cap_daily_pct", 0.5)))
    category_rate: dict[str, float] = config.get("category_rate", {})
    agg_window = int(config.get("aggregation_window_sec", 60))

    deductions: list[dict[str, Any]] = []
    d_total = 0
    if not is_protected:
        events = list(
            db.execute(
                select(FocusEvent).where(
                    FocusEvent.session_id == locked.session_id,
                    FocusEvent.verdict == "deductible",
                )
            ).scalars()
        )
        daily_used = _today_deducted(db, locked.user_id)

        for group in _merge_events(events, agg_window):
            first = group[0]
            rate = float(category_rate.get(first.category, 0.0))
            amount = min(int(hold * rate), cap_once)
            if amount <= 0:
                continue
            # 每日封顶：本任务能追加的扣除不超过当日剩余额度
            remaining_today = max(0, cap_daily - daily_used)
            amount = min(amount, remaining_today)
            if amount <= 0:
                break
            daily_used += amount
            d_total += amount

            first.deducted_amount = amount
            for event in group[1:]:
                event.deducted_amount = 0
            deductions.append(
                {
                    "event_id": str(first.event_id),
                    "category": first.category,
                    "app_token": first.app_token,
                    "start_at": first.start_at.isoformat(),
                    "end_at": group[-1].end_at.isoformat(),
                    "duration_sec": int(
                        (group[-1].end_at - first.start_at).total_seconds()
                    ),
                    "amount": amount,
                    "reason_code": "VIOLATION_DEDUCT",
                }
            )

    d_total = min(d_total, hold)
    exit_enabled = bool(config.get("exit_deduction_enabled", False))
    x_amount = int(hold * float(config.get("exit_deduct_pct", 0.15))) if (
        exit_requested and exit_enabled and not is_protected
    ) else 0
    x_amount = min(x_amount, hold)

    consumed = min(hold, d_total + x_amount)
    r_amount = hold - consumed
    reward_enabled = bool(config.get("reward_enabled", False))
    b_amount = (
        int(hold * float(config.get("reward_coef", 0.0)))
        if reward_enabled and not is_protected and d_total == 0 and x_amount == 0
        else 0
    )

    before = {"available": account.available, "held": account.held}
    if d_total:
        post_entry(
            db, account, entry_type="VIOLATION_DEDUCT", amount=d_total,
            idempotency_key=f"settle:{idempotency_key}:d",
            session_id=locked.session_id, rule_version=locked.rule_version,
        )
    if x_amount:
        post_entry(
            db, account, entry_type="TASK_EXIT_DEDUCT", amount=x_amount,
            idempotency_key=f"settle:{idempotency_key}:x",
            session_id=locked.session_id, rule_version=locked.rule_version,
        )
    if r_amount:
        post_entry(
            db, account, entry_type="TASK_RELEASE", amount=r_amount,
            idempotency_key=f"settle:{idempotency_key}:r",
            session_id=locked.session_id, rule_version=locked.rule_version,
        )
    if b_amount:
        post_entry(
            db, account, entry_type="REWARD_CREDIT", amount=b_amount,
            idempotency_key=f"settle:{idempotency_key}:b",
            session_id=locked.session_id, rule_version=locked.rule_version,
        )

    result = {
        "session_id": str(locked.session_id),
        "status": "PROTECTED" if is_protected else "SETTLED",
        "D": d_total,
        "X": x_amount,
        "R": r_amount,
        "B": b_amount,
        "hold_amount": hold,
        "before": before,
        "after": {"available": account.available, "held": account.held},
        "deductions": deductions,
        "protection_reason": locked.protection_reason,
        "rule_version": locked.rule_version,
        "settled_at": utcnow().isoformat(),
    }

    locked.end_at = utcnow()
    locked.status = result["status"]
    locked.result = result
    locked.version += 1

    if intent is None:
        db.add(
            SettlementIntent(
                session_id=locked.session_id,
                user_id=locked.user_id,
                payload={
                    "exit_requested": exit_requested,
                    "protected_reason": protected_reason,
                },
                result=result,
                status="SETTLED",
                idempotency_key=idempotency_key,
            )
        )
    else:
        intent.result = result
        intent.status = "SETTLED"

    db.commit()
    return result


def ensure_account(db: Session, user_id: uuid.UUID) -> PhotonAccount:
    account = db.get(PhotonAccount, user_id)
    if account is None:
        raise ApiError("NOT_FOUND", 404, "光子账户不存在")
    return account
