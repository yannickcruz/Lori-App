# AGENT_GUIDE — Aceleração Vulkan GPU, Seleção de Backend (CPU / GPU / Automático), Offload Híbrido e Benchmark Comparativo

> **Objetivo:** Especificar, com base na arquitetura real já implementada no aplicativo **Lori**, a introdução de aceleração por GPU via **Vulkan** para inferência local de modelos GGUF no Android, preservando integralmente a execução em **CPU** como alternativa e fallback seguro.
>
> Este guia transforma o referencial de ideias de aceleração Vulkan em um plano técnico realista e executável, contemplando:
> 1. **Análise da arquitetura atual e descoberta crítica sobre o binário nativo (`llamadart` `0.21.0`)**;
> 2. **Seleção de backend** (**Automático**, **Somente CPU**, **GPU Vulkan**) e **controle de offload híbrido de camadas (`gpuLayers`)**;
> 3. **Descoberta de dispositivos Vulkan, verificação de compatibilidade e proteção anti-crash com fallback automático para CPU**;
> 4. **Ferramenta de Benchmark comparativo (CPU vs. Vulkan)** medindo *Prompt Processing*, *Token Generation*, *Time to First Token*, *RAM*, *temperatura/estado térmico* e *estabilidade prolongada*.

---

## 1. Análise da Arquitetura Atual (Fatos Verificados no Código)

### 1.1. Descoberta Crítica sobre a Camada Nativa (`llama.cpp` + Vulkan)

Diferentemente de projetos que mantêm `llama.cpp` como submódulo Git compilado manualmente via `CMakeLists.txt` e Android NDK (`GGML_VULKAN=ON`), o **Lori** utiliza **`llamadart: ^0.21.0`** (`pubspec.yaml:37`, `pubspec.lock:471-478`) integrado via **Dart Native Assets** (`hook/build.dart`).

Inspeção direta do pacote `llamadart` `0.21.0` (`lib/src/hook/native_bundle_config.dart:309-320`) e do próprio APK release compilado (`build/app/outputs/flutter-apk/app-release.apk`) comprova que:

- O `resolveNativeBundleSpec` já configura `defaultBackends: ['cpu', 'vulkan']` para `android-arm64` e `android-x64`.
- **As bibliotecas nativas Vulkan da `llama.cpp` JÁ estão empacotadas no APK atual:**
  - `lib/arm64-v8a/libggml-vulkan.so` (`26.543.984` bytes ≈ 25,3 MB)
  - `lib/x86_64/libggml-vulkan.so` (`26.717.648` bytes ≈ 25,5 MB)
  - 7 variantes otimizadas de CPU ARM64 (`libggml-cpu-android_armv8.0_1.so` até `libggml-cpu-android_armv9.2_2.so`), além de `libllama.so`, `libggml.so`, `libggml-base.so` e `libllamadart.so`.
- A inferência já roda em um **worker isolate nativo dedicado** fora da UI thread do Flutter (não trava animações nem entrada de texto).

> **Conclusão arquitetural:** **NÃO** devemos criar `CMakeLists.txt` manual, compilar uma segunda cópia de `llama.cpp` ou adicionar uma camada FFI paralela. Fazer isso duplicaria bibliotecas nativas, aumentaria o APK em dezenas de megabytes e quebraria a manutenção. Todo o suporte Vulkan, offload híbrido, enumeração de GPU e contadores nativos de performance **já existem na camada nativa atual (`llamadart` `0.21.0`)** e estão simplesmente desativados no wrapper `LlamaEngine` do app.
>
> *(Nota opcional de otimização futura fora do escopo imediato: o APK atual também empacota `libLiteRtLm.so` (~32 MB em ARM64 e ~37 MB em x86_64) porque `defaultNativeRuntimes` do `llamadart` inclui `litert_lm`. Caso se deseje reduzir o APK no futuro, basta configurar `hooks.user_defines.llamadart.llamadart_native_runtimes: [llama_cpp]` mantendo `cpu` e `vulkan`.)*

---

### 1.2. Por que o App Hoje Roda 100% em CPU

1. **Wrapper do motor (`lib/engine/llama_engine.dart:67-76`):**
   - Fixa `gpuLayers: 0` e `device: llamadart.ComputeDevice.cpu` dentro de `LlamaEngine.load(...)`.
   - Calcula `numberOfThreads` e `numberOfThreadsBatch` como `max(2, Platform.numberOfProcessors - 2)` (`recommendedThreads()`).
2. **Contrato de inferência (`lib/engine/llm_engine.dart:3-21`):**
   - `load(String modelPath, {required int contextLength, int? threads})` não aceita configuração de backend nem de camadas GPU, e a interface não expõe diagnóstico de GPU nem contadores de performance (`promptEvalMs`, `evalMs`, `ttftMs`).
