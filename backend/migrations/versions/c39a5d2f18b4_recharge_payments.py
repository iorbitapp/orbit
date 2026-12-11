"""add recharge payments and hosted bank cards

Revision ID: c39a5d2f18b4
Revises: 8e7b1f4a2c90
Create Date: 2026-12-10
"""
from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "c39a5d2f18b4"
down_revision: str | None = "8e7b1f4a2c90"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_OLD_LEDGER_CHECK = (
    "type IN ('TASK_HOLD','TASK_RELEASE','VIOLATION_DEDUCT',"
    "'TASK_EXIT_DEDUCT','CORRECTION_CREDIT','REWARD_CREDIT')"
)
_NEW_LEDGER_CHECK = _OLD_LEDGER_CHECK[:-1] + ",'RECHARGE_CREDIT')"


def upgrade() -> None:
    with op.batch_alter_table("consent_records") as batch:
        batch.drop_constraint("ck_consent_type", type_="check")
        batch.create_check_constraint(
            "ck_consent_type",
            "consent_type IN ('privacy','identity','age_gate','payment')",
        )
    op.create_table(
        "bank_card_bindings",
        sa.Column("binding_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("provider", sa.String(length=24), nullable=False),
        sa.Column("provider_reference", sa.String(length=128), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("bank_name", sa.String(length=64), nullable=True),
        sa.Column("card_type", sa.String(length=16), nullable=True),
        sa.Column("last4", sa.String(length=4), nullable=True),
        sa.Column("test_mode", sa.Boolean(), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("bound_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("unbound_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "status IN ('pending','bound','failed','unbound')", name="ck_card_binding_status"
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.user_id"]),
        sa.PrimaryKeyConstraint("binding_id"),
        sa.UniqueConstraint("provider_reference"),
    )
    op.create_index(op.f("ix_bank_card_bindings_user_id"), "bank_card_bindings", ["user_id"])
    op.create_table(
        "payment_orders",
        sa.Column("order_id", sa.Uuid(), nullable=False),
        sa.Column("order_no", sa.String(length=32), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("product_id", sa.String(length=32), nullable=False),
        sa.Column("method", sa.String(length=16), nullable=False),
        sa.Column("amount_cents", sa.Integer(), nullable=False),
        sa.Column("photon_amount", sa.Integer(), nullable=False),
        sa.Column("currency", sa.String(length=3), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("idempotency_key", sa.String(length=128), nullable=False),
        sa.Column("card_binding_id", sa.Uuid(), nullable=True),
        sa.Column("provider_trade_no", sa.String(length=128), nullable=True),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("paid_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "status IN ('created','paying','paid','expired','failed','refunded')",
            name="ck_payment_order_status",
        ),
        sa.CheckConstraint("method IN ('alipay','wechat','card')", name="ck_payment_method"),
        sa.CheckConstraint("amount_cents > 0 AND photon_amount > 0", name="ck_payment_amounts"),
        sa.ForeignKeyConstraint(["card_binding_id"], ["bank_card_bindings.binding_id"]),
        sa.ForeignKeyConstraint(["user_id"], ["users.user_id"]),
        sa.PrimaryKeyConstraint("order_id"),
        sa.UniqueConstraint("order_no"),
        sa.UniqueConstraint("provider_trade_no"),
        sa.UniqueConstraint("user_id", "idempotency_key", name="uq_payment_user_idempotency"),
    )
    op.create_index(op.f("ix_payment_orders_user_id"), "payment_orders", ["user_id"])
    op.create_table(
        "payment_events",
        sa.Column("event_row_id", sa.Uuid(), nullable=False),
        sa.Column("provider", sa.String(length=24), nullable=False),
        sa.Column("provider_event_id", sa.String(length=160), nullable=False),
        sa.Column("payload_hash", sa.String(length=64), nullable=False),
        sa.Column("processed_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("event_row_id"),
        sa.UniqueConstraint("provider", "provider_event_id", name="uq_payment_provider_event"),
    )
    with op.batch_alter_table("photon_ledger") as batch:
        batch.drop_constraint("ck_ledger_type", type_="check")
        batch.create_check_constraint("ck_ledger_type", _NEW_LEDGER_CHECK)


def downgrade() -> None:
    with op.batch_alter_table("photon_ledger") as batch:
        batch.drop_constraint("ck_ledger_type", type_="check")
        batch.create_check_constraint("ck_ledger_type", _OLD_LEDGER_CHECK)
    op.drop_table("payment_events")
    op.drop_index(op.f("ix_payment_orders_user_id"), table_name="payment_orders")
    op.drop_table("payment_orders")
    op.drop_index(op.f("ix_bank_card_bindings_user_id"), table_name="bank_card_bindings")
    op.drop_table("bank_card_bindings")
    with op.batch_alter_table("consent_records") as batch:
        batch.drop_constraint("ck_consent_type", type_="check")
        batch.create_check_constraint(
            "ck_consent_type", "consent_type IN ('privacy','identity','age_gate')"
        )
