# AGENT_GUIDE — Correções v1.2 (Hero Responsivo, Controle de Timer e CRUD Semântico de Tarefas)

> **Objetivo:** Orientar um agente de desenvolvimento na implementação limpa, modular, testada e documentada de 3 correções/melhorias identificadas nos testes do app **Lori**:
> 1. Eliminar a sobreposição entre a mascote/logotipo e os textos no banner inicial (`HomeScreen`) com responsividade universal.
> 2. Permitir **pausar, retomar e encerrar** timers pelo chat da Lori de forma real e confiável.
> 3. Habilitar **CRUD completo de tarefas** (`Criar`, `Listar`, `Editar`, `Alterar Status` e `Excluir`) via chat com compreensão semântica de variações linguísticas em PT-BR.
>
> **Observações importantes de execução:**
> - Trabalhe **uma etapa por vez, em ordem**.
> - Ao final de cada etapa, valide com `dart analyze` (**0 erros/avisos**) e `flutter test` (**100% verde**) e faça **1 commit atômico** seguindo Conventional Commits em inglês.
> - **Não é necessário compilar um novo APK** nesta rodada (valide via `dart analyze` e `flutter test`).

---

## 1. Diagnóstico das Causas Raiz no Código Atual

| # | Problema Relatado | Causa Raiz Atual no Código | Etapa(s) |
|---|---|---|---|
| 1 | A imagem/logotipo da Lori fica por cima dos textos (`Lori` e `SUA ASSISTENTE LOCAL, SEMPRE COM VOCÊ`) na tela inicial | Em `_LoriHeroBanner` (`lib/features/home/home_screen.dart:298-382`), um `Stack` posiciona a mascote em `left: 4, width: 185` (ocupando `4..189 px`) e o bloco de texto em **`left: 154, right: 0`**, gerando **35 px de sobreposição fixa** em qualquer largura de tela. Além disso, `heroHeight` (`home_screen.dart:107-108`) ignora a largura da tela e o texto não escala proporcionalmente. | **Etapa 1** |
| 2 | O alarme desativa pelo chat, mas o timer não consegue ser pausado nem encerrado pelo chat | (a) A regex `hasDismissVerb` (`lib/actions/action_router.dart:302-304`) **não inclui** verbos como `pausar/pause`, `encerrar/encerre`, `finalizar/finalize`, `terminar/termine` ou `retomar`; (b) No Android (`AlarmClock`), **não existe** intent pública `PAUSE_TIMER`, e `ACTION_DISMISS_TIMER` só descarta timers que **já terminaram e estão tocando** — quando chamado para um timer ainda em contagem regressiva, o Google Clock aceita o intent silenciosamente sem pausar nem encerrar; (c) A Lori não controla o ciclo de vida do timer criado (delega via `SET_TIMER` sem handle/ID). | **Etapa 2** |
| 3 | O chat cria tarefas, mas não consegue marcá-las como `Feito` / `Não concluído`, editá-las ou excluí-las, nem compreender variações como `"marque como concluído"` → `Feito` | (a) `ToolDataStore` (`lib/actions/tools/lori_tools.dart:237-276`) não expõe `updateTask`, `deleteTask` nem busca normalizada por título; (b) `ActionRouter` (`lib/actions/action_router.dart`) só implementa `add_task` e listagem simples de pendentes — faltam comandos de atualização de status, edição, exclusão, listagem filtrada e desambiguação; (c) Não existe normalizador semântico PT-BR para mapear sinônimos (*"concluído"*, *"finalizado"*, *"já fiz"* → `Feito`; *"não consegui"*, *"fracassou"* → `Não concluído`; *"reabrir"* → `Em Andamento`), e o LLM local não recebe o resumo das tarefas existentes para resolver referências livres. | **Etapas 3 e 4** |

---

## 2. Regras Obrigatórias de Engenharia, Documentação e Git

1. **Idioma:** UI, mensagens ao usuário e system prompt em **português do Brasil (`pt-BR`)**; código, nomes de símbolos, Dartdoc (`///`) e mensagens de commit em **inglês**.
2. **Design System:** use exclusivamente tokens de `LoriTokens` (`lib/core/theme/app_tokens.dart`) e estilos de `LoriTypography` (`lib/core/theme/app_typography.dart`). Nunca hardcode cores ou sombras literais.
3. **Separação em camadas:** mantenha lógica de timer (`lib/domain/`), semântica/matching de tarefas (`lib/actions/`) e persistência (`lib/data/`) totalmente desacopladas dos widgets (`lib/features/`).
4. **Documentação de código:** adicione Dartdoc (`///`) claro em todas as classes, enums, métodos públicos e decisões não óbvias criados ou modificados.
5. **Qualidade antes de cada commit:** execute `dart analyze` (**0 problemas**) e `flutter test` (**100% verde**).
6. **Versionamento:** **1 commit atômico por etapa** (Conventional Commits). **Não** execute `flutter build apk`.

---

## 3. Plano de Implementação (Etapa por Etapa)

---

### Etapa 1 — Responsividade Universal do Hero Banner na `HomeScreen`

#### Objetivo
Reestruturar `_LoriHeroBanner` em `lib/features/home/home_screen.dart` para que mascote, halo luminoso, wordmark (`Lori`) e slogan (`SUA ASSISTENTE LOCAL, SEMPRE COM VOCÊ`) escalem proporcionalmente em **qualquer** tamanho de tela (celulares compactos de 320 dp, intermediários de 360–412 dp, telas grandes, landscape e tablets) com **zero sobreposição**.

