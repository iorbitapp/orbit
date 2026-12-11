from __future__ import annotations

import hashlib
import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import ApiError
from app.db.session import ensure_aware
from app.modules.users.models import User, UserSession


def new_token() -> str:
    return secrets.token_urlsafe(32)


def token_hash(token: str) -> str:
    """服务端只保存令牌哈希，泄露数据库也无法直接冒用。"""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def issue_token(db: Session, user_id, device_id: str | None) -> str:
    token = new_token()
    ttl = timedelta(days=get_settings().token_ttl_days)
    db.add(
        UserSession(
            user_id=user_id,
            token_hash=token_hash(token),
            device_id=device_id,
            expires_at=datetime.now(timezone.utc) + ttl,
        )
    )
    return token


def resolve_user(db: Session, token: str) -> User:
    row = db.execute(
        select(UserSession).where(
            UserSession.token_hash == token_hash(token),
            UserSession.revoked_at.is_(None),
        )
    ).scalar_one_or_none()
    if row is None or ensure_aware(row.expires_at) < datetime.now(timezone.utc):
        raise ApiError("AUTH_REQUIRED", 401, "登录状态失效，请重新进入")
    user = db.get(User, row.user_id)
    if user is None or user.status != "active":
        raise ApiError("AUTH_DENIED", 403, "账户不可用")
    user.last_active_at = datetime.now(timezone.utc)
    return user
