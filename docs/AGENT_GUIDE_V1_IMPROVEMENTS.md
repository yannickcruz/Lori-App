# AGENT_GUIDE — Correções e Melhorias Pós-APK v1

> **Objetivo:** Orientar um agente de desenvolvimento na implementação organizada, testada e documentada de 6 correções e melhorias identificadas na primeira compilação de testes (APK v1) do app **Lori** (`Flutter` + `Riverpod` + `Drift` + `llamadart`).
>
> **Regra de ouro de execução:** Trabalhe **uma etapa por vez, em ordem**. Ao final de cada etapa, valide com `dart analyze` e `flutter test`, e realize **1 commit limpo e atômico** antes de iniciar a etapa seguinte.

---

## 1. Resumo Executivo e Diagnóstico das Causas Raiz

| # | Problema / Melhoria Relatada | Causa Raiz Atual no Código | Etapa |
|---|---|---|---|
| 1 | A primeira conversa já vem preenchida com um pedido de alarme às 7h da manhã | `ChatScreen.initState()` (`lib/features/chat/chat_screen.dart:83`) carrega `buildReferenceSampleMessages()` e `AppDatabase.ensureReferenceSeedConversation()` (`lib/data/db/app_database.dart:490-532`) insere 2 mensagens estáticas de alarme. | **Etapa 1** |
| 2 | Texto longo no input do chat rola para a esquerda e desaparece | `ChatInputBar` (`lib/features/shared_widgets/chat_widgets.dart:325-365`) fixa `Container(height: 54)` e usa `TextField` de linha única (`maxLines: 1` padrão), sem crescimento vertical nem `Scrollbar`. | **Etapa 2** |
| 3 | Em `Minhas Tarefas`, clicar em `Criar` não faz nada; faltam campos de To-Do List, separação da Agenda, status, histórico e filtro por data | `TasksScreen._addTask()` (`lib/features/tasks/tasks_screen.dart:41-47`) retorna silenciosamente quando o input inline está vazio. O modelo `TaskItem` (`lib/domain/models/task_event_models.dart`) só tem `bool done`, sem `description`, `TaskStatus` (3 estados) ou `completedAt`, e não existe separação entre ativas e histórico nem agrupamento por data de criação. | **Etapas 3 e 4** |
| 4 | Ao pedir para a Lori agendar um compromisso no chat, ela afirma que fez, mas nada aparece em `Agenda e Alarmes` | (a) A regex em `ActionRouter.routeUserMessage()` (`lib/actions/action_router.dart:240`) exige `^` + infinitivo exato (`^(?:agendar\|marcar compromisso...)`), falhando em frases naturais (*"Lori, agende..."*, *"pode marcar..."*); (b) o prompt cai no LLM, que alucina confirmação porque `PersonaProvider` não documenta `<tool>` nem proíbe confirmar ações sem tool; (c) `ActionRouter.tryHandleLlmToolCall()` (`lib/actions/action_router.dart:280-327`) sequer possui `case 'add_event'`; (d) `PtBrTimeParser` não reconhece datas numéricas (`15/12`, `dia 20`). | **Etapa 5** |
| 5 | Garantir que o chat da Lori crie tarefas diretamente em `Minhas Tarefas` | A regex de tarefas (`lib/actions/action_router.dart:224-227`) também usa `^` rígido e `addTask` ainda não aceita descrição opcional nem prazo extraído de linguagem natural ou de `<tool>{"name":"add_task",...}</tool>`. | **Etapa 5** |
| 6 | A Lori cria alarmes e timers, mas não consegue desativá-los | Não existem métodos de desativação em `SystemIntentLauncher`, nem intents `DISMISS_ALARM`/`DISMISS_TIMER`/`SHOW_ALARMS`/`SHOW_TIMERS` no `AndroidManifest.xml`. No `ActionRouter`, qualquer frase com `"alarme"` ou `"timer"` cai nas regras de **criação** ou no LLM (que não executa nada). | **Etapa 6** |

---

## 2. Regras Obrigatórias de Engenharia, Documentação e Git

Siga estas diretrizes em **todas** as etapas:

1. **Idioma (consistência com `AGENT_GUIDE.md`):**
   - **UI, mensagens ao usuário e system prompt:** português do Brasil (`pt-BR`).
   - **Código, nomes de símbolos, comentários Dartdoc (`///`) e mensagens de commit:** inglês.
2. **Design System:**
   - Use exclusivamente os tokens de `LoriTokens` (`lib/core/theme/app_tokens.dart`) e estilos de `LoriTypography` (`lib/core/theme/app_typography.dart`). Nunca hardcode cores, raios ou sombras literais nos widgets.
3. **Arquitetura limpa e modularidade:**
   - Separe claramente **UI** (`lib/features/`), **domínio/regras** (`lib/domain/`, `lib/actions/`) e **persistência/infra** (`lib/data/`).
   - Nenhuma query SQL ou lógica complexa de negócio dentro de `Widget.build`.
   - Evite arquivos monolíticos: extraia subwidgets dedicados (ex.: `lib/features/tasks/widgets/`) quando uma tela crescer.
4. **Documentação de código:**
   - Adicione comentários Dartdoc (`///`) claros e concisos em **todas** as classes, enums, métodos públicos e decisões não óbvias criados ou alterados (ex.: migrações SQLite, precedência de regras do `ActionRouter`, fallbacks de intents do Android).
5. **Testes e qualidade antes de cada commit:**
   - Execute `dart analyze` (**0 erros e 0 avisos**).
   - Execute `flutter test` (**100% verde**).
   - Adicione testes unitários e/ou widget tests cobrindo exatamente o comportamento implementado na etapa.
6. **Versionamento (1 commit por etapa):**
   - Use **Conventional Commits** em inglês (`fix(...)`, `feat(...)`, `refactor(...)`, `test(...)`, `docs(...)`).
   - Cada etapa deve gerar seu próprio commit contendo apenas os arquivos pertinentes àquela etapa.
   - Nunca commite arquivos `.gguf`, segredos, keystores ou arquivos temporários.

---

## 3. Separação Explícita de Responsabilidades: `Minhas Tarefas` vs. `Agenda e Alarmes`

Antes de codificar as Etapas 3, 4 e 5, respeite rigorosamente esta fronteira de produto e arquitetura:

