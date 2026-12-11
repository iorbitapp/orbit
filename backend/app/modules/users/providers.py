from __future__ import annotations

import secrets
from dataclasses import dataclass
from typing import Protocol

import httpx

from app.core.config import get_settings
from app.core.errors import ApiError


@dataclass(frozen=True)
class SmsDelivery:
    provider_reference: str | None = None
    test_code: str | None = None


@dataclass(frozen=True)
class RealNameResult:
    provider_request_id: str
    status: str
    name_mask: str | None = None
    id_number_mask: str | None = None
    is_minor: bool | None = None
    failure_code: str | None = None
    test_mode: bool = False


class SmsProvider(Protocol):
    name: str

    def send(self, phone: str, code: str) -> SmsDelivery: ...


class RealNameProvider(Protocol):
    name: str

    def verify(self, *, name: str, id_number: str) -> RealNameResult: ...


class TestSmsProvider:
    name = "test"

    def send(self, phone: str, code: str) -> SmsDelivery:
        return SmsDelivery(provider_reference=f"test-{secrets.token_hex(8)}", test_code=code)


class WebhookSmsProvider:
    """对接企业已签约的短信网关；网关负责模板、签名和实际下发。"""

    name = "webhook"

    def __init__(self, url: str, api_key: str) -> None:
        self.url = url
        self.api_key = api_key

    def send(self, phone: str, code: str) -> SmsDelivery:
        try:
            response = httpx.post(
                self.url,
                json={"phone": phone, "code": code, "scene": "orbit-login"},
                headers={"Authorization": f"Bearer {self.api_key}"},
                timeout=10,
            )
            response.raise_for_status()
            data = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ApiError("SMS_PROVIDER_UNAVAILABLE", 502, "短信服务暂时不可用") from exc
        return SmsDelivery(provider_reference=str(data.get("request_id", ""))[:128] or None)


class TestRealNameProvider:
    """仅用于自动化测试的显式供应商，不核验任何真实公民身份。"""

    name = "test"

    def verify(self, *, name: str, id_number: str) -> RealNameResult:
        request_id = f"test-real-name-{secrets.token_hex(8)}"
        if id_number == "TEST-FAILED":
            return RealNameResult(request_id, "failed", failure_code="TEST_MISMATCH", test_mode=True)
        if id_number not in ("TEST-ADULT", "TEST-MINOR"):
            return RealNameResult(request_id, "failed", failure_code="TEST_UNSUPPORTED", test_mode=True)
        return RealNameResult(
            provider_request_id=request_id,
            status="verified",
            name_mask=f"{name[:1]}*" if name else None,
            id_number_mask="************TEST",
            is_minor=id_number == "TEST-MINOR",
            test_mode=True,
        )


class WebhookRealNameProvider:
    """合规供应商适配器。合同、授权范围和返回字段需由运营方确认。"""

    name = "webhook"

    def __init__(self, url: str, api_key: str) -> None:
        self.url = url
        self.api_key = api_key

    def verify(self, *, name: str, id_number: str) -> RealNameResult:
        try:
            response = httpx.post(
                self.url,
                json={"name": name, "id_number": id_number, "scene": "orbit-real-name"},
                headers={"Authorization": f"Bearer {self.api_key}"},
                timeout=15,
            )
            response.raise_for_status()
            data = response.json()
            status = data["status"]
            request_id = str(data["request_id"])
            if status not in ("pending", "verified", "failed"):
                raise ValueError("unsupported status")
        except (httpx.HTTPError, KeyError, ValueError) as exc:
            raise ApiError("IDENTITY_PROVIDER_UNAVAILABLE", 502, "实名服务暂时不可用") from exc
        return RealNameResult(
            provider_request_id=request_id,
            status=status,
            name_mask=data.get("name_mask"),
            id_number_mask=data.get("id_number_mask"),
            is_minor=data.get("is_minor"),
            failure_code=data.get("failure_code"),
        )


def sms_provider() -> SmsProvider:
    settings = get_settings()
    if settings.sms_provider == "test" and settings.allow_test_providers:
        return TestSmsProvider()
    if settings.sms_provider == "webhook" and settings.sms_webhook_url and settings.sms_api_key:
        return WebhookSmsProvider(settings.sms_webhook_url, settings.sms_api_key)
    raise ApiError("SMS_PROVIDER_UNAVAILABLE", 503, "手机号验证服务尚未配置")


def real_name_provider() -> RealNameProvider:
    settings = get_settings()
    if settings.identity_provider == "test" and settings.allow_test_providers:
        return TestRealNameProvider()
    if (
        settings.identity_provider == "webhook"
        and settings.identity_webhook_url
        and settings.identity_api_key
    ):
        return WebhookRealNameProvider(settings.identity_webhook_url, settings.identity_api_key)
    raise ApiError("IDENTITY_PROVIDER_UNAVAILABLE", 503, "实名认证服务尚未配置")
