from mcp.server.mcpserver import MCPServer
from groq import Groq
import os

mcp = MCPServer("QwenTester")
client = Groq(api_key=os.environ.get("GROQ_API_KEY"))

@mcp.tool()
def generar_pruebas_qwen(codigo: str, lenguaje: str = "python") -> str:
    """Usa Qwen gratis en Groq para generar pruebas unitarias de un código dado."""
    prompt = f"""
    Eres un ingeniero de QA experto. Escribe pruebas unitarias completas en {lenguaje} 
    para validar el siguiente código y sus casos borde. Devuelve solo el código de los tests:
    
    {codigo}
    """
    chat = client.chat.completions.create(
        messages=[{"role": "user", "content": prompt}],
        model="qwen/qwen3-32b",
    )
    return chat.choices[0].message.content

if __name__ == "__main__":
    mcp.run()
