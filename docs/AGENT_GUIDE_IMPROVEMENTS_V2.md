# AGENT_GUIDE — Melhorias V2 (Wordmark HD, Downloads com Notificação/Fila FIFO/Persistência e Exclusão de Tarefas via Chat)

> **Objetivo:** Especificar, com diagnóstico técnico exato e passos executáveis, as 4 melhorias/correções solicitadas para o aplicativo **Lori**:
> 1. Verificação e ajuste proporcional do novo `assets/images/lori_wordmark.png` em alta resolução;
> 2. Notificação Android com barra de progresso durante download de modelos + fila estrita **FIFO** (sem downloads simultâneos);
> 3. Persistência da barra de progresso na UI ao sair do app/bloquear a tela + tratamento condizente ao fechar completamente o app (force-close/swipe-kill);
> 4. Correção definitiva do bug em que a Lori afirma ter excluído uma tarefa via chat, mas a tarefa permanece no banco/lista.

---

## 1. Diagnóstico das Causas Raiz (Estado Atual)

### 1.1. Novo `lori_wordmark.png` em alta resolução (`assets/images/lori_wordmark.png` e `lib/features/home/home_screen.dart:313-434`)

Comparação medida diretamente entre o asset original do repositório e o novo arquivo em alta resolução:

| Métrica | Asset anterior (`assets/images/lori_wordmark.png`) | Novo asset HD (`StudioProjects/Lori-App/assets/images/lori_wordmark.png`) | Impacto no app |
| :--- | :--- | :--- | :--- |
| Dimensões do canvas | `154 × 89 px` (`19 KB`) | `2400 × 1792 px` (`1,23 MB`) | ~17 MB em RAM RGBA se decodificado sem otimização |
| Proporção do canvas | `1,7303 : 1` | `1,3393 : 1` (~4:3) | Mais quadrado/alto que o anterior |
| Bounding box útil (não-transparente) | `(0, 0, 154, 89)` — `154 × 89 px` | `(195, 352, 2400, 1437)` — `2205 × 1085 px` | Proporção útil real é **`2,0323 : 1`** |
| Margens transparentes (T / B / E / D) | `0 / 0 / 0 / 0 px` | **`352 / 355 / 195 / 0 px`** | **39,5% da altura** é vazio transparente; **8,1% à esquerda** é vazio |
| Preenchimento vertical efetivo | **`100,0%`** | **`60,5%`** | **O texto "Lori" encolhe ~40%!** |

**Por que isso afeta as proporções no `_LoriHeroBanner` (`lib/features/home/home_screen.dart:329, 386-411`):**
- O widget envolve `lori_wordmark.png` em `ConstrainedBox(constraints: BoxConstraints(maxHeight: wordmarkMaxHeight))` (`wordmarkMaxHeight = (maxHeight * 0.30).clamp(34.0, 66.0)`) com `fit: BoxFit.contain, alignment: Alignment.centerLeft`.
- Como a nova imagem possui `352 px` transparentes em cima e `355 px` embaixo, o wordmark visível passa a ocupar apenas **~60,5%** da altura anterior, aumenta artificialmente o vão até o slogan `"SUA ASSISTENTE LOCAL, SEMPRE COM VOCÊ"` e perde o alinhamento à esquerda devido aos `195 px` transparentes à esquerda da letra `L`.
- Além disso, o arquivo no repositório atual (`assets/images/lori_wordmark.png`) precisa ser sincronizado/substituído pelo novo arquivo HD caso ainda esteja na versão antiga `154 × 89`.

---

### 1.2. Ausência de notificação de download e falta de fila FIFO (`lib/domain/model_manager.dart`, `lib/features/models/models_screen.dart`, `android/app/src/main/AndroidManifest.xml`)

1. **Dependência ociosa:** `pubspec.yaml:18` já inclui `background_downloader: ^9.6.6`, porém o pacote não é importado nem inicializado em nenhum lugar do código.
2. **Download via `Dio` no isolate principal:** `ModelManager.downloadModel` (`lib/domain/model_manager.dart:43-179`) usa `HfClient.downloadResumable` diretamente no isolate da UI, sem serviço em primeiro plano nem notificação de progresso do sistema.
3. **Concorrência irrestrita:** `ModelManager._cancelTokens` (`lib/domain/model_manager.dart:23`) permite disparar múltiplos downloads simultâneos quando o usuário toca em **Baixar** em mais de um modelo.
4. **Permissões/serviço ausentes no `AndroidManifest.xml`:**
   - Falta `android.permission.POST_NOTIFICATIONS` (obrigatória no Android 13+ / API 33+);
   - Faltam `android.permission.FOREGROUND_SERVICE`, `android.permission.FOREGROUND_SERVICE_DATA_SYNC` e o `<service androidx.work.impl.foreground.SystemForegroundService android:foregroundServiceType="dataSync" />` (exigidos no Android 14+ / API 34+ para manter downloads grandes ativos em primeiro plano sem limite de 9 minutos do WorkManager).

---

### 1.3. Bug da barra de download que desaparece ao sair do app / bloquear a tela (`lib/features/models/models_screen.dart:31, 166-206` e `lib/domain/model_manager.dart:160-178`)

O desaparecimento da barra ocorre por **três falhas encadeadas**:

