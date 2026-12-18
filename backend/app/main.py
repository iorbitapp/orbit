from __future__ import annotations

import asyncio
import logging
import uuid

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import get_settings
from app.core.errors import ApiError, api_error_handler
from app.db.session import Base, SessionLocal, engine
from app.modules.appeals.ops import router as ops_router
from app.modules.appeals.router import router as appeals_router
from app.modules.ledger.router import router as photon_router
from app.modules.payments.router import router as payments_router
from app.modules.relax.router import router as relax_router
from app.modules.records.router import router as records_router
from app.modules.rules.router import router as rules_router
from app.modules.rules.service import ensure_default_rule
from app.modules.sessions.router import router as sessions_router
from app.modules.subscriptions.router import router as subscriptions_router
from app.modules.users.experiments import router as experiments_router
from app.modules.users.identity_router import router as identity_router
from app.modules.users.router import router as account_router

settings = get_settings()
logger = logging.getLogger("orbit.payments")
_reconcile_task: asyncio.Task | None = None

app = FastAPI(
    title="知止 Orbit API",
    version="0.1.0",
    docs_url="/docs" if settings.debug else None,
    redoc_url=None,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"] if settings.debug else [],
    allow_methods=["*"],
    allow_headers=["*"],
)
app.add_exception_handler(ApiError, api_error_handler)


@app.middleware("http")
async def attach_request_id(request: Request, call_next):
    request.state.request_id = request.headers.get("X-Request-Id") or str(uuid.uuid4())
    response = await call_next(request)
    response.headers["X-Request-Id"] = request.state.request_id
    return response


async def _payment_reconcile_loop() -> None:
    """兜底反查后台循环；异常只记录，不影响主服务。"""
    from app.modules.payments import service as payment_service

    while True:
        await asyncio.sleep(max(60, settings.payment_reconcile_interval_sec))
        try:
            with SessionLocal() as db:
                stats = payment_service.reconcile_pending_orders(db)
            if stats["scanned"]:
                logger.info("payment reconcile stats=%s", stats)
        except Exception:
            logger.exception("payment reconcile failed")


@app.on_event("startup")
async def on_startup() -> None:
    global _reconcile_task
    settings.validate_production_security()
    if settings.auto_create_tables:
        Base.metadata.create_all(bind=engine)
    with SessionLocal() as db:
        ensure_default_rule(db)
    if settings.payment_reconcile_enabled:
        _reconcile_task = asyncio.create_task(_payment_reconcile_loop())


@app.on_event("shutdown")
async def on_shutdown() -> None:
    if _reconcile_task is not None:
        _reconcile_task.cancel()


@app.get("/api/v1/health", tags=["ops"])
def health() -> dict[str, str]:
    return {"status": "ok", "service": settings.app_name, "env": settings.environment}


API_PREFIX = "/api/v1"
app.include_router(account_router, prefix=API_PREFIX)
app.include_router(identity_router, prefix=API_PREFIX)
app.include_router(experiments_router, prefix=API_PREFIX)
app.include_router(subscriptions_router, prefix=API_PREFIX)
app.include_router(payments_router, prefix=API_PREFIX)
app.include_router(rules_router, prefix=API_PREFIX)
app.include_router(sessions_router, prefix=API_PREFIX)
app.include_router(photon_router, prefix=API_PREFIX)
app.include_router(appeals_router, prefix=API_PREFIX)
app.include_router(records_router, prefix=API_PREFIX)
app.include_router(relax_router, prefix=API_PREFIX)
app.include_router(ops_router)