| Aspecto | `Minhas Tarefas` (`/tasks`) | `Agenda e Alarmes` (`/agenda`) |
|---|---|---|
| **Objetivo** | **To-Do List pessoal** para controlar coisas a fazer e acompanhar o histórico de execução. | **Compromissos datados/horários marcados** + atalhos para o **Relógio do Android** (alarmes e timers). |
| **Entidade / Tabela** | `TaskItem` / tabela `tasks` | `AgendaEvent` / tabela `events` (+ intents do Relógio/Calendário Android) |
| **Campos principais** | Nome (obrigatório), Descrição (opcional), Prazo de conclusão (opcional), Status (`Em Andamento`, `Feito`, `Não concluído`), Data de criação, Data de finalização. | Título (obrigatório), Data e hora de início (obrigatório), Fim (opcional), Observações (opcional). |
| **Ciclo de vida** | Nasce em **Em Andamento** → ao ser marcada como **Feito** ou **Não concluído**, sai da aba principal e vai para a aba **Histórico**. | Lista cronológica de compromissos agendados com opção de exportar para o calendário nativo do Android ou excluir. |
| **Intenções no chat** | *"criar tarefa..."*, *"adicionar tarefa..."*, *"anotar na lista de tarefas..."*, *"nova tarefa..."*, *"me lembre de fazer..."* → tool `add_task`. | *"agendar..."*, *"marcar compromisso..."*, *"criar evento..."*, *"colocar na agenda..."*, *"marcar reunião/consulta..."* → tool `add_event`. |

---

## 4. Plano de Implementação (Etapa por Etapa)

---

### Etapa 1 — Remover o seed do alarme às 7h e iniciar o chat limpo

#### Objetivo
Garantir que a primeira conversa aberta no app comece completamente limpa, sem nenhuma mensagem ou comando pré-embutido de alarme às 7 da manhã.

#### Arquivos a alterar
- `lib/data/db/app_database.dart`
- `lib/features/chat/chat_screen.dart`
- `test/widget_test.dart`
- `test/database_test.dart`

#### O que fazer
1. **`lib/data/db/app_database.dart`:**
   - Criar o método `Future<ConversationRecord> ensureInitialConversation({String defaultModelId = 'qwen3-1.7b-q4km'})`:
     - Busca `await getLatestConversation()`.
     - Se existir, retorna essa conversa.
     - Caso contrário, cria uma conversa vazia com `title: 'Nova conversa'`, `modelId: defaultModelId`, e **não insere nenhuma mensagem**.
   - Remover `ensureReferenceSeedConversation()` (ou mantê-lo apenas se usado por testes dedicados; prefira remover de produção para evitar reintrodução acidental).
2. **`lib/features/chat/chat_screen.dart`:**
   - Em `initState()`: quando `widget.initialPreviewMessages == null`, inicializar `_messages = const []` (remover a atribuição `_messages = ChatScreen.buildReferenceSampleMessages()`).
   - Em `_initConversationFromDb()` e `_handleSendText()`: substituir `db.ensureReferenceSeedConversation()` por `db.ensureInitialConversation()`.
   - Quando `_hasModelInstalled == true` e `_messages.isEmpty`, renderizar um estado vazio limpo e discreto (`_buildEmptyChatState()`): avatar da Lori (`LoriAvatar`), mensagem curta de boas-vindas (ex.: *"Olá! Sou a Lori. Como posso ajudar hoje?"*) e zero bolhas persistidas no histórico.
   - Quando `_hasModelInstalled == false` e `_messages.isEmpty`, manter `_buildNoModelCta()`.
   - Manter `initialPreviewMessages` apenas como parâmetro opcional para previews/testes visuais controlados.
3. **Testes:**
   - Atualizar `test/widget_test.dart`:
     - Adicionar teste verificando que abrir `ChatScreen()` sem `initialPreviewMessages` em um banco vazio **não** exibe `"Definir um alarme para amanhã às 7 da manhã"` e inicia com o chat limpo.
     - Manter o teste de preview explícito passando `initialPreviewMessages` se desejar continuar validando `QuickReplyChip`.
   - Adicionar teste em `test/database_test.dart` validando que `ensureInitialConversation()` cria conversa sem mensagens.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/data/db/app_database.dart lib/features/chat/chat_screen.dart test/widget_test.dart test/database_test.dart
  git commit -m "fix(chat): start first conversation cleanly without 7am alarm seed"
  ```

---

### Etapa 2 — Caixa de texto expansível com limite vertical e scroll no chat

#### Objetivo
Evitar que textos longos digitados no chat da Lori sejam empurrados para a esquerda e sumam da tela. O campo deve crescer verticalmente conforme o usuário digita até um teto confortável e, a partir desse teto, exibir uma barra de scroll interna para revisão do texto antes do envio.

#### Arquivos a alterar
- `lib/features/shared_widgets/chat_widgets.dart`
- `test/widget_test.dart`

#### O que fazer
1. **Refatorar `ChatInputBar` em `lib/features/shared_widgets/chat_widgets.dart`:**
   - Converter `ChatInputBar` de `StatelessWidget` para `StatefulWidget` para instanciar e descartar corretamente um `ScrollController` interno (`_inputScrollController`).
   - Adicionar parâmetro opcional `int maxLines = 5` (teto confortável: 5 linhas de `15px` com `height: 1.38` ocupam ~105–130 px, permitindo leitura confortável sem consumir a tela mesmo com o teclado aberto).
   - Substituir `height: 54` fixo do `Container` externo por:
     ```dart
     constraints: const BoxConstraints(minHeight: 54),
     ```
   - Ajustar o `borderRadius` do container para um valor que permaneça harmonioso tanto em 1 linha quanto em múltiplas linhas (ex.: `BorderRadius.circular(24)` ou novo token `LoriTokens.radiusInputExpanded` se necessário).
   - Alinhar a `Row` com `crossAxisAlignment: CrossAxisAlignment.end` e ajustar paddings verticais dos botões (emoji à esquerda e enviar/parar à direita) para ficarem ancorados na parte inferior quando o campo crescer.
   - Configurar o `TextField`:
     - `scrollController: _inputScrollController`
     - `minLines: 1`
     - `maxLines: widget.maxLines`
     - `keyboardType: TextInputType.multiline`
     - `textInputAction: TextInputAction.newline` (garante quebra de linha natural no teclado Android; o envio continua no botão circular enviar)
     - `textCapitalization: TextCapitalization.sentences`
   - Envolver o `TextField` em um `RawScrollbar` (ou `Scrollbar`) ligado ao mesmo `_inputScrollController`:
     - `controller: _inputScrollController`
     - `thumbVisibility: true` (só aparece quando o conteúdo ultrapassa o limite vertical, ou seja, `maxScrollExtent > 0`)
     - `thickness: 3.5`
     - `radius: const Radius.circular(8)`
     - `thumbColor: LoriTokens.accent.withValues(alpha: 0.55)`
     - Pequeno `padding` direito no `TextField` (`contentPadding: EdgeInsets.fromLTRB(0, 10, 8, 10)`) para o texto não colidir com a barra de scroll.
   - Garantir que, ao limpar `_inputController.clear()` após enviar, o campo encolha de volta para 1 linha automaticamente.
2. **Testes (`test/widget_test.dart`):**
   - Adicionar widget test para `ChatInputBar`:
     - Medir a altura do `ChatInputBar` com 1 linha de texto.
     - Inserir texto com 3 linhas → validar que a altura aumentou em relação a 1 linha.
     - Inserir texto com 12 linhas → validar que a altura **estaciona** em um teto confortável (ex.: `<= 180 px`, menor que a altura que 12 linhas ocupariam) sem `RenderFlex overflow`, que `maxScrollExtent > 0` no scroll interno, e que um widget `RawScrollbar`/`Scrollbar` está presente.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/features/shared_widgets/chat_widgets.dart test/widget_test.dart
  git commit -m "feat(chat-ui): make chat input bar expand vertically with max height and scrollbar"
  ```

