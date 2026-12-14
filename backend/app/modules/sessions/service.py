from __future__ import annotations

import uuid
from datetime import timedelta
from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.db.session import utcnow
from app.modules.ledger.models import PhotonLedger
from app.modules.ledger.service import lock_account, post_entry
from app.modules.rules.service import load_rule, required_hold
from app.modules.subscriptions.service import ensure_monthly_member_grant
from app.modules.sessions.models import FocusSession
from app.modules.users.models import User

MODES = ("light", "medium")


def _existing_by_idempotency(db: Session, key: str) -> FocusSession | None:
    entry = db.execute(
        select(PhotonLedger).where(PhotonLedger.idempotency_key == f"hold:{key}")
    ).scalar_one_or_none()
    if entry is None or entry.session_id is None:
        return None
    return db.get(FocusSession, entry.session_id)


def create_session(
    db: Session,
    user: User,
    *,
    mode: str,
    duration_sec: int,
    hold_amount: int,
    target_apps: list[str],
    whitelist_apps: list[str],
    rule_version: str | None,
    idempotency_key: str,
    title: str | None = None,
) -> FocusSession:
    if user.is_minor:
        raise ApiError("MINOR_PROTECTED", 403, "未成年人保护模式不支持惩罚性专注任务")
    if mode not in MODES:
        raise ApiError("VALIDATION", 422, "模式不合法")
    if not 60 <= duration_sec <= 4 * 3600:
        raise ApiError("VALIDATION", 422, "时长需在 1 分钟到 4 小时之间")
    if hold_amount <= 0:
        raise ApiError("VALIDATION", 422, "封存额度必须大于 0")
    if not idempotency_key:
        raise ApiError("VALIDATION", 422, "缺少幂等键")

    existing = _existing_by_idempotency(db, idempotency_key)
    if existing is not None:
        if existing.user_id != user.user_id:
            raise ApiError("IDEMPOTENCY_CONFLICT", 409, "幂等键已用于其他账户")
        return existing

    version, config = load_rule(db, rule_version)
    # 会员月度光子在启动时补发，保证本次预扣能用到当月权益。
    ensure_monthly_member_grant(db, user)
    # 服务端按选中时长统一计费（10 光子/分钟），忽略旧客户端按固定档位传来的金额。
    hold_amount = required_hold(config, duration_sec)

    active = db.execute(
        select(FocusSession).where(
            FocusSession.user_id == user.user_id, FocusSession.status.in_(("ACTIVE", "EXIT_CONFIRM"))
        )
    ).scalar_one_or_none()
    if active is not None:
        raise ApiError(
            "CONFLICT",
            409,
            "已有进行中的任务",
            {"session_id": str(active.session_id)},
        )

    account = lock_account(db, user.user_id)
    if account.available < hold_amount:
        raise ApiError(
            "INSUFFICIENT_PHOTONS",
            403,
            "光子不足，无法预扣本次时长的光子，请先充值",
            {
                "required": hold_amount,
                "available": account.available,
                "shortfall": hold_amount - account.available,
                "duration_sec": duration_sec,
                "photons_per_minute": int(config.get("photons_per_minute", 10)),
                "action": "RECHARGE",
            },
        )

    now = utcnow()
    session = FocusSession(
        user_id=user.user_id,
        status="ACTIVE",
        mode=mode,
        duration_sec=duration_sec,
        hold_amount=hold_amount,
        title=title,
        start_at=now,
        planned_end_at=now + timedelta(seconds=duration_sec),
        rule_version=version,
        rule_snapshot={
            "config": config,
            "target_apps": list(target_apps),
            "whitelist_apps": list(whitelist_apps),
            "consent_snapshot_version": "consent-v1",
        },
    )
    db.add(session)
    db.flush()

    post_entry(
        db,
        account,
        entry_type="TASK_HOLD",
        amount=hold_amount,
        idempotency_key=f"hold:{idempotency_key}",
        session_id=session.session_id,
        rule_version=version,
    )
    db.commit()
    db.refresh(session)
    return session


def get_session(db: Session, user: User, session_id: uuid.UUID) -> FocusSession:
    session = db.get(FocusSession, session_id)
    if session is None or session.user_id != user.user_id:
        # 不泄露资源是否存在
        raise ApiError("NOT_FOUND", 404, "任务不存在")
    return session


def session_view(session: FocusSession) -> dict[str, Any]:
    return {
        "session_id": str(session.session_id),
        "status": session.status,
        "mode": session.mode,
        "title": session.title,
        "duration_sec": session.duration_sec,
        "hold_amount": session.hold_amount,
        "start_at": session.start_at,
        "planned_end_at": session.planned_end_at,
        "end_at": session.end_at,
        "rule_version": session.rule_version,
        "protection_reason": session.protection_reason,
        "result": session.result,
    }
