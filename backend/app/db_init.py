import logging
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncEngine
from db.connection import engine
from backend.app.db.base import Base
from backend.app.models import __all__ as all_models  # Importa todos los modelos para registrar metadata

logger = logging.getLogger("auramind.db_init")


async def init_database() -> None:
    """
    Inicializa la base de datos:
    1. Verifica/crea la extensión pgvector
    2. Crea todas las tablas definidas en los modelos SQLAlchemy
    
    Lanza excepción si pgvector no está disponible en Neon.
    """
    logger.info("Iniciando inicialización de base de datos...")
    
    async with engine.begin() as conn:
        # 1. Verificar y crear extensión pgvector
        try:
            await conn.execute(text("CREATE EXTENSION IF NOT EXISTS vector;"))
            logger.info("Extensión pgvector verificada/creada correctamente")
        except Exception as e:
            logger.error(f"Error al crear extensión pgvector: {e}")
            raise RuntimeError(
                "La extensión pgvector no está disponible en la base de datos. "
                "Verifique que Neon tenga pgvector habilitado."
            ) from e
        
        # 2. Crear todas las tablas
        await conn.run_sync(Base.metadata.create_all)
        logger.info("Tablas creadas/verificadas correctamente")


async def close_database() -> None:
    """Cierra el motor de base de datos al apagar la aplicación."""
    logger.info("Cerrando conexiones de base de datos...")
    await engine.dispose()
    logger.info("Conexiones cerradas")