from __future__ import annotations

import hashlib
import hmac
import re
import secrets
import uuid
from datetime import timedelta
from typing import Any

from sqlalchemy import delete, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import ApiError
from app.core.security import issue_token
from app.db.session import ensure_aware, utcnow
from app.modules.ledger.models import PhotonAccount
from app.modules.users.identity_models import (
    ConsentRecord,
    PhoneIdentity,
    RealNameVerification,
    SmsChallenge,
)
from app.modules.users.models import User
from app.modules.users.providers import real_name_provider, sms_provider
from app.modules.users.service import (
    create_user_account,
    validate_signup_consent,
)

_PHONE_PATTERN = re.compile(r"^\+[1-9]\d{7,14}$")


def normalize_phone(raw: str) -> str:
    phone = raw.strip().replace(" ", "").replace("-", "")
    if re.fullmatch(r"1\d{10}", phone):
        phone = f"+86{phone}"
    if not _PHONE_PATTERN.fullmatch(phone):
        raise ApiError("VALIDATION", 422, "请输入有效手机号，中国大陆号码可输入 11 位数字")
    return phone


def identity_digest(value: str) -> str:
    key = get_settings().identity_hash_key.encode("utf-8")
    return hmac.new(key, value.encode("utf-8"), hashlib.sha256).hexdigest()


def phone_mask(phone: str) -> str:
    if phone.startswith("+86") and len(phone) == 14:
        return f"+86 {phone[3:6]}****{phone[-4:]}"
    return f"{phone[:4]}****{phone[-3:]}"


def request_sms_code(db: Session, raw_phone: str, *, purpose: str) -> dict[str, Any]:
    phone = normalize_phone(raw_phone)
    phone_hash = identity_digest(phone)
    db.execute(
        delete(SmsChallenge).where(
            SmsChallenge.phone_hash == phone_hash,
            SmsChallenge.expires_at < utcnow() - timedelta(days=1),
        )
    )
    latest = db.execute(
        select(SmsChallenge)
        .where(SmsChallenge.phone_hash == phone_hash, SmsChallenge.purpose == purpose)
        .order_by(SmsChallenge.created_at.desc())
        .limit(1)
    ).scalar_one_or_none()
    if latest is not None:
        elapsed = (utcnow() - ensure_aware(latest.created_at)).total_seconds()
        remaining = int(get_settings().sms_resend_interval_seconds - elapsed)
        if remaining > 0:
            raise ApiError(
                "SMS_RATE_LIMITED",
                429,
                f"验证码已发送，请 {remaining} 秒后重试",
                {"retry_after_seconds": remaining},
            )

    code = f"{secrets.randbelow(1_000_000):06d}"
    challenge = SmsChallenge(
        phone_hash=phone_hash,
        phone_mask=phone_mask(phone),
        purpose=purpose,
        code_hash=identity_digest(f"{phone_hash}:{code}"),
        expires_at=utcnow() + timedelta(seconds=get_settings().sms_code_ttl_seconds),
    )
    delivery = sms_provider().send(phone, code)
    challenge.provider_reference = delivery.provider_reference
    db.add(challenge)
    db.commit()
    db.refresh(challenge)
    response: dict[str, Any] = {
        "request_id": str(challenge.request_id),
        "phone_mask": challenge.phone_mask,
        "expires_in_seconds": get_settings().sms_code_ttl_seconds,
        "resend_after_seconds": get_settings().sms_resend_interval_seconds,
        "test_mode": delivery.test_code is not None,
    }
    if delivery.test_code is not None:
        response["test_code"] = delivery.test_code
    return response


def login_with_phone(
    db: Session,
    *,
    request_id: uuid.UUID,
    code: str,
    device_id: str | None,
    consent_version: str,
    consent_accepted: bool,
    adult_confirmed: bool,
) -> tuple[User, PhotonAccount, str, bool]:
    challenge = db.get(SmsChallenge, request_id)
    if challenge is None or challenge.purpose != "login":
        raise ApiError("SMS_CODE_INVALID", 422, "验证请求不存在或已失效")
    if challenge.consumed_at is not None or ensure_aware(challenge.expires_at) < utcnow():
        raise ApiError("SMS_CODE_EXPIRED", 422, "验证码已失效，请重新获取")
    if challenge.attempts >= 5:
        raise ApiError("SMS_ATTEMPTS_EXCEEDED", 429, "尝试次数过多，请重新获取验证码")
    challenge.attempts += 1

    # 验证码散列包含号码哈希，而不是号码原文；发送时按相同结构生成。
    phone_identity = db.execute(
        select(PhoneIdentity).where(PhoneIdentity.phone_hash == challenge.phone_hash)
    ).scalar_one_or_none()
    user = db.get(User, phone_identity.user_id) if phone_identity is not None else None
    if user is not None and user.status != "active":
        raise ApiError("AUTH_DENIED", 403, "账户不可用")

    # Test/provider code verification needs the original phone only during request_sms_code;
    # challenge.code_hash is deliberately verified by the challenge-specific digest below.
    if not hmac.compare_digest(
        challenge.code_hash, identity_digest(f"{challenge.phone_hash}:{code}")
    ):
        db.commit()
        raise ApiError("SMS_CODE_INVALID", 422, "验证码不正确")

    created = user is None
    if created:
        validate_signup_consent(consent_version, consent_accepted, adult_confirmed)
        user, account, token = create_user_account(
            db,
            device_id,
            account_type="registered",
            consent_version=consent_version,
            phone_hash=challenge.phone_hash,
            phone_mask=challenge.phone_mask,
        )
    else:
        account = db.get(PhotonAccount, user.user_id)
        if account is None:
            raise ApiError("NOT_FOUND", 404, "光子账户不存在")
        token = issue_token(db, user.user_id, device_id)
    challenge.consumed_at = utcnow()
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise ApiError("CONFLICT", 409, "该手机号已绑定其他账户，请直接登录") from exc
    return user, account, token, created


