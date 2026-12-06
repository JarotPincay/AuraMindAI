from fastapi.testclient import TestClient

from backend.app.main import app


client = TestClient(app)


def test_health_check_includes_database_status():
    response = client.get("/health")

    assert response.status_code == 200
    data = response.json()
    assert "database" in data
    assert data["database"]["backend"] == "neon-postgresql"
    assert isinstance(data["database"]["connected"], bool)