---

### Etapa 3 — Evolução do modelo e banco de dados de `Minhas Tarefas` (Schema v2)

#### Objetivo
Preparar a camada de domínio e persistência SQLite para suportar uma To-Do List completa (descrição opcional, prazo opcional, 3 status explícitos, rastreamento de finalização e migração segura de dados existentes).

#### Arquivos a alterar
- `lib/domain/models/task_event_models.dart`
- `lib/actions/tools/lori_tools.dart`
- `lib/data/db/app_database.dart`
- `test/database_test.dart`

#### O que fazer
1. **`lib/domain/models/task_event_models.dart`:**
   - Criar `enum TaskStatus`:
     ```dart
     /// Lifecycle status of a To-Do item in "Minhas Tarefas".
     enum TaskStatus {
       inProgress,
       done,
       notCompleted;

       /// Human-readable label in Brazilian Portuguese.
       String get labelPt => switch (this) {
             TaskStatus.inProgress => 'Em Andamento',
             TaskStatus.done => 'Feito',
             TaskStatus.notCompleted => 'Não concluído',
           };

       /// Whether this status belongs to the History tab.
       bool get isArchived =>
           this == TaskStatus.done || this == TaskStatus.notCompleted;

       static TaskStatus fromStorage(String? value, {bool legacyDone = false}) {
         return switch (value) {
           'in_progress' || 'inProgress' => TaskStatus.inProgress,
           'done' => TaskStatus.done,
           'not_completed' || 'notCompleted' => TaskStatus.notCompleted,
           _ => legacyDone ? TaskStatus.done : TaskStatus.inProgress,
         };
       }

       String get storageValue => switch (this) {
             TaskStatus.inProgress => 'in_progress',
             TaskStatus.done => 'done',
             TaskStatus.notCompleted => 'not_completed',
           };
     }
     ```
   - Evoluir `TaskItem`:
     - `final int id;`
     - `final String title;`
     - `final String? description;`
     - `final TaskStatus status;`
     - `final DateTime? dueAt;`
     - `final DateTime createdAt;`
     - `final DateTime? completedAt;`
     - Getter de conveniência `bool get done => status == TaskStatus.done;` (e `bool get isInHistory => status.isArchived;`) para manter clareza e legibilidade.
     - `copyWith` com flags `clearDescription` / `clearDueAt` / `clearCompletedAt` para permitir remover campos opcionais ao editar uma tarefa.
2. **`lib/actions/tools/lori_tools.dart`:**
   - Atualizar `ToolDataStore`:
     ```dart
     abstract class ToolDataStore {
       Future<TaskItem> addTask(
         String title, {
         String? description,
         DateTime? dueAt,
         TaskStatus status = TaskStatus.inProgress,
       });
       Future<List<TaskItem>> listTasks({
         bool onlyPending = true,
         bool onlyHistory = false,
       });
       Future<bool> completeTask(int id);
       Future<bool> updateTaskStatus(int id, TaskStatus status);
       Future<AgendaEvent> addEvent(
         String title,
         DateTime startsAt, {
         DateTime? endsAt,
         String? notes,
       });
     }
     ```
3. **`lib/data/db/app_database.dart`:**
   - Elevar `schemaVersion` de `1` para `2`.
   - Em `_createSchemaV1()` (ou `_createCurrentSchema()`), criar a tabela `tasks` já com:
     ```sql
     CREATE TABLE IF NOT EXISTS tasks (
       id INTEGER PRIMARY KEY AUTOINCREMENT,
       title TEXT NOT NULL,
       description TEXT,
       status TEXT NOT NULL DEFAULT 'in_progress',
       done INTEGER NOT NULL DEFAULT 0,
       due_at INTEGER,
       created_at INTEGER NOT NULL,
       completed_at INTEGER
     );
     ```
   - Implementar migração real em `onUpgrade(m, from, to)` para `from < 2`:
     - Adicionar colunas `description TEXT`, `status TEXT NOT NULL DEFAULT 'in_progress'`, `completed_at INTEGER` com `ALTER TABLE tasks ADD COLUMN ...` (checando `PRAGMA table_info(tasks)` para idempotência segura).
     - Executar backfill: `UPDATE tasks SET status = CASE WHEN done != 0 THEN 'done' ELSE 'in_progress' END`.
   - Atualizar métodos de tarefas no `AppDatabase`:
     - `addTask(String title, {String? description, DateTime? dueAt, TaskStatus status = TaskStatus.inProgress, DateTime? createdAt})`: salva `status.storageValue`, `done` (`1` se `done`, senão `0`), `description` (trimmed ou `null` se vazio), `completed_at` (preenchido se `status.isArchived`).
     - `listTasks({bool onlyPending = false, bool onlyHistory = false})`:
       - `onlyPending: true` → `WHERE status = 'in_progress' ORDER BY created_at DESC, id DESC`
       - `onlyHistory: true` → `WHERE status IN ('done', 'not_completed') ORDER BY created_at DESC, id DESC`
       - Ambos `false` → retorna todas ordenadas por `created_at DESC, id DESC`.
     - `updateTaskStatus(int id, TaskStatus status)`: atualiza `status`, `done` e `completed_at` (grava timestamp atual se `status.isArchived`, ou `NULL` se voltar para `inProgress`).
     - `updateTask(int id, {required String title, String? description, DateTime? dueAt, TaskStatus? status})`: permite edição completa da tarefa.
     - `completeTask(int id)`: delega para `updateTaskStatus(id, TaskStatus.done)`.
     - Atualizar `_mapTask(QueryRow row)` para ler `description`, `status` (via `TaskStatus.fromStorage`), `due_at`, `created_at`, `completed_at`.