1. **Progresso preso ao `State` local da tela:** `final Map<String, double> _downloadProgress = {};` (`lib/features/models/models_screen.dart:31`) é efêmero. Se o usuário navegar para outra tela (`HomeScreen`/`ChatScreen`) ou o widget for recriado, `_downloadProgress` volta vazio (`{}`).
2. **Queda de socket ao ir para background / bloquear tela:** Como o download roda em `Dio` no isolate da UI (sem Foreground Service / WorkManager), o Android suspende o processo/socket ao bloquear a tela ou trocar de app. `HfClient.downloadResumable` lança `LoriException(code: 'NETWORK_ERROR')`.
3. **Limpeza no `finally` sem persistir bytes baixados:**
   - Em `ModelsScreen._downloadModel` (`lib/features/models/models_screen.dart:201-205`), o `finally` remove a entrada de `_downloadProgress`, apagando a barra imediatamente;
   - Em `ModelManager.downloadModel` (`lib/domain/model_manager.dart:160-175`), o `catch` só trata `DOWNLOAD_PAUSED`, fazendo `rethrow` em `NETWORK_ERROR` sem atualizar `downloaded_bytes` no SQLite;
   - Entretanto, o arquivo `.gguf.part` permanece intacto em `Lori/models/`. Ao tocar novamente em **Baixar**, `HfClient.downloadResumable` lê `partFile.length()` e envia `Range: bytes=<existing>-`, dando a impressão de que "continuou de onde parou" apesar de a barra ter sumido.

---

### 1.4. Bug na exclusão de tarefas via chat ("Lori diz que excluiu, mas a tarefa continua lá")

Foram identificadas **6 causas raiz reais** no código (`lib/actions/action_router.dart`, `lib/actions/task_semantics.dart` e `lib/domain/chat_service.dart`):

1. **Conflito de precedência entre `_tryHandleListTasks` e `_tryHandleDeleteTask` (`lib/actions/action_router.dart:465-470, 685-726`):**
   - `_tryHandleListTasks` executa **antes** de `_tryHandleDeleteTask`.
   - Na linha `719`, `asksPending` casa qualquer mensagem contendo `minhas tarefas` (`\b(...|minhas tarefas|...)\b`), e na linha `711`, `asksAll` casa `todas as minhas tarefas` / `todas as tarefas`.
   - Consequência: frases como *"Excluir comprar pão das minhas tarefas"* ou *"Remover tarefa X das minhas tarefas"* são interceptadas como **listagem**, tornando `deleteFromTasksRegex` (`linha 796`) inoperante para `"minhas tarefas"`.
   - Adicionalmente, nas linhas `359-403`, se o título de uma tarefa contiver `alarme`, `despertador`, `timer` ou `cronômetro` (ex.: *"Excluir a tarefa configurar alarme"*), o roteador de relógio intercepta o comando antes de `_tryHandleDeleteTask`, mesmo contendo a palavra `tarefa`.
2. **Regexes rígidas em `_tryHandleDeleteTask` (`:788-816`) e `_stripConversationalLead` (`:1434-1454`):**
   - Frases naturais em PT-BR falham no roteador determinístico e vazam para o LLM local, por exemplo:
     - `"Eu quero excluir a tarefa X"` (`eu ` não é removido em `_stripConversationalLead`);
     - `"Tem como apagar a tarefa X?"`, `"Dá pra excluir..."`, `"Você poderia excluir..."`, `"Me exclui a tarefa X"`;
     - `"Exclua a minha tarefa X"` (dois determinantes `a minha` não casam `(?:a|minha|essa|esta)`) ou `"aquela tarefa X"`;
     - `"Exclui pra mim a tarefa X"` (`pra mim` / `para mim` entre verbo e `tarefa`);
     - `"Tira a tarefa X"` (`tira` ausente; só existe `tirar|tire`); verbos `descartar/descarte`, `eliminar/elimine`, `limpar/limpe`;
     - `"Exclua a tarefa X, por favor"` / `"Apague a tarefa X da minha lista de tarefas"` (sufixos de cortesia ou `"da minha lista de tarefas"` sujam `query` e derrubam o score de `TaskMatcher`);
     - `"Excluir comprar pão"` (sem a palavra `tarefa`, diferente de `_tryHandleUpdateTaskStatus` linha 870 que consulta o banco);
     - `"Excluir tarefa"` / `"Apagar uma tarefa"` / `"Pode excluir ela"` (sem repetir o título).
3. **Alucinação silenciosa do LLM local sem `<tool>` (`lib/domain/chat_service.dart:286-313`):**
   - Quando qualquer frase acima cai no LLM local (modelos compactos `0.6B–2B`), o modelo frequentemente ignora a instrução do system prompt e responde em texto livre *"Pronto! A tarefa X foi excluída com sucesso."* **sem emitir `<tool>...</tool>`**.
   - `ChatService` chama `tryHandleLlmToolCall(finalOutput)` → retorna `unhandled` → **salva e exibe a confirmação falsa no chat** sem nunca chamar `db.deleteTask(...)`.
4. **Parser `tryHandleLlmToolCall` (`lib/actions/action_router.dart:490-683`) frágil para saídas reais do Qwen3 / Qwen3.5:**
   - Aceita apenas `<tool>{...}</tool>` (Qwen3/Qwen3.5 nativamente tendem a emitir `<tool_call>{...}</tool_call>` ou blocos JSON);
   - Aceita apenas `"args"` (modelos frequentemente emitem `"arguments"`);
   - Em `case 'delete_task'` (linha `635`): `(args['id'] as num?)?.toInt()` **lança `TypeError`** quando o LLM emite `"id": "2"` (string) ou `"id": "#2"`, e o `catch (_)` (linha `678`) engole a exceção silenciosamente;
   - Só lê `args['query'] ?? args['title']`, ignorando `name`, `task`, `task_name`, `task_id`;
   - `ChatService:227` injeta `- #2 "Comprar pão" [Em Andamento]` no prompt; se o LLM copiar `#2 "Comprar pão"` em `query`, `TaskMatcher` (`lib/actions/task_semantics.dart:273`) só aceita `#2` isolado (`^(?:#|tarefa\s+#?)(\d+)$`).
5. **Desambiguação quebrada para respostas numéricas/ordinais (`_resolveTaskDisambiguation`, `lib/actions/action_router.dart:1232-1277`):**
   - Ao perguntar *"Encontrei mais de uma tarefa... Qual delas você quer excluir?"*, se o usuário responder `"1"`, `"a primeira"` ou `"a segunda"`, `TaskMatcher` não encontra correspondência, o `pendingAction` já foi limpo (`ChatService:116`), e a resposta cai no LLM, que alucina a exclusão pelo histórico da conversa.
