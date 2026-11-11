"""Application configuration loaded from environment variables."""

from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "DevOps Task Board API"
    app_env: str = "development"
    log_level: str = "info"

    database_url: str = "postgresql+psycopg://taskboard:taskboard@localhost:5432/taskboard"
    db_connect_timeout: int = 3

    # Kept as a string because pydantic-settings tries to JSON-decode list
    # values from the environment. Use cors_origin_list at call sites.
    cors_origins: str = "http://localhost:5173,http://127.0.0.1:5173"

    @property
    def cors_origin_list(self) -> list[str]:
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]


@lru_cache
def get_settings() -> Settings:
    """Return a cached settings instance (one per process)."""
    return Settings()