3. **Injeção e ciclo de vida (`lib/core/di/app_providers.dart:81-85`, `lib/domain/chat_service.dart:42-82`):**
   - `llmEngineProvider` instancia `LlamaEngine()`.
   - `ChatService.ensureActiveModelLoaded()` verifica apenas `engine.isLoaded && engine.loadedModelPath == installed.path` — portanto, mesmo que o usuário troque o backend ou `gpuLayers` nas Configurações, o modelo **não seria recarregado** sem rastrear a assinatura da configuração ativa.
4. **Configurações (`lib/features/settings/settings_screen.dart`):**
   - Persiste em `app_settings` (Drift/SQLite) apenas `temperature`, `context_length`, `max_new_tokens`, `custom_persona` e `hf_token` (Keystore). Não possui controles de aceleração nem atalho para benchmark.
5. **Camada Android nativa (`android/app/src/main/kotlin/br/dev/lori/lori/MainActivity.kt`):**
   - Atualmente possui apenas `class MainActivity : FlutterActivity()` (5 linhas), sem `MethodChannel` para leitura de RAM do processo (`PSS`), temperatura da bateria/status térmico Android ou nível de hardware Vulkan do SO.

---

### 1.3. APIs Já Disponíveis no `llamadart` `0.21.0` (Verificadas no Pacote)

| Capacidade | API no `llamadart` `0.21.0` | Observação crítica para Android |
|---|---|---|
| Seleção de dispositivo | `ComputeDevice.auto`, `ComputeDevice.cpu`, `ComputeDevice.gpu` | **Atenção:** `ComputeDevice.auto` sozinho escolhe **CPU no Android** (`compute_device.dart:15`). Para tentar Vulkan em modo automático no Lori, é necessário passar `preferredBackend: GpuBackend.vulkan` com `gpuLayers > 0` (ou lógica própria de decisão) e fallback para CPU. |
| Seleção de backend GPU | `GpuBackend.auto`, `GpuBackend.cpu`, `GpuBackend.vulkan` | `ComputeDevice.gpu` exige Vulkan e lança `LlamaUnsupportedException` se indisponível ou bloqueado; `ComputeDevice.auto` + `preferredBackend: GpuBackend.vulkan` faz fallback para CPU quando bloqueado. |
| Offload híbrido | `ModelParams.gpuLayers` (`0`, `1..N`, `-1` ou `ModelParams.maxGpuLayers = 999`) | `0` = 100% CPU; `1..N` = híbrido CPU + GPU; `999`/`-1` = todas as camadas elegíveis na GPU. |
| Descoberta segura de GPU | `engine.listGpuDevices(probeBackends: [GpuBackend.vulkan])` | Retorna `List<GpuDeviceInfo>` (`name`, `description`, `type`, `memoryFreeBytes`, `memoryTotalBytes`) com carregamento protegido do módulo Vulkan. |
| Diagnóstico ativo | `getBackendName()`, `getAvailableBackends()`, `isGpuSupported()`, `getResolvedGpuLayers()`, `getVramInfo()`, `getModelFileType()` | Permite exibir exatamente quantas camadas foram efetivamente descarregadas na GPU e qual backend está ativo. |
| Métricas reais para Benchmark | `engine.getPerformanceContext()` → `BackendPerfContextData` | Expõe `loadMs`, `promptEvalMs`, `promptEvalTokens`, `evalMs`, `evalTokens`, `decodeMs`, `sampleMs`, `reusedGraphs`. |
| Ajuste automático de VRAM | `ModelParams.gpuMemoryFit` | **NÃO usar como garantia no Android:** `model_params.dart:569` documenta que Android tem memória compartilhada CPU/GPU e `gpuMemoryFit` é ignorado (`skipped`). A proteção de memória deve ser feita na camada do Lori. |

---

## 2. Arquivos que Precisarão Ser Criados ou Modificados

### Novos arquivos
| Arquivo | Responsabilidade |
|---|---|
| `lib/engine/compute_config.dart` | Enums e modelos imutáveis: `ComputeBackendMode` (`auto`, `cpu`, `vulkan`), `InferenceComputeConfig`, `GpuDeviceSnapshot`, `ComputeProbeResult`, `InferenceLoadResult`, `InferencePerfMetrics`. |
| `lib/data/telemetry/device_telemetry_service.dart` | Interface `DeviceTelemetryService` + implementação `AndroidDeviceTelemetryService` via `MethodChannel('br.dev.lori.lori/telemetry')` (RAM PSS do processo, RAM livre do sistema, temperatura em °C, `thermalStatus`, versão/nível Vulkan Android e nome do SoC) com fallback seguro fora do Android. |
| `lib/domain/benchmark_service.dart` | Orquestrador determinístico de benchmark comparativo (`CPU` vs. `Vulkan` e teste opcional de estabilidade prolongada), usando o mesmo modelo GGUF, prompt fixo, `seed` fixa e coleta de `BackendPerfContextData` + telemetria. |
| `lib/features/benchmark/benchmark_screen.dart` | Tela dedicada (`/benchmark`) para executar, acompanhar em tempo real, comparar métricas lado a lado e aplicar em 1 toque o modo vencedor nas Configurações. |
| `test/compute_and_vulkan_fallback_test.dart` | Testes unitários de seleção de modo (`auto`/`cpu`/`vulkan`), filtro de software Vulkan (`SwiftShader`/`llvmpipe`), fallback para CPU, sentinel anti-crash-loop e `BenchmarkService`. |
| `test/benchmark_and_settings_test.dart` | Testes de widget para a nova seção de Aceleração em `SettingsScreen` e fluxo completo de `BenchmarkScreen`. |

