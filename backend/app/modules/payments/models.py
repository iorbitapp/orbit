from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Integer, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base, utcnow


class PaymentOrder(Base):
    """人民币订单与光子入账分离；只有验签后的服务端结果可以标记已支付。"""

    __tablename__ = "payment_orders"
    __table_args__ = (
        CheckConstraint(
            "status IN ('created','paying','paid','expired','failed','refunded')",
            name="ck_payment_order_status",
        ),
        CheckConstraint("method IN ('alipay','wechat','card')", name="ck_payment_method"),
        CheckConstraint("amount_cents > 0 AND photon_amount > 0", name="ck_payment_amounts"),
        UniqueConstraint("user_id", "idempotency_key", name="uq_payment_user_idempotency"),
    )

    order_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    order_no: Mapped[str] = mapped_column(String(32), unique=True)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    product_id: Mapped[str] = mapped_column(String(32))
    method: Mapped[str] = mapped_column(String(16))
    amount_cents: Mapped[int] = mapped_column(Integer)
    photon_amount: Mapped[int] = mapped_column(Integer)
    currency: Mapped[str] = mapped_column(String(3), default="CNY")
    status: Mapped[str] = mapped_column(String(16), default="created")
    idempotency_key: Mapped[str] = mapped_column(String(128))
    card_binding_id: Mapped[uuid.UUID | None] = mapped_column(
        ForeignKey("bank_card_bindings.binding_id"), nullable=True
    )
    provider_trade_no: Mapped[str | None] = mapped_column(String(128), unique=True, nullable=True)
    # 兜底反查记账：客户端轮询只触发本地状态读取，主动查渠道受最小间隔与次数限制。
    query_attempts: Mapped[int] = mapped_column(Integer, default=0)
    next_query_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_query_error: Mapped[str | None] = mapped_column(String(200), nullable=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    paid_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )


class BankCardBinding(Base):
    """银行卡由持牌机构托管；本表不出现完整卡号、CVV、有效期或支付密码。"""

    __tablename__ = "bank_card_bindings"
    __table_args__ = (
        CheckConstraint(
            "status IN ('pending','bound','failed','unbound')", name="ck_card_binding_status"
        ),
    )

    binding_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    provider: Mapped[str] = mapped_column(String(24))
    provider_reference: Mapped[str] = mapped_column(String(128), unique=True)
    status: Mapped[str] = mapped_column(String(16), default="pending")
    bank_name: Mapped[str | None] = mapped_column(String(64), nullable=True)
    card_type: Mapped[str | None] = mapped_column(String(16), nullable=True)
    last4: Mapped[str | None] = mapped_column(String(4), nullable=True)
    test_mode: Mapped[bool] = mapped_column(default=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    bound_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    unbound_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=utcnow, onupdate=utcnow
    )


class PaymentEvent(Base):
    """支付/绑卡回调去重。只保存载荷哈希，不保存完整回调或付款人信息。"""

    __tablename__ = "payment_events"

    event_row_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    provider: Mapped[str] = mapped_column(String(24))
    provider_event_id: Mapped[str] = mapped_column(String(160))
    payload_hash: Mapped[str] = mapped_column(String(64))
    processed_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    __table_args__ = (
        UniqueConstraint("provider", "provider_event_id", name="uq_payment_provider_event"),
    )
