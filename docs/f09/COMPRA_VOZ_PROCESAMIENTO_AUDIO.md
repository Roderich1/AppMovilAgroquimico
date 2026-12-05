# Compra por voz · captura y silencios

La segunda fase del PR #213 parte de `f19d5df`. Compra usa Whisper Small multilingüe `q5_1`, `whisper.cpp` `52a939a`, español, temperatura 0, haz 5 y hasta cuatro hilos. Se conserva la carga en paralelo a la captura y el contexto se reutiliza cuando se dicta de nuevo con el mismo modelo. Los cambios de captura se limitan al modo de turno completo. Aplicación y Planificación siguen usando el recorrido por frases con Vosk y su revisión.

## Captura y procesamiento

- Antes, un consumidor vaciaba una cola que podía descartar bloques. Al pulsar **Terminar**, el cierre del micrófono también podía coincidir con una lectura. Ahora un único lector escribe directamente en un búfer PCM16 del tamaño máximo del dictado (30 s, hasta 960 kB). **Terminar** pide detener la fuente. El lector incorpora las muestras devueltas por la última lectura y libera la fuente antes de entregar el audio. El límite se aplica a las muestras y, en el último bloque, se solicita solo el espacio disponible. La lectura se cierra sin temporizadores adicionales. [Contrato de AudioRecord](https://developer.android.com/reference/android/media/AudioRecord)
- **Cancelar** invalida el turno, detiene la captura y descarta cualquier resultado tardío. Flutter también descarta los eventos de generaciones anteriores. Las pruebas incluyen cancelación durante la apertura y una lectura con datos aún por entregar.
- Se recortan únicamente secuencias de ceros digitales exactos al principio y al final. Se conservan 250 ms a cada lado y el recorte en cada extremo requiere retirar al menos 100 ms. Las pausas internas, el ruido y las voces bajas se conservan. La selección usa índices y convierte solo una vez el intervalo útil a flotantes. Si toda la señal es cero, se omite la inferencia y el formulario conserva sus campos. El VAD que ofrece la revisión fijada requiere un modelo aparte. Las estadísticas de energía existentes siguen siendo diagnósticas. [Interfaz de whisper.cpp en la revisión fijada](https://github.com/ggml-org/whisper.cpp/blob/52a939a2a762224e255d366c1182b2af4dd1a032/include/whisper.h)
- La inferencia y la carga corren en el hilo de revisión. La compilación nativa ARM64 conserva `Release` y `GGML_NATIVE=OFF`. El ensayo no exige nuevas extensiones de CPU. El número de hilos se puede variar en una compilación de diagnóstico mediante `AGRO_VOICE_DIAG_THREADS`.

## Intérprete y casos anteriores

Se aplicaron ambas versiones a las mismas transcripciones sintéticas del ensayo anterior con haz 5. Los cuatro dictados continúan incompletos y 14 de los 18 siguen completos. Las mejoras recuperan datos presentes en la transcripción.

| Casos | Causa | Antes → ahora |
|---|---|---|
| `p03`, Helena, Laura y Pablo | Whisper transcribió «Prévoro Foliar». El lector descartaba la cláusula aun con «2 litros» y «12 bolivianos el litro». | Se conservan cantidad, unidad y precio con moneda para revisión. El producto requiere selección. |
| `p04`, Pablo | Whisper transcribió «predos litros». La forma «Del Boro Foliar con…» dejaba el producto sin resolver. | Se reconoce el producto exacto y se conserva el precio unitario explícito. La cantidad queda vacía. El evaluador tampoco da por completo el campo de unidad de esa cantidad. |

El intérprete conserva el texto de Whisper y no rellena un valor por semejanza con las frases del ensayo. El usuario ve una propuesta editable y confirma su corrección por el flujo habitual.

## Medición sintética en PC

Se ejecutaron seis frases nuevas con tres voces de Windows (`a01`–`a06`), con productos, precios, moneda y cantidades distintos del ensayo anterior. Las doce tomas de `a03` a `a06` se reservaron para evaluación. Se añadieron cuatro señales de control, con relleno, voz atenuada 32 veces, ruido determinista y cero digital. Las condiciones en caliente usan un único contexto con orden intercalado de semilla 213. El proceso de medida usa la misma revisión, modelo y parámetros de decodificación de Compra en un PC i7-13700HX. Los pares de tiempos son p50 / p95 de 22 tomas por condición, incluidos los cuatro controles. El equipo también estaba ejecutando verificaciones de la app. La interpretación se midió por separado con Dart.

| Condición en caliente | PCM procesado (ms) | Selección y conversión (µs) | Inferencia (ms) | Interpretación p50 (µs) | Completos / reserva |
|---|---:|---:|---:|---:|---:|
| Original, 4 hilos | 4.905 / 6.980 | 56,9 / 145,5 | 3.298,6 / 3.960,9 | 286 | 18/18 · 12/12 |
| Procesado, 4 hilos | 4.375 / 6.555 | 52,1 / 172,9 | 3.527,0 / 3.979,7 | 243 | 18/18 · 12/12 |
| Procesado, 2 hilos | 4.375 / 6.555 | 40,2 / 101,9 | 5.897,4 / 6.421,4 | 157 | 18/18 · 12/12 |

Un caso con relleno pasó de 6.310 a 4.090 ms de audio. En caliente, sus inferencias individuales fueron 3.091 ms original y 4.063 ms recortado con cuatro hilos. En frío, la misma toma tuvo una carga de 212–707 ms en original y 176–212 ms recortada (tres procesos por condición). Las medianas de inferencia fueron 3.601 y 3.563 ms. Las repeticiones en caliente reutilizaron el contexto y registraron 0 ms de carga.

El recorte disminuyó la cantidad de muestras convertidas y conservó los campos de la voz atenuada. La muestra de ceros pasó directamente a ausencia de señal. El ruido se conservó y Whisper llegó a emitir texto sobre ese ruido. Ninguna de las condiciones del ensayo produjo una tarjeta para el ruido. La medición no encontró un beneficio general de inferencia al recortar y dos hilos fueron más lentos en este equipo. Se mantienen el haz 5 y hasta cuatro hilos.

## Reproducción

En PowerShell, preparar `$whisperSrc` con el árbol de `whisper.cpp` fijado, `$hostBuild` con sus librerías compiladas en Release, `$smallModel` con `ggml-small-q5_1.bin` y `$whisperCli` con el CLI de esa compilación. Incluir FFmpeg y las voces es-ES de Windows Helena, Laura y Pablo.

```powershell
powershell -NoProfile -File tool/voice_local/synth_reference_audio.ps1 C:/tmp/agro-audio-fase2 tool/voice_local/purchase_audio_cases.tsv
powershell -NoProfile -File tool/voice_local/synth_reference_audio.ps1 C:/tmp/agro-audio-fase1 tool/voice_local/purchase_turn_cases.tsv
cmake -S tool/voice_local/purchase_audio_probe -B C:/tmp/agro-audio-probe "-DWHISPER_SRC=$whisperSrc" "-DWHISPER_LIB=$hostBuild/src/Release/whisper.lib"
cmake --build C:/tmp/agro-audio-probe --config Release
$env:PATH = "$hostBuild/bin/Release;$env:PATH"
python tool/voice_local/purchase_turn_compare.py "$whisperCli" "$smallModel" C:/tmp/agro-audio-fase1 C:/tmp/agro-audio-fase1.json
python tool/voice_local/purchase_audio_benchmark.py C:/tmp/agro-audio-probe/Release/purchase_audio_probe.exe "$smallModel" C:/tmp/agro-audio-fase2 C:/tmp/agro-audio-fase2.json
$env:AGRO_PURCHASE_AUDIO_PREVIOUS = 'C:/tmp/agro-audio-fase1.json'
$env:AGRO_PURCHASE_AUDIO_RESULTS = 'C:/tmp/agro-audio-fase2.json'
flutter test --reporter expanded tool/voice_local/score_purchase_audio_test.dart
```

Las pruebas nativas reproducen la captura con fuentes deterministas y PCM sintético. Para repetir los casos acústicos en emulador con ambos motores empaquetados, colocar un WAV de referencia de Aplicación o Planificación bajo `android/app/src/androidTest/assets/ref`. Para Compra, añadir `whole_purchase_test.wav` generado desde `p01_helena.wav` con FFmpeg y `-af 'adelay=1000:all=1,apad=pad_dur=1' -ar 16000 -ac 1 -sample_fmt s16`. Ejecutar `:app:connectedDebugAndroidTest` con las clases `WholeTurnCaptureTest` y `LocalVoiceEngineReferenceTest` en `com.comunidad.agro.agroquimicos`. El caso `paddedPurchaseKeepsSpeechAndReusesWhisperSmall` imprime los tiempos en `AgroVozSynthetic`. La prueba de formulario se reproduce con `flutter test -d <emulador> --dart-define=AGRO_VOICE_DIAG=true integration_test/compra_voz_orden_device_test.dart`.

```powershell
# Desde android/, usando el emulador x86_64 y los modelos de prueba.
$testPackage = 'com.comunidad.agro.agroquimicos'
./gradlew.bat :app:connectedDebugAndroidTest "-Pandroid.testInstrumentationRunnerArguments.class=$testPackage.WholeTurnCaptureTest,$testPackage.LocalVoiceEngineReferenceTest#paddedPurchaseKeepsSpeechAndReusesWhisperSmall,$testPackage.LocalVoiceEngineReferenceTest#referenceAudioThroughTheRealEngine"
```

Con el transporte simulado del test de formulario en el mismo AVD, la ejecución de la fase anterior midió 23.010 µs de interpretación y 155 ms hasta el primer cuadro editable. La ejecución de esta fase midió 35.986 µs y 233 ms. Es una toma en cada versión, con carga de trabajo variable. Sirve para comprobar el indicador y la persistencia de una sola compra confirmada. La captura y la inferencia se miden aparte con el ensayo acústico.

El recorrido nativo del AVD x86_64 pasó las nueve pruebas deterministas y los dos casos de motor. Whisper Small recibió 3.615 ms de un WAV de 5.835 ms, dio texto en ambos turnos y registró cero bloques descartados. En frío anotó 587 ms de carga, 13.179 µs de preparación y 13.768 ms de inferencia. En caliente anotó 0 ms de carga, 310 µs de preparación y 4.144 ms de inferencia. Son tomas individuales durante la verificación local. El recorrido por frases procesó WAV sintéticos de Aplicación y Planificación y conservó sus parciales y segmentos.

Para la APK de pruebas, preparar los modelos con `bash tool/voice_local/fetch_voice_models.sh both` y las librerías con `bash tool/voice_local/build_whisper_libs.sh arm64-v8a`. Después ejecutar desde la raíz:

```powershell
flutter build apk --debug --split-per-abi --target-platform android-arm64 --android-project-arg=force-version-code-ignoring-abi=true --dart-define=AGRO_API_BASE_URL=https://agrosindicatobackend-web-production.up.railway.app
```

Se comprobó la firma de depuración, la ABI exclusiva `arm64-v8a`, la versión 1.1.0 (código 2) y el SHA-256 del modelo Small dentro del APK. La app arrancó sin red en el AVD mediante su traducción de ARM64. Las pruebas de motor anteriores usaron x86_64 de forma nativa.

## Prueba física pendiente

1. En un mismo teléfono ARM64, usar compilaciones equivalentes a cuatro y dos hilos con `AGRO_VOICE_DIAG=true` y `AGRO_VOICE_DIAG_THREADS=4` o `2`. Mantener el haz 5. Empezar con los mismos WAV reproducidos a volumen y distancia fijos. Después repetir con habla real autorizada, incluidos finales rápidos, voces bajas, ruido y pausas largas.
2. Alternar perfiles y repetir en frío (proceso recién abierto) y en caliente. Anotar en `adb logcat` las fases de carga, preparación e inferencia y el tiempo desde **Terminar** hasta los campos editables. Comparar p50 y p95 por condición.
3. Contrastar transcripción, propuesta y corrección humana por separado. Registrar errores en producto, cantidad, unidad, moneda, precio y asociación. Probar también **Cancelar** y el cierre manual al terminar una palabra. Los tiempos de PC y emulador corresponden a pruebas sintéticas.
