import json
import logging
import os

import httpx
import pytest

from backend.app.core.config import settings
from backend.app.services import llm_gateway
from backend.app.services.llm_gateway import (
    LLMConfigurationError,
    LLMRateLimitError,
    LLMUnavailableError,
    generate_reply,
)


@pytest.mark.asyncio
async def test_mock_provider_is_default_safe_path(monkeypatch):
    monkeypatch.setattr(settings, "LLM_PROVIDER", "mock")

    reply = await generate_reply([{"role": "user", "content": "Hola"}])

    assert "Modo de prueba local" in reply
    assert "Hola" not in reply


@pytest.mark.asyncio
async def test_unknown_provider_fails_explicitly(monkeypatch):
    monkeypatch.setattr(settings, "LLM_PROVIDER", "unknown")

    with pytest.raises(LLMConfigurationError):
        await generate_reply([{"role": "user", "content": "Hola"}])


@pytest.mark.asyncio
async def test_external_provider_is_blocked_without_privacy_approval(monkeypatch):
    async def external_call(model, messages):
        raise AssertionError("No debe llamar al proveedor externo")

    monkeypatch.setattr(settings, "LLM_PROVIDER", "litellm")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", False)
    monkeypatch.setattr(llm_gateway, "_litellm_completion", external_call)

    with pytest.raises(LLMConfigurationError, match="deshabilitado"):
        await generate_reply([{"role": "user", "content": "Dato sensible"}])


@pytest.mark.asyncio
async def test_ollama_provider_uses_local_model_without_external_approval(monkeypatch):
    async def local_completion(messages):
        assert messages[0]["role"] == "system"
        assert "Victoria" in messages[0]["content"]
        return "Aquí estoy. ¿Qué te gustaría conversar?"

    monkeypatch.setattr(settings, "LLM_PROVIDER", "ollama")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", False)
    monkeypatch.setattr(llm_gateway, "_ollama_completion", local_completion)

    reply = await generate_reply(
        [
            {"role": "system", "content": "Victoria, asistente de IA"},
            {"role": "user", "content": "Hola"},
        ]
    )

    assert "¿Qué te gustaría conversar?" in reply


@pytest.mark.asyncio
async def test_provider_selection_is_logged_without_chat_content(caplog, monkeypatch):
    async def local_completion(messages):
        return "Respuesta local"

    private_message = "contenido privado de prueba"
    monkeypatch.setattr(settings, "LLM_PROVIDER", "ollama")
    monkeypatch.setattr(llm_gateway, "_ollama_completion", local_completion)

    with caplog.at_level(logging.INFO, logger="auramind.llm"):
        await generate_reply([{"role": "user", "content": private_message}])

    assert f"pid={os.getpid()} provider=ollama" in caplog.text
    assert private_message not in caplog.text


@pytest.mark.asyncio
async def test_ollama_completion_uses_local_chat_endpoint(monkeypatch):
    received = {}
    received_timeout = {}
    async_client = httpx.AsyncClient

    async def handler(request):
        received["url"] = str(request.url)
        received["payload"] = json.loads(request.content)
        return httpx.Response(
            200,
            json={"message": {"content": "Respuesta local de Victoria"}},
        )

    def client_factory(*, timeout):
        received_timeout["value"] = timeout
        return async_client(
            transport=httpx.MockTransport(handler),
            timeout=timeout,
        )

    monkeypatch.setattr(settings, "OLLAMA_BASE_URL", "http://127.0.0.1:11434")
    monkeypatch.setattr(settings, "OLLAMA_MODEL", "qwen3.5:2b")
    monkeypatch.setattr(llm_gateway.httpx, "AsyncClient", client_factory)

    reply = await llm_gateway._ollama_completion(
        [
            {"role": "system", "content": "Eres Victoria"},
            {"role": "user", "content": "Hola"},
        ]
    )

    assert received["url"] == "http://127.0.0.1:11434/api/chat"
    assert received["payload"]["model"] == "qwen3.5:2b"
    assert received["payload"]["stream"] is False
    assert received["payload"]["think"] is False
    assert received["payload"]["options"]["num_predict"] == 160
    assert received_timeout["value"] == 75.0
    assert reply == "Respuesta local de Victoria"


@pytest.mark.asyncio
async def test_ollama_unavailable_is_reported_without_external_fallback(monkeypatch):
    async_client = httpx.AsyncClient

    async def handler(request):
        raise httpx.ConnectError("local model offline", request=request)

    def client_factory(*, timeout):
        return async_client(
            transport=httpx.MockTransport(handler),
            timeout=timeout,
        )

    monkeypatch.setattr(settings, "OLLAMA_BASE_URL", "http://127.0.0.1:11434")
    monkeypatch.setattr(llm_gateway.httpx, "AsyncClient", client_factory)

    with pytest.raises(LLMUnavailableError, match="Ollama local"):
        await llm_gateway._ollama_completion(
            [{"role": "user", "content": "Hola"}]
        )


@pytest.mark.asyncio
async def test_primary_rate_limit_uses_fallback(monkeypatch):
    class FakeRateLimitError(Exception):
        pass

    calls = []

    async def completion(model, messages):
        calls.append(model)
        if model == "primary":
            raise FakeRateLimitError()
        return "respuesta secundaria"

    monkeypatch.setattr(settings, "LLM_PROVIDER", "litellm")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", True)
    monkeypatch.setattr(settings, "LLM_PRIMARY_MODEL", "primary")
    monkeypatch.setattr(settings, "LLM_FALLBACK_MODEL", "fallback")
    monkeypatch.setattr(llm_gateway, "RateLimitError", FakeRateLimitError)
    monkeypatch.setattr(llm_gateway, "_litellm_completion", completion)

    reply = await generate_reply([{"role": "user", "content": "Hola"}])

    assert reply == "respuesta secundaria"
    assert calls == ["primary", "fallback"]


@pytest.mark.asyncio
async def test_exhausted_rate_limit_is_reported(monkeypatch):
    class FakeRateLimitError(Exception):
        pass

    async def completion(model, messages):
        raise FakeRateLimitError()

    monkeypatch.setattr(settings, "LLM_PROVIDER", "litellm")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", True)
    monkeypatch.setattr(settings, "LLM_PRIMARY_MODEL", "primary")
    monkeypatch.setattr(settings, "LLM_FALLBACK_MODEL", "fallback")
    monkeypatch.setattr(llm_gateway, "RateLimitError", FakeRateLimitError)
    monkeypatch.setattr(llm_gateway, "_litellm_completion", completion)

    with pytest.raises(LLMRateLimitError):
        await generate_reply([{"role": "user", "content": "Hola"}])
