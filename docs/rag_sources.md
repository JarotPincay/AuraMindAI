# Registro de fuentes y evidencias RAG

Este registro conserva la procedencia y el estado de aprobación de cada fuente. Que un documento sea accesible en internet no implica permiso para incorporarlo al corpus.

## Fuente WHO-2020-STRESS-EN-ADAPT-ES

| Campo | Valor |
|---|---|
| Título original | *Doing What Matters in Times of Stress: An Illustrated Guide* |
| Organización | World Health Organization (WHO) |
| Autoría de contenido reconocida por WHO | Russ Harris |
| Publicación | 2020 |
| Idioma de origen / idioma de las tarjetas | Inglés / español |
| Página oficial | https://www.who.int/publications/i/item/9789240003927 |
| PDF inglés oficial utilizado | https://iris.who.int/server/api/core/bitstreams/65bb7c04-5180-4773-a0d8-0d5be2cc35a0/content |
| ISBN electrónico | 978-92-4-000391-0 |
| Licencia | CC BY-NC-SA 3.0 IGO |
| SHA-256 del PDF inglés verificado | `5413685924bf3041a4b1fdd14bcad9a640dac2cf823c6e840ade5862400ef5c2` |
| Estado | Aprobada para uso no comercial por el usuario; tarjetas parafraseadas, no texto completo |

El usuario aprobó expresamente el uso no comercial de esta fuente y la opción de embeddings locales. Las tarjetas de `data/knowledge/who_stress_es.jsonl` son adaptaciones breves en español del texto inglés, citan páginas impresas y páginas PDF, y se distribuyen bajo la misma licencia CC BY-NC-SA 3.0 IGO. Se excluyeron las ilustraciones y el material visual; solo se utilizaron pasajes textuales. El aviso del PDF asigna al usuario la responsabilidad de obtener permiso para cualquier material atribuido a terceros.

Aviso de traducción/adaptación requerido por WHO:

> Esta traducción no fue creada por la Organización Mundial de la Salud (OMS). La OMS no es responsable del contenido ni de la exactitud de esta traducción. La edición original en inglés será la edición vinculante y auténtica.

Atribución sugerida: *Doing What Matters in Times of Stress: An Illustrated Guide*. Geneva: World Health Organization; 2020. Licencia: CC BY-NC-SA 3.0 IGO. Esta adaptación en español no fue creada por WHO y no implica respaldo de WHO a AuraMind AI.

La edición española enlazada desde repositorios WHO no se pudo descargar como PDF durante esta verificación; su URL devolvió una página HTML corta. Por ello, las tarjetas identifican explícitamente al inglés como original, conservan el enlace al PDF exacto y no se presentan como texto oficial de WHO en español.

Las referencias de página de cada tarjeta incluyen tanto la paginación impresa del libro como el número de página física del PDF. El PDF temporal de origen no se incorpora al repositorio.

## Modelo de embeddings local

| Campo | Valor |
|---|---|
| Modelo | `Qwen/Qwen3-Embedding-0.6B` |
| Licencia declarada | Apache-2.0 |
| Dimensión configurada | 1024 |
| Estado | Aprobado y probado localmente; salida de 1024 valores finitos |
| Datos enviados a terceros | Ninguno por el proceso de embedding; el modelo y sus pesos se ejecutan localmente |

En esta ejecución se usó CPU porque el entorno instalado tiene PyTorch `2.15.0+cpu`; la RTX 3050 está visible con 8 GB de VRAM, pero no se configuró PyTorch CUDA. La codificación de una consulta y las siete tarjetas se completó localmente.

Como comprobación inicial, el mejor puntaje coseno fue 0,433 para una consulta pertinente de grounding, 0,503 para pedir apoyo ante estrés intolerable, 0,561 para pensamientos difíciles y 0,578 para amabilidad. Tres consultas claramente ajenas puntuaron entre 0,139 y 0,214; una consulta sobre tratamiento clínico puntuó 0,302. El umbral inicial 0,4 separó estos ocho ejemplos, pero este conjunto pequeño no es una evaluación representativa ni una garantía de recuperación; debe ampliarse antes del despliegue.

Fuentes consultadas:

- Model card: https://huggingface.co/Qwen/Qwen3-Embedding-0.6B
- Metadata de licencia/dimensiones: https://huggingface.co/api/models/Qwen/Qwen3-Embedding-0.6B
- Política WHO de copyright: https://www.who.int/about/policies/publishing/copyright
- Licencia: https://creativecommons.org/licenses/by-nc-sa/3.0/igo/

## Procedencia por fragmento

Cada `knowledge_chunk` debe poder rastrearse a un registro `knowledge_source`, el checksum del original, la sección, páginas impresas y páginas PDF, idioma, indicación de adaptación, checksum del texto y modelo de embedding. La respuesta RAG expone `source_id`, título, URL, licencia, sección, ambas paginaciones y el aviso de traducción. Sin fragmentos aprobados que superen el umbral local de similitud, el asistente indica que no tiene evidencia suficiente.

La migración 002 es aditiva: conserva la columna histórica `embedding VECTOR(1536)` y agrega `embedding_1024 VECTOR(1024)` para el nuevo corpus; no modifica ni elimina datos de `knowledge_chunks` y no toca `memories`. Debe revisarse y ejecutarse explícitamente en una base antes de arrancar la nueva versión; `create_all()` no aplica migraciones a tablas existentes.