4. **Testes (`test/database_test.dart`):**
   - Testar criação com título + descrição + prazo + status padrão `inProgress`.
   - Testar transição `inProgress` → `done` (some de `onlyPending: true`, aparece em `onlyHistory: true` com `completedAt != null`).
   - Testar transição `inProgress` → `notCompleted` (some de `onlyPending: true`, aparece em `onlyHistory: true`).
   - Testar reabertura `done`/`notCompleted` → `inProgress` (volta para `onlyPending: true` e zera `completedAt`).
   - Testar edição completa (`updateTask`) incluindo limpeza de descrição e prazo.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/domain/models/task_event_models.dart lib/actions/tools/lori_tools.dart lib/data/db/app_database.dart test/database_test.dart
  git commit -m "feat(tasks,db): add task status lifecycle, optional description and schema v2 migration"
  ```

---

### Etapa 4 — Nova tela `Minhas Tarefas` (To-Do List, Modal Criar, Histórico e Filtro por Data)

#### Objetivo
Corrigir o botão `Criar` que não fazia nada e transformar `Minhas Tarefas` em uma To-Do List completa, claramente separada de `Agenda e Alarmes`, com abas **Em Andamento** e **Histórico**, controle dos 3 status (`Feito`, `Em Andamento`, `Não concluído`) e filtro padrão calibrado por **Data de criação** com rótulo de data e espaçamento (gap) entre grupos.

#### Arquivos a criar / alterar
- `lib/features/tasks/tasks_screen.dart`
- `lib/features/tasks/widgets/task_form_sheet.dart` *(novo — modal de criação/edição)*
- `lib/features/tasks/widgets/task_card.dart` *(novo — card de tarefa com status, prazo, descrição e ações)*
- `lib/features/tasks/widgets/task_grouped_list.dart` *(novo — agrupamento por data de criação com rótulo + gap)*
- `lib/features/agenda/agenda_screen.dart` *(melhoria complementar: adicionar seletor de data/hora no diálogo de novo compromisso e reforçar separação visual)*
- `lib/main.dart` *(garantir inicialização de `initializeDateFormatting('pt_BR')` se usar formatos localizados `DateFormat(..., 'pt_BR')`)*
- `test/tasks_screen_test.dart` *(novo — suíte completa de widget tests)*

#### O que fazer
1. **Fluxo do botão `Criar` (corrigir bug principal):**
   - Na `AppBar` (ou barra superior/FAB da `TasksScreen`), disponibilizar um botão **"Criar"** (`NeonOutlinedButton(label: 'Criar', icon: Icons.add_rounded, ...)`) que **sempre** abre `TaskFormSheet` (`showModalBottomSheet` com `isScrollControlled: true` e `LoriTokens.surfaceElevated`).
   - Campos dentro do `TaskFormSheet` (tanto para criar quanto para editar):
     - **Nome da tarefa** *(obrigatório)*: `TextFormField` com validação inline (`"Informe o nome da tarefa."`).
     - **Descrição** *(opcional)*: `TextFormField` multilinha (`minLines: 2`, `maxLines: 4`).
     - **Prazo de conclusão** *(opcional)*: botão/campo que abre `showDatePicker` (locale `pt_BR`) + opção de hora (`showTimePicker`), exibindo a data escolhida com botão `"Limpar"` (`Icons.close_rounded`).
     - **Status**: seletor entre `Em Andamento` (padrão ao criar), `Feito` e `Não concluído`.
     - Botões **Cancelar** e **Salvar tarefa**.
2. **Duas Abas na `TasksScreen` (`DefaultTabController` / `TabController`):**
   - **Aba 1: `Em Andamento`** (com contador discreto, ex.: `Em Andamento (3)`):
     - Lista exclusivamente tarefas com `status == TaskStatus.inProgress`.
     - Quando o usuário altera uma tarefa para **Feito** ou **Não concluído**:
       - Atualiza no banco via `db.updateTaskStatus(task.id, newStatus)`.
       - Recarrega as listas: a tarefa **desaparece imediatamente** da aba `Em Andamento` e passa a aparecer na aba `Histórico`.
       - Exibe `SnackBar` informativo (ex.: *"Tarefa movida para o Histórico como Feito."*) com `SnackBarAction(label: 'Desfazer', ...)` que restaura para `TaskStatus.inProgress`.
   - **Aba 2: `Histórico`** (com contador, ex.: `Histórico (5)`):
     - Lista exclusivamente tarefas com `status == TaskStatus.done || status == TaskStatus.notCompleted`.
     - Exibe badge visual claro diferenciando **Feito** (`LoriTokens.success` + ícone `Icons.check_circle_outline_rounded`) de **Não concluído** (`LoriTokens.danger` + ícone `Icons.cancel_outlined`).
     - Permite:
       - Filtrar no histórico por resultado: `Todas`, `Feitas`, `Não concluídas` (chips discretos no topo da aba Histórico).
       - Reabrir uma tarefa (voltar para `Em Andamento`) ou excluí-la permanentemente.
3. **Filtro e Agrupamento por Data de Criação (Padrão):**
   - Definir enum `TaskSortFilter`:
     - `createdDate` (**Padrão obrigatório**: `"Data de criação"`)
     - `dueDate` (`"Prazo de conclusão"`)
     - `alphabetical` (`"Ordem alfabética"`)
   - Exibir uma barra compacta de filtro no topo da listagem mostrando o filtro ativo (`Filtrar por: Data de criação`) e permitindo alternar via `PopupMenuButton` ou chips.
   - **Quando o filtro for `Data de criação` (padrão):**
     - Agrupar as tarefas pela data local de `createdAt` (`DateTime(t.createdAt.year, t.createdAt.month, t.createdAt.day)`), ordenando os dias do mais recente para o mais antigo (e dentro do dia, mais recentes primeiro).
     - Para cada grupo de dia:
       - Exibir um **rótulo de data de criação** nítido (ex.: `Hoje • 01/12/2026`, `Ontem • 30/11/2026`, ou `dd/MM/yyyy` com dia da semana), estilizado com `LoriTokens.accentSoft`, ícone sutil `Icons.calendar_today_rounded` e linha divisória sutil.
       - Logo abaixo (`SizedBox(height: 8)`), exibir os cards das tarefas criadas naquele dia (separados por `SizedBox(height: 10)`).
       - **Gap entre grupos:** inserir um espaçamento generoso (`SizedBox(height: 24)`) entre o fim de um grupo de data e o rótulo do próximo grupo de data.
   - **Quando o filtro for `Prazo de conclusão`:**
     - Tarefas com prazo vêm primeiro ordenadas por `dueAt ASC` (destacando visualmente prazos vencidos em `LoriTokens.danger` na aba `Em Andamento`), seguidas por tarefas `"Sem prazo"`.
4. **Separação explícita na UI com `AgendaScreen`:**
   - Na `TasksScreen`, manter o foco 100% em lista de tarefas (To-Do); incluir empty state claro (*"Nenhuma tarefa em andamento. Toque em 'Criar' para adicionar uma tarefa à sua lista ou peça para a Lori no chat."*).
   - Na `AgendaScreen` (`lib/features/agenda/agenda_screen.dart`), melhorar `_showNewEventDialog()` adicionando seletores de **data** (`showDatePicker`) e **hora** (`showTimePicker`) para o usuário escolher quando o compromisso acontece (em vez de travar em `now + 1h`), deixando ainda mais nítida a diferença entre **Compromisso com horário (Agenda)** e **Tarefa de To-Do (Minhas Tarefas)**.
   - Garantir `initializeDateFormatting('pt_BR')` (de `package:intl/date_symbol_data_local.dart`) em `main()` antes de `runApp(...)` caso utilize nomes de meses/dias em português via `DateFormat`.
5. **Testes (`test/tasks_screen_test.dart`):**
   - Clicar em `Criar` abre o formulário; tentar salvar vazio mostra mensagem de validação.
   - Criar tarefa com nome, descrição e prazo → aparece na aba `Em Andamento` abaixo do rótulo da data de criação.
   - Marcar tarefa como `Feito` → desaparece da aba `Em Andamento` e aparece na aba `Histórico` com badge `Feito`.
   - Marcar outra tarefa como `Não concluído` → desaparece da aba `Em Andamento` e aparece na aba `Histórico` com badge `Não concluído`.
   - Criar tarefas em datas de criação diferentes (injetando `createdAt` distintos no `AppDatabase`) → verificar que aparecem dois rótulos de data separados com gap visual entre grupos.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/main.dart lib/features/tasks/ lib/features/agenda/agenda_screen.dart test/tasks_screen_test.dart
  git commit -m "feat(tasks-ui): implement to-do list modal, history tab, status workflow and date grouping"
  ```

