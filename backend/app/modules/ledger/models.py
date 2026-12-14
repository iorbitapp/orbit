from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import BigInteger, CheckConstraint, DateTime, ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base, utcnow

LEDGER_TYPES = (
    "TASK_HOLD",
    "TASK_RELEASE",
    "VIOLATION_DEDUCT",
    "TASK_EXIT_DEDUCT",
    "CORRECTION_CREDIT",
    "REWARD_CREDIT",
    "RECHARGE_CREDIT",
    "MEMBER_MONTHLY_GRANT",
)


class PhotonAccount(Base):
    """账户汇总。余额只能由账务事务维护，CHECK 约束兜底非负。"""

    __tablename__ = "photon_accounts"
    __table_args__ = (
        CheckConstraint("available >= 0", name="ck_account_available_non_negative"),
        CheckConstraint("held >= 0", name="ck_account_held_non_negative"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), primary_key=True)
    available: Mapped[int] = mapped_column(BigInteger, default=0)
    held: Mapped[int] = mapped_column(BigInteger, default=0)
    total_earned: Mapped[int] = mapped_column(BigInteger, default=0)
    total_deducted: Mapped[int] = mapped_column(BigInteger, default=0)
    version: Mapped[int] = mapped_column(BigInteger, default=0)


class PhotonLedger(Base):
    """不可变流水：只追加，不更新不删除。"""

    __tablename__ = "photon_ledger"
    __table_args__ = (
        CheckConstraint(
            "type IN ('TASK_HOLD','TASK_RELEASE','VIOLATION_DEDUCT',"
            "'TASK_EXIT_DEDUCT','CORRECTION_CREDIT','REWARD_CREDIT','RECHARGE_CREDIT',"
            "'MEMBER_MONTHLY_GRANT')",
            name="ck_ledger_type",
        ),
    )

    ledger_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    type: Mapped[str] = mapped_column(String(32))
    amount: Mapped[int] = mapped_column(BigInteger)
    available_before: Mapped[int] = mapped_column(BigInteger)
    available_after: Mapped[int] = mapped_column(BigInteger)
    held_before: Mapped[int] = mapped_column(BigInteger)
    held_after: Mapped[int] = mapped_column(BigInteger)
    session_id: Mapped[uuid.UUID | None] = mapped_column(nullable=True, index=True)
    event_id: Mapped[uuid.UUID | None] = mapped_column(nullable=True)
    rule_version: Mapped[str | None] = mapped_column(String(32), nullable=True)
    idempotency_key: Mapped[str] = mapped_column(String(128), unique=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