#### Arquivos a alterar
- `lib/features/home/home_screen.dart`
- `test/widget_test.dart`

#### O que fazer
1. **Substituir o `Stack` com `Positioned(left: 154)` fixo por `LayoutBuilder` + `Row` proporcional em `_LoriHeroBanner`:**
   - Calcular altura do hero no `LayoutBuilder` principal de `HomeScreen` levando em conta **largura e altura** da viewport:
     ```dart
     final heroHeight = (constraints.maxWidth * 0.48).clamp(
       148.0,
       isCompact ? 180.0 : 228.0,
     );
     ```
   - Dentro de `_LoriHeroBanner`, usar `LayoutBuilder` para calcular medidas relativas a `constraints.maxWidth` e `constraints.maxHeight`:
     - **Largura reservada para a mascote:** `mascotBoxWidth = (maxWidth * 0.42).clamp(108.0, 210.0)` (e nunca maior que `maxHeight * 0.98`, garantindo proporção harmônica em landscape/tablets).
     - **Gap horizontal proporcional entre mascote e texto:** `gap = (maxWidth * 0.035).clamp(10.0, 20.0)`.
     - **Bloco esquerdo (Mascote + Halo circular isolados):**
       - Um `SizedBox(width: mascotBoxWidth, height: maxHeight)` contendo um `Stack(alignment: Alignment.bottomCenter)` **apenas para o círculo luminoso e a imagem `assets/images/lori_hero.png`**:
         - O círculo luminoso usa `AspectRatio(aspectRatio: 1)` centralizado/limitado ao interior de `mascotBoxWidth` (ex.: diâmetro = `min(mascotBoxWidth * 0.94, maxHeight * 0.92)`), sem jamais vazar para a coluna da direita.
         - A imagem `assets/images/lori_hero.png` usa `fit: BoxFit.contain`, `alignment: Alignment.bottomCenter`, com `Key('lori_hero_mascot')` para validação geométrica em teste.
     - **Espaçamento explícito:** `SizedBox(width: gap)`.
     - **Bloco direito (`Expanded` — Wordmark + Slogan):**
       - `Expanded` com `Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center)`:
         - **Wordmark (`assets/images/lori_wordmark.png`):** envolto em `ConstrainedBox(constraints: BoxConstraints(maxHeight: (maxHeight * 0.30).clamp(34.0, 66.0)))` + `Align(alignment: Alignment.centerLeft)` com `fit: BoxFit.contain` e `Key('lori_hero_wordmark')`. No `errorBuilder`, usar `FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, ...)` para o texto `'Lori'`.
         - **Gap vertical proporcional:** `SizedBox(height: (maxHeight * 0.04).clamp(4.0, 10.0))`.
         - **Slogan (`'SUA ASSISTENTE LOCAL,\nSEMPRE COM VOCÊ'`):** usar `FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, ...)` contendo o `Text` com `LoriTypography.heroSlogan.copyWith(fontSize: (maxWidth * 0.038).clamp(11.5, 16.0))` e `Key('lori_hero_slogan')`. Isso garante que mesmo em telas de 320 dp ou com escala de fonte de acessibilidade aumentada, o slogan jamais estoure a largura nem encoste na mascote.
   - Em telas muito largas (`maxWidth > 600`), centralizar o conteúdo do banner ou limitar a largura máxima do `Row` com `Align` + `ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560))` para que mascote e texto não fiquem excessivamente separados.
2. **Testes geométricos de regressão (`test/widget_test.dart`):**
   - Adicionar widget test validando `HomeScreen` em 4 viewports distintas:
     - Compacto estreito: `Size(320, 640)`
     - Compacto padrão: `Size(360, 640)`
     - Smartphone padrão: `Size(412, 915)`
     - Tablet / largo: `Size(800, 1280)`
   - Em **todas** as 4 resoluções:
     - Verificar que não ocorre `RenderFlex overflow`.
     - Obter `Rect` via `tester.getRect(...)` de `Key('lori_hero_mascot')`, `Key('lori_hero_wordmark')` e `Key('lori_hero_slogan')`.
     - Asserção matemática obrigatória:
       - `expect(mascotRect.right, lessThanOrEqualTo(wordmarkRect.left));`
       - `expect(mascotRect.right, lessThanOrEqualTo(sloganRect.left));`

