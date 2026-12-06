import logging
import os
from typing import Any

import httpx
from litellm import acompletion
from litellm.exceptions import RateLimitError

from backend.app.core.config import settings
from mocks.mock_llm import mock_completion

logger = logging.getLogger("auramind.llm")


class LLMConfigurationError(RuntimeError):
    pass


class LLMRateLimitError(RuntimeError):
    pass


class LLMUnavailableError(LLMConfigurationError):
    pass


async def _ollama_completion(messages: list[dict[str, str]]) -> str:
    endpoint = f"{settings.OLLAMA_BASE_URL.rstrip('/')}/api/chat"
    try:
        async with httpx.AsyncClient(timeout=75.0) as client:
            response = await client.post(
                endpoint,
                json={
                    "model": settings.OLLAMA_MODEL,
                    "messages": messages,
                    "stream": False,
                    "think": False,
                    "options": {"temperature": 0.3, "num_predict": 160},
                },
            )
            response.raise_for_status()
    except httpx.RequestError as exc:
        raise LLMUnavailableError(
            "No se pudo conectar con Ollama local. Verifica que el modelo esté iniciado."
        ) from exc
    except httpx.HTTPStatusError as exc:
        raise LLMConfigurationError(
            f"Ollama local respondió con estado HTTP {exc.response.status_code}."
        ) from exc

    try:
        payload = response.json()
    except ValueError as exc:
        raise LLMConfigurationError(
            "Ollama local devolvió una respuesta inválida."
        ) from exc
    if not isinstance(payload, dict):
        raise LLMConfigurationError("Ollama local devolvió una respuesta inválida.")

    message = payload.get("message")
    content = message.get("content") if isinstance(message, dict) else None
    if not isinstance(content, str) or not content.strip():
        raise LLMConfigurationError("Ollama local devolvió una respuesta vacía.")
    return content.strip()


def _api_key_for(model: str) -> str:
    provider = model.partition("/")[0].lower()
    if provider == "groq":
        api_key = settings.GROQ_API_KEY
    elif provider in {"gemini", "google"}:
        api_key = settings.GEMINI_API_KEY
    else:
        raise LLMConfigurationError(
            f"No hay una API key configurada para el proveedor '{provider}'."
        )

    if not api_key:
        raise LLMConfigurationError(
            f"Falta configurar la API key para el proveedor '{provider}'."
        )
    return api_key


async def _litellm_completion(model: str, messages: list[dict[str, str]]) -> str:
    try:
        response: Any = await acompletion(
            model=model,
            messages=messages,
            api_key=_api_key_for(model),
            num_retries=0,
        )
    except RateLimitError:
        raise

    content = response.choices[0].message.content
    if not isinstance(content, str) or not content.strip():
        raise RuntimeError("El proveedor LLM devolvió una respuesta vacía.")
    return content


async def generate_reply(messages: list[dict[str, str]]) -> str:
    provider = settings.LLM_PROVIDER
    logger.info("LLM request: pid=%s provider=%s", os.getpid(), provider)
    if provider == "mock":
        return await mock_completion(messages)
    if provider == "ollama":
        return await _ollama_completion(messages)
    if provider != "litellm":
        raise LLMConfigurationError(
            f"LLM_PROVIDER no soportado: '{provider}'."
        )
    if not settings.LLM_EXTERNAL_DATA_APPROVED:
        raise LLMConfigurationError(
            "El envío de conversaciones a proveedores externos está deshabilitado. "
            "Confirme la política de privacidad antes de habilitarlo."
        )

    try:
        return await _litellm_completion(settings.LLM_PRIMARY_MODEL, messages)
    except RateLimitError:
        logger.warning(
            "El modelo LLM primario llegó al límite de solicitudes; se probará el fallback."
        )
        try:
            return await _litellm_completion(settings.LLM_FALLBACK_MODEL, messages)
        except RateLimitError as fallback_error:
            raise LLMRateLimitError(
                "Los modelos configurados agotaron temporalmente su cuota."
            ) from fallback_error
