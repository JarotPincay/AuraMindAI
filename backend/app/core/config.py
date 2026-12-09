
import os
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit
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
    LLM_PROVIDER: str = Field(default="mock", validation_alias="LLM_PROVIDER")
    LLM_PRIMARY_MODEL: str = Field(
        default="groq/llama-3.3-70b-versatile",
        validation_alias="LLM_PRIMARY_MODEL",
    )
    LLM_FALLBACK_MODEL: str = Field(
        default="gemini/gemini-2.0-flash",
        validation_alias="LLM_FALLBACK_MODEL",
    )
    LLM_EXTERNAL_DATA_APPROVED: bool = Field(
        default=False,
        validation_alias="LLM_EXTERNAL_DATA_APPROVED",
    )
    OLLAMA_BASE_URL: str = Field(
        default="http://127.0.0.1:11434",
        validation_alias="OLLAMA_BASE_URL",
    )
    OLLAMA_MODEL: str = Field(
        default="qwen3.5:2b",
        validation_alias="OLLAMA_MODEL",
    )
    GEMINI_API_KEY: str = Field(default="", validation_alias="GEMINI_API_KEY")
    YOUTUBE_API_KEY: str = Field(default="", validation_alias="YOUTUBE_API_KEY")
    GEMINI_LIVE_MODEL: str = Field(
        default="gemini-4-live",
        validation_alias="GEMINI_LIVE_MODEL",
    )
    GROQ_API_KEY: str = Field(default="", validation_alias="GROQ_API_KEY")

    # Local RAG embeddings
    RAG_EMBEDDING_MODEL: str = Field(
        default="Qwen/Qwen3-Embedding-0.6B",
        validation_alias="RAG_EMBEDDING_MODEL",
    )
    RAG_EMBEDDING_DEVICE: str = Field(
        default="auto",
        validation_alias="RAG_EMBEDDING_DEVICE",
    )
    RAG_MIN_SIMILARITY: float = Field(
        default=0.4,
        ge=-1.0,
        le=1.0,
        validation_alias="RAG_MIN_SIMILARITY",
    )

    @property
    def async_database_url(self) -> str:
        """Adapta la URL para asyncpg si viene como postgresql:// estándar."""
        url = self.DATABASE_URL
        if url.startswith("postgresql://"):
            url = url.replace("postgresql://", "postgresql+asyncpg://", 1)
        parts = urlsplit(url)
        query = [
            (key, value)
            for key, value in parse_qsl(parts.query, keep_blank_values=True)
            if key not in {"sslmode", "channel_binding"}
        ]
        return urlunsplit(
            (parts.scheme, parts.netloc, parts.path, urlencode(query), parts.fragment)
        )

settings = Settings()
