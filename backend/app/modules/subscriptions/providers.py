from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from urllib.parse import quote

from app.core.config import get_settings
from app.core.errors import ApiError
from app.db.session import utcnow


@dataclass(frozen=True)
class VerifiedPurchase:
    status: str
    expires_at: datetime | None
    auto_renewing: bool
    test_mode: bool = False


class TestPlayVerifier:
    """显式测试供应商，只识别 TEST 前缀，不代表 Google Play 支付成功。"""

    def verify(self, product_id: str, purchase_token: str) -> VerifiedPurchase:
        if purchase_token.startswith("TEST-ACTIVE-"):
            return VerifiedPurchase(
                status="active",
                expires_at=utcnow() + timedelta(days=30),
                auto_renewing=True,
                test_mode=True,
            )
        if purchase_token.startswith("TEST-EXPIRED-"):
            return VerifiedPurchase(
                status="expired",
                expires_at=utcnow() - timedelta(days=1),
                auto_renewing=False,
                test_mode=True,
            )
        raise ApiError("PURCHASE_INVALID", 422, "测试购买令牌无效")


class GooglePlayVerifier:
    """使用服务账号调用 Google Play Developer API，权益以 Google 返回值为准。"""

    def verify(self, product_id: str, purchase_token: str) -> VerifiedPurchase:
        settings = get_settings()
        if not settings.google_play_service_account_file:
            raise ApiError("BILLING_NOT_CONFIGURED", 503, "Google Play 校验服务尚未配置")
        try:
            from google.auth.transport.requests import AuthorizedSession
            from google.oauth2 import service_account

            credentials = service_account.Credentials.from_service_account_file(
                settings.google_play_service_account_file,
                scopes=["https://www.googleapis.com/auth/androidpublisher"],
            )
            session = AuthorizedSession(credentials)
            url = (
                "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/"
                f"{settings.google_play_package_name}/purchases/subscriptions/"
                f"{product_id}/tokens/{quote(purchase_token, safe='')}"
            )
            response = session.get(url, timeout=15)
        except Exception as exc:
            raise ApiError("BILLING_PROVIDER_UNAVAILABLE", 502, "订阅校验服务暂时不可用") from exc
        if response.status_code in (400, 404, 410):
            raise ApiError("PURCHASE_INVALID", 422, "购买凭证无效或已失效")
        if response.status_code != 200:
            raise ApiError("BILLING_PROVIDER_UNAVAILABLE", 502, "订阅校验服务暂时不可用")
        try:
            data = response.json()
            expires_at = datetime.fromtimestamp(
                int(data["expiryTimeMillis"]) / 1000, tz=timezone.utc
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise ApiError("BILLING_PROVIDER_UNAVAILABLE", 502, "订阅返回数据不完整") from exc
        status = "active" if expires_at > utcnow() and not data.get("cancelReason") else "expired"
        # 用户取消续订但在 expires_at 前仍有权益，Google 的 cancelReason 不等于立即失效。
        if expires_at > utcnow():
            status = "active"
        return VerifiedPurchase(
            status=status,
            expires_at=expires_at,
            auto_renewing=bool(data.get("autoRenewing", False)),
        )


def purchase_verifier():
    settings = get_settings()
    if settings.subscription_provider == "test" and settings.allow_test_providers:
        return TestPlayVerifier()
    if settings.subscription_provider == "google_play":
        return GooglePlayVerifier()
    raise ApiError("BILLING_NOT_CONFIGURED", 503, "订阅服务尚未配置")