6. **Retorno de `dataStore.deleteTask` ignorado (`lib/actions/action_router.dart:1123-1128`):**
   - `_executeDeleteTask` não verifica o `bool` retornado por `await dataStore.deleteTask(resolved.id)` antes de afirmar que a tarefa foi excluída.

---

## 2. Regras de Operação para o Agente Executor

1. **Commits incrementais obrigatórios:** faça **um commit atômico ao concluir cada etapa** abaixo (Etapas 1 a 5), executando `dart analyze` e `flutter test` antes de cada commit.
2. **Convenções do projeto:**
   - Usar sempre `package:material_ui/material_ui.dart` e `package:cupertino_ui/cupertino_ui.dart` (nunca `package:flutter/material.dart`);
   - Centralizar cores/tokens em `LoriTokens` (`lib/core/theme/app_tokens.dart`) e estilos em `LoriTypography` (`lib/core/theme/app_typography.dart`);
   - Manter textos de UI, notificações e mensagens do chat em **português do Brasil (pt-BR)**; identificadores de código e mensagens de commit em inglês;
   - Preservar integralmente o armazenamento público de modelos em `Armazenamento interno/Lori/models` (`ModelStorageService`).
3. **Sem novas dependências desnecessárias:** utilize `background_downloader: ^9.6.6` e `permission_handler: ^13.0.2`, que **já estão declarados** em `pubspec.yaml`.
4. **Testabilidade obrigatória:** encapsule `FileDownloader` atrás de uma interface/abstração (`ModelDownloadEngine` / `ModelDownloadBackend`) para que testes unitários e widget tests rodem 100% determinísticos sem depender de WorkManager/canais nativos do Android.

---

## 3. Plano de Implementação em Etapas

### Etapa 1 — Ajuste proporcional e otimização de `assets/images/lori_wordmark.png`

**Arquivos envolvidos:**
- `assets/images/lori_wordmark.png`
- `lib/features/home/home_screen.dart`
- `test/widget_test.dart`

**Ações:**
1. **Verificar e sincronizar o asset HD:**
   - Confirme se `assets/images/lori_wordmark.png` no workspace já está na versão de alta resolução. Caso ainda seja o arquivo legado `154 × 89`, copie a versão HD (`2400 × 1792`) antes do processamento.
2. **Recortar margens transparentes excessivas preservando alta resolução:**
   - Execute um script (ex.: Python com Pillow) para remover o excesso de transparência usando `im.getbbox()`:
     - Trim total na esquerda, topo e base (`0 px` de padding morto à esquerda para alinhar perfeitamente com o slogan abaixo) e margem mínima de respiro uniforme se desejado (≤ 2% em todos os lados, ex.: `12–16 px` no canvas de alta resolução, evitando cortar o pingo do `i` à direita).
     - Redimensionar proporcionalmente (com `Image.Resampling.LANCZOS`) para largura máxima de **`1024–1200 px`** (ex.: `1200 × 590 px`, ~3–4× a densidade `xxxhdpi` de um wordmark de ~120 dp, reduzindo o peso de `1,23 MB` para `~150–250 KB` sem perda visual alguma).
   - Validar após o recorte que:
     - O conteúdo visível ocupa **≥ 92%** da altura e **≥ 92%** da largura da imagem;
     - A proporção final fica próxima de **`~2,0 : 1`** (nitidez total e sem o artefato de halo azulado que existia no canto esquerdo da versão antiga `154 × 89`).
3. **Ajustar `_LoriHeroBanner` (`lib/features/home/home_screen.dart:329, 386-411`):**
   - Manter o aspecto visual equivalente ao anterior levando em conta que o novo wordmark limpo é ligeiramente mais largo (`~2,03:1` vs `1,73:1`):
     - Revisar `wordmarkMaxHeight` (ex.: `(maxHeight * 0.28).clamp(34.0, 62.0)`) e garantir que o `Image.asset` dentro do `Expanded` continue usando `fit: BoxFit.contain`, `alignment: Alignment.centerLeft` e agora **`filterQuality: FilterQuality.medium`** para downscaling suave de asset HD.
     - Validar que o `verticalGap` entre o wordmark e o slogan continue equilibrado (`(maxHeight * 0.045).clamp(5.0, 10.0)`), já que a margem transparente inferior foi removida.
4. **Testes da Etapa 1 (`test/widget_test.dart`):**
   - Garantir que o teste existente `HomeScreen hero banner avoids overlap across compact, phone and tablet viewports` continua passando (`320×640`, `360×640`, `412×915`, `800×1280`);
   - Adicionar um teste verificando as proporções/dimensões renderizadas do `lori_hero_wordmark` (altura > 0, sem overflow, alinhado à esquerda junto ao `lori_hero_slogan`: `(wordmarkRect.left - sloganRect.left).abs() <= 2.0`).

**Commit sugerido:** `fix(ui): trim high-res lori_wordmark and preserve hero banner proportions`

---

### Etapa 2 — Infraestrutura Android + Backend de Download Nativo (`background_downloader`) com Notificação de Progresso

