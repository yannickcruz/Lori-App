# Registro de Decisões Arquiteturais e Técnicas (DECISIONS.md)

## 1. Arte da Mascote e Wordmark (`lori_hero.png`, `lori_avatar.png`, `lori_wordmark.png`)
- **Contexto**: O guia especifica que a arte low-poly da Lori e o wordmark devem ser gerados a partir das imagens fornecidas como placeholders, podendo ser substituídos por arquivos finais equivalentes.
- **Decisão**: O usuário forneceu tanto o mockup completo (`docs/design/reference.png`) quanto a ilustração isolada em alta resolução da mascote Lori. Processamos a ilustração isolada para remover o fundo quadriculado (gerando `assets/images/lori_mascot.png`, `assets/images/lori_hero.png` e `assets/images/lori_avatar.png`) e extraímos o wordmark de `reference.png` (`assets/images/lori_wordmark.png`). Para trocar a arte no futuro, basta substituir esses arquivos em `assets/images/`.

## 2. Calibração de Cores e Tokens a partir de `docs/design/reference.png`
- **Contexto**: A seção 0.7 e 4.2 determinam calibrar os tokens com conta-gotas na imagem de referência e centralizá-los em `lib/core/theme/app_tokens.dart`.
- **Decisão**: Amostramos os pixels de `reference.png` (`#020D14` base, `#04222D` glow, `#0A2530` surface, `#0E3140` bolha do usuário, `#16323E` bolha da Lori, `#22D3EE` ciano neon principal, `#22C55E` verde online/instalado) e centralizamos todos os raios, sombras, espaçamentos e cores em `LoriTokens`.

## 3. Fontes Embutidas Offline
- **Contexto**: O app é 100% offline após o download do modelo e não deve baixar fontes em tempo de execução.
- **Decisão**: Embutimos as fontes `Rajdhani` (títulos condensados tecnológicos e cabeçalho) e `Inter` (corpo e interface) em `assets/fonts/` e declaramos no `pubspec.yaml`.

## 4. Inferência Nativa Real (`LlamaEngine` via `llamadart`)
- **Contexto**: A seção 2.1 pede inferência real de arquivos `.gguf` via `llama.cpp` em Isolate, suportando streaming, cancelamento seguro e arquiteturas Android `arm64-v8a` e `x86_64`.
- **Decisão**: Avaliamos os pacotes mantidos compatíveis com Dart 3.14 / Flutter 3.50 e adotamos **`llamadart` (`^0.21.0`)**, que empacota os binários nativos da `llama.cpp` via Dart Native Assets (`code_assets`) para **Android `arm64-v8a` e `x86_64`**, executando carregamento e streaming de tokens em Isolate com suporte nativo ao template de chat do modelo e controle `enableThinking` (além do `ThinkTagFilter` como camada extra de segurança). `FakeEngine` foi removido de produção e permanece restrito apenas à suíte de testes (`test/`).

## 7. Renderização de Markdown nas Bolhas da Lori
- **Contexto**: Respostas da calculadora (`**4**`) e trechos de código gerados pelo LLM exigem formatação visual sem exibir marcações literais.
- **Decisão**: `MessageBubble` renderiza mensagens da assistente usando `MarkdownBody` (`flutter_markdown`) com `MarkdownStyleSheet` construído diretamente a partir de `LoriTokens` e `LoriTypography` (evitando acoplamento com `ThemeData` legado).

## 5. Persistência Drift sem dependência de codegen frágil
- **Contexto**: O banco SQLite local (`drift` + `sqlite3_flutter_libs`) precisa suportar migrações versionadas desde o dia 1, FK cascade e testes em memória.
- **Decisão**: Implementamos `AppDatabase` estendendo `GeneratedDatabase` do `drift` com `MigrationStrategy` explícita (schema v1, `PRAGMA foreign_keys = ON`, índice `idx_messages_conv_created` e `NativeDatabase.memory()` para testes), garantindo compilação imediata sem depender de geração `.g.dart`.

## 6. Tratamento de "amanhã" na Intent de Alarme do Android (Seção 7.4)
- **Contexto**: A intent `AlarmClock.ACTION_SET_ALARM` do Android agenda a **próxima ocorrência** do horário `HH:mm`. Se o usuário pedir um alarme para "amanhã às 18:00" quando ainda são 10:00 de hoje, a próxima ocorrência seria hoje às 18:00.
- **Decisão**: O `ActionRouter` verifica via `AppClock` se o pedido para `"amanhã"` tem um horário que ainda não passou hoje. Quando isso ocorre, a mensagem de confirmação avisa explicitamente o usuário sobre o comportamento do Relógio do Android. Coberto por teste unitário.