### Arquivos modificados
| Arquivo | Modificações previstas |
|---|---|
| `android/app/src/main/kotlin/br/dev/lori/lori/MainActivity.kt` | Registrar `MethodChannel('br.dev.lori.lori/telemetry')` para ler RAM (`ActivityManager` / `Debug.getMemoryInfo`), temperatura da bateria (`ACTION_BATTERY_CHANGED`), status térmico (`PowerManager.currentThermalStatus`, API 29+), `FEATURE_VULKAN_HARDWARE_LEVEL`/`VERSION` e `Build.SOC_MODEL`/`Build.HARDWARE`. |
| `lib/engine/llm_engine.dart` | Estender `LlmEngine` mantendo compatibilidade retroativa: aceitar `InferenceComputeConfig? computeConfig` em `load(...)`, adicionar `probeComputeDevices()`, `lastLoadResult`, `lastPerfMetrics` e `loadedConfigSignature`. |
| `lib/engine/llama_engine.dart` | Implementar descoberta Vulkan (filtrando `SwiftShader`/`Lavapipe`), seleção de `ComputeDevice`/`GpuBackend`/`gpuLayers`, fallback automático para CPU em erro Vulkan, e captura de `BackendPerfContextData` + TTFT em cada geração. |
| `lib/engine/fake_engine.dart` | Implementar os novos métodos opcionais de `LlmEngine` para suportar testes unitários e de widget (incluindo simulação de sucesso Vulkan, indisponibilidade e fallback). |
| `lib/core/di/app_providers.dart` | Registrar `deviceTelemetryServiceProvider` e `benchmarkServiceProvider`. |
| `lib/domain/chat_service.dart` | Ler `compute_backend_mode` e `gpu_layers` de `app_settings`, aplicar **sentinel anti-crash-loop** antes/depois do load Vulkan, recarregar o modelo se a configuração de compute mudou e expor aviso amigável caso ocorra fallback para CPU. |
| `lib/features/settings/settings_screen.dart` | Adicionar seção **ACELERAÇÃO DE HARDWARE (CPU / GPU VULKAN)** (diagnóstico da GPU, seletor Automático / CPU / Vulkan, controle de `gpuLayers` híbrido e botão **Benchmark CPU vs. Vulkan**). |
| `lib/features/home/home_screen.dart` e `lib/features/shared_widgets/model_summary_card.dart` | Exibir badge discreto indicando o modo/backend configurado ou ativo (ex.: `CPU`, `Vulkan • 24/28 camadas`, `Auto → CPU`) sem alterar a hierarquia visual. |
| `lib/features/chat/chat_screen.dart` | Mostrar sutilmente o backend ativo no subtítulo/status ou banner informativo caso tenha ocorrido fallback automático de Vulkan para CPU. |
| `lib/main.dart` | Registrar rota `/benchmark` no `GoRouter`. |
| `docs/NATIVE_BUILD.md` e `docs/DECISIONS.md` | Documentar a arquitetura Vulkan via `llamadart`, o sentinel anti-crash, a heurística do modo Automático e os achados sobre memória unificada no Android. |

---

## 3. Riscos de Compatibilidade, Quantizações e Otimização Mobile

### 3.1. Fragmentação de GPUs e Drivers Android (Snapdragon vs. Exynos vs. MediaTek)

