from fastapi import APIRouter, Depends
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import text
from db.connection import get_db_session, check_db_health
from backend.app.core.config import settings
from backend.app.schemas.health import HealthResponse, HealthDetailResponse

router = APIRouter(tags=["Monitor"])


@router.get("/health", response_model=HealthDetailResponse)
async def health_check():
    """
    Health check liviano sin dependencias pesadas.
    Ideal para health-check de Render y balanceadores de carga.
    """
    try:
        db_health = await check_db_health()
        status_value = "ok" if db_health["connected"] else "degraded"
    except Exception:
        db_health = {"connected": False, "backend": "neon-postgresql"}
        status_value = "degraded"

    return HealthDetailResponse(
        status=status_value,
        service="auramind-backend",
        environment=settings.ENVIRONMENT,
        database=db_health
    )


@router.get("/health/detail", response_model=HealthDetailResponse)
async def health_check_detail(db: AsyncSession = Depends(get_db_session)):
    """
    Health check extendido que verifica conectividad real a Neon PostgreSQL.
    """
    db_health = await check_db_health()
    
    return HealthDetailResponse(
        status="ok" if db_health["connected"] else "degraded",
        service="auramind-backend",
        environment=settings.ENVIRONMENT,
        database=db_health
    )