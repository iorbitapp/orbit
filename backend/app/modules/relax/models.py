from __future__ import annotations

import uuid
from datetime import datetime
from typing import Any

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base, JSONType, utcnow


class RelaxSession(Base):
    """一次呼吸放松练习记录。客户端完成后上报，服务端只记事实、不做处罚。"""

    __tablename__ = "relax_sessions"
    __table_args__ = (
        CheckConstraint("actual_sec >= 0", name="ck_relax_actual_sec_non_negative"),
        CheckConstraint("cycles >= 0", name="ck_relax_cycles_non_negative"),
    )

    id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    pattern_id: Mapped[str] = mapped_column(String(32))
    noise_id: Mapped[str | None] = mapped_column(String(32), nullable=True)
    planned_sec: Mapped[int] = mapped_column(Integer)
    actual_sec: Mapped[int] = mapped_column(Integer)
    cycles: Mapped[int] = mapped_column(Integer, default=0)
    completed: Mapped[bool] = mapped_column(default=False)
    dedup_key: Mapped[str] = mapped_column(String(160), unique=True)
    client_meta: Mapped[dict[str, Any] | None] = mapped_column(JSONType, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