**Arquivos envolvidos:**
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/res/values/strings.xml` (criar se não existir)
- `lib/data/downloads/model_download_backend.dart` (novo)
- `lib/data/downloads/background_model_download_backend.dart` (novo)

**Ações:**
1. **Permissões e Foreground Service em `android/app/src/main/AndroidManifest.xml`:**
   - Adicionar `xmlns:tools="http://schemas.android.com/tools"` na tag `<manifest>`.
   - Adicionar permissões:
     ```xml
     <!-- Download progress notifications (Android 13+ / API 33+) -->
     <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
     <!-- Keep large GGUF downloads alive with progress notification (Android 14+ / API 34+) -->
     <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
     <uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC" />
     ```
   - Dentro de `<application>`, declarar o serviço exigido pelo `background_downloader` para `Config.runInForeground` em API 34+:
     ```xml
     <service
         android:name="androidx.work.impl.foreground.SystemForegroundService"
         android:foregroundServiceType="dataSync"
         tools:node="merge" />
     ```
2. **Localizar botões e canal de notificação em PT-BR (`android/app/src/main/res/values/strings.xml`):**
   ```xml
   <?xml version="1.0" encoding="utf-8"?>
   <resources>
       <string name="bg_downloader_cancel">Cancelar</string>
       <string name="bg_downloader_pause">Pausar</string>
       <string name="bg_downloader_resume">Retomar</string>
       <string name="bg_downloader_notification_channel_name">Downloads de modelos</string>
       <string name="bg_downloader_notification_channel_description">Mostra o progresso do download dos modelos locais da Lori</string>
   </resources>
   ```
3. **Configurar `background_downloader: ^9.6.6` no backend (`BackgroundModelDownloadBackend`):**
   - Definir constante de grupo: `static const String modelsGroup = 'lori_models';`
   - Na inicialização (`initialize()`):
     - Registrar callbacks ou listener **antes** de chamar `FileDownloader().start(...)` (requisito documentado em `background_downloader/doc/database.md:31`):
       - Usar `FileDownloader().registerCallbacks(group: modelsGroup, taskStatusCallback: ..., taskProgressCallback: ...)` (mais seguro que o stream single-subscription `updates`).
     - Configurar o `FileDownloader`:
       - `(Config.holdingQueue, (1, 1, 1))` — garante na camada nativa que **nunca** haja mais de 1 download simultâneo;
       - `(Config.runInForeground, Config.always)` — remove o timeout de 9 minutos do WorkManager e mantém o download rodando com tela bloqueada ou app em segundo plano;
       - `(Config.useCacheDir, Config.never)` — evita que o Android apague arquivos temporários grandes de pausa/retomada;
       - Quando `publicModelsDir` estiver acessível, configurar `(Config.tempFilePath, p.join(publicModelsDir.path, '.tmp'))` para que o arquivo temporário fique na mesma partição de `Lori/models` (rename O(1) ao finalizar, sem precisar de 2× espaço em disco).
     - Configurar notificação nativa com barra de progresso para o grupo `modelsGroup`:
       ```dart
       FileDownloader().configureNotificationForGroup(
         modelsGroup,
         running: const TaskNotification(
           'Baixando {displayName}',
           'Progresso: {progress}',
         ),
         paused: const TaskNotification(
           'Download pausado: {displayName}',
           'Toque em Retomar para continuar de {progress}',
         ),
         complete: const TaskNotification(
           'Modelo pronto: {displayName}',
           'Download concluído em Lori/models',
         ),
         error: const TaskNotification(
           'Falha no download: {displayName}',
           'Abra a Lori para retomar de onde parou',
         ),
         progressBar: true,
       );
       ```
     - Iniciar com controle explícito de tarefas encerradas pelo SO:
       ```dart
       await FileDownloader().start(
         autoCleanDatabase: true,
         doRescheduleKilledTasks: false,
       );
       ```
       *(Nota: `doRescheduleKilledTasks: false` evita downloads surpresa após force-close; a Etapa 3 reconcilia o estado e apresenta uma ação clara ao usuário.)*
   - Ao iniciar um `DownloadTask`:
     - `taskId: model.id` (facilita correlação 1:1 com o catálogo e evita duplicatas);
     - `group: modelsGroup`;
     - `url: HfClient.resolveUrl(model.repo, model.file)`;
     - `displayName: model.displayName`;
     - `headers`: incluir `Authorization: Bearer <token>` se houver token HF configurado;
     - `baseDirectory: BaseDirectory.root`, `directory: publicModelsDir.path`, `filename: '${model.file}.part'` (baixar como `.part` e só renomear para `model.file` após validar tamanho e SHA-256 — garantindo que `syncExistingModelsFromDisk` nunca considere um arquivo incompleto como pronto!);
     - `updates: Updates.statusAndProgress`;
     - `allowPause: true`;
     - `retries: 2` (resiliência a oscilações breves de rede).
   - Expor na interface `ModelDownloadBackend`:
     - `initialize()`, `requestNotificationPermission()`, `enqueue(ModelDownloadRequest)`, `pause(String modelId)`, `resume(String modelId)`, `cancel(String modelId)`, `queryTrackedRecords()`, `resumeFromBackground()`, `Stream<ModelDownloadEvent> get events`.

**Commit sugerido:** `feat(downloads): configure background_downloader native notifications and foreground service`

---

### Etapa 3 — Controlador Global de Fila FIFO, Persistência de Estado e Ação ao Fechar o App

**Arquivos envolvidos:**
- `lib/domain/models/catalog_model.dart` (adicionar `queued` ou status dedicado no estado de download)
- `lib/domain/model_download_controller.dart` (novo — `ChangeNotifier` / Riverpod `Notifier` singleton)
- `lib/domain/model_manager.dart` (integrar validação/finalização e limpeza de `.part`/`.tmp`)
- `lib/core/di/app_providers.dart` (registrar `modelDownloadBackendProvider` e `modelDownloadControllerProvider`)
- `lib/main.dart` (inicializar controller no boot + reconciliar em `didChangeAppLifecycleState(AppLifecycleState.resumed)`)

**Ações:**
1. **Criar `ModelDownloadController` (estado global fora das telas):**
   - Mantém um `ModelDownloadQueueState` imutável observável por qualquer tela (`ModelsScreen`, `HomeScreen`, etc.):
     - `String? activeModelId` (apenas **1** modelo baixando por vez);
     - `List<String> fifoQueue` (ordem estrita FIFO dos `modelId`s aguardando na fila);
     - `Map<String, ModelDownloadItemState> items` contendo para cada modelo em andamento/fila/pausado/interrompido:
       - `status`: `queued`, `downloading`, `paused`, `interrupted`, `verifying`, `failed`;
       - `progress`: `double` (`0.0..1.0`);
       - `downloadedBytes` e `totalBytes`;
       - `networkSpeedMBps` / `timeRemaining` (opcional, vindo do `TaskProgressUpdate`);
       - `errorMessagePt` (se falhou);
       - `queuePosition` (`1..N` quando `queued`).
2. **Lógica estrita de fila FIFO:**
   - `enqueueModel(CatalogModel model)`:
     1. Se o modelo já está `ready` no disco, ignora;
     2. Se o modelo já é `activeModelId` ou já está em `fifoQueue`, não duplica (apenas retorna feedback informativo);
     3. Valida permissão de armazenamento (`Lori/models`), permissão de notificação (`POST_NOTIFICATIONS` com diálogo amigável no Android 13+), token HF (se `gated`) e espaço em disco (`sizeBytes * 1.1`);
     4. Se `activeModelId == null`: inicia imediatamente o download (ou chama `resume` se já estiver pausado com resume data válido);
     5. Se já existe outro download ativo (`activeModelId != null`): **NÃO inicia em paralelo** — adiciona ao final de `fifoQueue`, persiste a fila no SQLite (`app_settings['download_fifo_queue']` em JSON) e emite estado `queued` com a posição na fila!
   - `_pumpNextInQueue()`:
     - Chamado automaticamente sempre que o download ativo terminar (`complete`), for cancelado (`canceled`) ou falhar definitivamente (`failed`);
     - Retira o primeiro elemento (`fifoQueue.removeAt(0)` — FIFO), persiste a fila atualizada e inicia seu download.
   - `removeFromQueue(String modelId)`:
     - Remove um modelo que está aguardando na fila sem interromper o download ativo.
   - `pauseActive(String modelId)` / `resumeModel(CatalogModel model)`:
     - Pausar o download ativo mantém seu progresso salvo; permite ao usuário retomar depois (ou o usuário pode iniciar/retomar outro modelo, que assume o slot ativo enquanto o pausado aguarda retomada explícita).
   - `cancelDownload(CatalogModel model)`:
     - Cancela no backend nativo, remove da fila FIFO, apaga `.gguf.part` (e temporários), remove do SQLite e chama `_pumpNextInQueue()`.
3. **Finalização segura ao receber `TaskStatus.complete`:**
   - Transicionar item para `verifying` (evitando fechar a barra abruptamente durante cálculo de SHA-256);
   - Validar tamanho real do `.part` e SHA-256 (quando disponível no catálogo/HEAD);
   - Renomear `.part` → `model.file` em `Lori/models`;
   - Registrar `InstalledModelRecord(status: ready)` no `AppDatabase` e definir `active_model_id` caso ainda não exista modelo ativo pronto;
   - Limpar registro do item no controller e disparar `_pumpNextInQueue()`.
4. **Persistência da barra em background / bloqueio de tela:**
   - Como o estado vive em `modelDownloadControllerProvider` (singleton no `ProviderScope` raiz), navegar entre telas ou bloquear/desbloquear a tela **nunca apaga a barra de progresso**;
   - No `LoriApp` (`lib/main.dart`), em `didChangeAppLifecycleState(AppLifecycleState state)`:
     - Quando `state == AppLifecycleState.resumed`, chamar `ref.read(modelDownloadControllerProvider).syncWithBackend()` (que executa `backend.resumeFromBackground()` e sincroniza `queryTrackedRecords()` com a UI e SQLite).
   - Persistir `downloadedBytes` no SQLite com throttle (a cada ~2–5% ou 3 s) para ter histórico fiel mesmo se o processo morrer abruptamente.
5. **Ação condizente ao fechar completamente o app (swipe-kill / force-stop):**
   - Na inicialização (`LoriApp.initState` → `reconcileOnAppStart()`):
     1. Consultar `backend.queryTrackedRecords()` + `db.listInstalledModels()` + `app_settings['download_fifo_queue']` + arquivos `.part` existentes em `Lori/models`;
     2. **Caso A — Download ainda vivo no serviço nativo (`running` / `enqueued`):** reconectar imediatamente ao `ModelDownloadController` — a barra de progresso volta a aparecer viva na `HomeScreen` e na `ModelsScreen` automaticamente!
     3. **Caso B — Download concluiu enquanto o app estava fechado (`complete`):** executar a validação/finalização (`.part` → `.gguf`), marcar como `ready` no banco e liberar o modelo para uso.
     4. **Caso C — App foi fechado completamente e o download foi interrompido** (registro em `paused`/`failed`/`canceled` ou registro no SQLite em `downloading` sem tarefa ativa no `FileDownloader`, com `.part` ou progresso parcial > 0):
        - **Cancelar/limpar qualquer notificação órfã** do download interrompido;
        - Marcar o modelo como **`interrupted`** no `ModelDownloadController` e `InstalledModelStatus.paused` no SQLite, preservando a porcentagem exata já baixada (via `record.progress` ou `partFile.length() / expectedSize`);
        - Manter os itens restantes da `fifoQueue` persistida em estado **pausado/aguardando confirmação** (não reiniciar consumo de dados em silêncio após um force-close intencional!);
        - Exibir na UI (tanto no card do modelo em `ModelsScreen` quanto no `ModelSummaryCard` da `HomeScreen`) a barra de progresso congelada na `%` em que parou com o aviso **"Download interrompido em XX% (app encerrado)"** e ações diretas **"Retomar"** (retoma exatamente de onde parou + reativa a fila) e **"Cancelar"** (apaga `.part` e limpa a fila).

**Commit sugerido:** `feat(downloads): add global FIFO ModelDownloadController with lifecycle reconciliation`

---

### Etapa 4 — Atualizar UI (`ModelsScreen` e `HomeScreen`) para Barra Persistente, Fila FIFO e Estado Interrompido

**Arquivos envolvidos:**
- `lib/features/models/models_screen.dart`
- `lib/features/home/home_screen.dart`
- `lib/features/shared_widgets/model_summary_card.dart`

**Ações:**
1. **`ModelsScreen` (`lib/features/models/models_screen.dart`):**
   - **Remover completamente** o estado efêmero local `final Map<String, double> _downloadProgress = {};`;
   - Observar `ref.watch(modelDownloadControllerProvider)` (ou `ListenableBuilder` no controller global);
   - Quando um modelo concluir o download, recarregar `_installed` automaticamente (via listener no controller);
   - Exibir no topo da lista (quando houver fila ativa ou downloads interrompidos):
     - Um card compacto de **Fila de Downloads** mostrando o download ativo + a lista ordenada FIFO (`#1`, `#2`...) com botão para remover da fila; ou, caso haja downloads interrompidos após fechamento do app, um banner com **"Retomar downloads"** / **"Descartar"**.
   - Em cada `_buildModelCard`:
     - **`downloading`**: barra `LinearProgressIndicator(value: progress)` + texto `"Baixando: XX% (YYY MB / ZZZ MB)"` + botões **"Pausar"** e **"Cancelar"**;
     - **`verifying`**: `LinearProgressIndicator()` indeterminado + `"Verificando integridade do arquivo…"`;
     - **`queued`**: badge `"Na fila (#N)"` (cor `LoriTokens.warning` / `LoriTokens.accentSoft`) + botão **"Sair da fila"** (nunca permite iniciar em paralelo!);
     - **`paused` / `interrupted`**: barra `LinearProgressIndicator(value: progress)` + texto `"Pausado em XX%"` ou `"Interrompido em XX%"` + botões **"Retomar"** e **"Excluir/Cancelar"**;
     - **`ready`**: mantém estado `"Ativo"` / `"Usar modelo"` e `"Excluir"`;
     - **Não instalado**: botão **"Baixar"** (quando já houver outro download ativo, exibir label clara `"Adicionar à fila"` ou snackbar `"Modelo X adicionado à fila de downloads (#N)"` ao tocar!).
   - Ao tocar em **Baixar** (ou **Adicionar à fila**), solicitar permissão de armazenamento (`_ensureStoragePermissionWithDialog`) e, no Android 13+, permissão de notificação (`POST_NOTIFICATIONS`) com explicação clara de que serve para mostrar a barra de progresso do download.
