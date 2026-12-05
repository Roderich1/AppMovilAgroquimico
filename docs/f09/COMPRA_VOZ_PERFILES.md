# Compra por voz · evaluación integral

La referencia es el PR #213 en `ecd073c168dcb99be9fb50aee0790cba0d93fc3e`, con su CI aprobada. Compra usa **Whisper Small multilingüe q5_1**, español fijo, PCM16 a 16 kHz en memoria, conversión a flotantes y JNI. La revisión de `whisper.cpp` es `52a939a2a762224e255d366c1182b2af4dd1a032`. El SHA-256 de `ggml-small-q5_1.bin` es `ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb`. La referencia usa CPU, hasta cuatro hilos, haz 5, temperatura cero y recorte de ceros digitales. Ya tenía precarga, reutilización, pistas de catálogo, orden flexible, tarjetas parciales y diagnóstico de tiempos. [Informe de la referencia](COMPRA_VOZ_PROCESAMIENTO_AUDIO.md)

## Siguiente dictado

En el panel **Diagnóstico de Compra por voz → Perfil del próximo dictado** se seleccionan las opciones de forma independiente. Durante un turno se usa la configuración capturada al iniciarlo. El perfil de referencia se puede restaurar desde ese panel. La interfaz habitual abre con CPU, haz 5, cuatro hilos solicitados, pista original y recorte digital. La compra continúa requiriendo revisión y confirmación.

| Opción | Comportamiento |
|---|---|
| Hilos | 2, 4, 6 u 8. Kotlin limita por procesadores disponibles y registra tanto la solicitud como el valor efectivo que recibe JNI. Sin afinidad ni ajuste de frecuencia. |
| Vista previa | Apagada al inicio. Intervalos de 1.200, 2.000 y 3.500 ms de audio, con greedy y `best_of=1`. Una lectura PCM publica prefijos inmutables para el consumidor. Una tarea activa y como máximo un prefijo pendiente, reemplazable. Cada texto provisional sustituye al anterior. |
| Terminar y Cancelar | El cierre conserva la lectura positiva en curso. **Terminar** descarta el prefijo pendiente y pide el aborto cooperativo del activo. El hilo de revisión espera el retorno de JNI antes de usar el contexto para el audio completo. **Cancelar** descarta el resultado. El aborto del turno entero tiene su propio identificador y no usa la señal global de la revisión por frases. |
| Final | Haz 5 por defecto y haz 3 para comparar. Sólo su texto entra al intérprete. La vista previa es texto con etiqueta propia y nunca se aplica al formulario. |
| Silero | Evalúa bordes con el VAD publicado para esta versión. El perfil necesita una región de habla suficientemente clara y conserva muestras con probabilidad baja alrededor de los extremos, más 500 ms de margen. Las pausas internas quedan completas. Si no hay confianza para recortar, el motor conserva el resultado del recorte digital. Sólo los ceros digitales se tratan como ausencia de señal. |
| Pista rotativa | Unidades, monedas y expresiones de precio tienen espacio primero. Los nombres del catálogo rotan entre dictados. Se incluyen nombres completos y JNI limita la pista por el contexto real del modelo. Los alias sólo pueden entrar como nombres autorizados del catálogo. Compra no dispone de un campo separado de alias. |
| Vulkan | Requiere la librería compilada y activación explícita. Se registra sólo dentro de la operación experimental. El motor examina qué backend inicializó el contexto antes de etiquetar el resultado. Si falla la inicialización o una inferencia recuperable, continúa con CPU y publica una sola propuesta. El marcador persistente antes de entrar al controlador desactiva Vulkan en el próximo intento si el proceso se cerró durante la operación. Un cierre nativo puede interrumpir el dictado en curso. |

El intérprete conserva la transcripción del motor. Si una cláusula inicial contiene un precio claramente unitario y la sigue una compra con un solo producto exacto, puede asociarla cuando las unidades coinciden. Con varias líneas, importes contradictorios o una asociación dudosa pide revisión. Compra también interpreta «y cuarto» tras una cantidad entera y su unidad. Con decimales más ese complemento deja la cantidad por revisar. En el corpus anterior siguen pendientes los nombres de producto en las tres tomas `p03` y la cantidad en `p04_pablo`. Los campos entendidos se conservan.

## Resultados locales

En PC se usó un i7-13700HX y cinco dictados de voz sintética. `e02` sirvió para detectar que el texto con «un kilo y cuarto» estaba bien transcrito y se interpretaba de forma incompleta. Se retiró de la reserva al usarlo para corregir la regla. Los otros cuatro dictados conservaron sus 25 campos correctos en todas las condiciones. El mismo texto de `e02` produjo la cantidad correcta tras la corrección. La pista no incluía cantidades ni precios.