| Família de SoC / GPU | Comportamento típico com `ggml-vulkan` | Mitigação obrigatória no Lori |
|---|---|---|
| **Qualcomm Snapdragon (Adreno 6xx / 7xx)** | Drivers Vulkan 1.1/1.3 amplamente presentes, mas versões específicas têm bugs sérios de compilador SPIR-V. O próprio `llamadart` (`model_params.dart:165-167`) já bloqueia o driver **Adreno 750 `2150604839`**. Primeiro carregamento pode demorar segundos extras compilando pipelines Vulkan. | Manter fallback automático para CPU + **sentinel persistido em SQLite** (se o driver causar SIGSEGV/abort nativo que encerre o processo, a próxima abertura reverte automaticamente para CPU). |
| **Samsung Exynos (Xclipse RDNA — Exynos 2200/2400)** | Suporte Vulkan 1.3 moderno e boa largura de banda, porém sujeito a aquecimento rápido e *thermal throttling* sob geração contínua. | Monitorar temperatura e `PowerManager.currentThermalStatus` no benchmark prolongado; permitir modo híbrido (`gpuLayers` parcial) para equilibrar calor e velocidade. |
| **ARM Mali (Exynos mais antigos / MediaTek Dimensity)** | Muitos drivers Mali têm overhead alto de submissão Vulkan em *decode* token-a-token (onde 1 token por passo é *memory-bandwidth bound*), podendo tornar **Vulkan mais lento que CPU ARMv8.2+/ARMv9** em modelos pequenos (`0.6B–2B`), embora acelere *prompt processing*. | **Nunca assumir que Vulkan é mais rápido.** O Benchmark mede *prompt* e *generation* separadamente e só recomenda Vulkan quando houver ganho líquido real sem degradação térmica/instabilidade. |
| **Emuladores (`x86_64`) / Renderizadores Software** | Emuladores expõem Vulkan via `SwiftShader` ou `llvmpipe`/`Lavapipe`, rodando em software com desempenho catastrófico. | Filtrar qualquer `GpuDeviceInfo` cujo `name`/`description` contenha `swiftshader`, `llvmpipe`, `lavapipe` ou `software`: **nunca elegível no modo Automático** e exibir aviso explícito se o usuário tentar forçar GPU. |

### 3.2. Memória Unificada (RAM Compartilhada CPU + GPU) e Risco de OOM / LMK

- No Android, CPU e GPU compartilham a mesma RAM física. Além disso, `ModelParams.gpuMemoryFit` **é ignorado no Android** pelo `llamadart`.
- Carregar um modelo de `2B` em `Q8_0` (~2,2 GB) com `contextSize = 8192` + buffers Vulkan pode acionar o **Android Low Memory Killer (LMK)** e matar o processo silenciosamente.
- **Mitigação:**
  - Em dispositivos com `totalRamMb <= 4200`, limitar `gpuLayers` padrão no modo **Automático** (ou preferir **CPU** para modelos grandes/alta precisão), reservando margem de segurança de RAM.
  - Exibir aviso claro nas Configurações quando o usuário selecionar `gpuLayers = Todas` em aparelhos com pouca RAM livre.

### 3.3. Suporte a Quantizações GGUF (8 a 2 bits) e Operações que Permanecem na CPU

O catálogo V3 do Lori (`assets/catalog.json`) possui **108 quantizações reais entre 8 e 2 bits**:

- **Alta maturidade em `ggml-vulkan`:** `Q4_K_M` (padrão do app), `Q4_K_S`, `Q4_0`, `Q5_K_M`, `Q5_K_S`, `Q6_K`, `Q8_0` — possuem kernels Vulkan consolidados para multiplicação matriz-vetor e matriz-matriz.
- **Cuidados com quantizações avançadas (`IQ2_*`, `IQ3_*`, `IQ4_*`, `UD-IQ2_XXS`, `UD-Q2_K_XL`):** formatos de *importance-matrix quantization* (especialmente 2 e 3 bits) frequentemente exigem tabelas de lookup ou desquantização menos eficientes em GPUs móveis, ou caem para execução na CPU com transferências adicionais.
  - No **Modo Automático**, priorizar Vulkan apenas quando a quantização for compatível/eficiente (ex.: `Q4_K_M`, `Q4_0`, `Q5_K_*`, `Q6_K`, `Q8_0`), ou sugerir rodar o **Benchmark** para validar a quantização escolhida.
- **Operações que permanecem na CPU mesmo com GPU ativada (`gpuLayers = 999`):**
  1. **Tokenização e detokenização** (`llama_tokenize` / `llama_detokenize`);
  2. **Amostragem de tokens (*sampling*)** (`temperature`, `topP`, `repeatPenalty`);
  3. **Filtro de raciocínio e roteamento de ferramentas do app** (`ThinkTagFilter`, `ActionRouter`, `ChatService`);
  4. **Operadores sem suporte no driver/kernel Vulkan** ou camadas acima do limite `gpuLayers` no **modo híbrido CPU + GPU** (por exemplo, `16` camadas na GPU e o restante + camada de embedding/saída na CPU, sincronizadas pelo `ggml-backend` scheduler da `llama.cpp`).

### 3.4. Risco de Crash Nativo (SIGSEGV / Driver Hang)

Um erro em driver Vulkan Android muitas vezes **não lança exceção Dart** — ele derruba o processo inteiro (`SIGSEGV` / `SIGABRT`).

- **Mitigação obrigatória (Circuit-Breaker / Sentinel):**
  - Antes de inicializar um load Vulkan, gravar em `app_settings`:
    - `vulkan_load_sentinel = '<device_fingerprint>|<model_id>|<timestamp>'`
  - Assim que `setModel` + primeiro ciclo saudável completar, limpar `vulkan_load_sentinel = ''`.
  - Se o app iniciar e detectar `vulkan_load_sentinel` ainda preenchido, registrar `vulkan_crash_detected = true` para aquele dispositivo, **reverter automaticamente para `ComputeBackendMode.cpu`** e exibir um aviso claro ao usuário (permitindo que ele reative manualmente se desejar testar após atualização do sistema).