2. **`HomeScreen` e `ModelSummaryCard` (`lib/features/home/home_screen.dart`, `lib/features/shared_widgets/model_summary_card.dart`):**
   - Observar `modelDownloadControllerProvider` na `HomeScreen`:
     - Se houver **qualquer** download ativo (mesmo de um modelo diferente do `active_model_id`), refletir seu nome, progresso em tempo real (`LinearProgressIndicator`) e estado (`Baixando (XX%)…`, `Na fila: +N modelo(s)` ou `Interrompido em XX%`) no `ModelSummaryCard` — tocando no botão leva direto para `/models`;
     - Garantir que `HomeScreen` atualize imediatamente ao concluir um download sem depender apenas de `context.push().then(...)`.

**Commit sugerido:** `feat(ui): bind ModelsScreen and HomeScreen to persistent FIFO download state`

---

### Etapa 5 — Correção Completa da Exclusão de Tarefas via Chat (4 Camadas de Defesa)

**Arquivos envolvidos:**
- `lib/actions/action_router.dart`
- `lib/actions/task_semantics.dart`
- `lib/domain/chat_service.dart`
- `test/actions_and_time_parser_test.dart`
- `test/task_semantics_test.dart`

**Ações:**
1. **Corrigir precedência em `ActionRouter.routeUserMessage` (`lib/actions/action_router.dart:331-487`):**
   - Criar flag `final mentionsTask = RegExp(r'\btarefas?\b').hasMatch(lower);`.
   - Nas regras de timer/alarme (`linhas 336-463`), **não** interceptar se `mentionsTask == true` (evita que `"excluir tarefa configurar alarme"` ou `"apagar tarefa timer"` vá para o Relógio!).
   - Inverter/proteger a ordem entre listagem e mutação de tarefas:
     - Executar **`_tryHandleDeleteTask`**, `_tryHandleUpdateTaskStatus`, `_tryHandleUpdateTask`, `_tryHandleAddTask` **antes** de `_tryHandleListTasks`, **OU** adicionar guarda em `_tryHandleListTasks` retornando `null` se a frase contiver verbos de mutação (`excluir|exclua|exclui|apagar|apague|apaga|deletar|delete|deleta|remover|remova|remove|tirar|tire|tira|descartar|descarte|eliminar|elimine|limpar|limpe|criar|crie|adicionar|adicione|anotar|anote|editar|edite|renomear|alterar|mudar|concluir|finalizar|marcar`). Idealmente aplicar **ambas** as proteções!
