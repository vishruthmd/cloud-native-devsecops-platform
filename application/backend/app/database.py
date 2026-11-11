"""Database engine, session factory, and dependency for FastAPI."""

from collections.abc import Generator

from sqlalchemy import create_engine
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.config import get_settings


class Base(DeclarativeBase):
    """Declarative base for all ORM models."""


settings = get_settings()


def _engine_kwargs(database_url: str) -> dict:
    if database_url.startswith("postgresql"):
        return {
            "pool_pre_ping": True,
            "connect_args": {"connect_timeout": settings.db_connect_timeout},
        }
    return {}


engine = create_engine(settings.database_url, **_engine_kwargs(settings.database_url))
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


def get_db() -> Generator[Session, None, None]:
    """Yield a database session and always close it afterwards."""
    with SessionLocal() as session:
        yield session
