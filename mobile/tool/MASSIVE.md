# MASSIVE 1.1 en AuraMind

El [repositorio de Alexa](https://github.com/alexa/massive/tree/f966f21846043aabef9b0f974fa7970027f43738) enlaza el [archivo de Amazon](https://amazon-massive-nlu-dataset.s3.amazonaws.com/amazon-massive-dataset-1.1.tar.gz).
El archivo original tiene SHA-256 4cba5faa11c71437928e17cb1b9b3d8b8e727e7ea363a3a9a8045e19c0491577.
La atribución, las modificaciones y la licencia CC BY 4.0 están en [NOTICE.txt](../assets/massive/NOTICE.txt).

## Regeneración desde la raíz

Extrae 1.1/data/es-ES.jsonl en un directorio temporal. El script verifica su SHA-256 y usa la biblioteca estándar de Python. Sustituye RUTA por el directorio de extracción.

```powershell
python mobile/tool/train_massive.py RUTA/1.1/data/es-ES.jsonl
Set-Location mobile
flutter test test/massive_spanish_test.dart
```

Se entrena un perceptrón promediado durante ocho pasadas sobre 11 514 frases de entrenamiento con semilla 42, palabras y pares de palabras. El APK incluye pesos cuantizados y etiquetas. El entrenamiento no necesita conversaciones de usuarios.

| Partición | Aciertos en todas las frases | Aciertos con margen de al menos 25 |
| --- | --- | --- |
| Desarrollo | 1629/2033 | 1469/1620 |
| Prueba | 2350/2974 | 2108/2343 |

El margen es la diferencia entre las dos puntuaciones más altas en unidades del modelo. En prueba se descartan 631 predicciones por margen. Estas medidas corresponden a clasificación de texto es-ES antes de validar las órdenes. No miden reconocimiento de voz, español ecuatoriano ni ejecución de acciones.

## Comportamiento

El chat y Gemini Live conservan el texto original. La clasificación es local. La voz sigue usando Gemini Live y el control de seguridad del servidor. Si el modelo no carga, la predicción es ambigua o la forma de la petición no está admitida, se mantiene el procesamiento anterior.

| Intención | Ejemplo | Resultado |
| --- | --- | --- |
| alarm_set | Despiértame mañana a las 07:30 | Revisar la alarma |
| calendar_query | ¿Qué hay en mi calendario esta semana? | Consultar agenda con permisos |
| calendar_set | Añade una cita mañana a las 15:00 | Revisar la cita |
| play_music | Toca música de jazz | Iniciar búsqueda musical |
| lists_createoradd | Añade pan a mi lista de compras | Crear una nota local independiente con la etiqueta Compras |

Las otras 55 categorías no disparan nuevas acciones. Las notas personales como «agrega que hoy corrí 12 km» siguen usando el reconocimiento explícito. No hay envío automático a contactos.
