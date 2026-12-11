from __future__ import annotations

from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """服务配置。所有密钥只从环境变量注入，不写入仓库。"""

    model_config = SettingsConfigDict(env_file=".env", env_prefix="ORBIT_", extra="ignore")

    app_name: str = "orbit-backend"
    environment: str = "local"
    database_url: str = "postgresql+psycopg://orbit:orbit@localhost:5432/orbit"
    # 游客设备首次创建账户时赠送的光子，仅实验配置
    initial_photons: int = 1000
    token_ttl_days: int = 365
    default_rule_version: str = "rv-default"
    # 仅用于内部申诉复核接口；生产通过环境变量注入强随机值
    admin_token: str = "dev-admin"
    # 本地开发便捷建表；生产必须为 false，统一走 Alembic 迁移
    auto_create_tables: bool = True
    debug: bool = False

    privacy_consent_version: str = "consent-v1"
    identity_consent_version: str = "identity-consent-v1"
    identity_hash_key: str = "local-only-change-this-identity-key"
    sms_provider: str = "disabled"  # disabled | test | webhook
    sms_webhook_url: str | None = None
    sms_api_key: str | None = None
    sms_code_ttl_seconds: int = 300
    sms_resend_interval_seconds: int = 60
    identity_provider: str = "disabled"  # disabled | test | webhook
    identity_webhook_url: str | None = None
    identity_api_key: str | None = None
    subscription_provider: str = "disabled"  # disabled | test | google_play
    google_play_package_name: str = "com.orbit.app"
    google_play_product_id: str = "orbit_pro_monthly"
    google_play_service_account_file: str | None = None
    allow_test_providers: bool = False
    experiment_seed: str = "orbit-experiment-v1"
    payment_mode: str = "disabled"  # disabled | test | production
    payment_public_base_url: str = "http://localhost:8000"
    payment_order_ttl_minutes: int = 30
    payment_consent_version: str = "payment-consent-v1"
    # 客户端轮询时，主动查询渠道的最短间隔；防止 2s 轮询把渠道接口打爆。
    payment_query_min_interval_sec: int = 10
    # 后台兜底反查：默认关闭，由部署环境显式开启（或用 ops 接口由外部 cron 触发）。
    payment_reconcile_enabled: bool = False
    payment_reconcile_interval_sec: int = 300
    # 绑卡默认关闭；未签约托管机构时必须保持 false。
    card_provider_enabled: bool = False
    alipay_app_id: str | None = None
    alipay_seller_id: str | None = None
    alipay_private_key_file: str | None = None
    alipay_public_key_file: str | None = None
    alipay_gateway: str = "https://openapi.alipay.com/gateway.do"
    wechat_app_id: str | None = None
    wechat_mch_id: str | None = None
    wechat_merchant_serial_no: str | None = None
    wechat_private_key_file: str | None = None
    wechat_api_v3_key: str | None = None
    wechat_platform_public_key_file: str | None = None
    # 平台证书缓存目录：文件名即序列号，支持双证书轮换与未知 serial 自动下载。
    wechat_platform_cert_dir: str | None = None
    wechat_platform_serial_no: str | None = None
    card_provider_url: str | None = None
    card_provider_api_key: str | None = None
    card_provider_webhook_secret: str | None = None

    def validate_production_security(self) -> None:
        """生产启动即失败，避免测试供应商或弱密钥被误带到线上。"""
        if self.environment != "production":
            return
        problems = []
        if self.admin_token == "dev-admin" or len(self.admin_token) < 32:
            problems.append("ORBIT_ADMIN_TOKEN 至少 32 位且不可使用默认值")
        if len(self.identity_hash_key) < 32 or self.identity_hash_key.startswith("local-only"):
            problems.append("ORBIT_IDENTITY_HASH_KEY 必须配置强随机密钥")
        if self.allow_test_providers:
            problems.append("生产环境禁止 ORBIT_ALLOW_TEST_PROVIDERS")
        if self.sms_provider != "webhook" or not self.sms_webhook_url or not self.sms_api_key:
            problems.append("生产环境必须配置短信 webhook 供应商")
        if (
            self.identity_provider != "webhook"
            or not self.identity_webhook_url
            or not self.identity_api_key
        ):
            problems.append("生产环境必须配置实名 webhook 供应商")
        for name, url in (
            ("ORBIT_SMS_WEBHOOK_URL", self.sms_webhook_url),
            ("ORBIT_IDENTITY_WEBHOOK_URL", self.identity_webhook_url),
        ):
            if url and not url.startswith("https://"):
                problems.append(f"{name} 必须使用 HTTPS")
        if self.subscription_provider != "google_play" or not self.google_play_service_account_file:
            problems.append("生产环境必须配置 Google Play 服务账号校验")
        payment_keys = (
            self.alipay_app_id,
            self.alipay_private_key_file,
            self.alipay_public_key_file,
            self.wechat_app_id,
            self.wechat_mch_id,
            self.wechat_merchant_serial_no,
            self.wechat_private_key_file,
            self.wechat_api_v3_key,
        )
        if self.payment_mode != "production" or not all(payment_keys):
            problems.append("生产环境必须完整配置支付宝与微信支付商户凭据")
        if not (self.wechat_platform_public_key_file or self.wechat_platform_cert_dir):
            problems.append("生产环境必须配置微信平台证书文件或证书目录")
        if self.card_provider_enabled and not all(
            (
                self.card_provider_url,
                self.card_provider_api_key,
                self.card_provider_webhook_secret,
            )
        ):
            problems.append("启用绑卡时必须完整配置银行卡托管机构凭据")
        if not self.payment_public_base_url.startswith("https://"):
            problems.append("ORBIT_PAYMENT_PUBLIC_BASE_URL 必须使用 HTTPS")
        if self.card_provider_url and not self.card_provider_url.startswith("https://"):
            problems.append("ORBIT_CARD_PROVIDER_URL 必须使用 HTTPS")
        if problems:
            raise RuntimeError("；".join(problems))


@lru_cache
def get_settings() -> Settings:
    return Settings()