## 8. Migração SQLite v1 → v2 e Ciclo de Vida de Tarefas (`TaskStatus`)
- **Contexto**: A primeira versão de `Minhas Tarefas` possuía apenas `bool done`, sem descrição opcional nem separação entre tarefas ativas e histórico.
- **Decisão**: Elevamos `AppDatabase.schemaVersion` para `2` com migração idempotente em `onUpgrade` (`PRAGMA table_info(tasks)` + backfill a partir de `done`), adicionando `description TEXT`, `status TEXT` (`in_progress`, `done`, `not_completed`) e `completed_at INTEGER`. `TaskItem` mantém o getter `done` para compatibilidade e `isInHistory` para mover tarefas concluídas (`Feito`) ou fracassadas (`Não concluído`) automaticamente para a aba **Histórico**.

## 9. Separação de Responsabilidades: `Minhas Tarefas` vs. `Agenda e Alarmes`
- **Contexto**: Compromissos datados e tarefas de To-Do List tinham fronteiras ambíguas na UI e no roteamento de chat.
- **Decisão**: `Minhas Tarefas` (`TasksScreen`) atua exclusivamente como To-Do List (criação/edição via `TaskFormSheet`, abas **Em Andamento** e **Histórico**, filtro padrão agrupado por **Data de criação** com rótulo de data e espaçamento vertical de `24 px` entre dias). `Agenda e Alarmes` (`AgendaScreen`) concentra compromissos com data e hora marcados na tabela `events` e atalhos para o Relógio do Android.

## 10. Regras Híbridas Flexíveis no `ActionRouter` e Regra Anti-Alucinação
- **Contexto**: Prefixos naturais (*"Lori, pode agendar..."*, *"cria uma tarefa..."*) falhavam nas âncoras `^` rígidas, caindo no LLM local que confirmava ações sem gravar no banco, além da ausência de `case 'add_event'` em `tryHandleLlmToolCall` e de parser para datas numéricas/extenso.
- **Decisão**: `PtBrTimeParser` passou a extrair datas explícitas (`dd/MM`, `dd/MM/yyyy`, `dia X`, `X de mês`) mascarando tokens de data antes da busca de horário, mais `parseDateOnly` para prazos de tarefas. `ActionRouter` remove prefixos conversacionais, extrai descrição/prazo/título de tarefas e eventos (com `PendingAction` de esclarecimento quando falta hora ou período) e implementa `add_event` e `add_task` completo em `tryHandleLlmToolCall`. `PersonaProvider` documenta as ferramentas `<tool>` e proíbe explicitamente confirmar ações sem emitir `<tool>`.

## 11. Estratégia em 3 Camadas para Desativação de Alarmes e Timers
- **Contexto**: Apps terceiros no Android não possuem acesso direto ao banco privado do Relógio do sistema, e fabricantes (OEMs) variam no suporte silencioso a `DISMISS_ALARM` / `DISMISS_TIMER`.
- **Decisão**: (1) Declaramos `DISMISS_ALARM`, `DISMISS_TIMER`, `SHOW_ALARMS` e `SHOW_TIMERS` em `<queries>` no `AndroidManifest.xml`; (2) `AndroidSystemIntentLauncher` verifica `canResolveActivity()` antes de disparar `DISMISS_ALARM`/`DISMISS_TIMER` e faz fallback automático para `SHOW_ALARMS`/`SHOW_TIMERS`, retornando `ClockActionOutcome` (`dismissed`, `openedClockApp`, `unavailable`); (3) `ActionRouter` avalia verbos de desativação **antes** das regras de criação (evitando falso positivo na preposição `"para"`), consulta `last_lori_alarm` persistido em `app_settings` quando o horário não é informado e oferece Quick Replies `'Abrir alarmes'` / `'Abrir timers'`.

## 12. Responsividade Universal do `_LoriHeroBanner`
- **Contexto**: O posicionamento fixo via `Stack` (`left: 4, width: 185` para a mascote e `left: 154` para wordmark/slogan) causava sobreposição de 35 px entre a imagem da mascote e os textos na `HomeScreen`.
- **Decisão**: Substituímos o `Stack` sobreposto por `LayoutBuilder` + `Row` proporcional (`mascotBoxWidth`, gap horizontal dinâmico e `Expanded` à direita com `FittedBox` no slogan e `ConstrainedBox` no wordmark). Testado geometricamente em `320×640`, `360×640`, `412×915` e `800×1280` garantindo `mascotRect.right <= wordmarkRect.left` e `mascotRect.right <= sloganRect.left`.

