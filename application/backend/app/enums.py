"""Domain enums shared by the ORM models, schemas, and routes."""

from enum import StrEnum


class TaskStatus(StrEnum):
    """Allowed task states. Values are what the API and database store."""

    TODO = "todo"
    IN_PROGRESS = "in-progress"
    DONE = "done"