2. **Tornar `_stripConversationalLead`, `_stripConversationalTail` e `_tryHandleDeleteTask` abrangentes para PT-BR natural (`lib/actions/action_router.dart`):**
   - Expandir `_stripConversationalLead` (`:1434-1454`) para remover também:
     - `"eu "` (`"eu quero..."`, `"eu preciso..."`, `"eu gostaria de..."`);
     - `"você poderia"`, `"vc poderia"`, `"você consegue"`, `"vc consegue"`, `"tem como"`, `"dá pra"`, `"da pra"`, `"dá para"`, `"da para"`, `"será que você pode"`, `"sera que voce pode"`, `"faz favor de"`, `"faz o favor de"`, `"me "` (ex.: `"me exclui..."`, `"me apaga..."`).
   - Adicionar `_stripTaskQueryNoise(String raw)` removendo sufixos comuns no fim da query:
     - Pontuação final (`[?!.]+$`);
     - Expressões de cortesia/destinatário: `,?\s*(?:por\s+favor|pfv|pls|pra\s+mim|para\s+mim|agora|j[áa]|por\s+gentileza)$`;
     - Sufixos de contexto de lista: `\s+(?:da\s+minha\s+lista\s+de\s+tarefas|da\s+lista\s+de\s+tarefas|das?\s+minhas?\s+tarefas?|de\s+minhas?\s+tarefas?|das?\s+tarefas?|do\s+hist[óo]rico(?:\s+de\s+tarefas)?)$`;
     - Aspas envolvendo o título (`"..."`, `'...'`).
   - Expandir `_tryHandleDeleteTask` (`:788-816`):
     - Verbos: `excluir|exclua|exclui|apagar|apague|apaga|deletar|delete|deleta|remover|remova|remove|tirar|tire|tira|descartar|descarte|eliminar|elimine|limpar|limpe`;
     - Permitir `"pra mim"` / `"para mim"` opcional logo após o verbo (`"apaga pra mim a tarefa X"`);
     - Determinantes compostos: `(?:(?:a|o|as|os)\s+)?(?:(?:minha|meu|minhas|meus|essa|esse|esta|este|aquela|aquele)\s+)?`;
     - Conectores opcionais após `tarefa`: `(?:chamada\s+|com\s+(?:o\s+)?nome\s+|intitulada\s+|n[úu]mero\s+|n[º°]\s*|de\s+)?`;
     - **Caso 1 — Exclusão com a palavra `tarefa` + alvo** → `_executeDeleteTask(query: cleanedQuery)`;
     - **Caso 2 — Exclusão com `das (minhas) tarefas` / `da (minha) lista de tarefas`** → `_executeDeleteTask(query: cleanedQuery)`;
     - **Caso 3 — Exclusão sem especificar qual tarefa** (ex.: `"excluir tarefa"`, `"apagar uma tarefa"`, `"quero excluir uma tarefa"`):
       - Buscar todas as tarefas em `dataStore.listTasks(onlyPending: false, onlyHistory: false)`;
       - Se vazio → responder `"Você não tem nenhuma tarefa cadastrada para excluir."`;
       - Se houver 1 ou mais → listar até 6 tarefas como Quick Replies e abrir `PendingAction(tool: 'task_disambiguation', step: 'delete_task', args: {'candidateIds': ...})` perguntando `"Qual tarefa você quer excluir?"`.
     - **Caso 4 — Exclusão implícita sem a palavra `tarefa`** (ex.: `"excluir comprar pão"`, `"apaga revisar relatório"`):
       - Similar ao `implicitDoneFree` (`linha 871`), só dispara se `TaskMatcher.findMatches(allTasks, cleanedQuery)` encontrar **pelo menos 1 tarefa real** no banco (não interfere em conversas normais como `"apagar a luz"` ou `"deletar um arquivo"`).
   - Em `_executeDeleteTask` (`:1078-1129`):
     - Checar o retorno booleano:
       ```dart
       final deleted = await dataStore.deleteTask(resolved.id);
       if (!deleted) {
         return ActionRouteResult(
           handled: true,
           responseText:
               'Não consegui excluir a tarefa **${resolved.title}** (ela pode já ter sido removida).',
         );
       }
       ```