---

### Etapa 5 — Corrigir agendamento de compromissos e criação de tarefas pelo chat da Lori

#### Objetivo
1. Fazer com que pedir à Lori para **agendar um compromisso** no chat realmente salve o evento na tabela `events` e ele apareça imediatamente em **Agenda e Alarmes → Seus Compromissos**.
2. Garantir que pedir à Lori para **criar uma tarefa** no chat salve o item na tabela `tasks` (com título, descrição opcional e prazo opcional, em status `Em Andamento`) e ele apareça imediatamente em **Minhas Tarefas**.
3. Eliminar alucinações onde o LLM responde *"Agendei seu compromisso!"* sem executar nenhuma ferramenta.

#### Arquivos a alterar
- `lib/actions/pt_br_time_parser.dart`
- `lib/actions/action_router.dart`
- `lib/domain/persona/persona_provider.dart`
- `lib/features/chat/chat_screen.dart` *(garantir refresh ao navegar/retornar se aplicável)*
- `test/actions_and_time_parser_test.dart`
- `test/prompt_and_chat_test.dart`

#### O que fazer
1. **Expandir `PtBrTimeParser` (`lib/actions/pt_br_time_parser.dart`):**
   - Adicionar suporte a **datas explícitas em português**:
     - Numéricas: `dd/MM` e `dd/MM/yyyy` (ex.: `"15/12"`, `"15/12/2026"`).
     - Por extenso: `"dia 15"`, `"15 de dezembro"`, `"3 de janeiro"` (com e sem acento nos meses: `janeiro`..`dezembro`, `março`/`marco`).
     - Se ano não for informado e a data já passou no ano atual, avançar para o próximo ano (ou manter mês seguinte para `"dia X"` se o dia já passou no mês atual).
   - Adicionar método `DateTime? parseDateOnly(String input)` (para prazos de tarefas sem hora explícita, ex.: *"criar tarefa pagar aluguel até amanhã"* ou *"até dia 10/12"* → salva o dia com horário padrão `23:59`, ou `parseDateTime` quando houver hora explícita).
   - Cuidado para que a regex de hora **não confunda** o número do dia (`"dia 15"` ou `"15/12"`) com horas! Remova/mascare o trecho da data já extraída antes de rodar a regex de horário.
