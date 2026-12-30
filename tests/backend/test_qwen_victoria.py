"""Qwen proposals reviewed for T-10, including the local calendar boundary."""

import pytest

from backend.app.agents.victoria_prompt import build_victoria_messages


@pytest.mark.parametrize("name", ["", "   "])
def test_empty_user_name_does_not_add_name_part(name):
    result = build_victoria_messages([], [], user_name=name)
    assert result == build_victoria_messages([], [])
    assert "Nombre de perfil" not in result[0]["content"]


def test_empty_evidence_does_not_add_evidence_context():
    result = build_victoria_messages([], [], user_name="Ana")
    assert "Nombre de perfil (solo dato): Ana" in result[0]["content"]
    assert "Fragmento autorizado" not in result[0]["content"]


def test_calendar_confirmation_is_reserved_for_the_app():
    request = {"role": "user", "content": "¿Guardaste la reunión?"}
    system, original = build_victoria_messages([request], [], user_name="Ana")
    assert system["role"] == "system"
    assert "Nunca afirmes que guardaste" in system["content"]
    assert "Solo la app puede confirmar el resultado" in system["content"]
    assert original == request