---

## 4. Regras de Operação para o Agente Executor

1. **Commits incrementais obrigatórios:** 1 commit atômico por etapa (Etapas 1 a 6), executando `dart analyze` e `flutter test` antes de cada commit.
2. **Convenções obrigatórias do projeto:**
   - Importar sempre `package:material_ui/material_ui.dart` e `package:cupertino_ui/cupertino_ui.dart` (nunca `package:flutter/material.dart`);
   - Usar exclusivamente tokens centralizados de `LoriTokens` (`lib/core/theme/app_tokens.dart`) e `LoriTypography` (`lib/core/theme/app_typography.dart`);
   - UI, logs voltados ao usuário e documentação em **português do Brasil (pt-BR)**; identificadores de código e mensagens de commit em **inglês**.
3. **Zero dependências externas desnecessárias:**
   - Reaproveitar `llamadart: ^0.21.0` já instalado e `MethodChannel` nativo em `MainActivity.kt` (não adicionar pacotes novos ao `pubspec.yaml`).
4. **Preservação integral das funcionalidades existentes:**
   - Não alterar o fluxo de download FIFO, pasta pública `Lori/models`, catálogo 2–8 bits, chat reverso, tarefas, agenda, alarmes ou timers.

---

## 5. Plano de Implementação em Etapas

### Etapa 1 — Modelos de Configuração de Inferência e Persistência (`app_settings`)

**Arquivos:**
- `lib/engine/compute_config.dart` (novo)
- `test/compute_and_vulkan_fallback_test.dart` (novo — testes iniciais de serialização/regras)

**Ações:**
1. Criar `enum ComputeBackendMode`:
   - `auto` (`'auto'`, rótulo UI `'Automático'`)
   - `cpu` (`'cpu'`, rótulo UI `'Somente CPU'`)
   - `vulkan` (`'vulkan'`, rótulo UI `'GPU Vulkan'`)
2. Criar `class InferenceComputeConfig`:
   - `ComputeBackendMode mode` (padrão `ComputeBackendMode.auto`)
   - `int gpuLayers` (`-1` = automático/todas as camadas elegíveis; `0` = nenhuma camada na GPU; `1..99` = número exato de camadas em modo híbrido CPU + GPU)
   - `int? threads` (`null` = `LlamaEngine.recommendedThreads()`)
   - `String get signature` (ex.: `'${mode.storageKey}:$gpuLayers:${threads ?? 0}'`) para detectar mudanças que exigem recarregar o modelo na memória.
3. Criar modelos diagnósticos imutáveis:
   - `GpuDeviceSnapshot` (`name`, `description`, `backendName`, `isSoftwareRenderer`, `memoryFreeBytes`, `memoryTotalBytes`)
   - `ComputeProbeResult` (`vulkanAvailable`, `devices`, `availableBackendsSummary`, `unavailabilityReasonPt`)
   - `InferenceLoadResult` (`requestedMode`, `effectiveBackend`, `resolvedGpuLayers`, `fallbackTriggered`, `fallbackReasonPt`, `loadMs`, `gpuDeviceName`)
   - `InferencePerfMetrics` (`loadMs`, `ttftMs`, `promptTokens`, `promptEvalMs`, `evalTokens`, `evalMs`, `backendName`, `resolvedGpuLayers`, getters `promptTokensPerSec` e `evalTokensPerSec`).
4. Definir chaves estáveis para `app_settings` (sem precisar alterar schema SQLite!):
   - `'compute_backend_mode'` (`'auto' | 'cpu' | 'vulkan'`, default `'auto'`)
   - `'compute_gpu_layers'` (`'-1'` = automático/todas, `'0'`, `'8'`, `'16'`, etc.)
   - `'vulkan_load_sentinel'` (string vazia quando limpo)
   - `'vulkan_blocked_reason'` (preenchido se o sentinel detectar crash nativo anterior).

---

### Etapa 2 — Telemetria Nativa Android (`MainActivity.kt` + `DeviceTelemetryService`)

**Arquivos:**
- `android/app/src/main/kotlin/br/dev/lori/lori/MainActivity.kt`
- `lib/data/telemetry/device_telemetry_service.dart` (novo)
- `lib/core/di/app_providers.dart`

