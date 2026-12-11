from __future__ import annotations

from collections.abc import Iterator
from datetime import datetime, timezone

from sqlalchemy import JSON, create_engine
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.core.config import get_settings


class Base(DeclarativeBase):
    pass


# PostgreSQL 用 JSONB，测试库（SQLite）回落到通用 JSON
JSONType = JSON().with_variant(JSONB(), "postgresql")


def utcnow() -> datetime:
    """全库统一存 UTC，展示层再转本地时区。"""
    return datetime.now(timezone.utc)


def ensure_aware(value: datetime) -> datetime:
    """SQLite 取回的时间是 naive，统一补成 UTC 后再做比较。"""
    return value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)


_settings = get_settings()
_engine_kwargs: dict = {"pool_pre_ping": True, "future": True}
if _settings.database_url.startswith("sqlite"):
    # TestClient 跨线程访问同一连接池
    _engine_kwargs["connect_args"] = {"check_same_thread": False}

engine = create_engine(_settings.database_url, **_engine_kwargs)
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False, future=True)


def get_db() -> Iterator[Session]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
