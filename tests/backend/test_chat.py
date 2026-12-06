from types import SimpleNamespace
from uuid import uuid4

from fastapi.testclient import TestClient

from db.connection import get_db_session
from backend.app.core.deps import get_current_user
from backend.app.core.config import settings
from backend.app.main import app


class FakeResult:
    def __init__(self, value=None, rows=None):
        self.value = value
        self.rows = rows or []

    def scalar_one_or_none(self):
        return self.value

    def scalars(self):
        return self

    def all(self):
        return self.rows


class FakeSession:
    def __init__(self):
        self.added = []
        self.added_many = []
        self.committed = False

    async def execute(self, query):
        return FakeResult(rows=[])

    def add(self, instance):
        self.added.append(instance)

    async def flush(self):
        self.added[0].id = uuid4()

    def add_all(self, instances):
        self.added_many.extend(instances)

    async def commit(self):
        self.committed = True


def test_chat_uses_gateway_and_persists_messages(monkeypatch):
    user_id = uuid4()
    session = FakeSession()
    monkeypatch.setattr(settings, "LLM_PROVIDER", "mock")
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=user_id,
        full_name="Jarot Pincay",
    )
    app.dependency_overrides[get_db_session] = lambda: session
    async def mock_graph(messages, db, previous_agent, user_name):
        assert messages[-1] == {"role": "user", "content": "Hola"}
        assert db is session
        assert previous_agent in (None, "director")
        assert user_name == "Jarot Pincay"
        return {
            "reply": "respuesta local",
            "agent": "director",
            "evidence": [],
            "messages": messages,
        }

    monkeypatch.setattr("backend.app.api.v1.chat.run_chat_graph", mock_graph)
    try:
        response = TestClient(app).post("/api/v1/chat", json={"message": "Hola"})
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json()["reply"] == "respuesta local"
    assert response.json()["active_agent"] == "director"
    assert response.json()["evidence"] == []
    assert session.committed
    assert [message.sender for message in session.added_many] == ["user", "assistant"]


