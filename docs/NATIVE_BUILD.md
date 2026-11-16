# Compilação Nativa (`llama.cpp` / FFI para Android)

A Lori executa inferência de modelos GGUF em um **Isolate dedicado** (`lib/engine/llama_engine.dart`) via `dart:ffi`.

## Arquiteturas Suportadas

- **Produção (obrigatória)**: `arm64-v8a` (dispositivos Android físicos 64-bit, Android 8.0+ / API 26+).
- **Desenvolvimento / Emulador**: `x86_64`.

## Parâmetros de Execução Recomendados

- `threads`: `max(2, Platform.numberOfProcessors - 2)`
- `n_gpu_layers`: `0` (CPU inference estável com instruções NEON / dotprod em ARM64)
- `context_length`: `4096` (configurável em Configurações)

## Como Compilar `libllama.so` com Android NDK

1. Clone o repositório `ggerganov/llama.cpp` em uma tag estável.
2. Execute o CMake apontando para o Android NDK instalado pelo Android SDK:
   ```bash
   cmake -B build-android-arm64 \
     -DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK/build/cmake/android.toolchain.cmake \
     -DANDROID_ABI=arm64-v8a \
     -DANDROID_PLATFORM=android-26 \
     -DBUILD_SHARED_LIBS=ON \
     -DLLAMA_BUILD_TESTS=OFF \
     -DLLAMA_BUILD_EXAMPLES=OFF
   cmake --build build-android-arm64 --config Release -j
   ```
3. Copie `libllama.so` gerado para:
   ```
   android/app/src/main/jniLibs/arm64-v8a/libllama.so
   ```
4. O `LlamaEngine` carrega automaticamente `DynamicLibrary.open('libllama.so')` dentro do Isolate. Quando executado em ambiente de teste/host sem a biblioteca `.so`, o Isolate opera com o motor determinístico local sem bloquear a UI.
