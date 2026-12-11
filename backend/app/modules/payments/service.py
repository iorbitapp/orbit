from __future__ import annotations

import hashlib
import logging
import uuid
from datetime import datetime, timedelta
from typing import Any

from sqlalchemy import or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import ApiError
from app.db.session import ensure_aware, utcnow
from app.modules.ledger.service import lock_account, post_entry
from app.modules.payments.models import BankCardBinding, PaymentEvent, PaymentOrder
from app.modules.payments.providers import (
    CardEvent,
    PaymentResult,
    card_provider,
    payment_provider,
    payment_provider_available,
)
from app.modules.users.identity_models import ConsentRecord
from app.modules.users.identity_service import identity_digest, latest_real_name
from app.modules.users.models import User

logger = logging.getLogger("orbit.payments")

# 单订单主动反查上限；超过后转人工队列，不自动退款也不自动继续入账。
MAX_QUERY_ATTEMPTS = 10
TERMINAL_STATUSES = ("paid", "expired", "failed", "refunded")

PRODUCTS = {
    "photon_100": {"photon_amount": 100, "amount_cents": 100, "name": "100 光子"},
    "photon_500": {"photon_amount": 500, "amount_cents": 500, "name": "500 光子"},
    "photon_1000": {"photon_amount": 1000, "amount_cents": 1000, "name": "1000 光子"},
}


def _test_mode() -> bool:
    settings = get_settings()
    return settings.payment_mode == "test" and settings.allow_test_providers


def _assert_eligible(db: Session, user: User) -> None:
    if user.is_minor:
        raise ApiError("MINOR_PROTECTED", 403, "未成年人账户不能充值或绑定银行卡")
    identity = latest_real_name(db, user.user_id)
    if identity is None or identity.status != "verified":
        raise ApiError("REAL_NAME_REQUIRED", 403, "充值与绑卡前需完成手机号绑定和实名认证")
    if get_settings().payment_mode == "production" and identity.test_mode:
        raise ApiError("REAL_NAME_REQUIRED", 403, "生产支付需要生产实名认证结果")


def _accept_payment_consent(db: Session, user: User, accepted: bool) -> None:
    if not accepted:
        raise ApiError("CONSENT_REQUIRED", 422, "请先同意充值与光子扣除规则")
    version = get_settings().payment_consent_version
    existing = db.execute(
        select(ConsentRecord).where(
            ConsentRecord.user_id == user.user_id,
            ConsentRecord.consent_type == "payment",
            ConsentRecord.version == version,
        )
    ).scalar_one_or_none()
    if existing is None:
        db.add(
            ConsentRecord(
                user_id=user.user_id,
                consent_type="payment",
                version=version,
                accepted=True,
            )
        )


def product_catalog() -> dict[str, Any]:
    """支付方式按真实可用性下发；未启用绑卡时前端据此隐藏入口。"""
    return {
        "products": [
            {"product_id": product_id, **product, "currency": "CNY"}
            for product_id, product in PRODUCTS.items()
        ],
        "methods": [
            {"method": method, "enabled": payment_provider_available(method)}
            for method in ("alipay", "wechat", "card")
        ],
        "test_mode": _test_mode(),
    }


def order_view(order: PaymentOrder) -> dict[str, Any]:
    return {
        "order_id": str(order.order_id),
        "order_no": order.order_no,
        "product_id": order.product_id,
        "method": order.method,
        "amount_cents": order.amount_cents,
        "photon_amount": order.photon_amount,
        "currency": order.currency,
        "status": order.status,
        "card_binding_id": str(order.card_binding_id) if order.card_binding_id else None,
        "expires_at": order.expires_at,
        "paid_at": order.paid_at,
        "created_at": order.created_at,
    }


