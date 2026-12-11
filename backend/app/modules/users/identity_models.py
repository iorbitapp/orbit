from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import Boolean, CheckConstraint, DateTime, ForeignKey, Integer, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base, utcnow


class PhoneIdentity(Base):
    """手机号仅以带密钥哈希和掩码落库，原始号码不出现在数据库中。"""

    __tablename__ = "phone_identities"

    phone_identity_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("users.user_id"), unique=True, index=True
    )
    phone_hash: Mapped[str] = mapped_column(String(64), unique=True)
    phone_mask: Mapped[str] = mapped_column(String(24))
    bound_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class SmsChallenge(Base):
    """短期短信挑战。验证码同样只存哈希，并限制有效期和尝试次数。"""

    __tablename__ = "sms_challenges"
    __table_args__ = (
        CheckConstraint("purpose IN ('login','bind')", name="ck_sms_purpose"),
        CheckConstraint("attempts >= 0", name="ck_sms_attempts_non_negative"),
    )

    request_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    phone_hash: Mapped[str] = mapped_column(String(64), index=True)
    phone_mask: Mapped[str] = mapped_column(String(24))
    purpose: Mapped[str] = mapped_column(String(8))
    code_hash: Mapped[str] = mapped_column(String(64))
    provider_reference: Mapped[str | None] = mapped_column(String(128), nullable=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    consumed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class ConsentRecord(Base):
    """同意审计只保存版本、类型与时间，不保存证件或生物信息。"""

    __tablename__ = "consent_records"
    __table_args__ = (
        UniqueConstraint("user_id", "consent_type", "version", name="uq_consent_user_type_version"),
        CheckConstraint(
            "consent_type IN ('privacy','identity','age_gate','payment')", name="ck_consent_type"
        ),
    )

    consent_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    consent_type: Mapped[str] = mapped_column(String(24))
    version: Mapped[str] = mapped_column(String(32))
    accepted: Mapped[bool] = mapped_column(Boolean)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class RealNameVerification(Base):
    """实名结果快照。姓名、证件原文仅经内存传给供应商，绝不写入此表。"""

    __tablename__ = "real_name_verifications"
    __table_args__ = (
        CheckConstraint(
            "status IN ('pending','verified','failed')", name="ck_real_name_status"
        ),
    )

    verification_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    provider: Mapped[str] = mapped_column(String(24))
    provider_request_id: Mapped[str] = mapped_column(String(128), unique=True)
    status: Mapped[str] = mapped_column(String(16))
    name_mask: Mapped[str | None] = mapped_column(String(32), nullable=True)
    id_number_mask: Mapped[str | None] = mapped_column(String(32), nullable=True)
    is_minor: Mapped[bool | None] = mapped_column(Boolean, nullable=True)
    failure_code: Mapped[str | None] = mapped_column(String(48), nullable=True)
    test_mode: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )
