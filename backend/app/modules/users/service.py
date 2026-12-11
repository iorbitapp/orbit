from __future__ import annotations

import uuid

from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import ApiError
from app.core.security import issue_token
from app.modules.ledger.models import PhotonAccount, PhotonLedger
from app.modules.rules.service import load_rule
from app.modules.users.identity_models import (
    ConsentRecord,
    PhoneIdentity,
    RealNameVerification,
    SmsChallenge,
)
from app.modules.users.models import User, UserSession
from app.db.session import utcnow


def create_user_account(
    db: Session,
    device_id: str | None,
    *,
    account_type: str,
    consent_version: str,
    phone_hash: str | None = None,
    phone_mask: str | None = None,
) -> tuple[User, PhotonAccount, str]:
    """创建账户及初始账本，由调用方在同一事务里提交。"""
    user = User(account_type=account_type, consent_version=consent_version)
    db.add(user)
    db.flush()
    db.add_all(
        [
            ConsentRecord(
                user_id=user.user_id,
                consent_type="privacy",
                version=consent_version,
                accepted=True,
            ),
            ConsentRecord(
                user_id=user.user_id,
                consent_type="age_gate",
                version=get_settings().privacy_consent_version,
                accepted=True,
            ),
        ]
    )
    if phone_hash is not None and phone_mask is not None:
        db.add(
            PhoneIdentity(user_id=user.user_id, phone_hash=phone_hash, phone_mask=phone_mask)
        )

    _, config = load_rule(db, None)
    initial = int(config.get("initial_photons", get_settings().initial_photons))
    account = PhotonAccount(
        user_id=user.user_id,
        available=initial,
        held=0,
        total_earned=initial,
        total_deducted=0,
    )
    db.add(account)
    db.add(
        PhotonLedger(
            user_id=user.user_id,
            type="REWARD_CREDIT",
            amount=initial,
            available_before=0,
            available_after=initial,
            held_before=0,
            held_after=0,
            idempotency_key=f"signup:{user.user_id}",
            rule_version=get_settings().default_rule_version,
        )
    )
    token = issue_token(db, user.user_id, device_id)
    return user, account, token


def validate_signup_consent(consent_version: str, accepted: bool, adult_confirmed: bool) -> None:
    if not accepted or consent_version != get_settings().privacy_consent_version:
        raise ApiError("CONSENT_REQUIRED", 422, "请先阅读并同意当前版本隐私政策")
    if not adult_confirmed:
        raise ApiError("ADULT_REQUIRED", 403, "本阶段仅向已完成成年人确认的用户开放")


def create_anonymous_user(
    db: Session,
    device_id: str | None,
    *,
    consent_version: str,
    consent_accepted: bool,
    adult_confirmed: bool,
) -> tuple[User, PhotonAccount, str]:
    validate_signup_consent(consent_version, consent_accepted, adult_confirmed)
    user, account, token = create_user_account(
        db,
        device_id,
        account_type="anon",
        consent_version=consent_version,
    )
    db.commit()
    db.refresh(account)
    return user, account, token


def active_session_count(db: Session, user_id: uuid.UUID) -> int:
    from app.modules.sessions.models import FocusSession

    return len(
        db.execute(
            select(FocusSession).where(
                FocusSession.user_id == user_id, FocusSession.status == "ACTIVE"
            )
        ).scalars().all()
    )


def delete_account(db: Session, user: User) -> None:
    """注销后立即停用令牌并删除直接身份关联，账本仅以匿名用户 ID 保留。"""
    if user.status == "deleted":
        raise ApiError("CONFLICT", 409, "账户已注销")
    phone = db.execute(
        select(PhoneIdentity).where(PhoneIdentity.user_id == user.user_id)
    ).scalar_one_or_none()
    if phone is not None:
        db.execute(delete(SmsChallenge).where(SmsChallenge.phone_hash == phone.phone_hash))
        db.delete(phone)
    db.execute(delete(RealNameVerification).where(RealNameVerification.user_id == user.user_id))
    sessions = db.execute(select(UserSession).where(UserSession.user_id == user.user_id)).scalars()
    for session in sessions:
        session.revoked_at = utcnow()
    user.status = "deleted"
    db.commit()