3. **Corrigir `_resolveTaskDisambiguation` (`lib/actions/action_router.dart:1232-1277`):**
   - Aceitar seleção por número ou ordinal PT-BR antes do `TaskMatcher`:
     - `"1"`, `"a 1"`, `"primeira"`, `"primeiro"`, `"1ª"`, `"1º"` → `candidates[0]`;
     - `"2"`, `"a 2"`, `"segunda"`, `"segundo"`, `"2ª"`, `"2º"` → `candidates[1]` (e assim por diante até `candidates.length`);
     - `"última"`, `"ultima"`, `"último"`, `"ultimo"` → `candidates.last`.
   - Se o usuário responder algo inválido durante a desambiguação (em vez de cancelar/mudar de assunto), evitar que caia em alucinação silenciosa.
4. **Endurecer `tryHandleLlmToolCall` (`lib/actions/action_router.dart:490-683`) e `TaskMatcher` (`lib/actions/task_semantics.dart`):**
   - Aceitar `<tool>{...}</tool>` **e** `<tool_call>{...}</tool_call>` (case-insensitive, `dotAll: true`);
   - Aceitar tanto `decoded['args']` quanto `decoded['arguments']` (inclusive se `arguments` vier serializado como string JSON);
   - Criar helper `int? _parseFlexibleInt(dynamic value)` que aceita `num` ou `String` (removendo `#` e espaços, ex.: `"#3"` → `3`, `"3"` → `3`), usando-o em `delete_task`, `update_task`, `update_task_status`, `complete_task`;
   - Em `delete_task`, ler `query` de `args['query'] ?? args['title'] ?? args['name'] ?? args['task'] ?? args['task_name']` e `id` de `args['id'] ?? args['task_id']`;
   - Em `TaskMatcher.findMatches` (`lib/actions/task_semantics.dart:262-343`):
     - Aceitar `#<id>` mesmo quando seguido de título/status (ex.: `#3 "Comprar pão" [Em Andamento]` → extrair ID `3` se existir em `tasks`!);
     - Remover sufixo `[Em Andamento]` / `[Feito]` / `[Não concluído]` e aspas na normalização da query;
     - Adicionar `'lista'`, `'historico'`, `'mim'`, `'pfv'` em `_stopwords`.
