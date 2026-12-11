"""add payment reconciliation bookkeeping

Revision ID: e5b8c1d7a3f2
Revises: c39a5d2f18b4
Create Date: 2026-12-10
"""
from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "e5b8c1d7a3f2"
down_revision: str | None = "c39a5d2f18b4"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "payment_orders",
        sa.Column("query_attempts", sa.Integer(), nullable=False, server_default="0"),
    )
    op.add_column(
        "payment_orders", sa.Column("next_query_at", sa.DateTime(timezone=True), nullable=True)
    )
    op.add_column(
        "payment_orders", sa.Column("last_query_error", sa.String(length=200), nullable=True)
    )
    op.create_index(
        op.f("ix_payment_orders_status_next_query"),
        "payment_orders",
        ["status", "next_query_at"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index(op.f("ix_payment_orders_status_next_query"), table_name="payment_orders")
    op.drop_column("payment_orders", "last_query_error")
    op.drop_column("payment_orders", "next_query_at")
    op.drop_column("payment_orders", "query_attempts")