def bind_phone(
    db: Session, user: User, *, request_id: uuid.UUID, code: str
) -> PhoneIdentity:
    challenge = db.get(SmsChallenge, request_id)
    if challenge is None or challenge.purpose != "bind":
        raise ApiError("SMS_CODE_INVALID", 422, "验证请求不存在或已失效")
    if challenge.consumed_at is not None or ensure_aware(challenge.expires_at) < utcnow():
        raise ApiError("SMS_CODE_EXPIRED", 422, "验证码已失效，请重新获取")
    if challenge.attempts >= 5:
        raise ApiError("SMS_ATTEMPTS_EXCEEDED", 429, "尝试次数过多，请重新获取验证码")
    challenge.attempts += 1
    if not hmac.compare_digest(
        challenge.code_hash, identity_digest(f"{challenge.phone_hash}:{code}")
    ):
        db.commit()
        raise ApiError("SMS_CODE_INVALID", 422, "验证码不正确")

    existing_owner = db.execute(
        select(PhoneIdentity).where(PhoneIdentity.phone_hash == challenge.phone_hash)
    ).scalar_one_or_none()
    if existing_owner is not None and existing_owner.user_id != user.user_id:
        raise ApiError("PHONE_ALREADY_BOUND", 409, "该手机号已绑定其他账户，请使用手机号登录")
    own = db.execute(
        select(PhoneIdentity).where(PhoneIdentity.user_id == user.user_id)
    ).scalar_one_or_none()
    if own is not None and own.phone_hash != challenge.phone_hash:
        raise ApiError("PHONE_ALREADY_BOUND", 409, "当前账户已绑定手机号")
    if own is None:
        own = PhoneIdentity(
            user_id=user.user_id,
            phone_hash=challenge.phone_hash,
            phone_mask=challenge.phone_mask,
        )
        db.add(own)
    user.account_type = "registered"
    challenge.consumed_at = utcnow()
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise ApiError("PHONE_ALREADY_BOUND", 409, "该手机号已绑定其他账户") from exc
    db.refresh(own)
    return own


def latest_real_name(db: Session, user_id: uuid.UUID) -> RealNameVerification | None:
    return db.execute(
        select(RealNameVerification)
        .where(RealNameVerification.user_id == user_id)
        .order_by(RealNameVerification.created_at.desc())
        .limit(1)
    ).scalar_one_or_none()


def real_name_view(row: RealNameVerification | None) -> dict[str, Any]:
    if row is None:
        return {"status": "unverified", "test_mode": False}
    return {
        "verification_id": str(row.verification_id),
        "status": row.status,
        "provider": row.provider,
        "name_mask": row.name_mask,
        "id_number_mask": row.id_number_mask,
        "is_minor": row.is_minor,
        "failure_code": row.failure_code,
        "test_mode": row.test_mode,
        "updated_at": row.updated_at,
    }


def account_profile(db: Session, user: User) -> dict[str, Any]:
    phone = db.execute(
        select(PhoneIdentity).where(PhoneIdentity.user_id == user.user_id)
    ).scalar_one_or_none()
    real_name = latest_real_name(db, user.user_id)
    return {
        "user_id": str(user.user_id),
        "account_type": user.account_type,
        "phone_mask": phone.phone_mask if phone else None,
        "phone_bound": phone is not None,
        "real_name": real_name_view(real_name),
        "is_minor": user.is_minor,
        "can_start_focus": not user.is_minor,
        "consent_version": user.consent_version,
    }


def verify_real_name(
    db: Session,
    user: User,
    *,
    name: str,
    id_number: str,
    consent_accepted: bool,
) -> RealNameVerification:
    if not consent_accepted:
        raise ApiError("CONSENT_REQUIRED", 422, "实名前需单独同意身份信息处理规则")
    phone = db.execute(
        select(PhoneIdentity).where(PhoneIdentity.user_id == user.user_id)
    ).scalar_one_or_none()
    if phone is None:
        raise ApiError("PHONE_REQUIRED", 409, "请先绑定手机号")
    latest = latest_real_name(db, user.user_id)
    if latest is not None and latest.status == "verified":
        return latest

    provider = real_name_provider()
    result = provider.verify(name=name.strip(), id_number=id_number.strip())
    row = RealNameVerification(
        user_id=user.user_id,
        provider=provider.name,
        provider_request_id=result.provider_request_id,
        status=result.status,
        name_mask=result.name_mask,
        id_number_mask=result.id_number_mask,
        is_minor=result.is_minor,
        failure_code=result.failure_code,
        test_mode=result.test_mode,
    )
    db.add(row)
    consent_version = get_settings().identity_consent_version
    consent = db.execute(
        select(ConsentRecord).where(
            ConsentRecord.user_id == user.user_id,
            ConsentRecord.consent_type == "identity",
            ConsentRecord.version == consent_version,
        )
    ).scalar_one_or_none()
    if consent is None:
        db.add(
            ConsentRecord(
                user_id=user.user_id,
                consent_type="identity",
                version=consent_version,
                accepted=True,
            )
        )
    if result.status == "verified" and result.is_minor is not None:
        user.is_minor = result.is_minor
    db.commit()
    db.refresh(row)
    return row
