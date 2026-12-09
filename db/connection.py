import logging
from typing import AsyncGenerator
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession, async_sessionmaker
from sqlalchemy import text
from backend.app.core.config import settings

logger = logging.getLogger("auramind.db")

# Creación del motor asíncrono optimizado para Neon Pooler
engine = create_async_engine(
    settings.async_database_url,
    echo=settings.ENVIRONMENT == "development",
    hide_parameters=True,
    pool_pre_ping=True,
    pool_size=5,
    max_overflow=2,
    pool_timeout=30,  # Tolera latencia de reactivación (cold-start) de Neon
    connect_args={
        "statement_cache_size": 0,  # Obligatorio para PgBouncer/Neon Pooler
        "ssl": "require",
    }
)

AsyncSessionLocal = async_sessionmaker(
    bind=engine,
    class_=AsyncSession,
    expire_on_commit=False,
    autocommit=False,
    autoflush=False
)

async def get_db_session() -> AsyncGenerator[AsyncSession, None]:
    """Inyección de dependencias para FastAPI: entrega una sesión asíncrona de base de datos."""
    async with AsyncSessionLocal() as session:
        try:
            yield session
        except Exception as e:
            await session.rollback()
            logger.error(f"Error en sesión de base de datos: {e}")
            raise
        finally:
            await session.close()

async def check_db_health() -> dict:
    """Verifica conectividad y latencia contra la instancia de Neon."""
    try:
        async with AsyncSessionLocal() as session:
            result = await session.execute(text("SELECT 1;"))
            row = result.scalar()
            return {"connected": row == 1, "backend": "neon-postgresql"}
    except Exception as exc:
        logger.error("Health check de base de datos falló: %s", exc)
        return {"connected": False, "backend": "neon-postgresql"}
