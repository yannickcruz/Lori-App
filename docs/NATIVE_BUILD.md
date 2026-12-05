# Compilação Nativa e Backends (`llama.cpp` via `llamadart` para Android)

A Lori executa inferência real de modelos `.gguf` localmente em Isolate dedicado usando o pacote **`llamadart`** (`^0.21.0`), encapsulado em `lib/engine/llama_engine.dart`.

## Arquiteturas e Backends Nativos Empacotados

- **Produção (obrigatória)**: `arm64-v8a` (dispositivos Android físicos 64-bit, Android 8.0+ / API 26+).
- **Desenvolvimento / Emulador**: `x86_64`.

Os binários nativos da `llama.cpp` são vinculados automaticamente durante o build do Flutter através do sistema de **Dart Native Assets** (`hooks` / `code_assets`), sem necessidade de manter `CMakeLists.txt` manual no app. O bundle Android inclui ambos os backends:
- **CPU multi-variante:** `libggml-cpu-android_armv8.0_1.so` até `libggml-cpu-android_armv9.2_2.so` (`arm64-v8a`) e `libggml-cpu.so` (`x86_64`).
- **GPU Vulkan:** `libggml-vulkan.so` (`arm64-v8a` e `x86_64`).

## Parâmetros de Execução Utilizados

- **Modos configuráveis (`ComputeBackendMode`):**
  - `auto` (**Automático**): detecta GPU Vulkan física (filtrando renderizadores por software como `SwiftShader` / `Lavapipe`), usa `ComputeDevice.auto` + `GpuBackend.vulkan` se suportado e aplica fallback automático para CPU.
  - `cpu` (**Somente CPU**): força `ComputeDevice.cpu` + `GpuBackend.cpu` + `gpuLayers: 0`.
  - `vulkan` (**GPU Vulkan**): prioriza `ComputeDevice.gpu` + `GpuBackend.vulkan` com `gpuLayers` configurado e fallback seguro para CPU caso falhe.
- **Offload híbrido (`gpuLayers`):** `-1` (todas as camadas compatíveis via `ModelParams.maxGpuLayers`), `0` (CPU), ou `1..40` camadas parciais na GPU mantendo tokenização, sampling e camadas restantes na CPU.
- **Sentinel anti-crash-loop:** persistido em `app_settings` (`vulkan_load_sentinel`) durante cargas Vulkan para reverter automaticamente para CPU caso um driver Android cause encerramento nativo abrupto.
- **`numberOfThreads` / `numberOfThreadsBatch`:** `max(2, Platform.numberOfProcessors - 2)`.
- **`contextSize`:** `4096` (configurável em Configurações: `2048`, `4096`, `8192`).
- **`enableThinking`:** controlado por `GenerationParams.disableThinking` (com `ThinkTagFilter` como proteção adicional em streaming).

## Pré-requisitos do Ambiente Android

- Android SDK `compileSdk = 37`, `minSdk = 26`
- Gradle `9.5.0`, AGP `9.3.1`, Kotlin `2.4.20`
- Android NDK `28.2.13676358` instalado via Android Studio SDK Manager