5. **Guarda anti-alucinação em `ChatService` (`lib/domain/chat_service.dart:258-313`):**
   - **Não vazar `<tool>`/`<tool_call>` cru na tela:** se o buffer começar com `<tool` (ou contiver `<tool>`/`<tool_call>`), segurar a exibição ou exibir estado neutro até o fim da geração e o processamento por `tryHandleLlmToolCall`;
   - **Guarda pós-geração contra falsa confirmação de exclusão:**
     - Se `fallbackTool.handled == false` **e** o texto gerado pelo LLM contiver afirmação de exclusão de tarefa (ex.: `RegExp(r'\b(exclu[íi]|exclu[íi]da|apaguei|apagada|removi|removida|deletei|deletada)\b.*\btarefa\b|\btarefa\b.*\b(exclu[íi]da|apagada|removida|deletada)\b', caseSensitive: false)`) **OU** o prompt do usuário claramente pediu exclusão de tarefa sem que nenhuma mutação tenha ocorrido:
       1. Tentar resolver via `actionRouter.recoverTaskDeletionFromContext(userText: displayUserText, llmText: finalOutput)` (checando se algum título de tarefa real aparece no texto do usuário ou do LLM; se houver match único, executar `deleteTask` de verdade; se houver múltiplos ou nenhum, abrir desambiguação com Quick Replies);
       2. **Jamais** persistir no chat a afirmação falsa do LLM dizendo que excluiu se `deleteTask` não retornou `true`!

**Commit sugerido:** `fix(tasks): harden delete_task routing, tool-call parsing and anti-hallucination guard`

---

## 4. Critérios de Aceite e Verificação Obrigatória

### 4.1. Testes automatizados obrigatórios (`dart analyze` + `flutter test`)

O agente deve criar/atualizar testes cobrindo explicitamente:
1. **Wordmark & Hero Banner (`test/widget_test.dart`):**
   - Sem sobreposição entre mascote, wordmark e slogan em `320×640`, `360×640`, `412×915` e `800×1280`;
   - Alinhamento à esquerda entre `lori_hero_wordmark` e `lori_hero_slogan`.
2. **Fila FIFO & Persistência de Download (`test/model_download_controller_test.dart` — novo):**
   - Enfileirar modelos A, B e C dispara **apenas A**; B fica na posição `#1` e C na `#2`;
   - Ao concluir A, **B inicia automaticamente** (e nunca C antes de B);
   - Remover B da fila não interrompe A; ao concluir A, C inicia;
   - Simular saída/retorno da `ModelsScreen` (dispose + novo `pumpWidget` no mesmo `ProviderScope`) mantém a barra de progresso e a `%` visíveis;
   - Simular reinício do app após force-close (`reconcileOnAppStart`) com download interrompido em 42%: estado volta como `interrupted` em `42%` com ação de retomar disponível, sem perder a barra nem iniciar download silencioso;
   - Simular reinício do app quando o download ainda está `running` no backend: reconecta e exibe a barra de progresso em andamento.
3. **Exclusão de Tarefas via Chat (`test/actions_and_time_parser_test.dart` e `test/task_semantics_test.dart`):**
   - `"Excluir comprar pão das minhas tarefas"` → **exclui** de verdade (não lista tarefas!);
   - `"Eu quero excluir a minha tarefa comprar pão, por favor"` → **exclui**;
   - `"Exclui pra mim a tarefa revisar relatório da minha lista de tarefas"` → **exclui**;
   - `"Tira a tarefa comprar pão"` / `"Apaga comprar pão"` → **exclui**;
   - `"Excluir a tarefa configurar alarme"` → **exclui a tarefa** (não chama `dismissAlarm`!);
   - `"Excluir tarefa"` (sem título) → lista tarefas em Quick Replies e exclui a escolhida;
   - Desambiguação respondendo `"1"` ou `"a primeira"` → exclui a tarefa correta;
   - `tryHandleLlmToolCall` com `<tool_call>{"name":"delete_task","arguments":{"id":"2"}}</tool_call>` e com `{"name":"delete_task","args":{"query":"#2 \"Comprar pão\" [Em Andamento]"}}` → **exclui**;
   - LLM fake alucinando `"Pronto! Excluí a tarefa Comprar pão."` **sem `<tool>`** → guarda anti-alucinação impede resposta falsa (executa a exclusão real ou pede confirmação/desambiguação com Quick Replies; nunca mente que excluiu mantendo a tarefa no SQLite!).

### 4.2. Checklist de Validação Manual no Android (Emulador ou Aparelho Físico)

- [ ] **Wordmark:** abrir `HomeScreen` e confirmar que `Lori` está nítido, com a mesma proporção visual de antes e alinhado à esquerda com o slogan.
- [ ] **Notificação + Fila FIFO:** na `ModelsScreen`, tocar em **Baixar** no modelo A e, em seguida, no modelo B. Verificar:
  - Notificação do Android aparece na barra de status com barra de progresso atualizando;
  - Modelo A mostra barra de progresso; Modelo B fica como **Na fila (#1)** e só inicia quando A termina.
- [ ] **Background / Bloqueio de tela:** com download em andamento, minimizar o app e bloquear a tela por 15–30 segundos; desbloquear e voltar ao app (e alternar entre Home e Modelos). Verificar que o download continuou e a barra de progresso continua visível sem desaparecer.
- [ ] **Fechar completamente o app (swipe-kill nos Recentes):** com download em andamento, encerrar o app nos Recentes e reabrir. Verificar que a notificação órfã é limpa (ou reconectada se o SO manteve viva) e a UI exibe claramente **"Interrompido em XX%"** com barra de progresso + botão **"Retomar"** (retomando da mesma `%`).
- [ ] **Exclusão de tarefa via chat:** criar uma tarefa, pedir para excluir com linguagem natural (ex.: *"Lori, exclui a tarefa X das minhas tarefas"*, *"apaga a tarefa X por favor"*), abrir **Minhas Tarefas** e confirmar que a tarefa **realmente foi removida** do banco.