def create_order(
    db: Session,
    user: User,
    *,
    product_id: str,
    method: str,
    idempotency_key: str,
    consent_accepted: bool,
    card_binding_id: uuid.UUID | None,
    client_ip: str | None,
) -> dict[str, Any]:
    _assert_eligible(db, user)
    if method not in ("alipay", "wechat", "card"):
        raise ApiError("VALIDATION", 422, "不支持的支付方式")
    if not payment_provider_available(method):
        # 凭据缺失必须在写库前失败：不允许留下无法支付的 pending 订单。
        raise ApiError("PAYMENT_NOT_CONFIGURED", 503, "支付渠道尚未配置，未创建订单")
    product = PRODUCTS.get(product_id)
    if product is None:
        raise ApiError("PRODUCT_NOT_ALLOWED", 422, "充值商品不存在")
    _accept_payment_consent(db, user, consent_accepted)

    order = db.execute(
        select(PaymentOrder).where(
            PaymentOrder.user_id == user.user_id,
            PaymentOrder.idempotency_key == idempotency_key,
        )
    ).scalar_one_or_none()
    if order is not None:
        if order.product_id != product_id or order.method != method:
            raise ApiError("IDEMPOTENCY_CONFLICT", 409, "幂等键已用于其他充值请求")
        if order.status == "paid":
            return {"order": order_view(order), "payment_url": None, "test_mode": _test_mode()}
    else:
        order = PaymentOrder(
            order_no=f"OR{uuid.uuid4().hex[:30]}",
            user_id=user.user_id,
            product_id=product_id,
            method=method,
            amount_cents=product["amount_cents"],
            photon_amount=product["photon_amount"],
            status="created",
            idempotency_key=idempotency_key,
            expires_at=utcnow() + timedelta(minutes=get_settings().payment_order_ttl_minutes),
        )
        db.add(order)
        db.flush()

    if ensure_aware(order.expires_at) < utcnow():
        order.status = "expired"
        db.commit()
        raise ApiError("ORDER_EXPIRED", 409, "充值订单已过期，请重新创建")

    card: BankCardBinding | None = None
    if method == "card":
        if card_binding_id is None:
            raise ApiError("CARD_REQUIRED", 422, "请选择已绑定的银行卡")
        card = db.get(BankCardBinding, card_binding_id)
        if card is None or card.user_id != user.user_id or card.status != "bound":
            raise ApiError("CARD_REQUIRED", 422, "银行卡不可用")
        order.card_binding_id = card.binding_id
    elif card_binding_id is not None:
        raise ApiError("VALIDATION", 422, "该支付方式不需要银行卡")

    db.commit()
    order_data = {
        "order_no": order.order_no,
        "amount_cents": order.amount_cents,
        "photon_amount": order.photon_amount,
        "client_ip": client_ip,
    }
    if method == "card":
        action = card_provider().charge(
            **order_data,
            provider_reference=card.provider_reference,
            user_ref=identity_digest(str(user.user_id)),
        )
    else:
        action = payment_provider(method).create(**order_data)
    if not action.test_mode and method != "card" and not action.payment_url:
        raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付机构未返回付款地址")
    order.status = "paying"
    db.commit()
    return {
        "order": order_view(order),
        "payment_url": action.payment_url,
        "test_mode": action.test_mode,
    }


def _record_event(
    db: Session, *, provider: str, event_id: str, payload: str
) -> bool:
    if not event_id:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "回调事件号缺失")
    existing = db.execute(
        select(PaymentEvent).where(
            PaymentEvent.provider == provider,
            PaymentEvent.provider_event_id == event_id,
        )
    ).scalar_one_or_none()
    if existing is not None:
        if existing.payload_hash != hashlib.sha256(payload.encode()).hexdigest():
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "回调事件号与载荷不一致")
        return False
    db.add(
        PaymentEvent(
            provider=provider,
            provider_event_id=event_id,
            payload_hash=hashlib.sha256(payload.encode()).hexdigest(),
        )
    )
    return True


def mark_paid(
    db: Session, result: PaymentResult, *, provider: str, payload: str = "query"
) -> PaymentOrder:
    order = db.execute(
        select(PaymentOrder).where(PaymentOrder.order_no == result.order_no).with_for_update()
    ).scalar_one_or_none()
    if order is None:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "充值订单不存在")
    expected_method = {"alipay": "alipay", "wechat": "wechat", "card": "card"}.get(provider)
    if order.method != expected_method:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "支付渠道与订单不匹配")
    if result.amount_cents != order.amount_cents:
        logger.warning(
            "payment amount mismatch order=%s expected=%s got=%s",
            order.order_no,
            order.amount_cents,
            result.amount_cents,
        )
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "支付金额与订单不一致")
    if not result.provider_trade_no:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "机构交易号缺失")
    other = db.execute(
        select(PaymentOrder).where(PaymentOrder.provider_trade_no == result.provider_trade_no)
    ).scalar_one_or_none()
    if other is not None and other.order_id != order.order_id:
        logger.warning(
            "provider trade no reused order=%s trade_no=%s",
            order.order_no,
            result.provider_trade_no,
        )
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "机构交易号已用于其他订单")
    if order.status == "paid":
        if order.provider_trade_no != result.provider_trade_no:
            logger.warning("paid order got a different trade no order=%s", order.order_no)
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "订单已使用其他交易号入账")
        return order
    if order.status in TERMINAL_STATUSES:
        # 非法流转一律拒绝并告警，不自动纠偏、不重复发光子。
        logger.warning(
            "illegal payment transition order=%s status=%s provider=%s",
            order.order_no,
            order.status,
            provider,
        )
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "订单状态不允许入账")

    if not _record_event(db, provider=provider, event_id=result.event_id, payload=payload):
        return order
    account = lock_account(db, order.user_id)
    post_entry(
        db,
        account,
        entry_type="RECHARGE_CREDIT",
        amount=order.photon_amount,
        idempotency_key=f"recharge:{order.order_no}",
        rule_version="pay-v1",
    )
    order.status = "paid"
    order.provider_trade_no = result.provider_trade_no
    order.paid_at = result.paid_at or utcnow()
    db.commit()
    db.refresh(order)
    db.refresh(account)
    return order