#### Critérios de aceite e Commit
- `dart analyze` sem problemas e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/features/home/home_screen.dart test/widget_test.dart
  git commit -m "fix(home-ui): make hero banner layout fully responsive without mascot-text overlap"
  ```

---

### Etapa 2 — Controle Completo de Timer pelo Chat (Iniciar, Pausar, Retomar, Encerrar e Consultar)

#### Contexto Técnico (Por que apenas `DISMISS_TIMER` não resolve)
No Android, a API pública `android.provider.AlarmClock`:
1. **Não oferece** nenhuma intent `PAUSE_TIMER` nem `RESUME_TIMER`.
2. Define `ACTION_DISMISS_TIMER` apenas para descartar um timer que **já expirou e está tocando**; para um timer em contagem regressiva no Google Clock, `DISMISS_TIMER` é aceito sem erro (`canResolveActivity() == true`), mas **não pausa nem cancela** o timer ativo.
3. **Armadilha a evitar:** se a Lori iniciar um timer no Relógio Android (`SET_TIMER`) **e** também iniciar um timer interno, ao pausar/encerrar pelo chat o timer do Relógio Android continuará rodando e disparará depois.

Por isso, timers iniciados pelo chat da Lori devem ser gerenciados por um **serviço próprio controlável (`LoriTimerService`)**, mantendo o fallback honesto para `SHOW_TIMERS` quando não houver timer ativo na Lori (ex.: um timer criado manualmente no app Relógio do sistema).

#### Arquivos a criar / alterar
- `lib/domain/timer_service.dart` *(novo — `LoriTimerService`, `LoriTimerState`, `LoriTimerStatus`)*
- `lib/core/di/app_providers.dart` *(registrar `loriTimerServiceProvider` e injetar no `ActionRouter`)*
- `lib/actions/action_router.dart` *(regras PT-BR e `<tool>` para iniciar, pausar, retomar, encerrar e consultar timer)*
- `lib/domain/persona/persona_provider.dart` *(adicionar `pause_timer`, `resume_timer` e `timer_status` no prompt)*
- `lib/features/chat/chat_screen.dart` *(exibir barra/pill discreta ao vivo quando houver timer ativo/pausado, com botões Pausar/Retomar e Encerrar, e alerta sonoro/háptico/visual ao concluir)*
- `test/actions_and_time_parser_test.dart`
- `test/prompt_and_chat_test.dart`
- `test/timer_service_test.dart` *(novo — testes unitários do ciclo de vida do timer)*

#### O que fazer
1. **Criar `lib/domain/timer_service.dart`:**
   - Definir:
     ```dart
     enum LoriTimerStatus { idle, running, paused, finished }

     class LoriTimerState {
       final LoriTimerStatus status;
       final String label;
       final Duration totalDuration;
       final Duration remaining;
       final DateTime? endsAt;
       // ...
     }
     ```
   - Implementar `LoriTimerService` (estendendo `ChangeNotifier` ou expondo `Stream<LoriTimerState>` + getter `state`) com injeção de `AppClock` (para 100% de testabilidade determinística sem `Future.delayed` frágil!):
     - `LoriTimerState start(Duration duration, {String label = 'Lori Timer'})`: cancela eventual timer anterior, calcula `endsAt = clock.now().add(duration)`, inicia `Timer.periodic(const Duration(seconds: 1), ...)` e recalcula `remaining` sempre a partir de `endsAt.difference(clock.now())` (garante precisão exata mesmo se o app for minimizado e reaberto!).
     - `LoriTimerState? pause()`: se `status == running`, congela `remaining = max(Duration.zero, endsAt.difference(clock.now()))`, cancela o `Timer` periódico, muda para `LoriTimerStatus.paused` e retorna o novo estado (ou `null` se não houver timer rodando).
     - `LoriTimerState? resume()`: se `status == paused` e `remaining > Duration.zero`, recalcula `endsAt = clock.now().add(remaining)`, retoma o `Timer.periodic`, muda para `LoriTimerStatus.running` e retorna o novo estado.
     - `bool cancel()`: se `status == running || status == paused || status == finished`, interrompe o `Timer`, limpa para `LoriTimerStatus.idle` e retorna `true`; senão retorna `false`.
     - `void acknowledgeFinished()`: limpa estado `finished` após o usuário dispensar o aviso.
     - `dispose()`: cancela o `Timer` periódico e libera recursos.
   - Persistência opcional leve via `AppDatabase.setSetting('active_lori_timer', ...)` (ou recuperação em memória na sessão) para sobreviver à navegação entre telas (Home ↔ Chat ↔ Agenda).
2. **Injetar `LoriTimerService` em `lib/core/di/app_providers.dart` e `ActionRouter`:**
   - Registrar `loriTimerServiceProvider = Provider<LoriTimerService>((ref) { ... ref.onDispose(service.dispose); return service; });`.
   - Adicionar `final LoriTimerService? timerService;` (com default interno ou obrigatório via DI) no `ActionRouter`.
3. **Atualizar regras PT-BR e `<tool>` no `ActionRouter` (`lib/actions/action_router.dart`):**
   - **Precedência:** manter todas as ações de controle de timer (**pausar**, **retomar**, **encerrar/cancelar/parar/desativar**, **consultar status**) **ANTES** da regra de criação de timer!
   - **Pausar timer:**
     - Verbos: `pausar`, `pause`, `pausa`, `congelar`, `congele`, `segurar`, `segure`, `dar uma pausa`, `colocar em pausa` + `(timer|cron[ôo]metro|contagem)`.
     - Se `timerService` está `running`: chama `timerService.pause()` e responde:
       - *"Timer pausado com **MM:SS** restantes."* + `quickReplies: const ['Retomar timer', 'Encerrar timer']` + `PendingAction(tool: 'timer_control', step: 'paused_actions')`.
     - Se `timerService` já está `paused`: avisa que já está pausado com o tempo restante e oferece `['Retomar timer', 'Encerrar timer']`.
     - Se **não** há timer ativo na Lori (`idle`): informa honestamente que não há um timer da Lori em execução e faz fallback abrindo `showTimers()` (ou oferecendo Quick Reply `'Abrir timers'`) caso o timer tenha sido criado no app Relógio do sistema!
   - **Retomar timer:**
     - Verbos: `retomar`, `retome`, `retoma`, `continuar`, `continue`, `continua`, `despausar`, `despause`, `voltar` + `(timer|cron[ôo]metro|contagem)` (ou resposta ao chip `'Retomar timer'`).
     - Se `timerService` está `paused`: chama `timerService.resume()` e responde *"Timer retomado! Faltam **MM:SS**."*
     - Senão: avisa que não há timer pausado no momento.
   - **Encerrar / Cancelar / Parar / Desativar timer:**
     - Expandir `hasDismissVerb` para incluir: `encerrar`, `encerre`, `encerra`, `finalizar`, `finalize`, `finaliza`, `terminar`, `termine`, `termina`, `interromper`, `interrompa`, `fechar`, `feche`, `zerar`, `zere`, `resetar`, `resete` (além dos existentes `desativar`, `desligar`, `cancelar`, `apagar`, `remover`, `excluir`, `parar`, `pare`, `silenciar`, `dispensar`, `tirar`).
     - Se `timerService` está `running`, `paused` ou `finished`: chama `timerService.cancel()` e responde *"Pronto! O timer foi encerrado."*
     - Se `timerService` está `idle`: mantém o fallback para o Relógio Android (`intentLauncher.dismissTimer()` / `showTimers()`), garantindo suporte também a timers externos do sistema!
   - **Consultar tempo restante do timer:**
     - Frases como *"quanto tempo falta no timer?"*, *"status do timer"*, *"como está o timer?"* → responde com o tempo restante formatado (`MM:SS` ou `HH:MM:SS`) e estado (`em andamento` / `pausado`).
   - **Criar / iniciar timer:**
     - Ao receber *"timer de 10 minutos"*, inicia no `timerService.start(duration)` (em vez de mandar sem controle para o Relógio externo) e responde *"Pronto! Iniciei um timer de 10 minutos."* + `quickReplies: const ['Pausar timer', 'Encerrar timer']` (resolvidos via `PendingAction(tool: 'timer_control', ...)` — lembrando de aceitar apenas os textos exatos dos chips para não interceptar novos comandos!).
     - Se o usuário pedir explicitamente *"no relógio do android"* (ex.: *"timer de 5 minutos no relógio"*), mantém o disparo via `intentLauncher.setTimer(...)`.
   - **Fallback LLM (`tryHandleLlmToolCall`):**
     - Suportar `set_timer`, `pause_timer`, `resume_timer`, `dismiss_timer` e `timer_status`.
4. **Banner/Pill de Timer Ativo na `ChatScreen` (`lib/features/chat/chat_screen.dart`):**
   - Ouvir `ref.watch(loriTimerServiceProvider)` (via `ListenableBuilder` ou `StreamBuilder`).
   - Quando `state.status != LoriTimerStatus.idle`, exibir uma faixa compacta logo abaixo do cabeçalho da `ChatScreen` (usando `LoriTokens.surface` + borda `LoriTokens.borderAccent`) mostrando:
     - Ícone `Icons.timer_outlined` + contagem regressiva (`04:58`) + label (`Em andamento` / `Pausado` / `Tempo esgotado!`).
     - Botão compacto **Pausar** / **Retomar** e botão **Encerrar**.
   - Quando o timer atingir `LoriTimerStatus.finished`, disparar `SystemSound.play(SystemSoundType.alert)` + `HapticFeedback.heavyImpact()` e mostrar aviso visível com botão **"Dispensar"**.
5. **Testes (`test/timer_service_test.dart`, `test/actions_and_time_parser_test.dart`, `test/prompt_and_chat_test.dart`):**
   - `test/timer_service_test.dart`: testar `start`, avanço de tempo com `AppClock` controlado, `pause` congelando `remaining`, `resume` retomando do tempo exato, `cancel` voltando para `idle` e transição para `finished`.
   - `test/actions_and_time_parser_test.dart`:
     - Fluxo completo no chat: `"timer de 5 minutos"` → `"pausar o timer"` → `"retomar o timer"` → `"encerrar o timer"`.
     - Verificar que `"encerrar cronômetro"`, `"finalizar timer"`, `"pausar timer"` funcionam corretamente.
     - Verificar que quando não há timer ativo na Lori, `"cancelar timer"` ainda aciona o fallback `intentLauncher.dismissTimer()`.
   - `test/prompt_and_chat_test.dart`: testar `<tool>{"name":"pause_timer","args":{}}</tool>`, `<tool>{"name":"resume_timer","args":{}}</tool>` e `<tool>{"name":"dismiss_timer","args":{}}</tool>`.

#### Critérios de aceite e Commit
- `dart analyze` sem problemas e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/domain/timer_service.dart lib/core/di/app_providers.dart lib/actions/action_router.dart lib/domain/persona/persona_provider.dart lib/features/chat/chat_screen.dart test/timer_service_test.dart test/actions_and_time_parser_test.dart test/prompt_and_chat_test.dart
  git commit -m "feat(timer,chat): add controllable in-app timer service with pause, resume and cancel via chat"
  ```

