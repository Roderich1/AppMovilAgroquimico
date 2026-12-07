# Componentes de voz local

| Componente | Fuente y versión | Licencia |
| --- | --- | --- |
| whisper.cpp y ggml | whisper.cpp 52a939a2a762224e255d366c1182b2af4dd1a032 y la copia de ggml incluida en ese commit | MIT |
| Whisper Small multilingüe q5_1 | Pesos de OpenAI convertidos a ggml y publicados en ggerganov/whisper.cpp en Hugging Face | MIT |
| Silero VAD v6.2.0 | Pesos de Silero convertidos a ggml y publicados en ggml-org/whisper-vad en Hugging Face | MIT |

fetch_voice_models.sh fija las fuentes y SHA-256 de los archivos. El manifiesto registra origen, tamaño y hash. La app verifica el tamaño y el SHA-256 al copiar los pesos a noBackupFilesDir/voice/.

build_whisper_libs.sh compila el puente JNI y las bibliotecas de whisper.cpp y ggml para arm64-v8a y x86_64. El directorio assets/licenses documenta los textos de licencia, sus hashes y los avisos de Vulkan y de las dependencias de compilaciones de prueba.