def guard_callback_nonce(db: Session, provider: str, nonce: str, raw: bytes) -> bool:
    """微信随机数防重放：同载荷重放仅确认不重复入账，异载荷复用 nonce 直接拒绝。"""
    if not nonce:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "回调随机数缺失")
    digest = hashlib.sha256(raw).hexdigest()
    db.add(
        PaymentEvent(
            provider=f"{provider}_nonce",
            provider_event_id=nonce,
            payload_hash=digest,
        )
    )
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        existing = db.execute(
            select(PaymentEvent).where(
                PaymentEvent.provider == f"{provider}_nonce",
                PaymentEvent.provider_event_id == nonce,
            )
        ).scalar_one_or_none()
        if existing is not None and existing.payload_hash == digest:
            logger.info("duplicate callback nonce provider=%s", provider)
            return True
        logger.warning("replayed callback nonce with different payload provider=%s", provider)
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "回调随机数重复且载荷不一致") from exc
    return False


def reconcile_pending_orders(
    db: Session, *, now: datetime | None = None, batch: int = 100
) -> dict[str, int]:
    """兜底反查：扫描超时未确认订单，渠道确认后走同一个入账点。"""
    now = now or utcnow()
    interval = timedelta(seconds=max(60, get_settings().payment_reconcile_interval_sec))
    rows = db.execute(
        select(PaymentOrder)
        .where(
            PaymentOrder.status.in_(("created", "paying")),
            PaymentOrder.method.in_(("alipay", "wechat")),
            PaymentOrder.query_attempts < MAX_QUERY_ATTEMPTS,
            or_(PaymentOrder.next_query_at.is_(None), PaymentOrder.next_query_at <= now),
        )
        .order_by(PaymentOrder.created_at.asc())
        .limit(batch)
    ).scalars().all()
    stats = {"scanned": len(rows), "paid": 0, "pending": 0, "escalated": 0, "errors": 0}
    for order in rows:
        try:
            result = payment_provider(order.method).query(order.order_no)
        except ApiError as exc:
            stats["errors"] += 1
            order.query_attempts += 1
            order.last_query_error = exc.code[:200]
            order.next_query_at = now + interval
        else:
            if result is not None:
                mark_paid(db, result, provider=order.method)
                stats["paid"] += 1
                continue
            order.query_attempts += 1
            order.last_query_error = None
            order.next_query_at = now + interval
        if order.query_attempts >= MAX_QUERY_ATTEMPTS:
            order.status = "failed"
            logger.warning("payment reconcile escalated order=%s", order.order_no)
            stats["escalated"] += 1
        else:
            stats["pending"] += 1
        db.commit()
    return stats


def refresh_order(db: Session, user: User, order_id: uuid.UUID) -> PaymentOrder:
    order = db.get(PaymentOrder, order_id)
    if order is None or order.user_id != user.user_id:
        raise ApiError("NOT_FOUND", 404, "充值订单不存在")
    if order.status in TERMINAL_STATUSES or order.method == "card":
        return order
    now = utcnow()
    next_at = ensure_aware(order.next_query_at) if order.next_query_at else None
    if next_at is not None and next_at > now:
        # 客户端 2s 轮询只查本地状态；主动查渠道受最短间隔约束。
        return order
    order.next_query_at = now + timedelta(
        seconds=max(1, get_settings().payment_query_min_interval_sec)
    )
    db.commit()
    try:
        result = payment_provider(order.method).query(order.order_no)
    except ApiError as exc:
        order.query_attempts += 1
        order.last_query_error = exc.code[:200]
        db.commit()
        raise
    if result is not None:
        return mark_paid(db, result, provider=order.method)
    if ensure_aware(order.expires_at) < now:
        order.status = "expired"
        db.commit()
    return order


def confirm_test_order(db: Session, user: User, order_id: uuid.UUID) -> PaymentOrder:
    if not _test_mode():
        raise ApiError("AUTH_DENIED", 404, "接口不存在")
    order = db.get(PaymentOrder, order_id)
    if order is None or order.user_id != user.user_id:
        raise ApiError("NOT_FOUND", 404, "充值订单不存在")
    return mark_paid(
        db,
        PaymentResult(
            order_no=order.order_no,
            amount_cents=order.amount_cents,
            provider_trade_no=f"TEST-PAID-{order.order_no}",
            event_id=f"test-confirm:{order.order_no}",
        ),
        provider=order.method,
        payload="explicit-test-confirmation",
    )


