import os
from pydantic_settings import BaseSettings, SettingsConfigDict
from pydantic import Field

class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    PROJECT_NAME: str = "AuraMind AI Backend"
    ENVIRONMENT: str = Field(default="development", validation_alias="ENVIRONMENT")
    PORT: int = Field(default=8000, validation_alias="PORT")
    
    # Neon Serverless PostgreSQL
    DATABASE_URL: str = Field(..., validation_alias="DATABASE_URL")
    
    # Seguridad
    JWT_SECRET: str = Field(default="dev_secret_key_change_in_production_32bytes", validation_alias="JWT_SECRET")
    JWT_ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 10080  # 7 días

    # Gateway IA
    GEMINI_API_KEY: str = Field(default="", validation_alias="GEMINI_API_KEY")
    GROQ_API_KEY: str = Field(default="", validation_alias="GROQ_API_KEY")

    @property
    def async_database_url(self) -> str:
        """Adapta la URL para asyncpg si viene como postgresql:// estándar."""
        url = self.DATABASE_URL
        if url.startswith("postgresql://"):
            url = url.replace("postgresql://", "postgresql+asyncpg://", 1)
        if "channel_binding=require" in url:
            url = url.replace("&channel_binding=require", "").replace("channel_binding=require&", "").replace("channel_binding=require", "")
        return url

settings = Settings()