| Perfil en caliente, 5 dictados por condición | Inferencia p50 / p95 | Campos de reserva |
|---|---:|---:|
| CPU 4, haz 5, recorte digital | 3.341 / 3.679 ms | 25/25 |
| CPU 4, haz 5, PCM sin recorte | 3.372 / 3.579 ms | 25/25 |
| CPU 2, haz 5 | 5.576 / 6.796 ms | 25/25 |
| CPU 6, haz 5 | 2.366 / 2.603 ms | 25/25 |
| CPU 8, haz 5 | 2.081 / 2.347 ms | 25/25 |
| CPU 4, haz 3 | 3.118 / 3.459 ms | 25/25 |

La carga fría fue 366 ms en una toma de PC. La carga posterior fue 0 ms al reutilizar el contexto. En CPU 4 con haz 5, las medianas de audio original y procesado fueron 5.395 y 4.970 ms. La preparación tuvo p50/p95 de 35/84 µs y la interpretación 346/763 µs. El recorte no mostró una reducción uniforme de inferencia. Los resultados de seis y ocho hilos corresponden a esta CPU de PC.

El AVD x86_64 ofrecía cuatro procesadores. Las solicitudes de seis y ocho registraron cuatro efectivos. En la toma sintética de Compra de 6.310 ms, el recorte digital dejó 4.090 ms. Con CPU y haz 5, la carga fría fue 587 ms, y en los usos consecutivos se registraron 0 ms de carga. La vista previa de 1.200 ms entregó el primer texto en 3.711 y 4.424 ms. La espera cooperativa al cerrar fue de 6 y 858 ms en esas dos tomas. Al combinar previa, Silero y pista rotativa, la espera fue de 2.009 y 2.103 ms. La vista previa sigue apagada en el perfil de referencia.

Silero conservó todo el audio disponible tras el recorte digital en las tomas normales y atenuadas. La voz atenuada conservó todos los campos. Ante ruido sintético, Silero marcó la señal como incierta y la conservó. Whisper llegó a emitir texto sobre ruido. Con cero digital se omitió la inferencia.

La comparación acústica aislada de pistas en PC arrojó 25/25 campos y 4/4 dictados completos con la pista base. Con una rotación del catálogo sintético fueron 21/25 campos y 2/4 completos. La pista rotativa perdió el producto en `e01` y `e04`, y `e01` quedó además con moneda y precio por revisar. Se mantiene apagada por defecto. Las pruebas de Dart verifican la rotación y el presupuesto de caracteres. La pasada nativa comprueba la ejecución con el límite efectivo de tokens.

En el AVD con la APK ARM64 experimental se comprobó la carga de las bibliotecas y una inferencia CPU con el backend Vulkan compilado. Al solicitar Vulkan, el controlador emulado Goldfish GFXStream con llvmpipe no inicializó un contexto Vulkan utilizable. La ejecución informó `vulkan-init`, hizo exactamente una propuesta con CPU y persistió la desactivación. La prueba del marcador cubre también el próximo arranque tras una interrupción simulada. La aceleración con una GPU física sigue pendiente. Los tiempos de la traducción ARM64 del emulador se excluyen de la comparación de rendimiento.

En la integración de formulario con texto inyectado, el provisional mostró cuatro litros, el final propuso dos, se corrigió el precio a mano y se guardó una sola compra con un lote en SQLite tras confirmar. El primer cuadro editable llegó a los 270 ms en esa toma, incluidas 78 ms de interpretación. Es un indicador del formulario. La matriz acústica mide captura e inferencia aparte. En el motor se conservaron los parciales y segmentos de los recorridos de Aplicación y Planificación.

## Compilación y modelos

La compilación nativa de Android usa Release, base ARMv8-A, `GGML_NATIVE=OFF` y el grupo de hilos de ggml. Las extensiones x86 del emulador se mantienen separadas. La ruta común escribe directamente en el búfer acotado de captura y convierte una vez el intervalo seleccionado a flotantes. En el VAD experimental hay un análisis adicional y una copia si el resultado se recorta más. El modelo de transcripción sigue en memoria mientras el contexto esté en uso. La app libera los recursos al salir de la vista.

