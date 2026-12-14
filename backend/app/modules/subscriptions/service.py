from __future__ import annotations

from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import ApiError
from app.db.session import ensure_aware, utcnow
from app.modules.ledger.models import PhotonLedger
from app.modules.ledger.service import lock_account, post_entry
from app.modules.rules.service import load_rule
from app.modules.subscriptions.models import Subscription
from app.modules.subscriptions.providers import purchase_verifier
from app.modules.users.identity_service import identity_digest
from app.modules.users.models import User


def _latest(db: Session, user: User) -> Subscription | None:
    return db.execute(
        select(Subscription)
        .where(Subscription.user_id == user.user_id)
        .order_by(Subscription.created_at.desc())
        .limit(1)
    ).scalar_one_or_none()


def _active_row(db: Session, user: User) -> Subscription | None:
    row = _latest(db, user)
    if row is None or row.status != "active":
        return None
    if row.expires_at is not None and ensure_aware(row.expires_at) <= utcnow():
        return None
    return row


def ensure_monthly_member_grant(db: Session, user: User) -> bool:
    """会员每个自然月发放一次光子；按 user+月份幂等，重复调用只发一次。"""
    if _active_row(db, user) is None:
        return False
    period = utcnow().strftime("%Y-%m")
    key = f"member-monthly:{user.user_id}:{period}"
    exists = db.execute(
        select(PhotonLedger).where(PhotonLedger.idempotency_key == key)
    ).scalar_one_or_none()
    if exists is not None:
        return False
    version, config = load_rule(db, None)
    amount = int(config.get("member_monthly_photons", 5000))
    account = lock_account(db, user.user_id)
    post_entry(
        db,
        account,
        entry_type="MEMBER_MONTHLY_GRANT",
        amount=amount,
        idempotency_key=key,
        rule_version=version,
    )
    db.commit()
    return True


def monthly_grant_view(db: Session, user: User) -> dict[str, Any]:
    _, config = load_rule(db, None)
    period = utcnow().strftime("%Y-%m")
    key = f"member-monthly:{user.user_id}:{period}"
    granted = (
        db.execute(
            select(PhotonLedger).where(PhotonLedger.idempotency_key == key)
        ).scalar_one_or_none()
        is not None
    )
    return {
        "monthly_photons": int(config.get("member_monthly_photons", 5000)),
        "monthly_period": period,
        "monthly_granted": granted,
    }


def subscription_view(row: Subscription | None) -> dict[str, Any]:
    settings = get_settings()
    configured = settings.subscription_provider == "google_play" or (
        settings.subscription_provider == "test" and settings.allow_test_providers
    )
    if row is None:
        return {
            "plan": "free",
            "active": False,
            "status": "none",
            "provider": settings.subscription_provider,
            "provider_configured": configured,
            "product_id": settings.google_play_product_id,
            "management_url": "https://play.google.com/store/account/subscriptions",
            "test_mode": False,
        }
    expired = row.expires_at is not None and ensure_aware(row.expires_at) <= utcnow()
    active = row.status == "active" and not expired
    return {
        "plan": "pro" if active else "free",
        "active": active,
        "status": "expired" if expired else row.status,
        "provider": row.provider,
        "provider_configured": configured,
        "product_id": row.product_id,
        "expires_at": row.expires_at,
        "auto_renewing": row.auto_renewing,
        "last_verified_at": row.last_verified_at,
        "management_url": "https://play.google.com/store/account/subscriptions",
        "test_mode": row.test_mode,
    }


def current_subscription(db: Session, user: User) -> dict[str, Any]:
    ensure_monthly_member_grant(db, user)
    result = subscription_view(_latest(db, user))
    result.update(monthly_grant_view(db, user))
    return result


def verify_google_play(
    db: Session, user: User, *, product_id: str, purchase_token: str
) -> dict[str, Any]:
    settings = get_settings()
    if product_id != settings.google_play_product_id:
        raise ApiError("PRODUCT_NOT_ALLOWED", 422, "不支持的订阅商品")
    token_hash = identity_digest(f"google-play:{purchase_token}")
    row = db.execute(
        select(Subscription).where(Subscription.purchase_token_hash == token_hash)
    ).scalar_one_or_none()
    if row is not None and row.user_id != user.user_id:
        raise ApiError("PURCHASE_ALREADY_BOUND", 409, "该购买已关联其他账户")

    result = purchase_verifier().verify(product_id, purchase_token)
    if row is None:
        row = Subscription(
            user_id=user.user_id,
            provider="test" if result.test_mode else "google_play",
            product_id=product_id,
            purchase_token_hash=token_hash,
            status=result.status,
            expires_at=result.expires_at,
            auto_renewing=result.auto_renewing,
            test_mode=result.test_mode,
        )
        db.add(row)
    else:
        row.status = result.status
        row.expires_at = result.expires_at
        row.auto_renewing = result.auto_renewing
        row.last_verified_at = utcnow()
    db.commit()
    db.refresh(row)
    ensure_monthly_member_grant(db, user)
    result = subscription_view(row)
    result.update(monthly_grant_view(db, user))
    return result
