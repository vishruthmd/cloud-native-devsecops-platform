"""Pydantic request and response models."""

import uuid
from datetime import UTC, datetime

from pydantic import BaseModel, ConfigDict, Field, field_serializer, field_validator
from pydantic.alias_generators import to_camel

from app.enums import TaskStatus


class ApiModel(BaseModel):
    """Base model: camelCase JSON aliases, snake_case Python attributes."""

    model_config = ConfigDict(
        alias_generator=to_camel,
        populate_by_name=True,
        from_attributes=True,
    )


class TaskCreateRequest(ApiModel):
    title: str = Field(min_length=1, max_length=200)
    description: str | None = Field(default=None, max_length=2000)
    status: TaskStatus = TaskStatus.TODO

    @field_validator("title")
    @classmethod
    def title_must_not_be_blank(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("title must not be blank")
        return value

    @field_validator("description")
    @classmethod
    def normalize_description(cls, value: str | None) -> str | None:
        if value is None:
            return None
        value = value.strip()
        return value or None


class TaskUpdateRequest(ApiModel):
    title: str | None = Field(default=None, min_length=1, max_length=200)
    description: str | None = Field(default=None, max_length=2000)
    status: TaskStatus | None = None

    @field_validator("title")
    @classmethod
    def title_must_not_be_blank_or_null(cls, value: str | None) -> str | None:
        if value is None:
            raise ValueError("title cannot be null; omit the field to keep it unchanged")
        value = value.strip()
        if not value:
            raise ValueError("title must not be blank")
        return value

    @field_validator("status")
    @classmethod
    def status_must_not_be_null(cls, value: TaskStatus | None) -> TaskStatus | None:
        if value is None:
            raise ValueError("status cannot be null; omit the field to keep it unchanged")
        return value

    @field_validator("description")
    @classmethod
    def normalize_description(cls, value: str | None) -> str | None:
        if value is None:
            return None
        value = value.strip()
        return value or None


class TaskResponse(ApiModel):
    id: uuid.UUID
    title: str
    description: str | None
    status: TaskStatus
    created_at: datetime
    updated_at: datetime

    @field_serializer("created_at", "updated_at")
    def serialize_timestamp(self, value: datetime) -> str:
        """Always emit an unambiguous ISO-8601 timestamp.

        PostgreSQL returns timezone-aware values; SQLite (tests/smoke runs)
        returns naive UTC values from CURRENT_TIMESTAMP.
        """
        if value.tzinfo is None:
            value = value.replace(tzinfo=UTC)
        return value.isoformat()


class DependencyCheck(ApiModel):
    name: str
    status: str


class HealthResponse(ApiModel):
    status: str
    service: str
    version: str
    environment: str
    checks: list[DependencyCheck] = Field(default_factory=list)


class ServiceInfo(ApiModel):
    service: str
    version: str
    docs: str
    openapi: str
