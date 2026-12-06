from pydantic import BaseModel, ConfigDict
from typing import Optional


class HealthResponse(BaseModel):
    """Respuesta básica de health check."""
    status: str
    service: str
    environment: str


class DatabaseHealth(BaseModel):
    """Estado de la base de datos."""
    connected: bool
    backend: str


class HealthDetailResponse(HealthResponse):
    """Respuesta extendida de health check con estado de BD."""
    database: DatabaseHealth