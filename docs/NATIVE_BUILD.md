# Compilação Nativa (`llama.cpp` via `llamadart` para Android)

A Lori executa inferência real de modelos `.gguf` localmente em Isolate dedicado usando o pacote **`llamadart`** (`^0.21.0`), encapsulado em `lib/engine/llama_engine.dart`.

## Arquiteturas Suportadas

- **Produção (obrigatória)**: `arm64-v8a` (dispositivos Android físicos 64-bit, Android 8.0+ / API 26+).
- **Desenvolvimento / Emulador**: `x86_64`.

Os binários nativos da `llama.cpp` são baixados/vinculados automaticamente durante o build do Flutter através do sistema de **Dart Native Assets** (`hooks` / `code_assets`), sem necessidade de manter `CMakeLists.txt` manual no app.

## Parâmetros de Execução Utilizados

- `device`: `ComputeDevice.cpu`
- `gpuLayers`: `0` (`n_gpu_layers = 0`, inferência CPU estável em emulador e aparelhos físicos)
- `numberOfThreads` / `numberOfThreadsBatch`: `max(2, Platform.numberOfProcessors - 2)`
- `contextSize`: `4096` (configurável em Configurações)
- `enableThinking`: controlado por `GenerationParams.disableThinking` (com `ThinkTagFilter` como proteção adicional em streaming)

## Pré-requisitos do Ambiente Android

- Android SDK `compileSdk = 37`, `minSdk = 26`
- Gradle `9.5.0`, AGP `9.3.1`, Kotlin `2.4.20`
- Android NDK `28.2.13676358` instalado via Android Studio SDK Manager
