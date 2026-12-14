from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.ledger.models import PhotonLedger
from app.modules.settlement.service import ensure_account
from app.modules.subscriptions.service import (
    current_subscription,
    ensure_monthly_member_grant,
)
from app.modules.users.models import User

router = APIRouter(tags=["photon"])


# 流水库里 amount 恒为非负，展示时按类型给出带符号值：
# 充值/奖励/返还/会员赠送为 +，封存/违规扣除/提前退出扣除为 -。
CREDIT_TYPES = frozenset(
    {
        "TASK_RELEASE",
        "CORRECTION_CREDIT",
        "REWARD_CREDIT",
        "RECHARGE_CREDIT",
        "MEMBER_MONTHLY_GRANT",
    }
)
DEBIT_TYPES = frozenset({"TASK_HOLD", "VIOLATION_DEDUCT", "TASK_EXIT_DEDUCT"})


def signed_amount(entry: PhotonLedger) -> int:
    if entry.type in DEBIT_TYPES:
        return -entry.amount
    return entry.amount


def _ledger_view(entry: PhotonLedger) -> dict[str, Any]:
    signed = signed_amount(entry)
    return {
        "ledger_id": str(entry.ledger_id),
        "type": entry.type,
        "amount": signed,
        "signed_amount": signed,
        "available_before": entry.available_before,
        "available_after": entry.available_after,
        "held_before": entry.held_before,
        "held_after": entry.held_after,
        "session_id": str(entry.session_id) if entry.session_id else None,
        "event_id": str(entry.event_id) if entry.event_id else None,
        "rule_version": entry.rule_version,
        "created_at": entry.created_at,
    }


@router.get("/photon/account")
def get_account(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict[str, Any]:
    ensure_monthly_member_grant(db, user)
    account = ensure_account(db, user.user_id)
    subscription = current_subscription(db, user)
    return {
        "available": account.available,
        "held": account.held,
        "total_earned": account.total_earned,
        "total_deducted": account.total_deducted,
        "version": account.version,
        "plan": subscription["plan"],
        "monthly_photons": subscription.get("monthly_photons"),
        "monthly_period": subscription.get("monthly_period"),
        "monthly_granted": subscription.get("monthly_granted"),
    }


@router.get("/photon/ledger")
def get_ledger(
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    type: str | None = Query(default=None),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    stmt = select(PhotonLedger).where(PhotonLedger.user_id == user.user_id)
    if type:
        stmt = stmt.where(PhotonLedger.type == type)
    rows = db.execute(
        stmt.order_by(PhotonLedger.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    ).scalars()
    return {"items": [_ledger_view(e) for e in rows], "page": page, "page_size": page_size}
