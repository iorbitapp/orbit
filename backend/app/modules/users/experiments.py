from __future__ import annotations

import hashlib
from typing import Any

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.users.models import ExperimentAssignment, User

router = APIRouter(tags=["experiments"])

_EXPERIMENTS = {
    "focus_onboarding": {
        "control": {"recommended_minutes": 30, "copy": "从 30 分钟的专注开始，把这段时间留给你的目标。"},
        "short_start": {"recommended_minutes": 15, "copy": "先完成一次 15 分钟的小目标。"},
    },
    "insight_layout": {
        "control": {"trend_first": False},
        "trend_first": {"trend_first": True},
    },
}


def _variant(user_id: object, experiment_key: str) -> str:
    seed = get_settings().experiment_seed
    digest = hashlib.sha256(f"{seed}:{user_id}:{experiment_key}".encode()).digest()
    bucket = int.from_bytes(digest[:8], "big") % 100
    return list(_EXPERIMENTS[experiment_key])[bucket // 50]


@router.get("/experiments/assignments")
def assignments(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict[str, Any]:
    existing = {
        row.experiment_key: row
        for row in db.execute(
            select(ExperimentAssignment).where(ExperimentAssignment.user_id == user.user_id)
        ).scalars()
    }
    changed = False
    items = []
    for key, variants in _EXPERIMENTS.items():
        row = existing.get(key)
        if row is None:
            row = ExperimentAssignment(
                user_id=user.user_id,
                experiment_key=key,
                variant=_variant(user.user_id, key),
            )
            db.add(row)
            changed = True
        items.append(
            {
                "experiment_key": key,
                "variant": row.variant,
                "params": variants[row.variant],
                "assignment_version": "ev-1",
            }
        )
    if changed:
        db.commit()
    return {"items": items}