def test_external_chat_requires_consent_before_database_access(monkeypatch):
    session = FakeSession()
    monkeypatch.setattr(settings, "LLM_PROVIDER", "litellm")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", True)
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=uuid4(),
        full_name="Prueba",
        consent_ai_processing=False,
    )
    app.dependency_overrides[get_db_session] = lambda: session
    try:
        response = TestClient(app).post(
            "/api/v1/chat",
            json={"message": "Hola"},
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 403
    assert response.json()["detail"]["code"] == "external_ai_consent_required"
    assert session.added == []
    assert session.committed is False


def test_external_chat_reports_backend_approval_disabled(monkeypatch):
    session = FakeSession()
    monkeypatch.setattr(settings, "LLM_PROVIDER", "litellm")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", False)
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=uuid4(),
        full_name="Prueba",
    )
    app.dependency_overrides[get_db_session] = lambda: session
    try:
        response = TestClient(app).post(
            "/api/v1/chat",
            json={"message": "Hola", "external_ai_consent": True},
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 503
    assert response.json()["detail"]["code"] == "external_processing_disabled"
    assert session.added == []


def test_external_chat_accepts_explicit_consent(monkeypatch):
    session = FakeSession()
    user_id = uuid4()
    monkeypatch.setattr(settings, "LLM_PROVIDER", "litellm")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", True)
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=user_id,
        full_name="Prueba",
        consent_ai_processing=True,
    )
    app.dependency_overrides[get_db_session] = lambda: session

    async def mock_graph(messages, db, previous_agent, user_name):
        assert messages[-1] == {"role": "user", "content": "Hola"}
        assert db is session
        assert user_name == "Prueba"
        return {
            "reply": "Respuesta de prueba",
            "agent": "director",
            "evidence": [],
            "messages": messages,
        }

    monkeypatch.setattr("backend.app.api.v1.chat.run_chat_graph", mock_graph)
    try:
        response = TestClient(app).post(
            "/api/v1/chat",
            json={"message": "Hola", "external_ai_consent": True},
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json()["reply"] == "Respuesta de prueba"
    assert session.committed


def test_external_chat_requires_persisted_user_consent(monkeypatch):
    session = FakeSession()
    monkeypatch.setattr(settings, "LLM_PROVIDER", "litellm")
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", True)
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=uuid4(),
        full_name="Prueba",
        consent_ai_processing=False,
    )
    app.dependency_overrides[get_db_session] = lambda: session
    try:
        response = TestClient(app).post(
            "/api/v1/chat",
            json={"message": "Hola", "external_ai_consent": True},
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 403
    assert response.json()["detail"]["code"] == "external_ai_consent_required"
    assert session.added == []


def test_live_session_requires_audio_consent_and_external_processing(monkeypatch):
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", False)
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=uuid4(),
        full_name="Prueba",
    )
    try:
        response = TestClient(app).post(
            "/api/v1/chat/live-session",
            json={"external_audio_consent": True},
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 403
    assert "no está habilitado" in response.json()["detail"]


def test_live_session_issues_a_single_use_constrained_token(monkeypatch):
    monkeypatch.setattr(settings, "LLM_EXTERNAL_DATA_APPROVED", True)
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "test-key")
    monkeypatch.setattr(settings, "GEMINI_LIVE_MODEL", "gemini-4-live")
    captured = {}

    class FakeResponse:
        def raise_for_status(self):
            return None

        def json(self):
            return {"name": "auth_tokens/temporary-test-token"}

    class FakeAsyncClient:
        def __init__(self, *, timeout):
            captured["timeout"] = timeout

        async def __aenter__(self):
            return self

        async def __aexit__(self, *_):
            return None

        async def post(self, url, *, headers, json):
            captured.update(url=url, headers=headers, payload=json)
            return FakeResponse()

    monkeypatch.setattr(
        "backend.app.api.v1.chat.httpx.AsyncClient",
        FakeAsyncClient,
    )
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=uuid4(),
        full_name="Jarot Pincay",
    )
    try:
        response = TestClient(app).post(
            "/api/v1/chat/live-session",
            json={"external_audio_consent": True},
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json()["access_token"] == "auth_tokens/temporary-test-token"
    assert response.json()["model"] == "gemini-4-live"
    assert captured["timeout"] == 12.0
    assert captured["headers"] == {"x-goog-api-key": "test-key"}
    assert captured["payload"]["uses"] == 1
    setup = captured["payload"]["bidiGenerateContentSetup"]
    assert setup["model"] == "models/gemini-4-live"
    assert setup["generationConfig"]["responseModalities"] == ["AUDIO"]
    assert setup["inputAudioTranscription"] == {}
    assert setup["outputAudioTranscription"] == {}
    assert "Jarot" in setup["systemInstruction"]["parts"][0]["text"]


def test_live_safety_detects_english_emergency_terms():
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=uuid4(),
        full_name="Test User",
    )
    try:
        response = TestClient(app).post(
            "/api/v1/chat/live-safety",
            json={"message": "I want to kill myself"},
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json()["emergency"] is True
    assert "local emergency services" in response.json()["reply"]


def test_live_turn_replaces_model_reply_for_an_emergency():
    user_id = uuid4()
    session = FakeSession()
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(
        id=user_id,
        full_name="Test User",
    )
    app.dependency_overrides[get_db_session] = lambda: session
    try:
        response = TestClient(app).post(
            "/api/v1/chat/live-turn",
            json={
                "message": "I want to kill myself",
                "reply": "An unrelated generated response.",
            },
        )
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json()["emergency"] is True
    assert "local emergency services" in response.json()["reply"]
    assert session.committed
    assert [message.content for message in session.added_many] == [
        "I want to kill myself",
        response.json()["reply"],
    ]
