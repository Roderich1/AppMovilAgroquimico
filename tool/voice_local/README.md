# Voz local de Agrocuentas

Compra, Aplicaciones y Planificación usan Whisper Small multilingüe q5_1 en español. El motor transcribe el turno completo al pulsar «Terminar» o al llegar a 30 segundos. La transcripción alimenta una propuesta editable. Cada operación se registra al confirmar su formulario.

El perfil habitual usa CPU, hasta ocho hilos, haz 5, pista de catálogo rotativa, Silero en los extremos y compresión de pausas. Cada formulario aporta vocabulario propio. Si falta el modelo o la biblioteca nativa, aparece «no disponible» y se puede seguir escribiendo.

## Compilar para Android

~~~bash
bash tool/voice_local/fetch_voice_models.sh
bash tool/voice_local/build_whisper_libs.sh
bash tool/voice_local/build_voice_apk.sh x64 <carpeta>
bash tool/voice_local/build_voice_apk.sh arm64 <carpeta>
~~~

El transcriptor y el detector se empaquetan con SHA-256 verificado. Para una compilación comparativa se puede omitir Silero con AGRO_VOICE_VAD=0. Configura AGRO_API_BASE_URL con el origen HTTPS del entorno si la instalación necesita activarse contra el Central. El reconocimiento de voz funciona localmente.

## Comprobar

- En el formulario selecciona «Completar por voz», pulsa «Hablar», dicta y pulsa «Terminar». Revisa la propuesta antes de confirmar. «Cancelar» descarta el turno.
- Para el emulador, activa Virtual microphone uses host audio input en los controles de micrófono.
- Genera WAV sintéticos con synth_reference_audio.ps1. Ejecuta run_reference_check.sh <carpeta-wav> <salida> en un emulador de evaluación. El script usa el paquete aislado .voz y LocalVoiceEngineReferenceTest.
- Los binarios C whisper_purchase_context_test.c y whisper_purchase_pauses_test.c admiten ejecución en el equipo de desarrollo. Compila y ejecuta cada uno con y sin AGRO_EVAL_SHORT_CONTEXT.
- Una compilación con AGRO_VOICE_DIAG=true muestra métricas y perfiles. La visualización de texto crudo requiere también AGRO_VOICE_RAW_QA=true y una instalación aislada.