## 13. Timer Controlável Internamente (`LoriTimerService`)
- **Contexto**: No Android (`AlarmClock`), não existe intent `PAUSE_TIMER`/`RESUME_TIMER`, e `ACTION_DISMISS_TIMER` descarta apenas timers expirados/tocando — impossibilitando pausar ou encerrar timers em contagem regressiva quando delegados apenas ao Relógio do sistema.
- **Decisão**: Criamos `LoriTimerService` (com `AppClock` injetado e recálculo baseado em `endsAt`) para gerenciar os timers iniciados no chat, oferecendo controle completo (**iniciar, pausar, retomar, consultar tempo restante e encerrar**) tanto por linguagem natural e `<tool>` quanto por uma barra ao vivo na `ChatScreen`. Pedidos explícitos `"no relógio"` e comandos de encerramento quando não há timer ativo na Lori continuam utilizando o fallback para `SystemIntentLauncher` (`SET_TIMER` / `DISMISS_TIMER` / `SHOW_TIMERS`).

## 14. CRUD Semântico Completo de Tarefas no Chat
- **Contexto**: O chat apenas criava e listava tarefas pendentes, sem suportar alteração de status (ex.: *"marque como concluído"* → `Feito`), edição de campos, exclusão ou desambiguação.
- **Decisão**: Criamos `TaskStatusResolver` (avaliando expressões negativas de `notCompleted` antes das positivas de `done`), `TaskMatcher` (busca normalizada sem acentos/stopwords com prioridade por status e suporte a ID `#n`) e expandimos `ToolDataStore` (`updateTask`, `deleteTask`, `getTaskById`). `ActionRouter` executa o CRUD completo com desambiguação por `PendingAction`, `PersonaProvider` documenta o mapeamento semântico canônico e `ChatService` injeta um resumo compacto das últimas tarefas no turno de sistema do LLM.

## 15. Armazenamento Público dos Modelos em `Lori/models` (Fora da Pasta `Download/`)
- **Contexto**: O armazenamento interno privado (`app_flutter/models/`) impedia que o usuário visualizasse, gerenciasse ou copiasse manualmente arquivos `.gguf` pelo Gerenciador de Arquivos do Android, e exigia novo download ao reinstalar o app. O runtime `llama.cpp` (`llamadart`) exige caminho POSIX direto (`fopen`/`mmap`), inviabilizando URIs `content://` do SAF/MediaStore.
- **Decisão**: Passamos a armazenar os arquivos `.gguf` em `/storage/emulated/0/Lori/models/` (`Armazenamento interno/Lori/models`) via `ModelStorageService`, mantendo `lori_db.sqlite` privado em `app_flutter`. Declaramos `MANAGE_EXTERNAL_STORAGE` (Android 11+ / API 30+) e `READ/WRITE_EXTERNAL_STORAGE` com `maxSdkVersion="29"` + `requestLegacyExternalStorage="true"` (Android 8–10) no `AndroidManifest.xml` (adequado para distribuição via APK/sideload; caso haja publicação futura na Google Play Store, revisar a política de `MANAGE_EXTERNAL_STORAGE`). Incluímos `.nomedia` na pasta, migração cross-device segura (cópia para `.part` → verificação → renomeio → remoção da origem) da pasta legada, descoberta automática de `.gguf` já presentes em disco (`syncExistingModelsFromDisk`) e botão **Verificar pasta** com diálogo explicativo de permissão na `ModelsScreen`.

## 16. Inclusão de `Qwen3.5 0.8B / 2B Q4_K_M` e Exclusão de `Qwen3.5 4B UD-IQ2_M`
- **Contexto**: Avaliamos os repositórios `unsloth/Qwen3.5-0.8B-GGUF`, `unsloth/Qwen3.5-2B-GGUF` e `unsloth/Qwen3.5-4B-GGUF` (especificamente `UD-IQ2_M`) para execução local em celulares Android via `llamadart` (`llamadart-native v1.0.0-4`).
- **Decisão**:
  - Incluímos **`Qwen3.5 0.8B Q4_K_M`** (`532.517.120` bytes, `min_ram_mb: 2000`) e **`Qwen3.5 2B Q4_K_M`** (`1.280.835.840` bytes, `min_ram_mb: 3400`), cujos binários GGUF (`qwen35`) e SHA-256 foram verificados no Hugging Face e são compatíveis com o runtime `llamadart-native v1.0.0-4`.
  - **Não incluímos `Qwen3.5 4B UD-IQ2_M`**: embora o formato GGUF/IQ2 exista no runtime `llama.cpp` recente, ele é **inadequado para uso geral em celulares** (`n_gpu_layers = 0` em CPU ARM64): (1) o arquivo de `~1,64 GB` somado ao estado híbrido/KV e ao Android excede com folga aparelhos de 4–6 GB de RAM, causando encerramentos por *Low Memory Killer*; (2) quantizações 2-bit (*I-quant* `IQ2_M`) sofrem penalidade de dequantização por tabela em CPUs ARM64 (ficando lentas) e degradação severa de coerência/instruções em modelos de 4B, entregando qualidade inferior ao `Qwen3.5 2B Q4_K_M`.