Preparar los modelos con `bash tool/voice_local/fetch_voice_models.sh both`. Para la APK de evaluación usar `AGRO_VOICE_VAD=1 bash tool/voice_local/fetch_voice_models.sh both`. Silero v6.2.0 pesa 885.098 bytes y tiene SHA-256 `2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987`. Se verifica al preparar la APK y al copiar el asset en el teléfono. La licencia MIT se incluye con los avisos de terceros. [Pesos fijados de Silero](https://huggingface.co/ggml-org/whisper-vad/blob/9ffd54a1e1ee413ddf265af9913beaf518d1639b/ggml-silero-v6.2.0.bin)

Para CPU ejecutar `bash tool/voice_local/build_whisper_libs.sh arm64-v8a`. Para la variante experimental, ejecutar el mismo comando con `AGRO_VOICE_VULKAN=1`, glslc, compilador de host y Vulkan-Headers y SPIRV-Headers disponibles. Si se necesitan rutas explícitas, el script admite `AGRO_VULKAN_HEADERS`, `AGRO_VULKAN_LIBRARY`, `AGRO_VULKAN_GLSLC`, `AGRO_SPIRV_HEADERS_DIR` y `AGRO_SPIRV_INCLUDE`. Se usaron NDK `28.2.13676358`, SPIRV-Headers de ese NDK y Vulkan-Headers `d55a082b9b4ae364e7faee0d2f44643c69f89bc4`. A partir de la revisión fijada, CMake prepara una copia de las tres llamadas de Vulkan 1.1 para resolverlas por el despachador de instancia. El binario ARM64 se enlazó con el mínimo Android API 24 de la app. [Configuración Vulkan de whisper.cpp](https://github.com/ggml-org/whisper.cpp/blob/52a939a2a762224e255d366c1182b2af4dd1a032/README.md#vulkan-gpu-support)

```powershell
flutter build apk --debug --split-per-abi --target-platform android-arm64 --android-project-arg=force-version-code-ignoring-abi=true --dart-define=AGRO_VOICE_DIAG=true --dart-define=AGRO_API_BASE_URL=https://agrosindicatobackend-web-production.up.railway.app
```

## Reproducción local

1. Generar la reserva en Windows con `powershell -NoProfile -File tool/voice_local/synth_reference_audio.ps1 C:/tmp/agro-reserva tool/voice_local/purchase_intensive_cases.tsv`. Compilar `tool/voice_local/purchase_audio_probe` con la revisión fijada como en el informe de referencia.
2. Ejecutar `python tool/voice_local/purchase_intensive_matrix.py <probe.exe> <small-q5_1.bin> <carpeta-WAV> <salida.json>`. Selecciona Helena de forma predeterminada y admite `--voice` para las demás voces. Cada condición en caliente usa la misma pista y el mismo contexto. Una lectura en frío se registra aparte. Ejecutar con `--catalog-only` y otro archivo de salida para comparar sólo la pista.
3. Para Android, colocar un WAV de Compra de 16 kHz mono PCM16 bajo `android/app/src/androidTest/assets/ref/whole_eval_*.wav`. Opcionalmente, colocar ahí controles `whole_vad_*.wav` y los WAV de Aplicación y Planificación. Ejecutar `PurchaseVoiceProfileTest`, `WholeTurnCaptureTest` y `LocalVoiceEngineReferenceTest#evaluatePurchaseProfiles` con AndroidJUnitRunner. El último admite `-e purchaseProfile vulkan` u otro perfil para acotar la prueba. Los tiempos están bajo `AgroVozEval`. El archivo `purchase-synthetic-eval.jsonl` contiene las transcripciones de los WAV de prueba y se puede extraer del directorio externo de la app en el AVD.
4. Pasar las rutas por `AGRO_PURCHASE_INTENSIVE_PC` y `AGRO_PURCHASE_INTENSIVE_ANDROID` y ejecutar `flutter test --reporter expanded tool/voice_local/score_purchase_intensive_test.dart`. La integración visual se verifica con `flutter test -d <AVD> --dart-define=AGRO_VOICE_DIAG=true integration_test/compra_voz_orden_device_test.dart`.

## Matriz física pendiente

| Comparación | Registrar |
|---|---|
| CPU 4, sin previa, haz 5 | Primer uso tras cerrar el proceso y cinco dictados consecutivos. Referencia de carga y tiempo hasta campos editables. |
| Sólo previa 1.200 y 2.000 ms | Primer texto, espera al interrumpir, final desde **Terminar**, una cancelación y un dictado inmediatamente posterior. |
| Sólo 2, 6 y 8 hilos si están disponibles | Hilos efectivos, p50 y p95 en repeticiones y precisión. Comparar en condiciones térmicas similares. |
| Sólo haz 3, sólo Silero, sólo pista rotativa | Dictados pareados, detalles de cantidad, unidad, moneda, precio y asociación, incluidos nombres parecidos, voces bajas, pausas y habla junto a los extremos. |
| Sólo Vulkan y combinación explícita | Backend efectivo, memoria, temperatura y tiempos con el dispositivo en frío y tras varios dictados. Anotar cada alternativa que caiga a CPU. |

Las métricas de la aplicación indican el identificador del turno, el perfil solicitado y el efectivo, carga, preparación, inferencia, espera de cancelación, interpretación y tiempo al primer cuadro editable. Los diagnósticos de recursos recogen PSS y estado térmico cuando Android los ofrece. Los registros generales contienen tiempos y códigos, sin PCM ni texto del dictado.
