from __future__ import annotations

import uuid
from typing import Any

from fastapi import APIRouter, Depends, Request
from fastapi.responses import PlainTextResponse
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.appeals.router import require_admin
from app.modules.payments import service
from app.modules.payments.providers import AlipayProvider, HostedCardProvider, WechatProvider
from app.modules.users.models import User

router = APIRouter(tags=["payments"])


class OrderCreateIn(BaseModel):
    product_id: str = Field(min_length=3, max_length=32)
    method: str = Field(pattern="^(alipay|wechat|card)$")
    idempotency_key: str = Field(min_length=8, max_length=128)
    consent_accepted: bool = False
    card_binding_id: uuid.UUID | None = None


class CardBindingIn(BaseModel):
    consent_accepted: bool = False


@router.get("/payments/products")
def products(_: User = Depends(get_current_user)) -> dict[str, Any]:
    return service.product_catalog()


@router.post("/payments/orders", status_code=201)
def create_order(
    body: OrderCreateIn,
    request: Request,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.create_order(
        db,
        user,
        product_id=body.product_id,
        method=body.method,
        idempotency_key=body.idempotency_key,
        consent_accepted=body.consent_accepted,
        card_binding_id=body.card_binding_id,
        client_ip=request.client.host if request.client else None,
    )


@router.get("/payments/orders")
def orders(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict[str, Any]:
    return service.list_orders(db, user)


@router.get("/payments/orders/{order_id}")
def order_status(
    order_id: uuid.UUID,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return {"order": service.order_view(service.refresh_order(db, user, order_id))}


@router.post("/payments/orders/{order_id}/test-confirm")
def test_confirm_order(
    order_id: uuid.UUID,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return {"order": service.order_view(service.confirm_test_order(db, user, order_id))}


@router.get("/payments/cards")
def cards(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict[str, Any]:
    return service.list_cards(db, user)


@router.post("/payments/cards/bindings", status_code=201)
def bind_card(
    body: CardBindingIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.start_card_binding(db, user, consent_accepted=body.consent_accepted)


@router.post("/payments/cards/bindings/{binding_id}/test-confirm")
def test_confirm_card(
    binding_id: uuid.UUID,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.confirm_test_card(db, user, binding_id)


@router.delete("/payments/cards/{binding_id}")
def unbind_card(
    binding_id: uuid.UUID,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, bool]:
    service.unbind_card(db, user, binding_id)
    return {"unbound": True}


@router.post("/payments/alipay/notify", response_class=PlainTextResponse)
async def alipay_notify(request: Request, db: Session = Depends(get_db)) -> PlainTextResponse:
    raw = await request.body()
    form = await request.form()
    result = AlipayProvider().parse_callback({str(key): str(value) for key, value in form.items()})
    service.mark_paid(db, result, provider="alipay", payload=raw.decode())
    return PlainTextResponse("success")


@router.post("/payments/wechat/notify")
async def wechat_notify(request: Request, db: Session = Depends(get_db)) -> dict[str, str]:
    raw = await request.body()
    result = WechatProvider().parse_callback(request.headers, raw)
    duplicate = service.guard_callback_nonce(
        db, "wechat", request.headers.get("Wechatpay-Nonce", ""), raw
    )
    if not duplicate:
        service.mark_paid(db, result, provider="wechat", payload=raw.decode())
    return {"code": "SUCCESS", "message": "成功"}


@router.post("/payments/card/notify")
async def card_notify(request: Request, db: Session = Depends(get_db)) -> dict[str, bool]:
    raw = await request.body()
    event = HostedCardProvider().parse_callback(request.headers, raw)
    service.handle_card_event(db, event, raw)
    return {"accepted": True}


@router.post("/ops/payments/reconcile", tags=["ops"])
def reconcile_payments(
    _: str = Depends(require_admin), db: Session = Depends(get_db)
) -> dict[str, int]:
    """供外部 cron 每 5 分钟触发；后台任务关闭时仍可人工调用。"""
    return service.reconcile_pending_orders(db)
