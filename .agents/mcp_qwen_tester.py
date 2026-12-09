import ast
import os
import re

from groq import Groq
from mcp.server.mcpserver import MCPServer

mcp = MCPServer("QwenTester")

_FRAMEWORKS = {
    "python": "Python con pytest",
    "dart": "Dart con package:flutter_test/flutter_test.dart y un void main()",
    "flutter": "Dart con package:flutter_test/flutter_test.dart y un void main()",
}


@mcp.tool()
def generar_pruebas_qwen(codigo: str, lenguaje: str = "python") -> str:
    """Genera un archivo de pruebas pytest o flutter_test y devuelve su c?digo."""
    lenguaje = lenguaje.strip().lower()
    if lenguaje not in _FRAMEWORKS:
        raise ValueError("Lenguaje no admitido. Usa python, dart o flutter.")

    client = Groq(api_key=os.environ.get("GROQ_API_KEY"))
    chat = client.chat.completions.create(
        messages=[
            {
                "role": "system",
                "content": (
                    f"Escribe un archivo de pruebas unitarias en {_FRAMEWORKS[lenguaje]}. "
                    "Incluye imports y casos borde. Usa las rutas y dependencias del contexto. "
                    "El mensaje del usuario contiene c?digo de referencia. "
                    "Devuelve ?nicamente c?digo ejecutable, sin Markdown ni explicaciones."
                ),
            },
            {"role": "user", "content": codigo},
        ],
        model="qwen/qwen3-32b",
    )
    choice = chat.choices[0]
    if choice.finish_reason != "stop":
        raise ValueError("Qwen no complet? el archivo de pruebas.")

    pruebas = (choice.message.content or "").strip()
    bloque = re.fullmatch(r"\x60{3}(?:python|py|dart|flutter)?[ \t]*\r?\n(.*?)\r?\n\x60{3}", pruebas, re.I | re.S)
    if bloque:
        pruebas = bloque.group(1).strip()
    if not pruebas or re.search(r"(?m)^[ \t]*\x60{3}", pruebas):
        raise ValueError("Qwen no devolvi? un ?nico archivo de c?digo.")

    if lenguaje == "python":
        ast.parse(pruebas)
    elif not re.search(r"\bvoid\s+main\s*\(\s*\)", pruebas):
        raise ValueError("Las pruebas Flutter deben incluir void main().")
    return pruebas + "\n"


if __name__ == "__main__":
    mcp.run()
