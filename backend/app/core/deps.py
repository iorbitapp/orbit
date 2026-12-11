from __future__ import annotations

from fastapi import Depends, Header
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.core.security import resolve_user
from app.db.session import get_db
from app.modules.users.models import User


def get_current_user(
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
) -> User:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise ApiError("AUTH_REQUIRED", 401, "缺少访问令牌")
    return resolve_user(db, authorization.split(" ", 1)[1].strip())