def list_orders(db: Session, user: User) -> dict[str, Any]:
    rows = db.execute(
        select(PaymentOrder)
        .where(PaymentOrder.user_id == user.user_id)
        .order_by(PaymentOrder.created_at.desc())
        .limit(50)
    ).scalars()
    return {"items": [order_view(order) for order in rows]}


def card_view(card: BankCardBinding) -> dict[str, Any]:
    return {
        "binding_id": str(card.binding_id),
        "status": card.status,
        "bank_name": card.bank_name,
        "card_type": card.card_type,
        "last4": card.last4,
        "test_mode": card.test_mode,
        "bound_at": card.bound_at,
    }


def list_cards(db: Session, user: User) -> dict[str, Any]:
    rows = db.execute(
        select(BankCardBinding).where(
            BankCardBinding.user_id == user.user_id,
            BankCardBinding.status == "bound",
        )
    ).scalars()
    return {"items": [card_view(card) for card in rows]}


def start_card_binding(
    db: Session, user: User, *, consent_accepted: bool
) -> dict[str, Any]:
    _assert_eligible(db, user)
    _accept_payment_consent(db, user, consent_accepted)
    provider = card_provider()
    binding = BankCardBinding(
        user_id=user.user_id,
        provider="test" if _test_mode() else "hosted",
        provider_reference=f"local:{uuid.uuid4()}",
        status="pending",
        test_mode=_test_mode(),
        expires_at=utcnow() + timedelta(minutes=30),
    )
    db.add(binding)
    db.flush()
    action = provider.create_binding(
        binding_id=str(binding.binding_id), user_ref=identity_digest(str(user.user_id))
    )
    binding.provider_reference = action.provider_reference
    db.commit()
    return {
        "binding_id": str(binding.binding_id),
        "status": binding.status,
        "action_url": action.action_url,
        "test_mode": action.test_mode,
    }


def confirm_test_card(db: Session, user: User, binding_id: uuid.UUID) -> dict[str, Any]:
    if not _test_mode():
        raise ApiError("AUTH_DENIED", 404, "接口不存在")
    card = db.get(BankCardBinding, binding_id)
    if card is None or card.user_id != user.user_id or card.provider != "test":
        raise ApiError("NOT_FOUND", 404, "绑卡请求不存在")
    card.status = "bound"
    card.bank_name = "测试银行"
    card.card_type = "debit"
    card.last4 = "4242"
    card.bound_at = utcnow()
    db.commit()
    return card_view(card)


def unbind_card(db: Session, user: User, binding_id: uuid.UUID) -> None:
    card = db.get(BankCardBinding, binding_id)
    if card is None or card.user_id != user.user_id or card.status != "bound":
        raise ApiError("NOT_FOUND", 404, "银行卡不存在")
    pending = db.execute(
        select(PaymentOrder).where(
            PaymentOrder.card_binding_id == card.binding_id,
            PaymentOrder.status.in_(("created", "paying")),
        )
    ).first()
    if pending is not None:
        raise ApiError("CONFLICT", 409, "该银行卡仍有进行中的充值订单")
    card_provider().unbind(
        provider_reference=card.provider_reference, user_ref=identity_digest(str(user.user_id))
    )
    card.status = "unbound"
    card.unbound_at = utcnow()
    db.commit()


def handle_card_event(db: Session, event: CardEvent, raw: bytes) -> None:
    if event.event_type == "payment_succeeded":
        if not event.order_no or event.amount_cents is None or not event.provider_trade_no:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "银行卡支付通知字段不完整")
        mark_paid(
            db,
            PaymentResult(
                order_no=event.order_no,
                amount_cents=event.amount_cents,
                provider_trade_no=event.provider_trade_no,
                event_id=event.event_id,
            ),
            provider="card",
            payload=raw.decode(),
        )
        return
    if event.event_type != "card_binding" or not event.provider_reference:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "不支持的银行卡事件")
    card = db.execute(
        select(BankCardBinding).where(
            BankCardBinding.provider_reference == event.provider_reference
        ).with_for_update()
    ).scalar_one_or_none()
    if card is None:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "绑卡请求不存在")
    if not _record_event(db, provider="card", event_id=event.event_id, payload=raw.decode()):
        return
    if event.status == "bound":
        if event.last4 is None or len(event.last4) != 4 or not event.last4.isdigit():
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "银行卡后四位不合法")
        card.status = "bound"
        card.bank_name = event.bank_name
        card.card_type = event.card_type
        card.last4 = event.last4
        card.bound_at = utcnow()
    elif event.status == "failed":
        card.status = "failed"
    elif event.status == "unbound":
        card.status = "unbound"
        card.unbound_at = utcnow()
    else:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "绑卡状态不合法")
    db.commit()
