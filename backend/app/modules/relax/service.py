from __future__ import annotations

from collections import Counter
from datetime import datetime, timedelta, timezone
from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db.session import ensure_aware, utcnow
from app.modules.relax.models import RelaxSession

# 配置版本号：客户端据此缓存；参数变更时递增。
RELAX_CONFIG_VERSION = "relax-v3"

# 呼吸节奏：inhale / hold / exhale / hold_after（秒）。hold_after 为呼完后的屏息。
# 四端引导动画与倒计时完全由这里的参数驱动，保证跨端一致。
BREATH_PATTERNS: list[dict[str, Any]] = [
    {
        "id": "478",
        "name": "4-7-8 呼吸",
        "description": "吸气 4 秒、屏息 7 秒、呼气 8 秒，快速平复心绪，适合睡前。",
        "inhale_sec": 4,
        "hold_sec": 7,
        "exhale_sec": 8,
        "hold_after_sec": 0,
        "suggested_cycles": 4,
    },
    {
        "id": "even",
        "name": "均匀呼吸",
        "description": "吸气与呼气各 4 秒，节奏平稳，适合入门与日常放松。",
        "inhale_sec": 4,
        "hold_sec": 0,
        "exhale_sec": 4,
        "hold_after_sec": 0,
        "suggested_cycles": 8,
    },
    {
        "id": "box",
        "name": "箱式呼吸",
        "description": "吸、屏、呼、屏各 4 秒，帮助集中注意、缓解压力。",
        "inhale_sec": 4,
        "hold_sec": 4,
        "exhale_sec": 4,
        "hold_after_sec": 4,
        "suggested_cycles": 6,
    },
    {
        "id": "belly",
        "name": "腹式深呼吸",
        "description": "吸气 4 秒、轻屏 2 秒、缓慢呼气 6 秒，放松副交感神经。",
        "inhale_sec": 4,
        "hold_sec": 2,
        "exhale_sec": 6,
        "hold_after_sec": 0,
        "suggested_cycles": 6,
    },
    {
        "id": "calm",
        "name": "舒缓呼吸",
        "description": "吸气与呼气各 5 秒，放慢节奏，平复情绪波动。",
        "inhale_sec": 5,
        "hold_sec": 0,
        "exhale_sec": 5,
        "hold_after_sec": 0,
        "suggested_cycles": 6,
    },
]

# 自然声环境音：真实田野录音（CC0，SpritePilot Free Ambient Loops），
# 已转为 22.05kHz / 16-bit 单声道无缝循环 PCM 并内置到四端 App，离线可用。
# asset 为客户端本地资源名；其余合成参数保留仅用于旧版客户端降级兼容。
NOISE_SOURCES: list[dict[str, Any]] = [
    {
        "id": "wind",
        "name": "微风",
        "asset": "wind.pcm",
        "kind": "pink",
        "filter": {"type": "lowpass", "cutoff_hz": 520, "q": 0.7},
        "lfo": {"freq_hz": 0.08, "depth": 0.65},
        "crackle": 0,
        "default_volume": 0.55,
    },
    {
        "id": "ocean",
        "name": "海浪",
        "asset": "ocean.pcm",
        "kind": "brown",
        "filter": {"type": "lowpass", "cutoff_hz": 860, "q": 0.7},
        "lfo": {"freq_hz": 0.12, "depth": 0.85},
        "crackle": 0,
        "default_volume": 0.6,
    },
    {
        "id": "rain",
        "name": "细雨",
        "asset": "rain.pcm",
        "kind": "white",
        "filter": {"type": "highpass", "cutoff_hz": 900, "q": 0.5},
        "lfo": {"freq_hz": 0.4, "depth": 0.12},
        "crackle": 3,
        "default_volume": 0.5,
    },
    {
        "id": "stream",
        "name": "溪流",
        "asset": "stream.pcm",
        "kind": "pink",
        "filter": {"type": "bandpass", "cutoff_hz": 1300, "q": 0.9},
        "lfo": {"freq_hz": 1.1, "depth": 0.35},
        "crackle": 0,
        "default_volume": 0.5,
    },
    {
        "id": "campfire",
        "name": "篝火",
        "asset": "campfire.pcm",
        "kind": "brown",
        "filter": {"type": "lowpass", "cutoff_hz": 420, "q": 0.7},
        "lfo": {"freq_hz": 0.15, "depth": 0.3},
        "crackle": 6,
        "default_volume": 0.45,
    },
]


def relax_config() -> dict[str, Any]:
    """下发呼吸法与自然声素材清单，客户端可据此缓存并离线运行。"""
    return {
        "version": RELAX_CONFIG_VERSION,
        "patterns": BREATH_PATTERNS,
        "noises": NOISE_SOURCES,
        "max_mix": 3,
        "timer_options_sec": [180, 300, 600, 900, 1800, 3600],
        "max_timer_sec": 3600,
        "timer_step_sec": 60,
        "disclaimer": "呼吸练习为放松辅助，不能替代医疗建议；如感不适请立即停止。",
    }


def record_session(
    db: Session,
    user_id: Any,
    *,
    pattern_id: str,
    planned_sec: int,
    actual_sec: int,
    cycles: int,
    completed: bool,
    noise_id: str | None,
    dedup_key: str,
    client_meta: dict[str, Any] | None,
) -> tuple[RelaxSession, bool]:
    """写入一次练习记录。dedup_key 唯一，重传返回既有记录（created=False 表示重复）。"""
    existing = db.scalar(
        select(RelaxSession).where(RelaxSession.dedup_key == dedup_key)
    )
    if existing is not None:
        return existing, False
    row = RelaxSession(
        user_id=user_id,
        pattern_id=pattern_id,
        noise_id=noise_id,
        planned_sec=int(planned_sec),
        actual_sec=int(actual_sec),
        cycles=int(cycles),
        completed=bool(completed),
        dedup_key=dedup_key,
        client_meta=client_meta,
    )
    db.add(row)
    db.commit()
    db.refresh(row)
    return row, True


def user_stats(db: Session, user_id: Any) -> dict[str, Any]:
    """统计累计时长、次数与最近 7 天分布。"""
    rows = list(
        db.scalars(
            select(RelaxSession).where(RelaxSession.user_id == user_id)
        ).all()
    )
    total_sec = sum(r.actual_sec for r in rows)
    completed_count = sum(1 for r in rows if r.completed)
    by_pattern = Counter(r.pattern_id for r in rows)

    today = datetime.now(timezone.utc).date()
    daily = Counter()
    for r in rows:
        d = ensure_aware(r.created_at).date()
        daily[d.isoformat()] += r.actual_sec
    last_7_days = [
        {"date": (today - timedelta(days=i)).isoformat(), "sec": daily.get((today - timedelta(days=i)).isoformat(), 0)}
        for i in range(6, -1, -1)
    ]

    streak = 0
    cursor = today
    while daily.get(cursor.isoformat(), 0) > 0:
        streak += 1
        cursor -= timedelta(days=1)

    return {
        "total_sec": total_sec,
        "total_sessions": len(rows),
        "completed_sessions": completed_count,
        "streak_days": streak,
        "by_pattern": dict(by_pattern),
        "last_7_days": last_7_days,
    }
