from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets
import time
import uuid
from collections.abc import Mapping
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation
from pathlib import Path
from typing import Any
from urllib.parse import quote, urlencode

import httpx
from cryptography import x509
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

from app.core.config import get_settings
from app.core.errors import ApiError
from app.db.session import utcnow


@dataclass(frozen=True)
class PaymentAction:
    payment_url: str | None = None
    provider_reference: str | None = None
    test_mode: bool = False


@dataclass(frozen=True)
class PaymentResult:
    order_no: str
    amount_cents: int
    provider_trade_no: str
    event_id: str
    paid_at: datetime | None = None


@dataclass(frozen=True)
class CardAction:
    provider_reference: str
    action_url: str | None = None
    test_mode: bool = False


@dataclass(frozen=True)
class CardEvent:
    event_id: str
    event_type: str
    status: str
    provider_reference: str | None = None
    order_no: str | None = None
    amount_cents: int | None = None
    provider_trade_no: str | None = None
    bank_name: str | None = None
    card_type: str | None = None
    last4: str | None = None


def _private_key(path: str | None):
    if not path:
        raise ApiError("PAYMENT_NOT_CONFIGURED", 503, "支付商户私钥未配置")
    return serialization.load_pem_private_key(Path(path).read_bytes(), password=None)


def _public_key(path: str | None):
    if not path:
        raise ApiError("PAYMENT_NOT_CONFIGURED", 503, "支付平台公钥未配置")
    return serialization.load_pem_public_key(Path(path).read_bytes())


def _rsa_sign(content: str, path: str | None) -> str:
    signature = _private_key(path).sign(content.encode(), padding.PKCS1v15(), hashes.SHA256())
    return base64.b64encode(signature).decode()


def _rsa_verify(content: str | bytes, signature: str, path: str | None) -> bool:
    try:
        _public_key(path).verify(
            base64.b64decode(signature),
            content.encode() if isinstance(content, str) else content,
            padding.PKCS1v15(),
            hashes.SHA256(),
        )
        return True
    except (ValueError, TypeError):
        return False
    except Exception:
        # cryptography 对无效签名抛出 InvalidSignature；不得把验签失败变成 500。
        return False


def _rsa_verify_obj(key: Any, content: bytes, signature: str) -> bool:
    """用已加载的公钥对象验签；平台证书轮换时不能直接依赖单一文件路径。"""
    try:
        key.verify(
            base64.b64decode(signature),
            content,
            padding.PKCS1v15(),
            hashes.SHA256(),
        )
        return True
    except Exception:
        # 验签失败是业务判定，不得泄漏为 500。
        return False


# 微信平台证书缓存：serial -> 公钥对象。支持配置目录内多证书并存（双证书轮换）。
_PLATFORM_CERTS: dict[str, Any] = {}


def _cents(value: Any) -> int:
    try:
        amount = Decimal(str(value))
        if amount != amount.quantize(Decimal("0.01")):
            raise InvalidOperation
        return int(amount * 100)
    except (InvalidOperation, ValueError) as exc:
        raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "支付金额格式不合法") from exc


def _request(method: str, url: str, **kwargs) -> dict[str, Any]:
    try:
        response = httpx.request(method, url, timeout=15, **kwargs)
        if response.status_code >= 400:
            raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付机构暂时不可用")
        data = response.json()
        if not isinstance(data, dict):
            raise ValueError("object expected")
        return data
    except ApiError:
        raise
    except (httpx.HTTPError, ValueError) as exc:
        raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付机构暂时不可用") from exc


def _required(data: Mapping[str, Any], key: str) -> Any:
    value = data.get(key)
    if value is None or value == "":
        raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付机构返回字段不完整")
    return value


class TestPaymentProvider:
    def __init__(self, method: str) -> None:
        self.method = method

    def create(self, **order: Any) -> PaymentAction:
        return PaymentAction(provider_reference=f"TEST-{uuid.uuid4()}", test_mode=True)

    def query(self, order_no: str) -> PaymentResult | None:
        return None


