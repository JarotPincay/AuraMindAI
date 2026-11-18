from fastapi import FastAPI
from pydantic import BaseModel
from backend.app.core.config import settings

class HealthResponse(BaseModel):
    status: str
    service: str
    environment: str

app = FastAPI(
    title=settings.PROJECT_NAME,
    version="1.0.0",
    description="Backend oficial de AuraMind AI (FastAPI + LangGraph + Neon PostgreSQL)"
)

@app.get("/health", response_model=HealthResponse, tags=["Monitor"])
async def health_check():
    """Endpoint de monitoreo sin dependencias pesadas, ideal para health-check de Render."""
    return HealthResponse(
        status="ok",
        service="auramind-backend",
        environment=settings.ENVIRONMENT
    )

if __name__ == "__main__":
    import uvicorn
    uvicorn.run("backend.app.main:app", host="0.0.0.0", port=settings.PORT, reload=True)