2. **Corrigir e flexibilizar `ActionRouter` (`lib/actions/action_router.dart`):**
   - **Remover a âncora rígida `^` nas regras de tarefas e compromissos**, aceitando cumprimentos/cortesias iniciais opcionais (ex.: `"Lori,"`, `"oi lori,"`, `"por favor,"`, `"pode"`, `"você pode"`, `"quero"`, `"preciso"`).
   - **Regra de criação de Tarefas (`add_task` → `Minhas Tarefas`):**
     - Reconhecer variações naturais em PT-BR:
       - `criar/crie/cria/adicionar/adicione/adiciona/anotar/anote/colocar/coloque/nova` + `tarefa` (ou `na(s) minha(s) tarefa(s)`, `na lista de tarefas`, `to-do`).
       - `me lembre de` / `lembrar de` (quando não indicar explicitamente compromisso/reunião/consulta na agenda).
     - Extrair de forma limpa:
       - `title`: removendo os verbos de comando iniciais (`"Lori, pode criar uma tarefa para..."`, `":"`, `"chamada"`, etc.) e removendo a cláusula de prazo/descrição se separada.
       - `description` (opcional): se o usuário usar marcadores explícitos como `"descrição: ..."`, `"com descrição ..."`, `"detalhes: ..."`.
       - `dueAt` (opcional): tentar `timeParser.parseDateTime(text)` e, se nulo, `timeParser.parseDateOnly(text)` (ex.: `"até amanhã"`, `"para sexta"`, `"até 20/12"`).
     - Persistir via `dataStore.addTask(title, description: description, dueAt: dueAt, status: TaskStatus.inProgress)`.
     - Responder com confirmação clara contendo título, prazo (se houver), descrição (se houver) e menção explícita a **Minhas Tarefas**:
       - Ex.: *"Tarefa adicionada em **Minhas Tarefas** (Em Andamento): **Estudar Flutter** (prazo: 04/12/2026)."*
   - **Regra de agendamento de Compromissos (`add_event` → `Agenda e Alarmes`):**
     - Reconhecer variações naturais em PT-BR:
       - `agendar`, `agende`, `agenda`, `marcar`, `marque`, `marca` + (`compromisso`, `reunião`, `reuniao`, `consulta`, `evento`, `dentista`, `médico`, `medico`, `encontro`, `aula`, `entrevista`, etc.) ou `colocar/adicionar/criar` + `(evento|compromisso)` / `na agenda`.
       - Também qualquer frase começando (após prefixo opcional `"lori"`, `"pode"`, `"quero"`) com `agendar`/`agende`/`marcar compromisso`/`marque um compromisso`/`criar evento`.
     - Extrair `startsAt`:
       - Usar `timeParser.parseDateTime(text)`.
       - Se o usuário informou **data sem hora** (ex.: `"agendar dentista amanhã"`), usar `PendingAction(tool: 'add_event', step: 'clarify_time', ...)` perguntando o horário (ex.: *"Para qual horário você quer agendar **Dentista** (amanhã)?"*) em vez de inventar silenciosamente `now + 1h`!
       - Se o horário for ambíguo (ex.: `"às 7"` sem manhã/noite), usar `PendingAction(tool: 'add_event', step: 'clarify_period', ...)` com chips `['Manhã', 'Noite']`, exatamente como no fluxo de alarme!
       - Se não houver nem data nem hora, perguntar data e horário via `PendingAction(tool: 'add_event', step: 'clarify_datetime', ...)`.
     - Extrair título limpo (removendo verbos de comando, conectivos e expressões temporais redundantes, capitalizando a primeira letra; fallback `'Compromisso'`).
     - Persistir via `dataStore.addEvent(title, eventStart, notes: notes)`.
     - Responder confirmando título, data formatada (`dd/MM/yyyy`) e horário (`HH:mm`), informando que o compromisso foi salvo em **Agenda e Alarmes → Seus Compromissos**.
   - **Atualizar `tryHandleLlmToolCall(String llmOutput)` (`lib/actions/action_router.dart:269-333`):**
     - Adicionar **`case 'add_event':`** aceitando `title`, `starts_at` (ISO-8601 ou texto PT-BR via `timeParser`), `ends_at` (opcional), `notes` (opcional) → persiste via `dataStore.addEvent(...)` e retorna mensagem de confirmação real!
     - Atualizar **`case 'add_task':`** aceitando `title`, `description` (opcional) e `due_at` (opcional, ISO-8601 ou texto PT-BR via `timeParser`) → persiste via `dataStore.addTask(...)` com `TaskStatus.inProgress`.
3. **Atualizar `PersonaProvider` (`lib/domain/persona/persona_provider.dart`):**
   - Adicionar ao `defaultSystemPrompt` instruções curtas, diretas e fáceis para modelos pequenos (Qwen3 0.6B/1.7B) sobre as ferramentas suportadas:
     - Formato: `<tool>{"name":"...","args":{...}}</tool>` (somente o bloco JSON quando precisar executar uma ação que não foi capturada pelas regras diretas).
     - Ferramentas listadas brevemente: `add_task` (`title`, `description?`, `due_at?`), `add_event` (`title`, `starts_at`, `notes?`), `set_alarm` (`hour`, `minute`), `dismiss_alarm` (`hour?`, `minute?`, `label?`, `all?`), `set_timer` (`seconds`), `dismiss_timer` (`{}`).
     - **Regra explícita anti-alucinação:** *"Nunca diga que criou uma tarefa, agendou um compromisso ou configurou/desativou um alarme ou timer sem emitir o bloco `<tool>...</tool>`. Se faltar informação (como horário ou título), pergunte ao usuário."*