**Ações:**
1. Implementar `MethodChannel("br.dev.lori.lori/telemetry")` em `MainActivity.kt` com o método `getTelemetrySnapshot` retornando `Map<String, Any?>`:
   - `processPssKb`: via `Debug.MemoryInfo()` + `Debug.getMemoryInfo(memInfo)` → `memInfo.totalPss`
   - `systemAvailRamMb` / `systemTotalRamMb`: via `ActivityManager.getMemoryInfo`
   - `batteryTempCelsius`: via `registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))` → `EXTRA_TEMPERATURE / 10.0` (sem exigir nenhuma permissão no `AndroidManifest.xml`!)
   - `thermalStatusCode` e `thermalStatusLabel`: via `PowerManager.currentThermalStatus` quando `Build.VERSION.SDK_INT >= 29` (`NONE`, `LIGHT`, `MODERATE`, `SEVERE`, `CRITICAL`, `EMERGENCY`, `SHUTDOWN`)
   - `hasVulkanHardware`: `packageManager.hasSystemFeature(PackageManager.FEATURE_VULKAN_HARDWARE_LEVEL)`
   - `vulkanVersion`: `packageManager.systemAvailableFeatures` (versão do `FEATURE_VULKAN_HARDWARE_VERSION`, formatada como `major.minor.patch`)
   - `socModel`: `Build.SOC_MODEL` (API 31+) ou `Build.HARDWARE` / `Build.BOARD`.
2. Criar `DeviceTelemetryService` abstrato em Dart + `AndroidDeviceTelemetryService` (com fallback seguro retornando leitura de `/proc/meminfo` e campos nulos fora do Android) e registrar `deviceTelemetryServiceProvider` em `lib/core/di/app_providers.dart`.

---

### Etapa 3 — Evolução do Motor (`LlmEngine` / `LlamaEngine`): Descoberta Vulkan, Offload Híbrido, Fallback e Métricas

**Arquivos:**
- `lib/engine/llm_engine.dart`
- `lib/engine/llama_engine.dart`
- `lib/engine/fake_engine.dart`
- `test/compute_and_vulkan_fallback_test.dart`

**Ações:**
1. Estender `LlmEngine` com compatibilidade retroativa:
   - `Future<void> load(String modelPath, {required int contextLength, int? threads, InferenceComputeConfig? computeConfig})`
   - `Future<ComputeProbeResult> probeComputeDevices()`
   - `InferenceLoadResult? get lastLoadResult`
   - `InferencePerfMetrics? get lastPerfMetrics`
   - `String? get loadedConfigSignature`
2. Implementar `probeComputeDevices()` em `LlamaEngine`:
   - Chama `_ensureEngine().listGpuDevices(probeBackends: const [llamadart.GpuBackend.vulkan])` dentro de `try/catch`;
   - Classifica renderizadores por software (`swiftshader`, `llvmpipe`, `lavapipe`, `software`) marcando `isSoftwareRenderer = true`;
   - Considera `vulkanAvailable = true` somente se houver ao menos 1 dispositivo `GpuBackend.vulkan` com `!isSoftwareRenderer`.
3. Implementar resolução de backend e fallback em `LlamaEngine.load(...)`:
   - Calcular `effectiveConfig = computeConfig ?? const InferenceComputeConfig()`.
   - Se já estiver carregado com mesmo `modelPath`, mesmo `contextLength` e mesmo `effectiveConfig.signature`, retornar sem recarregar.
   - **Caso `ComputeBackendMode.cpu` (ou `effectiveConfig.gpuLayers == 0`):**
     - Carregar com `device: ComputeDevice.cpu, gpuLayers: 0`.
   - **Caso `ComputeBackendMode.vulkan`:**
     - Calcular `requestedLayers = effectiveConfig.gpuLayers < 0 ? llamadart.ModelParams.maxGpuLayers : effectiveConfig.gpuLayers`.
     - Tentar `setModel` com `device: ComputeDevice.gpu, preferredBackend: GpuBackend.vulkan, gpuLayers: requestedLayers`.
     - Em caso de qualquer erro (`LlamaUnsupportedException`, `LlamaModelException`, erro de alocação/driver), registrar log estruturado em `AppLogger.warning`, descarregar parcialmente se necessário e **executar fallback automático para CPU** (`device: ComputeDevice.cpu, gpuLayers: 0`), preenchendo `lastLoadResult` com `fallbackTriggered: true` e `fallbackReasonPt` explicativo.
   - **Caso `ComputeBackendMode.auto`:**
     - Executar `probeComputeDevices()`;
     - Se `!probe.vulkanAvailable`, carregar diretamente em CPU (`effectiveBackend: 'CPU'`, sem erro);
     - Se `probe.vulkanAvailable`, tentar carregar com `device: ComputeDevice.auto, preferredBackend: GpuBackend.vulkan, gpuLayers: resolvedAutoLayers` (onde `resolvedAutoLayers` usa `effectiveConfig.gpuLayers` se explícito ou `ModelParams.maxGpuLayers` quando há RAM suficiente);
     - Se o carregamento Vulkan falhar, aplicar fallback limpo para CPU com `fallbackTriggered: true`.
   - Após o load bem-sucedido, consultar `getBackendName()` e `getResolvedGpuLayers()` para registrar no `InferenceLoadResult` exatamente qual backend e quantas camadas estão na GPU.
