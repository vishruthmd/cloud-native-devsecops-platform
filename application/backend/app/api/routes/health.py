"""Health, liveness, and readiness endpoints."""

import logging

from fastapi import APIRouter, Depends, Response, status
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app import __version__
from app.config import get_settings
from app.database import get_db
from app.schemas import DependencyCheck, HealthResponse

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/health", tags=["health"])


def _base_payload(status_value: str, checks: list[DependencyCheck]) -> HealthResponse:
    settings = get_settings()
    return HealthResponse(
        status=status_value,
        service=settings.app_name,
        version=__version__,
        environment=settings.app_env,
        checks=checks,
    )


def _database_check(db: Session) -> DependencyCheck:
    try:
        db.execute(text("SELECT 1"))
    except SQLAlchemyError:
        logger.warning("Readiness check failed: database is unreachable", exc_info=True)
        return DependencyCheck(name="database", status="error")
    return DependencyCheck(name="database", status="ok")


@router.get("/live", response_model=HealthResponse)
def liveness() -> HealthResponse:
    """Process liveness. Deliberately does not touch the database."""
    return _base_payload("ok", [])


@router.get("/ready", response_model=HealthResponse)
def readiness(response: Response, db: Session = Depends(get_db)) -> HealthResponse:
    """Traffic readiness. Checks required dependencies, including PostgreSQL."""
    check = _database_check(db)
    if check.status != "ok":
        response.status_code = status.HTTP_503_SERVICE_UNAVAILABLE
        return _base_payload("degraded", [check])
    return _base_payload("ok", [check])


@router.get("", response_model=HealthResponse)
def application_health(db: Session = Depends(get_db)) -> HealthResponse:
    """Human-readable health for the demo UI. Always returns 200 with details.

    Use /api/health/ready when a machine-readable status code is required.
    """
    check = _database_check(db)
    return _base_payload("ok" if check.status == "ok" else "degraded", [check])
