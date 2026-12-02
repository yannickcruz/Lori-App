# Progresso de Implementação — Lori

Checklist de acompanhamento das fases do `AGENT_GUIDE.md`.

- [x] **Pré-requisito**: `docs/design/reference.png` presente e validado
- [x] **Fase 1 — Bootstrap**: Projeto Flutter Android (`br.dev.lori`), `minSdk 26`, `arm64-v8a`, `.gitignore`, estrutura de pastas, edge-to-edge, CI (GitHub Actions)
- [x] **Fase 2 — Design system e telas estáticas fiéis**: Tokens calibrados, fontes locais, `LoriScaffold`, `HomeScreen`, `ChatScreen` idênticos à referência e golden tests
- [x] **Fase 3 — Persistência (Drift)**: Banco SQLite local (`conversations`, `messages`, `installed_models`, `tasks`, `events`, `app_settings`), DAOs, repositórios, `TokenStore` e testes em memória
- [x] **Fase 4 — Catálogo e tela de modelos**: `assets/catalog.json` validado, `CatalogRepository`, `DeviceCapabilityService`, `ModelsScreen` e `ModelSummaryCard` dinâmico
- [x] **Fase 5 — Downloader do Hugging Face**: `HfClient` (HEAD, Range, Bearer token), `ModelManager`, download retomável `.gguf.part`, verificação de espaço/SHA256
- [x] **Fase 6 — Engine de inferência**: `LlmEngine`, `FakeEngine`, `LlamaEngine` (Isolate FFI), filtro streaming `<think>...</think>`, `docs/NATIVE_BUILD.md`
- [x] **Fase 7 — Domínio do chat e integração da UI**: `PersonaProvider`, `PromptBuilder` (janela deslizante + reinjeção do system prompt), `ChatService` e integração completa na `ChatScreen`
- [x] **Fase 8 — Ações (tools) e respostas rápidas**: `PtBrTimeParser`, `ActionRouter` híbrido, `PendingAction`, tools Android (`set_alarm`, `set_timer`, `add_task`, `list_tasks`, `complete_task`, `add_event`, `calculate`) e chips Sim/Não
- [x] **Fase 9 — Telas de funcionalidades, configurações e onboarding**: `TasksScreen`, `AgendaScreen`, `SettingsScreen`, `AboutScreen`, `OnboardingScreen` (3 passos) e sheets de Timer e Calculadora
- [x] **Fase 10 — Curadoria do catálogo**: `tool/build_catalog.dart` (`--check`) e `docs/CATALOG_SCHEMA.md`
- [x] **Fase 11 — Qualidade e release**: Testes de integração, gerenciamento de ciclo de vida/memória, `docs/RELEASE.md`, `README.md` e build do APK release

## Pós-APK v1 — Correções e Melhorias

- [x] **Etapa 1 — Chat inicial limpo**: Remoção do seed estático do alarme às 7h da manhã (`ensureInitialConversation`) e estado vazio limpo na `ChatScreen`
- [x] **Etapa 2 — Input expansível com scroll**: `ChatInputBar` crescendo verticalmente até 5 linhas com `RawScrollbar` interno para textos longos
- [x] **Etapa 3 — Persistência de tarefas v2**: `TaskStatus` (`Em Andamento`, `Feito`, `Não concluído`), descrição opcional, `completedAt` e migração SQLite v1 → v2
- [x] **Etapa 4 — Nova tela `Minhas Tarefas`**: Modal `TaskFormSheet`, abas **Em Andamento** / **Histórico**, filtro padrão por **Data de criação** com rótulo + gap de `24 px` e seletor de data/hora na `AgendaScreen`
- [x] **Etapa 5 — Tarefas e compromissos pelo chat**: `PtBrTimeParser` com datas numéricas/extenso, regras naturais no `ActionRouter`, `<tool>` fallback (`add_event` e `add_task`) e regra anti-alucinação no `PersonaProvider`
- [x] **Etapa 6 — Desativar alarmes e timers**: Estratégia em 3 camadas com `DISMISS_ALARM` / `DISMISS_TIMER`, fallback para `SHOW_ALARMS` / `SHOW_TIMERS`, rastreamento do último alarme e precedência no `ActionRouter`
- [x] **Etapa 7 — Documentação e validação final**: Atualização de `DECISIONS.md` e `PROGRESS.md`, `dart analyze`, `flutter test`, catálogo e build do APK debug

## Pós-APK v1.2 — Responsividade, Timer Controlável e CRUD Semântico de Tarefas

- [x] **Etapa 1 — Hero banner responsivo**: `_LoriHeroBanner` refatorado com `LayoutBuilder` + `Row` proporcional e testes geométricos em `320×640`, `360×640`, `412×915` e `800×1280`
- [x] **Etapa 2 — Timer controlável via chat**: `LoriTimerService` (iniciar, pausar, retomar, consultar status e encerrar) + banner ao vivo na `ChatScreen` + fallback para o Relógio Android
- [x] **Etapa 3 — Semântica PT-BR e `ToolDataStore` completo**: `TaskStatusResolver`, `TaskMatcher` e `updateTask`/`deleteTask`/`getTaskById` no `AppDatabase`
- [x] **Etapa 4 — CRUD completo de tarefas no chat**: Regras determinísticas, `<tool>` fallbacks, desambiguação por Quick Replies, mapeamento semântico em `PersonaProvider` e injeção compacta de tarefas no `ChatService`
- [x] **Etapa 5 — Documentação e validação final**: Atualização de `DECISIONS.md` e `PROGRESS.md`, `dart analyze` e `flutter test` 100% verdes (sem build de APK)

## Armazenamento Público de Modelos (`Lori/models`)

- [x] **Etapa 1 — Permissões e `ModelStorageService`**: Permissões Android 8–16 no `AndroidManifest.xml`, criação da pasta própria `Lori/models` com `.nomedia` e provider dedicado
- [x] **Etapa 2 — `ModelManager` com migração e descoberta**: Migração segura entre partições da pasta privada antiga para `Lori/models` e reconexão automática de `.gguf` em disco
- [x] **Etapa 3 — UX na `ModelsScreen` e `HomeScreen`**: Diálogo explicativo de permissão, card com caminho visível `Armazenamento interno/Lori/models` e botão **Verificar pasta**
- [x] **Etapa 4 — Documentação e validação final**: Atualização de `DECISIONS.md` e `PROGRESS.md`, `dart analyze` e `flutter test` 100% verdes
