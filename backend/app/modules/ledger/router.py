from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.ledger.models import PhotonLedger
from app.modules.settlement.service import ensure_account
from app.modules.users.models import User

router = APIRouter(tags=["photon"])


def _ledger_view(entry: PhotonLedger) -> dict[str, Any]:
    return {
        "ledger_id": str(entry.ledger_id),
        "type": entry.type,
        "amount": entry.amount,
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
    account = ensure_account(db, user.user_id)
    return {
        "available": account.available,
        "held": account.held,
        "total_earned": account.total_earned,
        "total_deducted": account.total_deducted,
        "version": account.version,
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
