from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.db.session import get_db
from app.modules.rules.service import load_rule

router = APIRouter(tags=["rules"])


@router.get("/rules/current")
def current_rule(db: Session = Depends(get_db)) -> dict[str, Any]:
    version, config = load_rule(db, get_settings().default_rule_version)
    return {
        "rule_version": version,
        "effective_at": None,
        "config": config,
        "disclaimer": "参数为工程默认值，处罚能力需 POC 与实验校准后方可正式启用",
    }
