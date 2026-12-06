import math
from functools import lru_cache

from backend.app.core.config import settings


EMBEDDING_DIMENSION = 1024


class KnowledgeEmbeddingError(RuntimeError):
    """Raised when the configured local embedding model cannot be used."""


def _resolve_device() -> str:
    if settings.RAG_EMBEDDING_DEVICE != "auto":
        return settings.RAG_EMBEDDING_DEVICE

    import torch

    return "cuda" if torch.cuda.is_available() else "cpu"


@lru_cache(maxsize=1)
def _load_model():
    try:
        from sentence_transformers import SentenceTransformer
    except ImportError as exc:
        raise KnowledgeEmbeddingError(
            "Instala backend/requirements-rag.txt para habilitar embeddings locales."
        ) from exc

    return SentenceTransformer(
        settings.RAG_EMBEDDING_MODEL,
        device=_resolve_device(),
        truncate_dim=EMBEDDING_DIMENSION,
    )


def embed_text(text: str) -> list[float]:
    if not text.strip():
        raise ValueError("No se puede generar un embedding para texto vacío.")

    vector = _load_model().encode(
        text,
        normalize_embeddings=True,
        convert_to_numpy=True,
    )
    if vector.shape != (EMBEDDING_DIMENSION,):
        raise KnowledgeEmbeddingError(
            f"El modelo produjo {vector.shape} dimensiones; "
            f"se requieren {EMBEDDING_DIMENSION}."
        )

    result = [float(value) for value in vector]
    if not all(math.isfinite(value) for value in result):
        raise KnowledgeEmbeddingError("El embedding contiene valores no finitos.")
    return result