## 17. Catálogo Multi-Quantização Offline (2 a 8 Bits) e `tool/build_catalog.dart`
Em vez de consultar a API do Hugging Face em tempo de execução para listar quantizações — o que quebraria a experiência offline-first e aumentaria a latência de inicialização —, `assets/catalog.json` pré-armazena os 6 modelos base e todas as suas 108 quantizações válidas entre 2 e 8 bits (`21` para Qwen3.5 0.8B, `21` para Qwen3.5 2B, `22` para Qwen3 0.6B, `22` para Qwen3 1.7B, `8` para Qwen2.5 1.5B e `14` para Llama 3.2 1B), mantendo os arquivos `Q4_K_M` originais como padrão e filtrando `mmproj*`, `bf16`/`fp16`/`f16`/`f32`, `iq1`/`q1`, variantes repacotadas `q4_0_*` e `q2_k_l`. O script `tool/build_catalog.dart` (`--update` e `--check`) valida nomes `.gguf`, unicidade global de IDs e faixa `bits` em `2..8`, preservando varredura em pasta única de disco (`Lori/models`) em `ModelManager`.

## 18. Seletor de "Melhor Modelo", Busca/Ordenação, Agrupamento por Versão e Modo Avançado (`ModelsScreen`)
`DeviceCapabilityService.selectBestModel` escolhe de forma determinística o melhor modelo base para a RAM e espaço livre do dispositivo, exibido em destaque único logo abaixo da barra fixa de controles (`ModelsHeaderControls`: busca, ordenação por Versão, Alfabética, Parâmetros ou Tamanho MB com direção alternável, e interruptor `Modo Avançado`). Os demais cards são agrupados por família/versão (`QWEN 3.5`, `QWEN 3`, `QWEN 2.5`, `LLAMA 3.2`) via `ModelCatalogOrganizer`, e somente no `Modo Avançado` cada card libera a gaveta expansível de quantizações de 8 a 2 bits com filtro por precisão em bits — mantendo descoberta automática de quantizações alternadas já baixadas na pasta pública mesmo no modo padrão.

## 19. Abertura do Chat Diretamente na Última Mensagem (`ListView.separated(reverse: true)`)
`ChatScreen` passou a renderizar o histórico de mensagens com `ListView.separated(reverse: true, ...)` e índice invertido (`realIndex = _messages.length - 1 - index`), garantindo que tanto a abertura inicial quanto a troca de conversa pelo histórico posicionem imediatamente o viewport na mensagem mais recente (`offset = 0.0`) sem saltos pós-frame. O controlador mantém auto-rolagem inteligente apenas quando `_isNearBottom` (`pixels <= 120.0`) e exibe um botão flutuante (`chat_scroll_to_bottom_button`) sempre que o usuário rolar para mensagens antigas.

## 20. Aceleração Vulkan via Native Assets do `llamadart` (Sem CMake Manual Duplicado)
Em vez de manter um submódulo separado de `llama.cpp` compilado manualmente via NDK/CMake — o que duplicaria bibliotecas nativas e aumentaria o tamanho do APK —, a Lori utiliza diretamente `libggml-vulkan.so` (`arm64-v8a` e `x86_64`) já empacotado via Dart Native Assets pelo `llamadart: ^0.21.0`. Como `ComputeDevice.auto` no `llamadart` escolhe CPU por padrão no Android e `gpuMemoryFit` é ignorado em dispositivos Android com memória unificada, `LlamaEngine` realiza descoberta explícita via `listGpuDevices(probeBackends: [GpuBackend.vulkan])`, filtra renderizadores em software (`SwiftShader`, `llvmpipe`, `Lavapipe`) e aplica offload híbrido (`gpuLayers`) com fallback automático para CPU.

## 21. Sentinel Anti-Crash-Loop, Telemetria Android e Benchmark Comparativo CPU vs. Vulkan
Para proteger dispositivos Snapdragon (Adreno), Exynos (Xclipse/Mali) e MediaTek contra falhas nativas de driver (`SIGSEGV`/`SIGABRT`) não capturáveis por `try/catch` em Dart, `ChatService` grava `vulkan_load_sentinel` em `app_settings` antes de inicializar cargas Vulkan e o limpa após a carga bem-sucedida; em caso de encerramento abrupto, a sessão seguinte reverte automaticamente para `ComputeBackendMode.cpu` com aviso ao usuário. Além disso, `BenchmarkService` + `BenchmarkScreen` (`/benchmark`) comparam CPU vs. Vulkan sob o mesmo `.gguf`, `contextSize` e `seed = 42` usando `BackendPerfContextData` e o canal nativo `br.dev.lori.lori/telemetry` em `MainActivity.kt` (RAM PSS, temperatura da bateria e `PowerManager.currentThermalStatus`), recomendando CPU quando Vulkan não entrega ganho líquido ou sofre throttling térmico.