class AlipayProvider:
    def _params(self, method: str, biz: dict[str, Any], *, notify_path: str | None = None) -> dict:
        settings = get_settings()
        params = {
            "app_id": settings.alipay_app_id,
            "method": method,
            "format": "JSON",
            "charset": "utf-8",
            "sign_type": "RSA2",
            "timestamp": datetime.now(timezone(timedelta(hours=8))).strftime("%Y-%m-%d %H:%M:%S"),
            "version": "1.0",
            "biz_content": json.dumps(biz, ensure_ascii=False, separators=(",", ":")),
        }
        if notify_path:
            params["notify_url"] = settings.payment_public_base_url + notify_path
        content = "&".join(f"{key}={params[key]}" for key in sorted(params))
        params["sign"] = _rsa_sign(content, settings.alipay_private_key_file)
        return params

    def create(self, **order: Any) -> PaymentAction:
        settings = get_settings()
        biz = {
            "out_trade_no": order["order_no"],
            "total_amount": f"{order['amount_cents'] / 100:.2f}",
            "subject": f"知止光子 {order['photon_amount']}",
            "product_code": "QUICK_WAP_WAY",
        }
        params = self._params(
            "alipay.trade.wap.pay", biz, notify_path="/api/v1/payments/alipay/notify"
        )
        return PaymentAction(f"{settings.alipay_gateway}?{urlencode(params)}")

    @staticmethod
    def _response_node(raw: str, key: str) -> str:
        marker = f'"{key}"'
        start = raw.find(marker)
        brace = raw.find("{", start + len(marker))
        if start < 0 or brace < 0:
            raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付宝返回数据不完整")
        depth = 0
        in_string = False
        escaped = False
        for index in range(brace, len(raw)):
            char = raw[index]
            if escaped:
                escaped = False
            elif char == "\\" and in_string:
                escaped = True
            elif char == '"':
                in_string = not in_string
            elif not in_string:
                if char == "{":
                    depth += 1
                elif char == "}":
                    depth -= 1
                    if depth == 0:
                        return raw[brace : index + 1]
        raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付宝返回数据不完整")

    def query(self, order_no: str) -> PaymentResult | None:
        settings = get_settings()
        params = self._params("alipay.trade.query", {"out_trade_no": order_no})
        try:
            response = httpx.post(settings.alipay_gateway, data=params, timeout=15)
            raw = response.text
            data = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付宝查询暂时不可用") from exc
        key = "alipay_trade_query_response"
        node_raw = self._response_node(raw, key)
        if not _rsa_verify(node_raw, data.get("sign", ""), settings.alipay_public_key_file):
            raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付宝返回验签失败")
        node = data[key]
        if node.get("code") != "10000":
            if node.get("sub_code") == "ACQ.TRADE_NOT_EXIST":
                return None
            raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "支付宝查询未完成")
        if node.get("trade_status") not in ("TRADE_SUCCESS", "TRADE_FINISHED"):
            return None
        return PaymentResult(
            order_no=order_no,
            amount_cents=_cents(node["total_amount"]),
            provider_trade_no=node["trade_no"],
            event_id=f"query:{order_no}:{node['trade_no']}",
        )

    def parse_callback(self, form: Mapping[str, str]) -> PaymentResult:
        settings = get_settings()
        params = {key: value for key, value in form.items() if key not in ("sign", "sign_type")}
        content = "&".join(f"{key}={params[key]}" for key in sorted(params))
        if not _rsa_verify(content, form.get("sign", ""), settings.alipay_public_key_file):
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "支付宝回调验签失败")
        if form.get("app_id") != settings.alipay_app_id:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "支付宝应用不匹配")
        if settings.alipay_seller_id and form.get("seller_id") != settings.alipay_seller_id:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "支付宝收款账户不匹配")
        if form.get("trade_status") not in ("TRADE_SUCCESS", "TRADE_FINISHED"):
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "该通知不是成功支付")
        timestamp = form.get("timestamp")
        try:
            notified = datetime.strptime(timestamp, "%Y-%m-%d %H:%M:%S").replace(
                tzinfo=timezone(timedelta(hours=8))
            )
        except (TypeError, ValueError) as exc:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "回调时间无效") from exc
        if abs((utcnow() - notified).total_seconds()) > 24 * 3600:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "回调已过期")
        return PaymentResult(
            order_no=form.get("out_trade_no", ""),
            amount_cents=_cents(form.get("total_amount")),
            provider_trade_no=form.get("trade_no", ""),
            event_id=form.get("notify_id", ""),
            paid_at=notified,
        )