4. Capturar métricas reais ao fim de `generate(...)`:
   - Medir `ttftMs` no primeiro delta não-vazio recebido (`sw.elapsedMilliseconds`);
   - Ao finalizar o stream, chamar `await engine.getPerformanceContext()` para preencher `InferencePerfMetrics` com `loadMs`, `promptEvalMs`, `promptEvalTokens`, `evalMs`, `evalTokens`, `backendName` e `resolvedGpuLayers`.

---

### Etapa 4 — Integração no `ChatService`, `SettingsScreen`, `HomeScreen` e `ChatScreen`

**Arquivos:**
- `lib/domain/chat_service.dart`
- `lib/features/settings/settings_screen.dart`
- `lib/features/home/home_screen.dart`
- `lib/features/shared_widgets/model_summary_card.dart`
- `lib/features/chat/chat_screen.dart`

**Ações:**
1. **Carregamento com Sentinel Anti-Crash no `ChatService.ensureActiveModelLoaded()`:**
   - Ler `compute_backend_mode`, `compute_gpu_layers` e `vulkan_load_sentinel` de `app_settings`;
   - Se `vulkan_load_sentinel` estiver preenchido de uma execução anterior interrompida abruptamente, reverter o modo salvo para `'cpu'`, registrar `vulkan_blocked_reason` e limpar o sentinel;
   - Antes de carregar em modo `vulkan`/`auto`, gravar `vulkan_load_sentinel`; após concluir o `load(...)`, limpar `vulkan_load_sentinel = ''`;
   - Passar `computeConfig` para `engine.load(...)`, recarregando automaticamente o modelo caso a configuração tenha mudado desde o último load.
2. **Nova seção em `SettingsScreen` (`ACELERAÇÃO DE HARDWARE (CPU / GPU VULKAN)`):**
   - **Card de Diagnóstico:** exibe GPU Vulkan detectada (ex.: `Adreno (TM) 740` / `Xclipse 940`), versão Vulkan Android e SoC, ou indica *"Vulkan acelerado indisponível neste aparelho — usando CPU"*. Se o sentinel bloqueou Vulkan após crash anterior, mostrar aviso e botão *"Tentar reativar Vulkan"*.
   - **Seletor de Backend:** 3 opções claras (`Automático`, `Somente CPU`, `GPU Vulkan`), com descrição curta do comportamento de cada modo e nota honesta de que Vulkan pode não ser mais rápido que CPU em todos os chips.
   - **Controle de Offload Híbrido (`Camadas na GPU`):** visível quando o modo não for `Somente CPU`, oferecendo:
     - Modo **Automático (todas as camadas compatíveis)** (`-1`)
     - Controle manual híbrido (`0` a `40` camadas via slider/chips rápidos: `8`, `16`, `24`, `32`, `Todas`), explicando que camadas excedentes, tokenização e sampling continuam rodando na CPU.
   - **Botão `Executar Benchmark (CPU vs. Vulkan)`:** abre `/benchmark`.
   - Ao salvar configurações (`_saveSettings()`), se backend/camadas mudarem e houver modelo carregado, chamar `engine.unload()` para garantir aplicação imediata na próxima mensagem.
3. **Indicador discreto na `HomeScreen` e `ChatScreen`:**
   - Exibir chip/subtítulo compacto com o backend ativo (ex.: `CPU`, `Vulkan • 28 camadas`, ou aviso discreto em caso de fallback para CPU).

---

### Etapa 5 — Ferramenta de Benchmark Comparativo (`BenchmarkService` + `BenchmarkScreen`)

**Arquivos:**
- `lib/domain/benchmark_service.dart` (novo)
- `lib/features/benchmark/benchmark_screen.dart` (novo)
- `lib/core/di/app_providers.dart`
- `lib/main.dart`

**Ações:**
1. Implementar `BenchmarkService`:
   - Usa o **modelo GGUF ativo instalado** (ou permite escolher dentre os modelos já instalados em disco) com o **mesmo `contextSize`**, **mesma `seed` fixa (`42`)**, **`temperature = 0.0`** (para consistência) e **mesmo prompt padronizado** (~200 tokens em pt-BR para exercitar *prompt processing* de verdade) gerando `128` tokens (`maxNewTokens: 128`, `disableThinking: true`).
   - Executa em sequência limpa (descarregando o modelo entre rodadas para medição justa de RAM e `loadMs`):
     1. **Rodada CPU (`ComputeBackendMode.cpu`, `gpuLayers: 0`)**
     2. **Rodada Vulkan (`ComputeBackendMode.vulkan`, `gpuLayers` escolhido pelo usuário ou `Todas`)** — se Vulkan falhar ou não for suportado, registra resultado explícito de indisponibilidade/fallback sem quebrar o benchmark.
   - **Modo opcional "Estabilidade Prolongada" (3 a 5 iterações consecutivas):** mede deriva de `tokens/s` entre a 1ª e a última iteração, temperatura inicial vs. pico/final (`°C`), mudança de `thermalStatus` e eventual queda por throttling.
   - Coleta por rodada:
     - `promptTokensPerSec` (Prompt Processing, `t/s`)
     - `evalTokensPerSec` (Token Generation, `t/s`)
     - `ttftMs` (Time to First Token, `ms`)
     - `loadMs` (Tempo de carregamento, `ms`)
     - `peakProcessRamMb` (PSS do processo) e `systemFreeRamMb`
     - `startTempC` / `endTempC` e `thermalStatus` (quando disponíveis)
     - `resolvedGpuLayers` e `effectiveBackend`.
   - Gera **veredito objetivo** comparando velocidade de geração, prompt processing, TTFT e estabilidade térmica, recomendando `GPU Vulkan`, `Híbrido` ou `Somente CPU` com base nos números reais medidos no aparelho.
