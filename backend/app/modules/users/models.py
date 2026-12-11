from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base, utcnow


class User(Base):
    __tablename__ = "users"
    __table_args__ = (
        CheckConstraint(
            "account_type IN ('guest','anon','registered')", name="ck_users_account_type"
        ),
        CheckConstraint(
            "status IN ('active','frozen','deletion_pending','deleted')", name="ck_users_status"
        ),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    account_type: Mapped[str] = mapped_column(String(16), default="anon")
    status: Mapped[str] = mapped_column(String(24), default="active")
    region: Mapped[str] = mapped_column(String(8), default="CN")
    consent_version: Mapped[str] = mapped_column(String(32), default="consent-v1")
    is_minor: Mapped[bool] = mapped_column(default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    last_active_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class UserSession(Base):
    """登录令牌会话。只存令牌哈希，支持撤销。"""

    __tablename__ = "user_sessions"

    session_token_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    device_id: Mapped[str | None] = mapped_column(String(128), nullable=True)
    issued_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)


class ExperimentAssignment(Base):
    """服务端稳定分流；同一用户同一实验只分配一次，不随刷新跳组。"""

    __tablename__ = "experiment_assignments"
    __table_args__ = (
        UniqueConstraint("user_id", "experiment_key", name="uq_experiment_user_key"),
    )

    assignment_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    experiment_key: Mapped[str] = mapped_column(String(48))
    variant: Mapped[str] = mapped_column(String(32))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