---

### Etapa 3 — Resolução Semântica de Status, Busca Normalizada de Tarefas e `ToolDataStore` Completo

#### Objetivo
Construir a infraestrutura limpa de domínio/persistência necessária para o CRUD completo de tarefas pelo chat, incluindo compreensão semântica robusta de variações linguísticas em PT-BR e matching inteligente de títulos de tarefas.

#### Arquivos a criar / alterar
- `lib/actions/task_semantics.dart` *(novo — `TaskStatusResolver`, `TaskMatcher` e normalização PT-BR)*
- `lib/actions/tools/lori_tools.dart` *(expandir `ToolDataStore` com `updateTask`, `deleteTask` e `getTaskById`)*
- `lib/data/db/app_database.dart` *(implementar os novos retornos `Future<bool>` de `updateTask` e `deleteTask`)*
- `test/task_semantics_test.dart` *(novo — testes exaustivos de sinônimos e busca)*
- `test/database_test.dart`

#### O que fazer
1. **Expandir `ToolDataStore` (`lib/actions/tools/lori_tools.dart`) e `AppDatabase` (`lib/data/db/app_database.dart`):**
   - Adicionar à interface `ToolDataStore`:
     ```dart
     /// Updates editable fields of an existing task. Returns `true` if a row was updated.
     Future<bool> updateTask(
       int id, {
       required String title,
       String? description,
       DateTime? dueAt,
       TaskStatus? status,
     });

     /// Permanently deletes a task by [id]. Returns `true` if a row was deleted.
     Future<bool> deleteTask(int id);
     ```
   - Em `AppDatabase`, alterar `updateTask(...)` e `deleteTask(...)` para retornarem `Future<bool>` (`updated > 0` / `deleted > 0`) com `@override`.
