from __future__ import annotations

from typing import Any

from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.modules.rules.models import RuleConfig

# 工程默认参数：均可在 rule_configs 中版本化覆盖，未冻结前不宣传为已验证效果。
DEFAULT_RULE_CONFIG: dict[str, Any] = {
    # 免费用户注册赠送 500 光子；会员每月赠送见 member_monthly_photons。
    "initial_photons": 500,
    # 计费：10 积分/分钟（100 积分/10 分钟），预扣按选中时长线性计算。
    "photons_per_minute": 10,
    "member_monthly_photons": 5000,
    "modes": {
        "light": {"duration_sec": 1800, "hold": 300},
        "medium": {"duration_sec": 3600, "hold": 600},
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


def required_hold(config: dict[str, Any], duration_sec: int) -> int:
    """按规则版本计算本次时长的预扣光子：100 光子 / 10 分钟 = 10 光子 / 分钟。

    不足一分钟按一分钟计；时长由服务端统一换算，客户端传的 hold_amount 仅作展示，
    不参与最终扣款，避免旧版本客户端按固定档位少扣。
    """
    rate = int(config.get("photons_per_minute", 10))
    minutes = max(1, (int(duration_sec) + 59) // 60)
    return minutes * rate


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
