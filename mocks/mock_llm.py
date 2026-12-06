"""Deterministic local LLM substitute; does not access external services."""


async def mock_completion(messages: list[dict[str, str]]) -> str:
    if not messages or not any(message["role"] == "user" for message in messages):
        raise ValueError("Se requiere al menos un mensaje del usuario.")

    return (
        "Modo de prueba local: recibí tu mensaje. El gateway está funcionando; "
        "la respuesta de los agentes especializados aún no está habilitada."
    )