2. **Criar `lib/actions/task_semantics.dart`:**
   - **Normalizador de texto PT-BR (`normalizePtBr(String input)`):**
     - Converte para minúsculas, remove diacríticos/acentos (`áàâãä -> a`, `éèêë -> e`, `íìîï -> i`, `óòôõö -> o`, `úùûü -> u`, `ç -> c`), remove pontuação supérflua e colapsa espaços múltiplos.
   - **`TaskStatusResolver.parse(String raw)` → `TaskStatus?`:**
     - **ORDEM CRÍTICA DE AVALIAÇÃO:** testar expressões **negativas (`notCompleted`) ANTES** de expressões positivas (`done`), para que `"não concluído"` ou `"não feito"` nunca casem com `"concluído"` / `"feito"`!
     - **Mapeamento para `TaskStatus.notCompleted` ("Não concluído"):**
       - `not_completed`, `notcompleted`, `nao concluido`, `nao concluida`, `nao concluidos`, `nao concluidas`, `incompleto`, `incompleta`, `nao feito`, `nao feita`, `nao consegui`, `nao fiz`, `nao deu`, `nao realizado`, `nao realizada`, `fracassado`, `fracassada`, `fracasso`, `fracassei`, `falhou`, `falha`, `falhei`, `abandonado`, `abandonada`, `desisti`, `desistir`, `perdido`, `perdida`, `nao entregue`, `deixei de fazer`, `sem sucesso`, `cancelado`, `cancelada`.
     - **Mapeamento para `TaskStatus.inProgress` ("Em Andamento"):**
       - `in_progress`, `inprogress`, `em andamento`, `andamento`, `em progresso`, `pendente`, `ativa`, `ativo`, `aberta`, `aberto`, `reabrir`, `reaberta`, `reaberto`, `retomar`, `fazendo`, `a fazer`, `todo`, `to-do`, `desmarcar`, `voltar`, `nao terminei ainda`.
     - **Mapeamento para `TaskStatus.done` ("Feito"):**
       - `done`, `feito`, `feita`, `feitos`, `feitas`, `concluido`, `concluida`, `concluidos`, `concluidas`, `concluir`, `conclui`, `finalizado`, `finalizada`, `finalizar`, `finalizei`, `terminado`, `terminada`, `terminar`, `terminei`, `pronto`, `pronta`, `completo`, `completa`, `completado`, `completada`, `completar`, `completei`, `realizado`, `realizada`, `realizei`, `cumprido`, `cumprida`, `resolvido`, `resolvida`, `entregue`, `ja fiz`, `fiz`, `acabei`, `acabado`, `acabada`, `dar baixa`, `baixar`, `riscar`, `ticar`, `ok`.
   - **`TaskMatcher.findMatches(List<TaskItem> tasks, String rawQuery, {TaskStatus? preferredStatus})` → `List<TaskItem>`:**
     - Normaliza `rawQuery` e o título de cada tarefa com `normalizePtBr`.
     - Se `rawQuery` for um ID numérico explícito (ex.: `#2` ou `tarefa 2`), busca por `id`.
     - Senão, aplica cascata de relevância (retornando no primeiro nível com resultado):
       1. **Match exato normalizado** (`normTitle == normQuery`).
       2. **Match por substring** (`normTitle.contains(normQuery)` ou `normQuery.contains(normTitle)` quando `normTitle.length >= 3`).
       3. **Match por tokens significativos** (remove stopwords PT-BR como `a`, `o`, `as`, `os`, `de`, `do`, `da`, `dos`, `das`, `para`, `pra`, `com`, `em`, `no`, `na`, `um`, `uma`, `tarefa`, `tarefas`, `minha`, `minhas`, `essa`, `esta`, `aquela`; exige que todos os tokens da query apareçam no título ou score de sobreposição >= 60%).
     - Quando houver `preferredStatus` (ex.: `TaskStatus.inProgress` ao marcar como concluída; ou histórico ao reabrir) e o conjunto de matches contiver tarefas no status preferido, prioriza/filtra as do status preferido para evitar colisão com tarefas antigas já arquivadas!
