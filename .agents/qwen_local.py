"""Print a local Qwen test proposal for manual review."""

import argparse
import os
import sys
from pathlib import Path

from mcp_qwen_tester import generar_pruebas_qwen


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lenguaje", choices=("python", "dart"))
    parser.add_argument("archivo", type=Path)
    parser.add_argument("objetivo")
    parser.add_argument("--modelo", default=os.getenv("QWEN_LOCAL_MODEL") or "qwen3:4b")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    path = args.archivo.resolve()
    base = root / ("backend" if args.lenguaje == "python" else "mobile/lib")
    suffix = ".py" if args.lenguaje == "python" else ".dart"
    if not path.is_relative_to(base) or path.suffix != suffix:
        parser.error(f"Selecciona un archivo {suffix} de {base.relative_to(root)}")
    if not args.modelo.strip():
        parser.error("Se requiere un modelo local.")
    os.environ["QWEN_LOCAL_MODEL"] = args.modelo
    source = path.read_text(encoding="utf-8")
    prompt = (
        f"Archivo {path.relative_to(root).as_posix()}\n{source}\n"
        f"Tarea: {args.objetivo}\n"
        "El archivo de pruebas comienza por import. Sin bloques de Markdown, "
        "comentarios, explicaciones ni código de la aplicación."
    )
    result = generar_pruebas_qwen(prompt, lenguaje=args.lenguaje)
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stdout.write(result)


if __name__ == "__main__":
    main()
