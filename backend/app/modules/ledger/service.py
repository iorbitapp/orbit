from __future__ import annotations

import uuid

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.modules.ledger.models import PhotonAccount, PhotonLedger


def lock_account(db: Session, user_id: uuid.UUID) -> PhotonAccount:
    """结算/预扣前锁定账户行，余额与流水必须在同一事务内变化。"""
    account = db.execute(
        select(PhotonAccount)
        .where(PhotonAccount.user_id == user_id)
        .with_for_update()
    ).scalar_one_or_none()
    if account is None:
        raise ApiError("NOT_FOUND", 404, "光子账户不存在")
    return account


def post_entry(
    db: Session,
    account: PhotonAccount,
    *,
    entry_type: str,
    amount: int,
    idempotency_key: str,
    session_id: uuid.UUID | None = None,
    event_id: uuid.UUID | None = None,
    rule_version: str | None = None,
) -> PhotonLedger:
    """按流水类型更新余额并追加不可变流水。金额一律为非负整数光子。"""
    if amount < 0:
        raise ApiError("VALIDATION", 422, "流水金额不能为负")

    before_available, before_held = account.available, account.held

    if entry_type == "TASK_HOLD":
        account.available -= amount
        account.held += amount
    elif entry_type == "TASK_RELEASE":
        account.held -= amount
        account.available += amount
    elif entry_type == "VIOLATION_DEDUCT":
        account.held -= amount
        account.total_deducted += amount
    elif entry_type == "TASK_EXIT_DEDUCT":
        account.held -= amount
        account.total_deducted += amount
    elif entry_type == "CORRECTION_CREDIT":
        account.available += amount
    elif entry_type == "REWARD_CREDIT":
        account.available += amount
        account.total_earned += amount
    elif entry_type == "RECHARGE_CREDIT":
        account.available += amount
        account.total_earned += amount
    elif entry_type == "MEMBER_MONTHLY_GRANT":
        account.available += amount
        account.total_earned += amount
    else:
        raise ApiError("VALIDATION", 422, f"未知流水类型 {entry_type}")

    if account.available < 0 or account.held < 0:
        raise ApiError("LIMIT_REACHED", 403, "光子余额不足，操作被拒绝")

    account.version += 1
    entry = PhotonLedger(
        user_id=account.user_id,
        type=entry_type,
        amount=amount,
        available_before=before_available,
        available_after=account.available,
        held_before=before_held,
        held_after=account.held,
        session_id=session_id,
        event_id=event_id,
        rule_version=rule_version,
        idempotency_key=idempotency_key,
    )
    db.add(entry)
    return entry
