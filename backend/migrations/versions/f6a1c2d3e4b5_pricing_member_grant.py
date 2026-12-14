"""按分钟计费、免费 500 光子、会员月度赠送

Revision ID: f6a1c2d3e4b5
Revises: e5b8c1d7a3f2
Create Date: 2026-12-14
"""
from __future__ import annotations

from collections.abc import Sequence

from alembic import op

revision: str = "f6a1c2d3e4b5"
down_revision: str | None = "e5b8c1d7a3f2"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_NEW_TYPES = (
    "'TASK_HOLD','TASK_RELEASE','VIOLATION_DEDUCT',"
    "'TASK_EXIT_DEDUCT','CORRECTION_CREDIT','REWARD_CREDIT',"
    "'RECHARGE_CREDIT','MEMBER_MONTHLY_GRANT'"
)


def upgrade() -> None:
    # 已有环境的默认规则快照同步到新计费参数；版本化规则不受影响。
    op.execute(
        """
        UPDATE rule_configs
        SET config = jsonb_set(
                jsonb_set(
                    jsonb_set(
                        jsonb_set(config, '{initial_photons}', '500'::jsonb),
                        '{photons_per_minute}', '10'::jsonb),
                    '{member_monthly_photons}', '5000'::jsonb),
                '{modes}', '{"light": {"duration_sec": 1800, "hold": 300},'
                            '"medium": {"duration_sec": 3600, "hold": 600}}'::jsonb)
        WHERE rule_version = 'rv-default'
        """
    )
    # SQLite 测试/本地环境不检查约束名差异，Postgres 下替换流水类型约束。
    op.drop_constraint("ck_ledger_type", "photon_ledger", type_="check")
    op.create_check_constraint(
        "ck_ledger_type", "photon_ledger", f"type IN ({_NEW_TYPES})"
    )


def downgrade() -> None:
    op.drop_constraint("ck_ledger_type", "photon_ledger", type_="check")
    op.create_check_constraint(
        "ck_ledger_type",
        "photon_ledger",
        "type IN ('TASK_HOLD','TASK_RELEASE','VIOLATION_DEDUCT',"
        "'TASK_EXIT_DEDUCT','CORRECTION_CREDIT','REWARD_CREDIT','RECHARGE_CREDIT')",
    )
    op.execute(
        """
        UPDATE rule_configs
        SET config = jsonb_set(
                jsonb_set(config, '{initial_photons}', '1000'::jsonb),
                '{modes}', '{"light": {"duration_sec": 1800, "hold": 100},'
                            '"medium": {"duration_sec": 3600, "hold": 300}}'::jsonb)
                - 'photons_per_minute' - 'member_monthly_photons'
        WHERE rule_version = 'rv-default'
        """
    )
