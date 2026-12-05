# Latencia de Compra por voz en HONOR JDY-LX3P

## Entorno y controles

Se tomó la referencia del PR #213 en `c8889c2d4a17e2ca93710036c752604f79b8e0b1` con su [CI aprobada](https://github.com/Roderich1/AppMovilAgroquimico/actions/runs/47489852374/job/145584790827). Se instrumentó el recorrido en `ca40c40`. El teléfono usó Android 16, ARM64 y ocho CPU lógicas, con dos identificadores de parte ARM (`0xd05` y `0xd0a`). Las ocho enumeraron `asimd`, `asimddp` y `asimdhp`. La serie conservó la APK habitual, las instalaciones de evaluación anteriores y sus datos.

`com.comunidad.agro.agroquimicos.voiceperf` y `.voiceperfdot` usan SQLite local, cuatro productos sintéticos y `https://127.0.0.1:9`. Ambas APK de depuración son ARM64, 1.1.0 (código 2), con diagnóstico de voz y el mismo certificado de depuración, SHA-256 `dd55ce9692782418e48c00757e85e51628c85f8edcb46af8f3d66c382b66c3dc`. Se verificó el mismo modelo Whisper Small multilingüe q5_1 de 190.085.487 bytes, con SHA-256 `ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb`. La revisión nativa de [whisper.cpp](https://github.com/ggml-org/whisper.cpp/tree/52a939a2a762224e255d366c1182b2af4dd1a032) es `52a939a2a762224e255d366c1182b2af4dd1a032`. Se usó CPU, ocho hilos efectivos, haz 5, pista original, recorte digital, con vista previa, Silero y Vulkan apagados. El límite nativo fue 45 s.

## Qué mide cada reloj

- El formulario marca **Terminar** con un `Stopwatch` de Dart. El adaptador mide de su orden de parada a la recepción del resultado. La interpretación se cronometra aparte. El formulario marca el inicio de la incorporación, la actualización de su estado y el primer cuadro posterior. El turno acompaña a las métricas aun si no se guardó una compra.
- Android mide la entrega del último bloque, la espera del ejecutor, diagnóstico de PCM, recorte y conversión, comprobación de modelo, inferencia, muestreo de recursos y espera en la cola principal. La carga puede ocurrir durante la captura. `loadInReviewMs` identifica la parte iniciada durante la revisión y `modelReadyCheckUs` ya incluye ese trabajo.
- JNI mide el bloqueo de inferencia y el trabajo antes, durante y después de `whisper_full`. Los tiempos de mel, codificador, contexto inicial del decodificador, decodificación individual y por lote, y muestreo son diferencias de los contadores del contexto antes y después de la llamada, bajo el bloqueo nativo. La suma de esas fases pertenece al tiempo total de `whisper_full`. La prueba de dos turnos verifica que los contadores correspondan a cada invocación.
- Android y JNI publican duraciones monotónicas de sus propios relojes. El total hasta la pantalla usa el reloj de Dart. El residuo al comparar las duraciones incluye los canales de ida y vuelta y los puntos de entrega que quedan entre mediciones. El residuo dentro de `whisper_full` incluye preparación y control del bucle. Los logs generales de diagnóstico contienen identificadores, códigos, tamaños y tiempos.

## Codificador y bibliotecas

En la ruta observada, `encoderContextFrames` registra 1.500. El recorte de los extremos reduce el PCM de entrada, pero el grafo conserva el contexto de atención del modelo. El contador `encoderUs` abarca las convoluciones, el grafo del codificador y la proyección usada por la atención cruzada. En el grafo hay proyecciones de atención y capas de avance con `ggml_mul_mat`, junto con la atención propiamente dicha. [Grafo del codificador y proyección cruzada](https://github.com/ggml-org/whisper.cpp/blob/52a939a2a762224e255d366c1182b2af4dd1a032/src/whisper.cpp#L2070).

La referencia usa NDK `28.2.13676358`, Android API 24, CMake Release, `GGML_NATIVE=OFF`, `GGML_VULKAN=OFF`, `GGML_CPU_ARM_ARCH=armv8-a` y repaquetado de ggml activo. El candidato cambia sólo la arquitectura a `armv8-a+dotprod`. En `ggml_vec_dot_q5_1_q8_1` se inspeccionaron ocho instrucciones `smull`/`smull2` y cero `sdot` en la referencia, y cuatro `sdot` en el candidato. Son conteos estáticos del símbolo. ggml informó NEON en las dos bibliotecas. El candidato se limita al paquete experimental de este teléfono. [Kernel ARM cuantizado](https://github.com/ggml-org/whisper.cpp/blob/52a939a2a762224e255d366c1182b2af4dd1a032/ggml/src/ggml-cpu/arch/arm/quants.c#L1032).

El `simpleperf` del teléfono pidió cambiar la propiedad `security.perf_harden` para permitir el muestreo. Se mantuvo la configuración del teléfono. La inspección del código y de los ELF identifica la ruta de cómputo y el cambio de instrucciones. Falta el reparto de muestras de ejecución por operador. [Documentación de Simpleperf](https://android.googlesource.com/platform/system/extras/+/refs/heads/main/simpleperf/doc/android_application_profiling.md).

## Referencia anterior al cambio y primera comparación con el formulario

La APK aislada `c8889c2` reprodujo los seis WAV calientes con mediana de 22,24 s hasta texto y 15,07 s de codificador. Hubo seis resultados de seis. En el ensayo anterior con Debug y Release, ambos con las mismas bibliotecas nativas, las medianas hasta texto fueron 20,90 s y 23,75 s. El codificador subió de 15,14 s a 17,67 s y la memoria PSS bajó de 857.644 a 624.177 kB. Esas series se hicieron por separado y el cambio de memoria no demuestra una causa para el cambio de tiempo. La ronda actual usa una sola configuración Android de depuración y compilación Release para las bibliotecas nativas.

El WAV sintético `calcio` contiene 100.960 muestras PCM16 mono a 16 kHz. El SHA-256 de las muestras es `5f88183c459936d0a0df5066e7f98bf3203b6aebd28145f3a606ac58e389d537`. Ambos caminos procesaron 65.440 muestras. La instrumentación del formulario retiene un EOF hasta el toque real de **Terminar**, sin añadir muestras, y captura el parámetro `hints` de la llamada de comienzo. El motor directo recibe esos mismos bytes UTF-8. La pista sintética empieza por unidades, monedas y expresiones de precio y contiene los mismos cuatro productos. Los logs públicos muestran sólo sus 176 caracteres de longitud. La toma marcada como caliente reutilizó el contexto y ejecutó una inferencia final.

| Etapa del WAV `calcio`, contexto caliente | Motor directo, bloque inicial | Formulario con PCM inyectado |
|---|---:|---:|
| Cierre y espera de revisión | 0,7 ms | 6,5 ms |
| Estadísticas de PCM | 2,7 ms | 16,5 ms |
| Recorte y conversión | 37,3 ms | 47,5 ms |
| Comprobación de modelo | 0,02 ms | 0,02 ms |
| Carga tras cerrar | 0 ms | 0 ms |
| Bloqueo y preparación JNI | 0,17 ms | 0,22 ms |
| Mel | 17,2 ms | 29,4 ms |
| Codificador | 15,26 s | 19,69 s |
| Contexto inicial del decodificador | 1,27 s | 2,70 s |
| Decodificador por lote | 3,58 s | 6,42 s |
| Muestreo | 0,27 s | 0,28 s |
| `whisper_full` | 20,4 s | 29,37 s |
| Resultado nativo desde el cierre | 20,57 s | 29,55 s |
| Resultado recibido en Dart desde la orden de parada | — | 29,60 s |
| Interpretación en Dart | — | 5,9 ms |
| Incorporación al formulario | — | 2,5 ms |
| Hasta el primer cuadro con campos editables | — | 29,77 s |

La suma de las fases de `whisper_full` queda dentro de su intervalo en ambas tomas. En el formulario, la cola del puente tomó 0,49 ms y el residuo entre la orden de parada en Dart y la recepción del resultado fue aproximadamente 50 ms al descontar las etapas nativas medidas. Los 167 ms entre recepción en Dart y primer cuadro incluyen la interpretación, incorporación, espera de cuadro y otros avisos del formulario. Aproximadamente nueve segundos de diferencia aparecen antes de que Dart reciba el texto, durante el cálculo de Whisper. Quedaron igualados bytes, pista, contexto caliente, perfil e inferencias finales. El motivo de la variación de velocidad de la CPU entre ambas ejecuciones todavía requiere aislar la carga de la pantalla y las condiciones del sistema.

En la primera toma fría del formulario, el modelo tardó 2,99 s en estar disponible durante la captura y la inferencia tomó 29,49 s. Esta toma se cerró por el límite del adaptador antes de que la automatización pulsara **Terminar**. Se conserva para el desglose nativo y queda fuera de las mediciones desde un toque manual.

## Comparación de ARM64 con `dotprod`

Se alternaron cuatro bloques `A1 B1 B2 A2`, con el orden de los cinco WAV invertido en los dos últimos. Cada bloque empezó con `calcio` en un proceso nuevo y siguió con el contexto reutilizado. `A` es ARMv8-A y `B` añade `dotprod`. Cada cifra de tiempo es mediana / p95 por etapa. El p95 se calcula por rango más próximo y equivale al máximo para estas muestras. Las medianas describen fases por separado.

| Medida | ARMv8-A | `dotprod` |
|---|---:|---:|
| Primer uso, cierre a texto (2 por versión) | 23,92 / 26,40 s | 21,20 / 21,54 s |
| Primer uso, carga durante captura | 1,16 / 1,23 s | 2,70 / 4,05 s |
| Caliente, cierre a texto (10 por versión) | 24,13 / 27,97 s | 21,20 / 24,14 s |
| Preparación de PCM en caliente | 0,73 / 57,06 ms | 0,74 / 45,15 ms |
| Mel | 27,64 / 43,84 ms | 29,65 / 38,84 ms |
| Codificador | 16,81 / 17,72 s | 15,19 / 17,09 s |
| Contexto inicial del decodificador | 1,44 / 1,86 s | 1,34 / 1,72 s |
| Decodificador por lote | 4,83 / 7,93 s | 4,12 / 6,82 s |
| Muestreo | 0,31 / 0,55 s | 0,33 / 0,59 s |
| PSS caliente | 868.344 / 875.015 kB | 870.738 / 876.280 kB |
| Texto recibido, caliente | 10 de 10 | 10 de 10 |
| Campos correctos, caliente | 56 de 60 | 56 de 60 |
| Dictados completos, caliente | 6 de 10 | 6 de 10 |

`dotprod` fue más rápido en ocho de diez pares. La mediana de las diferencias pareadas fue 1,80 s, con 0,71 s en el primer bloque pareado y 3,93 s en el segundo. El estado térmico reportado fue 0. La batería cerró los bloques en 38,0–39,0 °C. Las dos bibliotecas procesaron todos los dictados dentro del límite. La forma textual de «tres» frente a «3» cambió en `calcio`, con campos iguales. Los casos de Fosfito quedaron parciales en ambas. La variación por bloque y la distribución de CPU compatibles mantienen `dotprod` como variante de evaluación para el HONOR.

## Contexto corto experimental

El parámetro `audio_ctx` de la revisión fijada permite cambiar el tamaño del grafo sin cambiar los pesos. La variante `AGRO_EVAL_SHORT_CONTEXT=ON` usa 512 cuadros sólo en la inferencia final de Compra con hasta 128.000 muestras procesadas (8 s a 16 kHz). Los 512 cuadros abarcan 10,24 s, con margen para el borde de ese audio. Las vistas previas, el reconocimiento por frases de Aplicación y Planificación y los turnos largos conservan su contexto habitual. La opción de CMake es `OFF` por defecto. La variante usa ARMv8-A sin `dotprod`. [Discusión del experimento de contexto variable en whisper.cpp](https://github.com/ggml-org/whisper.cpp/issues/1855).

El montaje sintético `calcio-pausa` añade cinco segundos al interior del WAV `calcio`. El PCM procesado en la variante corta duró 9,09 s. El motor registró 1.500 cuadros, devolvió un resultado en 23,88 s y conservó la pausa en el audio que recibió Whisper. La transcripción añadió «10 litros» en la zona de la pausa. El caso comprueba la selección de contexto por duración y queda como fallo acústico aparte de los cinco WAV cortos.

Se compararon diez pares calientes en orden `A B B A`. El control fue ARMv8-A con 1.500 cuadros en ambos extremos. Se conservaron cinco WAV y se invirtió su orden entre parejas de bloques. El primer uso de cada bloque se midió aparte. Las cifras son mediana / p95 por condición.

| Medida | Contexto de 1.500 cuadros | Contexto de 512 cuadros |
|---|---:|---:|
| Primer uso, cierre a texto (2 por condición) | 25,57 / 26,40 s | 9,75 / 9,94 s |
| Primer uso, carga durante la captura | 1,10 / 1,11 s | 2,39 / 3,79 s |
| En caliente, cierre a texto (10 por condición) | 24,60 / 27,97 s | 9,69 / 11,77 s |
| Cierre y entrega del PCM en caliente | 0,20 / 0,27 ms | 0,28 / 0,36 ms |
| Espera del ejecutor | 0,44 / 0,74 ms | 0,49 / 0,58 ms |
| Preparación del PCM | 0,80 / 57,06 ms | 0,86 / 52,84 ms |
| Mel | 31,66 / 70,08 ms | 25,51 / 33,72 ms |
| Codificador | 17,59 / 18,46 s | 5,20 / 5,31 s |
| Contexto inicial del decodificador | 1,50 / 1,86 s | 1,11 / 1,34 s |
| Decodificación por lote | 4,65 / 7,88 s | 2,78 / 4,73 s |
| Muestreo | 0,33 / 0,56 s | 0,32 / 0,55 s |
| PSS caliente | 869.188 / 875.015 kB | 834.301 / 844.285 kB |
| Texto recibido, caliente | 10 de 10 | 10 de 10 |
| Campos correctos, caliente | 56 de 60 | 56 de 60 |
| Dictados completos, caliente | 6 de 10 | 6 de 10 |

El contexto corto redujo la espera en los diez pares. La mediana de las diferencias fue 15,19 s. El estado térmico reportado fue 0 y la batería cerró los bloques en 39,0–40,0 °C. Los mismos productos pendientes de resolución en `e01` y `e04` explican los cuatro campos restantes de cada variante. El resultado respalda conservar el candidato para pruebas aisladas de audios cortos. La precisión fuera de este corpus y el efecto con micrófono se evalúan aparte.

### Recorrido completo con contexto corto

Se repitió `calcio` en el formulario con la misma fuente y pista. El encabezado quedó con una línea por 3 L a 18 Bs/L, total de 54 Bs, en los dos turnos cortos. Las propuestas quedaron en el borrador local. En caliente se reutilizó el modelo y hubo un resultado por turno.

| Medida con `calcio` | Referencia fría | Referencia caliente | Contexto corto frío | Contexto corto caliente |
|---|---:|---:|---:|---:|
| Carga del modelo durante la captura | 1.224 ms | 0 ms | 1.110 ms | 0 ms |
| Codificador | 24,75 s | 19,69 s | 7,86 s | 8,19 s |
| Inferencia total | 36,76 s | 29,37 s | 16,64 s | 17,75 s |
| Recepción en Dart desde la parada | 37,15 s | 29,60 s | 17,17 s | 18,01 s |
| Interpretación | 125,0 ms | 5,9 ms | 110,5 ms | 5,6 ms |
| Terminar a campos editables | 37,67 s | 29,77 s | 17,66 s | 18,19 s |

Con contexto caliente se observaron 11,57 s menos en el formulario con el mismo WAV. Es una toma por condición. La prueba pareada de diez tomas mide únicamente el motor. En el formulario con contexto corto siguió observándose más tiempo de inferencia que en el motor directo, aun con los mismos bytes, pista y modelo reutilizado. En la toma caliente los 183 ms después de recibir texto representan menos del 2% de la espera total.

La APK compatible `.voiceperf`, evidencia base, tiene SHA-256 `96dd732547261dd929847e5fcb44550a311c2cd1dbfe0d5f29f960fab06171e3`. La APK `.voiceperfshort` para evaluación se compiló desde `6fd7415` y tiene SHA-256 `93e370cbcbe6d6aa799ec05e396b0ddf8beaa568c93cd099431a3a5026ced05f`. La biblioteca JNI, la biblioteca CPU y los pesos coinciden byte a byte con los de la APK usada en la matriz de contexto corto. La compilación final normaliza la clave de diagnóstico a `nativeDecodeUs`. Las trazas originales conservan la clave con la que se midieron. La APK `dotprod` (`c3ff671a69199dc232c92574630d61118c890a9cc0b0519bb812c7e579880490`) queda como comparación separada.

## Reproducción

1. Preparar los modelos fijados según [la guía de compilación de voz](../../tool/voice_local/README.md). Compilar las bibliotecas ARM64 con el NDK indicado y los mismos valores de CMake. Activar `AGRO_EVAL_SHORT_CONTEXT` sólo al empaquetar la variante candidata en un identificador aislado.
2. Usar la fuente PCM de AndroidJUnitRunner para alimentar el motor y el formulario. El paquete de evidencia local incluye fuentes de inyección, los WAV, el SQLite sintético y las instrucciones de compilación. Conservar los argumentos `hints`, `wholeThreads`, `beamSize`, `variant`, `turnTimeoutMs` y el resto de flags entre caminos.
3. Medir `calcio` con el proceso recién iniciado y luego con el contexto reutilizado. Pulsar **Terminar** sólo después de la entrega de las 100.960 muestras y antes de que expire la captura. Registrar `voz turno`, `voz inferencia` y `voz compra` por turno. Las trazas de dos intentos fallidos de automatización de la interfaz se conservan separadas de las mediciones.
4. Para la matriz cruzada, usar los WAV `calcio`, `e01`, `e03`, `e04` y `e05`, mantener el teléfono en primer plano y respetar el orden por bloques. Evaluar los campos con el mismo intérprete e incluir todos los resultados y fallos en el denominador.
