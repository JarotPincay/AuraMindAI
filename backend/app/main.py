import logging
import os
from contextlib import asynccontextmanager
from fastapi import FastAPI
from backend.app.core.config import settings
from backend.app.db_init import init_database, close_database
from backend.app.api.v1 import auth, chat, expenses, vitals, health, music

logger = logging.getLogger("uvicorn.error")


@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info(
        "AuraMind runtime config: PID=%s LLM_PROVIDER=%s "
        "LLM_EXTERNAL_DATA_APPROVED=%s GEMINI_API_KEY_CONFIGURED=%s",
        os.getpid(),
        settings.LLM_PROVIDER,
        settings.LLM_EXTERNAL_DATA_APPROVED,
        bool(settings.GEMINI_API_KEY),
    )
    await init_database()
    yield
    await close_database()


app = FastAPI(
    title=settings.PROJECT_NAME,
    version="1.0.0",
    description="Backend oficial de AuraMind AI (FastAPI + LangGraph + Neon PostgreSQL)",
    lifespan=lifespan
)

# Incluir routers
app.include_router(auth.router, prefix="/api/v1")
app.include_router(chat.router, prefix="/api/v1")
app.include_router(expenses.router, prefix="/api/v1")
app.include_router(vitals.router, prefix="/api/v1")
app.include_router(music.router, prefix="/api/v1")
app.include_router(health.router)


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("backend.app.main:app", host="0.0.0.0", port=settings.PORT, reload=True)