class WechatProvider:
    BASE = "https://api.mch.weixin.qq.com"

    def _headers(self, method: str, path: str, body: str = "") -> dict[str, str]:
        settings = get_settings()
        timestamp = str(int(time.time()))
        nonce = secrets.token_urlsafe(24)
        message = f"{method}\n{path}\n{timestamp}\n{nonce}\n{body}\n"
        signature = _rsa_sign(message, settings.wechat_private_key_file)
        authorization = (
            f'WECHATPAY2-SHA256-RSA2048 mchid="{settings.wechat_mch_id}",'
            f'nonce_str="{nonce}",timestamp="{timestamp}",signature="{signature}",'
            f'serial_no="{settings.wechat_merchant_serial_no}"'
        )
        return {"Authorization": authorization, "Content-Type": "application/json"}

    def create(self, **order: Any) -> PaymentAction:
        settings = get_settings()
        path = "/v3/pay/transactions/h5"
        body = json.dumps(
            {
                "appid": settings.wechat_app_id,
                "mchid": settings.wechat_mch_id,
                "description": f"知止光子{order['photon_amount']}",
                "out_trade_no": order["order_no"],
                "notify_url": settings.payment_public_base_url + "/api/v1/payments/wechat/notify",
                "amount": {"total": order["amount_cents"], "currency": "CNY"},
                "scene_info": {
                    "payer_client_ip": order.get("client_ip") or "127.0.0.1",
                    "h5_info": {
                        "type": "Android",
                        "app_name": "知止Orbit",
                        "package_name": "com.orbit.app",
                    },
                },
            },
            ensure_ascii=False,
            separators=(",", ":"),
        )
        data = _request(
            "POST", self.BASE + path, content=body, headers=self._headers("POST", path, body)
        )
        return PaymentAction(payment_url=str(_required(data, "h5_url")))

    def query(self, order_no: str) -> PaymentResult | None:
        settings = get_settings()
        path = (
            f"/v3/pay/transactions/out-trade-no/{quote(order_no, safe='')}"
            f"?mchid={settings.wechat_mch_id}"
        )
        data = _request("GET", self.BASE + path, headers=self._headers("GET", path))
        if data.get("trade_state") != "SUCCESS":
            return None
        if (
            data.get("appid") != settings.wechat_app_id
            or data.get("mchid") != settings.wechat_mch_id
        ):
            raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "微信商户返回不匹配")
        return PaymentResult(
            order_no=order_no,
            amount_cents=int(_required(data.get("amount", {}), "total")),
            provider_trade_no=str(_required(data, "transaction_id")),
            event_id=f"query:{order_no}:{_required(data, 'transaction_id')}",
        )

    def _load_platform_certs(self) -> dict[str, Any]:
        """从配置文件与缓存目录重建 cert 映射；目录内文件名即平台证书序列号。"""
        settings = get_settings()
        certs: dict[str, Any] = {}
        if settings.wechat_platform_serial_no and settings.wechat_platform_public_key_file:
            certs[settings.wechat_platform_serial_no] = serialization.load_pem_public_key(
                Path(settings.wechat_platform_public_key_file).read_bytes()
            )
        if settings.wechat_platform_cert_dir:
            cert_dir = Path(settings.wechat_platform_cert_dir)
            if cert_dir.is_dir():
                for path in sorted(cert_dir.iterdir()):
                    if path.suffix.lower() not in (".pem", ".crt", ".cer"):
                        continue
                    try:
                        certs[path.stem] = serialization.load_pem_public_key(path.read_bytes())
                    except (ValueError, TypeError, OSError):
                        continue
        _PLATFORM_CERTS.clear()
        _PLATFORM_CERTS.update(certs)
        return certs

    def _download_platform_certs(self) -> None:
        """未知 serial 时下载平台证书：响应验签 + APIv3 密钥解密后写入缓存目录。"""
        settings = get_settings()
        path = "/v3/certificates"
        response = httpx.get(self.BASE + path, headers=self._headers("GET", path), timeout=15)
        if response.status_code >= 400:
            raise ApiError("PAYMENT_PROVIDER_UNAVAILABLE", 502, "微信平台证书下载失败")
        envelope = response.json()
        message = (
            f"{envelope.get('timestamp', '')}\n{envelope.get('nonce', '')}\n".encode()
            + response.content
            + b"\n"
        )
        known = list(_PLATFORM_CERTS.values()) or list(self._load_platform_certs().values())
        if not any(
            _rsa_verify_obj(key, message, envelope.get("signature", "")) for key in known
        ):
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信平台证书响应验签失败")
        api_key = (settings.wechat_api_v3_key or "").encode()
        cert_dir = (
            Path(settings.wechat_platform_cert_dir) if settings.wechat_platform_cert_dir else None
        )
        if cert_dir:
            cert_dir.mkdir(parents=True, exist_ok=True)
        for item in envelope.get("data", []):
            resource = item.get("encrypt_certificate", {})
            try:
                pem = AESGCM(api_key).decrypt(
                    resource["nonce"].encode(),
                    base64.b64decode(resource["ciphertext"]),
                    resource.get("associated_data", "").encode(),
                )
                certificate = x509.load_pem_x509_certificate(pem)
            except (KeyError, ValueError, TypeError, InvalidTag) as exc:
                raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信平台证书解密失败") from exc
            serial = format(certificate.serial_number, "X")
            _PLATFORM_CERTS[serial] = certificate.public_key()
            if cert_dir:
                (cert_dir / f"{serial}.pem").write_bytes(pem)

    def _platform_key(self, serial: str) -> Any:
        key = _PLATFORM_CERTS.get(serial)
        if key is not None:
            return key
        key = self._load_platform_certs().get(serial)
        if key is not None:
            return key
        # 未知 serial 属于轮换窗口：下载刷新后再验一次，而不是直接拒绝新证书。
        self._download_platform_certs()
        key = _PLATFORM_CERTS.get(serial)
        if key is None:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信平台证书序列号未知")
        return key

    def parse_callback(self, headers: Mapping[str, str], raw: bytes) -> PaymentResult:
        settings = get_settings()
        serial = headers.get("Wechatpay-Serial", "")
        timestamp = headers.get("Wechatpay-Timestamp", "")
        nonce = headers.get("Wechatpay-Nonce", "")
        if not serial or not nonce:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信回调头缺少序列号或随机数")
        if not timestamp.isdigit() or abs(time.time() - int(timestamp)) > 300:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信回调已过期")
        message = f"{timestamp}\n{nonce}\n".encode() + raw + b"\n"
        if not _rsa_verify_obj(
            self._platform_key(serial), message, headers.get("Wechatpay-Signature", "")
        ):
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信回调验签失败")
        try:
            envelope = json.loads(raw)
            resource = envelope["resource"]
            if resource.get("algorithm", "AEAD_AES_256_GCM") != "AEAD_AES_256_GCM":
                raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信回调加密算法不支持")
            key = (settings.wechat_api_v3_key or "").encode()
            if len(key) != 32:
                raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信 APIv3 密钥长度不合法")
            decrypted = AESGCM(key).decrypt(
                resource["nonce"].encode(),
                base64.b64decode(resource["ciphertext"]),
                resource.get("associated_data", "").encode(),
            )
            data = json.loads(decrypted)
        except (ValueError, KeyError, TypeError, InvalidTag) as exc:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信回调解密失败") from exc
        if data.get("trade_state") != "SUCCESS":
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "该通知不是成功支付")
        if (
            data.get("appid") != settings.wechat_app_id
            or data.get("mchid") != settings.wechat_mch_id
        ):
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "微信商户不匹配")
        return PaymentResult(
            order_no=data["out_trade_no"],
            amount_cents=int(data["amount"]["total"]),
            provider_trade_no=data["transaction_id"],
            event_id=envelope["id"],
        )