4. **Testes (`test/actions_and_time_parser_test.dart` e `test/prompt_and_chat_test.dart`):**
   - Testar `PtBrTimeParser`: `"15/12 às 14h"`, `"dia 20 às 9h30"`, `"10 de dezembro"`, `"até amanhã"`.
   - Testar agendamento natural pelo chat:
     - `"Lori, pode agendar um compromisso no dentista amanhã às 14h?"` → salva em `db.listEvents()` com título limpo (`Dentista` / `Compromisso no dentista`) e data/hora correta.
     - `"Marque uma reunião sexta às 10h30"` → salva em `db.listEvents()`.
     - Fallback `<tool>{"name":"add_event","args":{"title":"Consulta","starts_at":"2026-11-18T15:00:00"}}</tool>` vindo do `FakeEngine` → salva em `db.listEvents()`.
   - Testar criação de tarefa natural pelo chat:
     - `"Lori, cria uma tarefa para revisar o relatório até amanhã"` → salva em `db.listTasks(onlyPending: true)` com `status == TaskStatus.inProgress` e `dueAt != null`.
     - `"Adicionar tarefa comprar café com descrição torra média"` → salva `title` e `description`.
     - Fallback `<tool>{"name":"add_task","args":{"title":"Estudar Dart","description":"Capítulo 4","due_at":"amanhã"}}</tool>` → salva corretamente no banco.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/actions/pt_br_time_parser.dart lib/actions/action_router.dart lib/domain/persona/persona_provider.dart test/actions_and_time_parser_test.dart test/prompt_and_chat_test.dart
  git commit -m "feat(actions,chat): fix agenda event scheduling and enable rich task creation from chat"
  ```

---

### Etapa 6 — Estratégia completa para desativar/cancelar alarmes e timers pela Lori

#### Contexto Técnico do Android (leia antes de implementar)
No Android, o acesso ao Relógio do sistema ocorre por intents da classe `android.provider.AlarmClock` (com a permissão `com.android.alarm.permission.SET_ALARM`, já declarada no `AndroidManifest.xml`):

- **`android.intent.action.DISMISS_ALARM`** (API 23+):
  - Aceita `android.intent.extra.alarm.SEARCH_MODE` com os valores oficiais:
    - `'android.time'` + `HOUR` + `MINUTES` (descarta/desativa alarme de horário específico)
    - `'android.label'` + `MESSAGE` (descarta/desativa por rótulo)
    - `'android.next'` (descarta/desativa o próximo alarme)
    - `'android.all'` (descarta/desativa todos os alarmes)
- **`android.intent.action.DISMISS_TIMER`** (API 26+): descarta um timer ativo/tocando.
- **`android.intent.action.SHOW_ALARMS`** (API 19+): abre diretamente a aba de alarmes do app Relógio.
- **`android.intent.action.SHOW_TIMERS`** (API 26+): abre diretamente a aba de timers do app Relógio.

**Limitação conhecida entre fabricantes Android (OEMs):**
Apps de terceiros não têm permissão de leitura/escrita no banco privado do Relógio do sistema. No **Google Clock** (Android padrão/Pixel/Motorola/Emulador), `DISMISS_ALARM` funciona diretamente (para alarmes tocando, em soneca ou próximo alarme, e alguns OEMs também aceitam horário/rótulo). Porém, em alguns aparelhos (ex.: certas versões de Samsung Clock / MIUI), `DISMISS_ALARM` ou `DISMISS_TIMER` pode **não ter uma Activity correspondente** (`canResolveActivity() == false`) ou exigir confirmação manual na tela do Relógio.

#### Estratégia em 3 Camadas (Resiliente e Honesta)
1. **Camada 1 — Visibilidade de intents no Android 11+ (`AndroidManifest.xml`):**
   - Declarar `DISMISS_ALARM`, `DISMISS_TIMER`, `SHOW_ALARMS` e `SHOW_TIMERS` dentro de `<queries>`.
2. **Camada 2 — `SystemIntentLauncher` com verificação prévia e fallback automático:**
   - Criar `enum ClockActionOutcome { dismissed, openedClockApp, unavailable }`.
   - Adicionar ao `SystemIntentLauncher`:
     - `Future<ClockActionOutcome> dismissAlarm({int? hour, int? minute, String? label, bool all = false});`
     - `Future<ClockActionOutcome> dismissTimer();`
     - `Future<bool> showAlarms();`
     - `Future<bool> showTimers();`
   - Na implementação `AndroidSystemIntentLauncher`:
     - **Para `dismissAlarm`:**
       1. Montar `AndroidIntent(action: 'android.intent.action.DISMISS_ALARM', arguments: ...)`:
          - Se `all == true` → `'android.intent.extra.alarm.SEARCH_MODE': 'android.all'`.
          - Senão se `hour != null` → `'android.intent.extra.alarm.SEARCH_MODE': 'android.time'`, `'android.intent.extra.alarm.HOUR': hour`, `'android.intent.extra.alarm.MINUTES': minute ?? 0`.
          - Senão se `label != null && label.isNotEmpty` → `'android.intent.extra.alarm.SEARCH_MODE': 'android.label'`, `'android.intent.extra.alarm.MESSAGE': label`.
          - Senão → `'android.intent.extra.alarm.SEARCH_MODE': 'android.next'`.
          - Incluir `'android.intent.extra.alarm.SKIP_UI': false` (ou `true` se desejado; `false` é mais confiável quando o OEM precisa mostrar o alarme a confirmar, enquanto `true` tenta silenciosamente — recomenda-se tentar `DISMISS_ALARM` e, se `canResolveActivity() != true` ou lançar `PlatformException`, fazer **fallback automático** para `showAlarms()`!).
       2. Checar `final canDismiss = await intent.canResolveActivity() ?? false;`.
       3. Se `canDismiss`: tentar `await intent.launch();` → retornar `ClockActionOutcome.dismissed`.
       4. Se `!canDismiss` ou `catch (_)`: chamar `await showAlarms();` → se abrir, retornar `ClockActionOutcome.openedClockApp`; senão `ClockActionOutcome.unavailable`.
     - **Para `dismissTimer`:**
       1. Montar `AndroidIntent(action: 'android.intent.action.DISMISS_TIMER')`.
       2. Checar `canResolveActivity()`; se suportado e `launch()` suceder, retornar `ClockActionOutcome.dismissed`.
       3. Caso contrário, fazer fallback automático para `showTimers()` (`android.intent.action.SHOW_TIMERS`) → retornar `ClockActionOutcome.openedClockApp` ou `ClockActionOutcome.unavailable`.
3. **Camada 3 — Rastreamento local leve + Precedência de Regras no `ActionRouter`:**
   - **Precedência crítica no `ActionRouter.routeUserMessage()`:**
     - As regras de **desativar/cancelar/parar/apagar/desligar/remover/silenciar** alarme ou timer DEVEM ser avaliadas **ANTES** das regras de **criar** alarme ou timer!
     - Regex de verbos de desativação:
       ```dart
       r'\b(desativar|desative|desativa|desligar|desligue|desliga|cancelar|cancele|cancela|apagar|apague|apaga|remover|remova|excluir|exclua|parar|pare|para|silenciar|silencie|dispensar|dispense|tirar|tire)\b'
       ```
   - **Rastreamento local leve (em `app_settings` ou memória/tabela):**
     - Ao criar um alarme via `set_alarm`, registrar o último alarme criado pela Lori (ex.: chave `last_lori_alarm` em `app_settings` com JSON `{"hour": 7, "minute": 0, "label": "..."}`).
     - Se o usuário pedir *"desativar o alarme"* sem especificar horário nem *"todos"*:
       - Se existir `last_lori_alarm` recente, usar `dismissAlarm(hour: ..., minute: ...)` (ou se não existir, usar `dismissAlarm()` com `SEARCH_MODE = 'android.next'`).
     - Se o usuário pedir *"desativar o alarme das 7h"* → extrair `07:00` via `PtBrTimeParser` e chamar `dismissAlarm(hour: 7, minute: 0)`.
     - Se o usuário pedir *"desativar todos os alarmes"* → chamar `dismissAlarm(all: true)`.
     - Se o usuário pedir *"desativar/cancelar/parar o timer"* ou *"cronômetro"* → chamar `dismissTimer()`.
   - **Respostas claras e honestas + Quick Reply de apoio:**
     - `ClockActionOutcome.dismissed`:
       - Alarme: *"Enviei o comando para desativar o alarme das 07:00 no Relógio do Android. Se o seu aparelho pedir confirmação ou não desligar automaticamente, você pode abrir a lista abaixo."* + Quick Reply opcional `['Abrir alarmes']` (resolvido via `PendingAction(tool: 'open_clock', step: 'show_alarms', ...)`).
       - Timer: *"Enviei o comando para cancelar o timer no Relógio do Android."* + Quick Reply opcional `['Abrir timers']`.
     - `ClockActionOutcome.openedClockApp`:
       - *"O app de Relógio deste aparelho não permite desativar diretamente em segundo plano, então abri a lista de alarmes/timers para você desligar com um toque."*
     - `ClockActionOutcome.unavailable`:
       - *"Não encontrei um app de Relógio compatível neste aparelho para gerenciar alarmes/timers."*
   - **Fallback LLM (`tryHandleLlmToolCall`):**
     - Adicionar `case 'dismiss_alarm':` e `case 'dismiss_timer':`.
   - **Atalho útil na `AgendaScreen`:**
     - Opcionalmente adicionar um botão discreto `"Ver alarmes"` / `"Ver timers"` na seção `ATALHOS DO RELÓGIO ANDROID` chamando `launcher.showAlarms()` / `launcher.showTimers()`.

#### Arquivos a alterar
- `android/app/src/main/AndroidManifest.xml`
- `lib/actions/tools/lori_tools.dart`
- `lib/actions/action_router.dart`
- `lib/features/agenda/agenda_screen.dart` *(opcional: atalho para abrir alarmes/timers)*
- `test/actions_and_time_parser_test.dart`
- `test/prompt_and_chat_test.dart` *(atualizar `_NoOpIntentLauncher` com os novos métodos da interface)*

#### Testes obrigatórios desta etapa
- `"desativar alarme das 7h"` **NÃO** chama `setAlarm`; chama `dismissAlarm(hour: 7, minute: 0)`.
- `"cancelar todos os alarmes"` chama `dismissAlarm(all: true)`.
- `"desligar o alarme"` (sem horário) chama `dismissAlarm(...)` com o último alarme ou `android.next`.
- `"parar o timer"` / `"cancelar cronômetro"` **NÃO** chama `setTimer`; chama `dismissTimer()`.
- Testar os 3 resultados de `ClockActionOutcome` (`dismissed`, `openedClockApp`, `unavailable`), verificando as mensagens adequadas e a resolução do Quick Reply `'Abrir alarmes'` / `'Abrir timers'`.
- Testar `<tool>{"name":"dismiss_alarm","args":{"hour":7,"minute":0}}</tool>` e `<tool>{"name":"dismiss_timer","args":{}}</tool>`.

#### Critérios de aceite e Commit
- `dart analyze` sem erros/avisos e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add android/app/src/main/AndroidManifest.xml lib/actions/tools/lori_tools.dart lib/actions/action_router.dart lib/features/agenda/agenda_screen.dart test/actions_and_time_parser_test.dart test/prompt_and_chat_test.dart
  git commit -m "feat(actions,clock): add alarm and timer dismissal strategy with Android clock fallback"
  ```

