"""新增呼吸放松练习记录表

Revision ID: a7b3c9d2e1f4
Revises: f6a1c2d3e4b5
Create Date: 2026-12-18
"""
from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "a7b3c9d2e1f4"
down_revision: str | None = "f6a1c2d3e4b5"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "relax_sessions",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("user_id", sa.Uuid(), sa.ForeignKey("users.user_id"), nullable=False),
        sa.Column("pattern_id", sa.String(32), nullable=False),
        sa.Column("noise_id", sa.String(32), nullable=True),
        sa.Column("planned_sec", sa.Integer(), nullable=False),
        sa.Column("actual_sec", sa.Integer(), nullable=False),
        sa.Column("cycles", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("completed", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("dedup_key", sa.String(160), nullable=False, unique=True),
        sa.Column("client_meta", sa.JSON(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("actual_sec >= 0", name="ck_relax_actual_sec_non_negative"),
        sa.CheckConstraint("cycles >= 0", name="ck_relax_cycles_non_negative"),
    )
    op.create_index("ix_relax_sessions_user_id", "relax_sessions", ["user_id"])


def downgrade() -> None:
    op.drop_index("ix_relax_sessions_user_id", table_name="relax_sessions")
    op.drop_table("relax_sessions")