class TestCardProvider:
    def create_binding(self, **data: Any) -> CardAction:
        return CardAction(f"TEST-BIND-{uuid.uuid4()}", test_mode=True)

    def charge(self, **data: Any) -> PaymentAction:
        return PaymentAction(provider_reference=f"TEST-CARD-{uuid.uuid4()}", test_mode=True)

    def unbind(self, **data: Any) -> None:
        return None


class HostedCardProvider:
    """PCI 合规机构的托管绑卡/扣款适配器，原始卡信息只在机构页面采集。"""

    def _url(self, path: str) -> str:
        return (get_settings().card_provider_url or "").rstrip("/") + path

    def _headers(self) -> dict[str, str]:
        return {"Authorization": f"Bearer {get_settings().card_provider_api_key}"}

    def create_binding(self, **data: Any) -> CardAction:
        result = _request(
            "POST",
            self._url("/bindings"),
            json={
                "request_id": data["binding_id"],
                "user_ref": data["user_ref"],
                "notify_url": (
                    get_settings().payment_public_base_url + "/api/v1/payments/card/notify"
                ),
            },
            headers=self._headers(),
        )
        return CardAction(str(result["binding_id"]), result.get("action_url"))

    def charge(self, **data: Any) -> PaymentAction:
        result = _request(
            "POST",
            self._url("/payments"),
            json={
                "request_id": data["order_no"],
                "binding_id": data["provider_reference"],
                "amount_cents": data["amount_cents"],
                "currency": "CNY",
                "notify_url": (
                    get_settings().payment_public_base_url + "/api/v1/payments/card/notify"
                ),
            },
            headers=self._headers(),
        )
        return PaymentAction(result.get("action_url"), result.get("payment_id"))

    def unbind(self, **data: Any) -> None:
        _request(
            "POST",
            self._url(f"/bindings/{quote(data['provider_reference'], safe='')}/unbind"),
            json={"user_ref": data["user_ref"]},
            headers=self._headers(),
        )

    def parse_callback(self, headers: Mapping[str, str], raw: bytes) -> CardEvent:
        timestamp = headers.get("X-Orbit-Timestamp", "")
        signature = headers.get("X-Orbit-Signature", "")
        secret = (get_settings().card_provider_webhook_secret or "").encode()
        expected = hmac.new(secret, timestamp.encode() + b"\n" + raw, hashlib.sha256).hexdigest()
        if not timestamp.isdigit() or abs(time.time() - int(timestamp)) > 300:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "银行卡机构回调已过期")
        if not hmac.compare_digest(signature, expected):
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "银行卡机构回调验签失败")
        try:
            data = json.loads(raw)
            return CardEvent(
                event_id=data["event_id"],
                event_type=data["event_type"],
                status=data["status"],
                provider_reference=data.get("binding_id"),
                order_no=data.get("order_no"),
                amount_cents=int(data["amount_cents"]) if "amount_cents" in data else None,
                provider_trade_no=data.get("transaction_id"),
                bank_name=data.get("bank_name"),
                card_type=data.get("card_type"),
                last4=data.get("last4"),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise ApiError("PAYMENT_CALLBACK_INVALID", 400, "银行卡机构回调字段不完整") from exc


def payment_provider_available(method: str) -> bool:
    """凭据必须完整且私钥/公钥可解析；缺一项即视为未配置，不允许半可用。"""
    settings = get_settings()
    if settings.payment_mode == "test" and settings.allow_test_providers:
        return True
    if settings.payment_mode != "production":
        return False
    try:
        if method == "alipay":
            return bool(
                settings.alipay_app_id
                and _private_key(settings.alipay_private_key_file)
                and _public_key(settings.alipay_public_key_file)
            )
        if method == "wechat":
            return bool(
                settings.wechat_app_id
                and settings.wechat_mch_id
                and settings.wechat_merchant_serial_no
                and settings.wechat_api_v3_key
                and _private_key(settings.wechat_private_key_file)
                and (
                    settings.wechat_platform_public_key_file
                    and _public_key(settings.wechat_platform_public_key_file)
                    or settings.wechat_platform_cert_dir
                )
            )
        if method == "card":
            return bool(
                settings.card_provider_enabled
                and settings.card_provider_url
                and settings.card_provider_api_key
                and settings.card_provider_webhook_secret
            )
    except (ApiError, OSError, ValueError, TypeError):
        return False
    return False


def payment_provider(method: str):
    settings = get_settings()
    if settings.payment_mode == "test" and settings.allow_test_providers:
        return TestPaymentProvider(method)
    if settings.payment_mode != "production":
        raise ApiError("PAYMENT_NOT_CONFIGURED", 503, "充值支付服务尚未配置")
    if method not in ("alipay", "wechat"):
        raise ApiError("VALIDATION", 422, "不支持的支付方式")
    if not payment_provider_available(method):
        raise ApiError("PAYMENT_NOT_CONFIGURED", 503, "支付商户凭据未完整配置")
    return AlipayProvider() if method == "alipay" else WechatProvider()


def card_provider():
    settings = get_settings()
    if settings.payment_mode == "test" and settings.allow_test_providers:
        return TestCardProvider()
    if settings.payment_mode == "production" and payment_provider_available("card"):
        return HostedCardProvider()
    raise ApiError("PAYMENT_NOT_CONFIGURED", 503, "银行卡托管服务尚未配置")