3. **Testes (`test/task_semantics_test.dart`):**
   - Validar todas as variações linguísticas em `TaskStatusResolver.parse(...)`:
     - `"concluído"`, `"concluida"`, `"finalizada"`, `"terminei"`, `"já fiz"`, `"pronta"`, `"ok"`, `"done"` → `TaskStatus.done`.
     - `"não concluído"`, `"nao concluida"`, `"não feita"`, `"incompleta"`, `"fracassou"`, `"não consegui fazer"`, `"abandonada"`, `"not_completed"` → `TaskStatus.notCompleted`.
     - `"em andamento"`, `"pendente"`, `"reabrir"`, `"em progresso"`, `"ativa"`, `"in_progress"` → `TaskStatus.inProgress`.
   - Validar `TaskMatcher.findMatches(...)`:
     - Sem acento (`"comprar pao"` acha `"Comprar pão"`).
     - Substring (`"relatorio"` acha `"Revisar o relatório mensal"`).
     - Múltiplas correspondências retornando lista para desambiguação.
     - Prioridade por `preferredStatus` (ativa antes de arquivada com nome parecido).

#### Critérios de aceite e Commit
- `dart analyze` sem problemas e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/actions/task_semantics.dart lib/actions/tools/lori_tools.dart lib/data/db/app_database.dart test/task_semantics_test.dart test/database_test.dart
  git commit -m "feat(tasks): add PT-BR semantic status resolver, normalized task matcher and full ToolDataStore CRUD"
  ```

---

### Etapa 4 — CRUD Completo de Tarefas no Chat (`ActionRouter`, `PersonaProvider` e Contexto no `ChatService`)

#### Objetivo
Permitir que o usuário execute **todas** as operações de CRUD em `Minhas Tarefas` conversando naturalmente com a Lori — tanto pelas regras determinísticas quanto pelo LLM com `<tool>{...}</tool>` — compreendendo variações linguísticas (*"marque a tarefa X como concluída"*, *"já fiz a tarefa X"*, *"não consegui fazer X"*, *"reabra a tarefa X"*, *"mude o nome da tarefa X para Y"*, *"altere o prazo da tarefa X para sexta"*, *"exclua a tarefa X"*).

#### Arquivos a alterar
- `lib/actions/action_router.dart`
- `lib/domain/persona/persona_provider.dart`
- `lib/domain/chat_service.dart`
- `test/actions_and_time_parser_test.dart`
- `test/prompt_and_chat_test.dart`

#### O que fazer
1. **Expandir `ActionRouter` (`lib/actions/action_router.dart`) com CRUD completo de tarefas:**
   - **Precedência dentro do bloco de tarefas:**
     1. **Listar tarefas (`list_tasks`)** — reconhecer filtros naturais:
        - Ativas/pendentes (padrão): *"minhas tarefas"*, *"listar tarefas"*, *"tarefas em andamento"*.
        - Histórico: *"histórico de tarefas"*, *"tarefas antigas"*, *"tarefas arquivadas"*.
        - Feitas: *"tarefas feitas"*, *"tarefas concluídas"*, *"tarefas finalizadas"*.
        - Não concluídas: *"tarefas não concluídas"*, *"tarefas fracassadas"*, *"tarefas incompletas"*.
        - Todas: *"todas as minhas tarefas"*.
        - Formatar a resposta exibindo título, status (quando misto) e prazo (quando existir).
     2. **Excluir tarefa (`delete_task`)** — **avaliar antes de criar tarefa!**
        - Reconhecer variações naturais: `(?:excluir|exclua|exclui|apagar|apague|apaga|deletar|delete|deleta|remover|remova|remove|tirar|tire)\s+(?:a\s+|minha\s+)?tarefa\s+(.+)` (e também `"apague comprar pão das minhas tarefas"`).
        - Buscar via `TaskMatcher.findMatches(allTasks, query)`:
          - **0 matches:** responder *"Não encontrei nenhuma tarefa parecida com **$query**."* + `quickReplies: const ['Minhas tarefas']`.
          - **1 match:** chamar `await dataStore.deleteTask(match.id)` e responder *"Tarefa **${match.title}** excluída de **Minhas Tarefas**."*
          - **>1 matches:** retornar `PendingAction(tool: 'task_disambiguation', step: 'delete_task', args: {'candidateIds': ...})` com `quickReplies` exibindo até 4 títulos candidatos!
     3. **Alterar status de tarefa (`update_task_status`)** — **avaliar antes de criar tarefa!**
        - Reconhecer padrões naturais variados em PT-BR:
          - Padrão explícito com status alvo:
            - *"marcar/marque/marca/colocar/coloque/mudar/mude/alterar/altere/definir/defina (a )?tarefa `<query>` como/para `<status_expr>`"*
            - *"marque `<query>` como `<status_expr>`"* (ex.: *"marque comprar pão como concluído"*, *"coloque revisar relatório como não concluída"*).
          - Padrão implícito por verbo de ação:
            - Conclusão (`TaskStatus.done`): *"concluir/conclua/finalizar/finalize/terminar/termine/completar/complete/dar baixa na (a )?tarefa `<query>`"*, *"já fiz a tarefa `<query>`"*, *"terminei a tarefa `<query>`"*.
            - Fracasso (`TaskStatus.notCompleted`): *"não consegui fazer a tarefa `<query>`"*, *"fracassei na tarefa `<query>`"*, *"marcar tarefa `<query>` como fracassada/incompleta"*.
            - Reabertura (`TaskStatus.inProgress`): *"reabrir/reabra/retomar/retome/desmarcar/desmarque a tarefa `<query>`"*.
        - Traduzir `<status_expr>` usando **`TaskStatusResolver.parse(...)`**!
        - Buscar tarefa via `TaskMatcher.findMatches(...)` com `preferredStatus`:
          - Se alvo for `done` ou `notCompleted` → `preferredStatus: TaskStatus.inProgress`.
          - Se alvo for `inProgress` (reabrir) → priorizar tarefas do histórico (`isInHistory`).
        - **1 match:** chamar `await dataStore.updateTaskStatus(match.id, targetStatus)` e confirmar explicitamente:
          - Se `targetStatus.isArchived`: *"Tarefa **${match.title}** marcada como **${targetStatus.labelPt}** e movida para a aba **Histórico** em Minhas Tarefas."*
          - Se `targetStatus == TaskStatus.inProgress`: *"Tarefa **${match.title}** reaberta em **Em Andamento** em Minhas Tarefas."*
        - **>1 matches:** retornar `PendingAction(tool: 'task_disambiguation', step: 'update_task_status', args: {'targetStatus': targetStatus.storageValue, 'candidateIds': ...})` com `quickReplies` dos títulos!
     4. **Editar tarefa (`update_task`)** — **avaliar antes de criar tarefa!**
        - Reconhecer:
          - Renomear: *"editar/edite/renomear/renomeie/alterar nome da/mudar nome da tarefa `<old>` para `<new>`"*.
          - Alterar descrição: *"alterar/mudar/adicionar/editar descrição da tarefa `<query>` para `<desc>`"*.
          - Alterar prazo: *"alterar/mudar/definir/atualizar prazo da tarefa `<query>` para `<date_expr>`"* (ou *"remover prazo da tarefa `<query>`"*).
        - Buscar tarefa via `TaskMatcher.findMatches(...)`, aplicar `dataStore.updateTask(...)` preservando os campos não alterados e confirmar os novos dados!
     5. **Criar tarefa (`add_task`)** — mantém o comportamento da Etapa 5 da rodada anterior.
   - **Resolver `PendingAction(tool: 'task_disambiguation', ...)` em `resolvePendingAction`:**
     - Quando o usuário tocar no Quick Reply (ou digitar o nome de uma das candidatas), localizar a tarefa escolhida entre `candidateIds`, executar a operação pendente (`update_task_status`, `delete_task` ou `update_task`) e responder com confirmação.
   - **Expandir `tryHandleLlmToolCall(String llmOutput)` com todas as tools de CRUD:**
     - `case 'list_tasks':` (aceita `filter`: `in_progress`, `history`, `done`, `not_completed`, `all`, usando `TaskStatusResolver.parse` se vier em português!).
     - `case 'update_task_status':` (aceita `id` ou `query`/`title`, e `status` passado por **`TaskStatusResolver.parse(rawStatus)`** — garantindo que mesmo se o LLM emitir `"concluído"` ou `"Feito"`, o app resolva para `TaskStatus.done`!).
     - `case 'update_task':` (aceita `id` ou `query`, mais `title?`, `description?`, `due_at?`, `status?` via `TaskStatusResolver.parse`).
     - `case 'delete_task':` (aceita `id` ou `query`/`title`).
     - `case 'complete_task':` (alias de compatibilidade chamando `update_task_status` com `TaskStatus.done`).
2. **Atualizar `PersonaProvider` (`lib/domain/persona/persona_provider.dart`):**
   - Documentar todas as tools de CRUD de tarefas de forma compacta e clara para modelos pequenos (Qwen3 0.6B/1.7B):
     - `add_task`: `{"title":"...","description":"...","due_at":"..."}`
     - `list_tasks`: `{"filter":"in_progress|history|done|not_completed|all"}`
     - `update_task_status`: `{"query":"nome da tarefa","status":"done|not_completed|in_progress"}`
     - `update_task`: `{"query":"nome atual","title":"...","description":"...","due_at":"...","status":"..."}`
     - `delete_task`: `{"query":"nome da tarefa"}`
   - Incluir explicitamente o guia de equivalência semântica no system prompt:
     - *"Para status de tarefas, converta variações de sentido para os estados canônicos: concluído/terminado/finalizado/pronto/já fiz → `done` (Feito); não concluído/incompleto/fracassou/não consegui → `not_completed` (Não concluído); em andamento/pendente/reabrir/fazendo → `in_progress` (Em Andamento)."*
   - Manter a regra obrigatória anti-alucinação cobrindo criação, edição, mudança de status e exclusão de tarefas.
3. **Injetar contexto compacto de tarefas no `ChatService` (`lib/domain/chat_service.dart`):**
   - Antes de invocar `engine.generate(...)` no passo 3 (conversa livre), consultar `await db.listTasks()` (limitando às 15 mais recentes para não consumir o budget de contexto do modelo local).
   - Se existirem tarefas cadastradas, anexar ao `customAddition` passado ao `PersonaProvider` (ou como bloco compacto no system prompt do turno) uma lista curta:
     ```text
     Tarefas cadastradas do usuário (use estes títulos exatos ao emitir tools de tarefa):
     - #1 "Comprar pão" [Em Andamento]
     - #2 "Revisar relatório" [Feito]
     ```
   - Isso permite que pedidos muito coloquiais que escapem das regex determinísticas (ex.: *"já fiz aquilo do pão"*, *"infelizmente não consegui terminar o relatório"*, *"tira a do pão da minha lista"*) sejam entendidos pelo LLM com 100% de contexto real, emitindo o `<tool>` correto com o título exato!
4. **Testes (`test/actions_and_time_parser_test.dart` e `test/prompt_and_chat_test.dart`):**
   - **CRUD determinístico + semântica (`test/actions_and_time_parser_test.dart`):**
     - Criar tarefa `"Comprar pão"` e `"Revisar relatório"` pelo chat.
     - `"Marque a tarefa comprar pão como concluído"` → `status == TaskStatus.done`, some de `onlyPending: true`, aparece em `onlyHistory: true`.
     - `"Marque revisar relatório como fracassada"` / `"não consegui fazer a tarefa revisar relatório"` → `status == TaskStatus.notCompleted`, vai para `onlyHistory: true`.
     - `"Reabrir a tarefa comprar pão"` → volta para `TaskStatus.inProgress` em `onlyPending: true`.
     - `"Editar tarefa comprar pão para Comprar pão integral"` → título atualizado no banco.
     - `"Alterar prazo da tarefa comprar pão integral para amanhã"` → `dueAt` atualizado.
     - `"Excluir tarefa comprar pão integral"` → removida do banco (`listTasks()` não contém mais o item).
     - Testar desambiguação quando existem `"Estudar Flutter"` e `"Estudar Dart"` e o usuário pede `"marcar tarefa estudar como concluída"` → retorna Quick Replies com as duas opções e resolve corretamente ao tocar em uma delas!
   - **CRUD via fallback LLM `<tool>` + contexto (`test/prompt_and_chat_test.dart`):**
     - Verificar que `ChatService` inclui o resumo das tarefas cadastradas no turno de sistema enviado ao `engine.generate(...)`.
     - Testar `<tool>{"name":"update_task_status","args":{"query":"Comprar pão","status":"concluído"}}</tool>` → traduz `"concluído"` para `TaskStatus.done` e persiste!
     - Testar `<tool>{"name":"update_task","args":{"query":"Comprar pão","title":"Comprar pão francês","description":"Padaria da esquina"}}</tool>` → atualiza título e descrição!
     - Testar `<tool>{"name":"delete_task","args":{"query":"Comprar pão francês"}}</tool>` → remove do banco!

#### Critérios de aceite e Commit
- `dart analyze` sem problemas e `flutter test` 100% verde.
- Commit sugerido:
  ```bash
  git add lib/actions/action_router.dart lib/domain/persona/persona_provider.dart lib/domain/chat_service.dart test/actions_and_time_parser_test.dart test/prompt_and_chat_test.dart
  git commit -m "feat(actions,chat): enable full task CRUD via chat with semantic status understanding"
  ```

---

### Etapa 5 — Documentação Arquitetural e Validação Final (Sem Build de APK)

#### Objetivo
Registrar as novas decisões arquiteturais e confirmar que toda a base de código está limpa e com todos os testes passando.

#### Arquivos a alterar
- `docs/DECISIONS.md`
- `docs/PROGRESS.md`

#### O que fazer
1. Atualizar `docs/DECISIONS.md` registrando:
   - Layout proporcional do `_LoriHeroBanner` (`LayoutBuilder` + `Row`) garantindo zero sobreposição entre mascote e textos em qualquer tela.
   - Adoção do `LoriTimerService` gerenciado internamente para suportar pausa, retomada, consulta e encerramento reais via chat (contornando a ausência de `PAUSE_TIMER` e a restrição de `DISMISS_TIMER` apenas a timers expirados no Android), mantendo fallback para `SHOW_TIMERS`.
   - Arquitetura semântica de CRUD de tarefas (`TaskStatusResolver`, `TaskMatcher`, desambiguação via `PendingAction` e injeção compacta de tarefas no contexto do LLM).
2. Atualizar `docs/PROGRESS.md` adicionando a seção **"Pós-APK v1.2 — Responsividade, Timer Controlável e CRUD Semântico de Tarefas"** com todas as etapas marcadas.
3. Executar a validação final (**sem compilar APK**):
   - `dart analyze` → **0 erros e 0 avisos**
   - `flutter test` → **todos os testes verdes**

#### Commit final
```bash
git add docs/DECISIONS.md docs/PROGRESS.md
git commit -m "docs: record responsive hero banner, controllable timer and semantic task CRUD decisions"
```

---

## 4. Checklist de Verificação Pós-Implementação

- [ ] **Hero Banner sem sobreposição:** Testado em `320×640`, `360×640`, `412×915` e `800×1280` com asserção geométrica comprovando `mascotRect.right <= wordmarkRect.left` e `mascotRect.right <= sloganRect.left`.
- [ ] **Timer controlável pelo chat:** Comandos *"timer de 5 minutos"*, *"pausar o timer"*, *"retomar o timer"*, *"quanto falta no timer?"* e *"encerrar o timer"* funcionam de ponta a ponta com banner ao vivo no chat.
- [ ] **CRUD completo de tarefas pelo chat:** Criar, listar (ativas/histórico/feitas/não concluídas), marcar status, editar título/descrição/prazo e excluir tarefas pelo chat refletem imediatamente em `Minhas Tarefas`.
- [ ] **Compreensão semântica PT-BR:** Expressões como *"marque como concluído"*, *"terminei a tarefa"*, *"já fiz"* mapeiam para **Feito**; *"não concluída"*, *"fracassou"*, *"não consegui"* mapeiam para **Não concluído**; *"reabrir"*, *"pendente"* mapeiam para **Em Andamento** — tanto nas regras diretas quanto nos `<tool>` emitidos pelo LLM.
- [ ] **Validação limpa (sem build de APK):** `dart analyze` zerado e `flutter test` 100% verde, com 1 commit atômico por etapa.
