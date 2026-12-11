from __future__ import annotations

from typing import Any

from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.modules.rules.models import RuleConfig

# 工程默认参数：均可在 rule_configs 中版本化覆盖，未冻结前不宣传为已验证效果。
DEFAULT_RULE_CONFIG: dict[str, Any] = {
    "initial_photons": 1000,
    "modes": {
        "light": {"duration_sec": 1800, "hold": 100},
        "medium": {"duration_sec": 3600, "hold": 300},
    },
    "touch_threshold_sec": 3,
    "aggregation_window_sec": 60,
    "cap_once_pct": 0.15,
    "cap_daily_pct": 0.50,
    "category_rate": {"short_video": 0.10, "social": 0.05},
    "exit_deduct_pct": 0.15,
    "exit_deduction_enabled": False,
    "reward_enabled": False,
    "reward_coef": 0.0,
    "confidence_threshold": 0.5,
    "event_grace_window_sec": 120,
}


def ensure_default_rule(db: Session) -> None:
    version = get_settings().default_rule_version
    if db.get(RuleConfig, version) is None:
        db.add(
            RuleConfig(
                rule_version=version,
                config=DEFAULT_RULE_CONFIG,
                status="active",
                created_by="system",
            )
        )
        db.commit()


def load_rule(db: Session, rule_version: str | None) -> tuple[str, dict[str, Any]]:
    """读取规则快照；版本不存在时回落到默认版本，保证任务可启动但参数可解释。"""
    version = rule_version or get_settings().default_rule_version
    row = db.get(RuleConfig, version)
    if row is None or row.status != "active":
        version = get_settings().default_rule_version
        row = db.get(RuleConfig, version)
    config = dict(DEFAULT_RULE_CONFIG)
    if row is not None:
        config.update(row.config)
    return version, config
