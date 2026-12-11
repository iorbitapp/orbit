"""add identity subscriptions experiments and review audit

Revision ID: 8e7b1f4a2c90
Revises: 4a2e0626a0e1
Create Date: 2026-12-10
"""
from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "8e7b1f4a2c90"
down_revision: str | None = "4a2e0626a0e1"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "consent_records",
        sa.Column("consent_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("consent_type", sa.String(length=24), nullable=False),
        sa.Column("version", sa.String(length=32), nullable=False),
        sa.Column("accepted", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "consent_type IN ('privacy','identity','age_gate')", name="ck_consent_type"
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.user_id"]),
        sa.PrimaryKeyConstraint("consent_id"),
        sa.UniqueConstraint("user_id", "consent_type", "version", name="uq_consent_user_type_version"),
    )
    op.create_index(op.f("ix_consent_records_user_id"), "consent_records", ["user_id"])
    op.create_table(
        "experiment_assignments",
        sa.Column("assignment_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("experiment_key", sa.String(length=48), nullable=False),
        sa.Column("variant", sa.String(length=32), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.user_id"]),
        sa.PrimaryKeyConstraint("assignment_id"),
        sa.UniqueConstraint("user_id", "experiment_key", name="uq_experiment_user_key"),
    )
    op.create_index(op.f("ix_experiment_assignments_user_id"), "experiment_assignments", ["user_id"])
    op.create_table(
        "phone_identities",
        sa.Column("phone_identity_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("phone_hash", sa.String(length=64), nullable=False),
        sa.Column("phone_mask", sa.String(length=24), nullable=False),
        sa.Column("bound_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.user_id"]),
        sa.PrimaryKeyConstraint("phone_identity_id"),
        sa.UniqueConstraint("phone_hash"),
    )
    op.create_index(
        op.f("ix_phone_identities_user_id"), "phone_identities", ["user_id"], unique=True
    )
    op.create_table(
        "real_name_verifications",
        sa.Column("verification_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("provider", sa.String(length=24), nullable=False),
        sa.Column("provider_request_id", sa.String(length=128), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("name_mask", sa.String(length=32), nullable=True),
        sa.Column("id_number_mask", sa.String(length=32), nullable=True),
        sa.Column("is_minor", sa.Boolean(), nullable=True),
        sa.Column("failure_code", sa.String(length=48), nullable=True),
        sa.Column("test_mode", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "status IN ('pending','verified','failed')", name="ck_real_name_status"
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.user_id"]),
        sa.PrimaryKeyConstraint("verification_id"),
        sa.UniqueConstraint("provider_request_id"),
    )
    op.create_index(
        op.f("ix_real_name_verifications_user_id"), "real_name_verifications", ["user_id"]
    )
    op.create_table(
        "sms_challenges",
        sa.Column("request_id", sa.Uuid(), nullable=False),
        sa.Column("phone_hash", sa.String(length=64), nullable=False),
        sa.Column("phone_mask", sa.String(length=24), nullable=False),
        sa.Column("purpose", sa.String(length=8), nullable=False),
        sa.Column("code_hash", sa.String(length=64), nullable=False),
        sa.Column("provider_reference", sa.String(length=128), nullable=True),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("attempts", sa.Integer(), nullable=False),
        sa.Column("consumed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("purpose IN ('login','bind')", name="ck_sms_purpose"),
        sa.CheckConstraint("attempts >= 0", name="ck_sms_attempts_non_negative"),
        sa.PrimaryKeyConstraint("request_id"),
    )
    op.create_index(op.f("ix_sms_challenges_phone_hash"), "sms_challenges", ["phone_hash"])
    op.create_table(
        "subscriptions",
        sa.Column("subscription_id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("provider", sa.String(length=24), nullable=False),
        sa.Column("product_id", sa.String(length=64), nullable=False),
        sa.Column("purchase_token_hash", sa.String(length=64), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("auto_renewing", sa.Boolean(), nullable=False),
        sa.Column("test_mode", sa.Boolean(), nullable=False),
        sa.Column("last_verified_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "status IN ('pending','active','expired','revoked')", name="ck_subscription_status"
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.user_id"]),
        sa.PrimaryKeyConstraint("subscription_id"),
        sa.UniqueConstraint("purchase_token_hash"),
    )
    op.create_index(op.f("ix_subscriptions_user_id"), "subscriptions", ["user_id"])
    op.create_table(
        "appeal_reviews",
        sa.Column("review_id", sa.Uuid(), nullable=False),
        sa.Column("appeal_id", sa.Uuid(), nullable=False),
        sa.Column("reviewer", sa.String(length=64), nullable=False),
        sa.Column("from_status", sa.String(length=16), nullable=False),
        sa.Column("to_status", sa.String(length=16), nullable=False),
        sa.Column("note", sa.String(length=200), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["appeal_id"], ["appeals.appeal_id"]),
        sa.PrimaryKeyConstraint("review_id"),
    )
    op.create_index(op.f("ix_appeal_reviews_appeal_id"), "appeal_reviews", ["appeal_id"])


def downgrade() -> None:
    op.drop_index(op.f("ix_appeal_reviews_appeal_id"), table_name="appeal_reviews")
    op.drop_table("appeal_reviews")
    op.drop_index(op.f("ix_subscriptions_user_id"), table_name="subscriptions")
    op.drop_table("subscriptions")
    op.drop_index(op.f("ix_sms_challenges_phone_hash"), table_name="sms_challenges")
    op.drop_table("sms_challenges")
    op.drop_index(
        op.f("ix_real_name_verifications_user_id"), table_name="real_name_verifications"
    )
    op.drop_table("real_name_verifications")
    op.drop_index(op.f("ix_phone_identities_user_id"), table_name="phone_identities")
    op.drop_table("phone_identities")
    op.drop_index(op.f("ix_experiment_assignments_user_id"), table_name="experiment_assignments")
    op.drop_table("experiment_assignments")
    op.drop_index(op.f("ix_consent_records_user_id"), table_name="consent_records")
    op.drop_table("consent_records")
