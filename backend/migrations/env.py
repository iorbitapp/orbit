from __future__ import annotations

from logging.config import fileConfig

from alembic import context
from sqlalchemy import engine_from_config, pool

from app.core.config import get_settings
from app.db.session import Base

# 必须导入全部模型模块，autogenerate 才能看到完整元数据
from app.modules.appeals.models import Appeal, AppealReview  # noqa: F401
from app.modules.ledger.models import PhotonAccount, PhotonLedger  # noqa: F401
from app.modules.payments.models import BankCardBinding, PaymentEvent, PaymentOrder  # noqa: F401
from app.modules.rules.models import RuleConfig  # noqa: F401
from app.modules.sessions.models import FocusEvent, FocusSession  # noqa: F401
from app.modules.settlement.models import SettlementIntent  # noqa: F401
from app.modules.subscriptions.models import Subscription  # noqa: F401
from app.modules.users.identity_models import (  # noqa: F401
    ConsentRecord,
    PhoneIdentity,
    RealNameVerification,
    SmsChallenge,
)
from app.modules.users.models import ExperimentAssignment, User, UserSession  # noqa: F401

config = context.config
if config.config_file_name is not None:
    fileConfig(config.config_file_name)

config.set_main_option("sqlalchemy.url", get_settings().database_url)
target_metadata = Base.metadata


def run_migrations_offline() -> None:
    context.configure(
        url=get_settings().database_url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        compare_type=True,
    )
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    connectable = engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )
    with connectable.connect() as connection:
        context.configure(
            connection=connection, target_metadata=target_metadata, compare_type=True
        )
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
