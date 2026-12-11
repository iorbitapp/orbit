from __future__ import annotations

import uuid
from typing import Any

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.db.session import utcnow
from app.modules.appeals.models import Appeal, AppealReview
from app.modules.ledger.models import PhotonAccount
from app.modules.ledger.service import post_entry
from app.modules.sessions.models import FocusEvent, FocusSession
from app.modules.users.models import User


def _owned_event(db: Session, user: User, event_id: uuid.UUID) -> FocusEvent:
    event = db.get(FocusEvent, event_id)
    if event is None or event.user_id != user.user_id:
        raise ApiError("NOT_FOUND", 404, "事件不存在")
    return event


def create_appeal(
    db: Session, user: User, event_id: uuid.UUID, *, reason: str, note: str | None, appeal_key: str
) -> Appeal:
    existing = db.execute(
        select(Appeal).where(Appeal.appeal_key == appeal_key)
    ).scalar_one_or_none()
    if existing is not None:
        if existing.user_id != user.user_id:
            raise ApiError("IDEMPOTENCY_CONFLICT", 409, "幂等键冲突")
        return existing

    event = _owned_event(db, user, event_id)
    if event.verdict != "deductible" or event.deducted_amount <= 0:
        raise ApiError("CONFLICT", 409, "该事件没有可申诉的扣除")

    appeal = Appeal(
        event_id=event.event_id,
        user_id=user.user_id,
        status="submitted",
        reason=reason,
        note=note,
        appeal_key=appeal_key,
    )
    db.add(appeal)
    db.commit()
    db.refresh(appeal)
    return appeal


def get_appeal(db: Session, user: User, appeal_id: uuid.UUID) -> Appeal:
    appeal = db.get(Appeal, appeal_id)
    if appeal is None or appeal.user_id != user.user_id:
        raise ApiError("NOT_FOUND", 404, "申诉不存在")
    return appeal


def resolve_appeal(
    db: Session, appeal_id: uuid.UUID, *, decision: str, note: str, reviewer: str
) -> Appeal:
    """复核：撤销时追加更正流水，绝不修改或删除原始流水。"""
    if decision not in ("upheld", "corrected"):
        raise ApiError("VALIDATION", 422, "复核结论不合法")

    appeal = db.get(Appeal, appeal_id)
    if appeal is None:
        raise ApiError("NOT_FOUND", 404, "申诉不存在")
    if appeal.status in ("corrected", "upheld", "closed"):
        return appeal

    event = db.get(FocusEvent, appeal.event_id)
    if event is None:
        raise ApiError("NOT_FOUND", 404, "关联事件不存在")

    previous_status = appeal.status
    appeal.status = decision
    appeal.review_result = note
    appeal.resolved_at = utcnow()
    db.add(
        AppealReview(
            appeal_id=appeal.appeal_id,
            reviewer=reviewer,
            from_status=previous_status,
            to_status=decision,
            note=note,
        )
    )

    if decision == "corrected" and event.deducted_amount > 0:
        account = db.execute(
            select(PhotonAccount)
            .where(PhotonAccount.user_id == appeal.user_id)
            .with_for_update()
        ).scalar_one()
        post_entry(
            db,
            account,
            entry_type="CORRECTION_CREDIT",
            amount=event.deducted_amount,
            idempotency_key=f"appeal:{appeal.appeal_id}",
            session_id=event.session_id,
            event_id=event.event_id,
            rule_version=event.rule_version,
        )
        event.verdict = "exempt"
        event.reason_code = "APPEAL_CORRECTED"

    db.commit()
    db.refresh(appeal)
    return appeal


def appeal_admin_view(db: Session, appeal: Appeal, *, include_reviews: bool = False) -> dict[str, Any]:
    event = db.get(FocusEvent, appeal.event_id)
    session = db.get(FocusSession, event.session_id) if event is not None else None
    data = {
        **appeal_view(appeal),
        "user_id": str(appeal.user_id),
        "evidence": {
            "category": event.category,
            "app_token": event.app_token,
            "start_at": event.start_at,
            "end_at": event.end_at,
            "deducted_amount": event.deducted_amount,
            "event_verdict": event.verdict,
            "session_id": str(event.session_id),
            "rule_version": event.rule_version,
            "session_result": session.result if session is not None else None,
        }
        if event is not None
        else None,
    }
    if include_reviews:
        reviews = db.execute(
            select(AppealReview)
            .where(AppealReview.appeal_id == appeal.appeal_id)
            .order_by(AppealReview.created_at.desc())
        ).scalars()
        data["reviews"] = [
            {
                "review_id": str(review.review_id),
                "reviewer": review.reviewer,
                "from_status": review.from_status,
                "to_status": review.to_status,
                "note": review.note,
                "created_at": review.created_at,
            }
            for review in reviews
        ]
    return data


def list_appeals(
    db: Session, *, status: str | None, page: int, page_size: int
) -> dict[str, Any]:
    filters = []
    if status:
        filters.append(Appeal.status == status)
    total = db.execute(select(func.count(Appeal.appeal_id)).where(*filters)).scalar_one()
    rows = db.execute(
        select(Appeal)
        .where(*filters)
        .order_by(Appeal.created_at.asc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    ).scalars()
    return {
        "items": [appeal_admin_view(db, appeal) for appeal in rows],
        "total": total,
        "page": page,
        "page_size": page_size,
    }


def appeal_view(appeal: Appeal) -> dict[str, Any]:
    return {
        "appeal_id": str(appeal.appeal_id),
        "event_id": str(appeal.event_id),
        "status": appeal.status,
        "reason": appeal.reason,
        "note": appeal.note,
        "review_result": appeal.review_result,
        "created_at": appeal.created_at,
        "resolved_at": appeal.resolved_at,
    }