2. Implementar `BenchmarkScreen` (`/benchmark`):
   - Exibe modelo selecionado, quantização (`Q4_K_M`, `Q8_0`, etc.), controles de `gpuLayers` de teste e switch *"Teste prolongado (estabilidade e temperatura)"*.
   - Barra de progresso por etapa (`Carregando CPU…` → `Gerando em CPU…` → `Carregando Vulkan…` → `Gerando em Vulkan…`) + botão **Cancelar**.
   - Tabela/cards comparativos lado a lado (CPU vs. Vulkan) destacando o vencedor em cada métrica (`Prompt t/s`, `Geração t/s`, `TTFT`, `RAM`, `Temperatura`).
   - Botão de ação rápida: **"Aplicar modo recomendado nas Configurações"**.

---

### Etapa 6 — Testes Automatizados, Documentação e Verificação

**Arquivos:**
- `test/compute_and_vulkan_fallback_test.dart`
- `test/benchmark_and_settings_test.dart`
- `docs/NATIVE_BUILD.md`
- `docs/DECISIONS.md`

**Ações:**
1. Cobrir em testes unitários:
   - Seleção correta de parâmetros em `auto`, `cpu` e `vulkan` (incluindo `gpuLayers` parcial/híbrido);
   - Rejeição de renderizadores Vulkan por software (`SwiftShader` / `llvmpipe`) no modo `auto`;
   - Fallback automático para CPU quando `setModel` em Vulkan falha com `LlamaUnsupportedException` ou erro de alocação;
   - Sentinel anti-crash-loop revertendo automaticamente para `cpu` na inicialização seguinte;
   - Cálculo preciso de `promptTokensPerSec`, `evalTokensPerSec` e comparação CPU vs. Vulkan em `BenchmarkService`.
2. Cobrir em testes de widget:
   - `SettingsScreen` renderizando diagnóstico Vulkan, alternando entre `Automático` / `Somente CPU` / `GPU Vulkan`, ajustando `gpuLayers` e persistindo no `AppDatabase`;
   - `BenchmarkScreen` executando benchmark simulado via `FakeEngine` + `FakeDeviceTelemetryService`, exibindo tabela comparativa e aplicando o modo vencedor.
3. Atualizar `docs/NATIVE_BUILD.md` (removendo a afirmação de que `gpuLayers` é fixo em `0` / apenas CPU) e registrar as decisões técnicas em `docs/DECISIONS.md`.
4. Rodar verificação completa:
   - `dart analyze` (0 issues)
   - `flutter test` (100% passando)
   - `flutter build apk --debug` e teste em dispositivo físico ARM64 (Snapdragon / Exynos) para validar Vulkan real e benchmark.

---

## 6. Critérios de Aceite

- [ ] Nenhuma compilação manual duplicada de `llama.cpp` adicionada; o app utiliza o `libggml-vulkan.so` já entregue pelo `llamadart` `0.21.0` via Native Assets.
- [ ] Usuário consegue escolher entre **Automático**, **Somente CPU** e **GPU Vulkan** em `SettingsScreen`, além de configurar **offload híbrido de camadas (`gpuLayers`)**.
- [ ] Em aparelhos sem Vulkan ou com driver incompatível/software (`SwiftShader`), o app nunca trava o chat e faz fallback limpo para CPU com indicação transparente ao usuário.
- [ ] Sentinel anti-crash-loop protege contra travamentos nativos de driver Vulkan em carregamentos subsequentes.
- [ ] A inferência continua fora da thread principal do Flutter, preservando streaming de tokens, `ThinkTagFilter`, ferramentas determinísticas, fila FIFO e catálogo 2–8 bits.
- [ ] `BenchmarkScreen` compara **CPU vs. Vulkan** com o mesmo modelo GGUF e configurações idênticas, exibindo *Prompt processing (t/s)*, *Token generation (t/s)*, *TTFT (ms)*, *RAM*, *temperatura/status térmico* (quando disponíveis) e opção de aplicar o vencedor.
- [ ] `dart analyze`, `flutter test` e `flutter build apk --debug` passam sem erros.
