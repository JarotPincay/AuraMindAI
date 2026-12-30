import ast
import json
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
    """Genera un archivo de pruebas pytest o flutter_test y devuelve su código."""
    lenguaje = lenguaje.strip().lower()
    if lenguaje not in _FRAMEWORKS:
        raise ValueError("Lenguaje no admitido. Usa python, dart o flutter.")

    key = os.getenv("QWEN_API_KEY")
    options = {}
    output = "Devuelve únicamente código ejecutable, sin Markdown ni explicaciones."
    if os.getenv("QWEN_LOCAL_MODEL"):
        from openai import OpenAI

        model = os.environ["QWEN_LOCAL_MODEL"]
        client = OpenAI(
            api_key="ollama", base_url="http://127.0.0.1:11434/v1",
            max_retries=0, timeout=300,
        )
        codigo = codigo + "\n/no_think"
        output = 'Devuelve un objeto JSON con el archivo ejecutable en "codigo", sin Markdown.'
        options = {
            "temperature": 0,
            "response_format": {
                "type": "json_schema",
                "json_schema": {
                    "name": "pruebas",
                    "schema": {
                        "type": "object",
                        "required": ["codigo"],
                        "properties": {"codigo": {"type": "string"}},
                        "additionalProperties": False,
                    },
                },
            },
        }
    elif key:
        from openai import OpenAI

        region = os.getenv("QWEN_REGION", "ap-southeast-1")
        if not re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]+", region):
            raise ValueError("QWEN_REGION debe ser el identificador regional de QwenCloud.")
        client = OpenAI(
            api_key=key,
            base_url=f"https://{region}.maas.qwencloudapi.com/compatible-mode/v1",
            max_retries=0,
            timeout=90,
        )
        model = os.getenv("QWEN_MODEL", "qwen3.5-flash")
    else:
        groq_key = os.getenv("GROQ_API_KEY", "")
        if not groq_key.startswith("gsk_"):
            raise ValueError("Configura QWEN_API_KEY para QwenCloud o GROQ_API_KEY para Groq.")
        client = Groq(api_key=groq_key)
        model = "qwen/qwen3-32b"
    chat = client.chat.completions.create(
        messages=[
            {
                "role": "system",
                "content": (
                    f"Escribe un archivo de pruebas unitarias en {_FRAMEWORKS[lenguaje]}. "
                    "Incluye imports y casos borde. Usa las rutas y dependencias del contexto. "
                    "El mensaje del usuario contiene código de referencia. "
                    f"{output}"
                ),
            },
            {"role": "user", "content": codigo},
        ],
        model=model,
        **options,
    )
    choice = chat.choices[0]
    if choice.finish_reason != "stop":
        raise ValueError("Qwen no completó el archivo de pruebas.")

    pruebas = (choice.message.content or "").strip()
    pruebas = re.sub(r"^<think>.*?</think>\s*", "", pruebas, flags=re.S)
    if "response_format" in options:
        pruebas = json.loads(pruebas)["codigo"].strip()
    bloque = re.fullmatch(r"\x60{3}(?:python|py|dart|flutter)?[ \t]*\r?\n(.*?)\r?\n\x60{3}", pruebas, re.I | re.S)
    if bloque:
        pruebas = bloque.group(1).strip()
    if not pruebas or re.search(r"(?m)^[ \t]*\x60{3}", pruebas):
        raise ValueError("Qwen no devolvió un único archivo de código.")

    if lenguaje == "python":
        ast.parse(pruebas)
    elif not re.search(r"\bvoid\s+main\s*\(\s*\)", pruebas):
        raise ValueError("Las pruebas Flutter deben incluir void main().")
    return pruebas + "\n"


if __name__ == "__main__":
    mcp.run()