---

### Etapa 7 — Documentação arquitetural e validação final do APK

#### Objetivo
Registrar todas as novas decisões arquiteturais, validar build Android completo e verificar todos os fluxos ponta a ponta.

#### Arquivos a alterar
- `docs/DECISIONS.md`
- `docs/PROGRESS.md`

#### O que fazer
1. Atualizar `docs/DECISIONS.md` documentando:
   - Migração SQLite v1 → v2 (`tasks` com `description`, `status`, `completed_at`).
   - Separação de responsabilidades entre `Minhas Tarefas` (To-Do List com histórico e agrupamento por data de criação) e `Agenda e Alarmes` (compromissos + Relógio Android).
   - Estratégia em 3 camadas para `DISMISS_ALARM` / `DISMISS_TIMER` com fallback para `SHOW_ALARMS` / `SHOW_TIMERS` devido às diferenças de OEMs Android.
   - Regras híbridas flexíveis no `ActionRouter` + regra anti-alucinação no `PersonaProvider`.
2. Atualizar `docs/PROGRESS.md` adicionando seção **"Pós-APK v1 — Correções e Melhorias"** com checklist marcado.
3. Executar validação completa:
   - `dart analyze` → **0 erros e 0 avisos**
   - `flutter test` → **todos os testes verdes**
   - `dart run tool/build_catalog.dart --check` → **aprovado**
   - `flutter build apk --debug` → **compila sem erros**

#### Commit final
```bash
git add docs/DECISIONS.md docs/PROGRESS.md
git commit -m "docs: record v1 post-APK improvements, task lifecycle and clock dismissal decisions"
```

---

## 5. Checklist de QA Manual no APK (Pós-Implementação)

Após concluir todas as etapas e gerar o novo APK, valide no aparelho/emulador:

- [ ] **Chat limpo:** Abrir o chat pela primeira vez (instalação limpa) → não há nenhuma mensagem prévia de alarme às 7h da manhã.
- [ ] **Input expansível:** Digitar um texto de 10+ linhas no chat → a caixa cresce verticalmente até ~5 linhas sem invadir a tela e exibe barra de scroll vertical para rolar e revisar o texto antes de enviar; após enviar, volta para 1 linha.
- [ ] **Minhas Tarefas — Criar:** Abrir `Minhas Tarefas` na Home → tocar em **Criar** → abre modal com Nome, Descrição (opcional), Prazo (opcional) e Status; criar tarefa e confirmar que aparece em **Em Andamento** abaixo do rótulo de data de criação.
- [ ] **Minhas Tarefas — Histórico e Gap:** Marcar uma tarefa como **Feito** e outra como **Não concluído** → ambas somem da aba **Em Andamento** e aparecem na aba **Histórico** com seus respectivos badges; confirmar filtro padrão por **Data de criação** com rótulo da data e gap visível entre dias distintos.
- [ ] **Criar tarefa pelo chat:** No chat, pedir *"Lori, cria uma tarefa para estudar Flutter até amanhã"* → Lori confirma e a tarefa aparece em `Minhas Tarefas` (aba `Em Andamento`).
- [ ] **Agendar compromisso pelo chat:** No chat, pedir *"Lori, pode agendar dentista amanhã às 15h?"* → Lori confirma e o compromisso aparece imediatamente em `Agenda e Alarmes → Seus Compromissos`.
- [ ] **Desativar alarme e timer pela Lori:** Criar um alarme/timer pelo chat e depois pedir *"desativar alarme das 7h"* e *"cancelar timer"* → a Lori dispara a desativação no Relógio do Android (ou abre a tela de alarmes/timers automaticamente com aviso transparente caso o Relógio do fabricante bloqueie ação silenciosa).
