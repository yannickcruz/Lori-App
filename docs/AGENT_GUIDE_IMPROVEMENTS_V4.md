# AGENT_GUIDE — Melhorias V4 (SnackBar Temporário 5s + Botão Desfazer Ciano, Segundo Header de Estatísticas no Chat e Ajuste em Sobre)

> **Objetivo:** Especificar, com diagnóstico técnico exato no código atual da **Lori**, as três atualizações e correções solicitadas:
> 1. **Correção do SnackBar na aba de Tarefas (e tema global):** desaparecer automaticamente após **5 segundos** (sem ficar preso na tela) e corrigir a cor do botão **`Desfazer`** para o **ciano padrão do app (`LoriTokens.accent`)**;
> 2. **Novo toggle nas Configurações (`Mostrar estatísticas nas conversas`):** desligado por padrão; quando ativado, renderiza um **segundo header ultra compacto** no `ChatScreen`, logo abaixo do header da Lori, exibindo **tok/s**, **tokens totais no chat**, **tokens na última pergunta**, **temperatura da CPU**, **consumo de RAM** e **modelo atual carregado**;
> 3. **Refinamento na aba `Sobre o Lori`:** renomear `CRÉDITOS E AUTORIA` para **`CRÉDITOS`** e remover a frase descritiva abaixo do nome do autor.

---

## 1. Diagnóstico do Estado Atual (Verificado no Código)

### 1.1. SnackBar com "Desfazer" escuro e preso na tela (`lib/core/theme/app_theme.dart`, `lib/features/tasks/tasks_screen.dart`)

A imagem reportada mostra exatamente o `SnackBar` emitido em `TasksScreen._changeTaskStatus()` (`lib/features/tasks/tasks_screen.dart:103-116`):

```dart
ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(message),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () async { ... },
      ),
    ),
  );
```

Inspeção direta do pacote **`material_ui-1.11.1`** utilizado pelo app comprova as duas causas-raiz:

1. **Por que o SnackBar nunca desaparecia até fechar o app:**
   - Em `material_ui-1.11.1/lib/src/snack_bar.dart:323`, o construtor de `SnackBar` usa a regra do Material 3:
     ```dart
     persist = persist ?? action != null;
     ```
   - E em `material_ui-1.11.1/lib/src/scaffold.dart:676-683`, o timer do `ScaffoldMessengerState` verifica:
     ```dart
     if (snackBar.persist) {
       return;
     }
     hideCurrentSnackBar(reason: SnackBarClosedReason.timeout);
     ```
   - Como `TasksScreen` passa `action: SnackBarAction(...)` sem `persist: false`, o `SnackBar` nasce com `persist = true` e **o timeout nunca dispara**.
   - **Solução:** definir explicitamente `duration: const Duration(seconds: 5)` e `persist: false` no `SnackBar` de `TasksScreen` (e padronizar também no `SnackBar` com `SnackBarAction` de `lib/features/models/models_screen.dart:161-169`).

2. **Por que o botão `"Desfazer"` ficou quase invisível com fonte escura:**
   - Em `lib/core/theme/app_theme.dart:34-42`, `LoriTheme.darkTheme.snackBarTheme` define o fundo escuro `backgroundColor: LoriTokens.surfaceElevated` (`#071D2A`), mas **não define `actionTextColor`**.
   - Sem `actionTextColor`, `SnackBarAction` usa `_SnackbarDefaultsM3.actionTextColor` (`material_ui-1.11.1/lib/src/generated/snackbar_defaults_m3.g.dart:21-35`), que aponta para `colorScheme.inversePrimary` — uma cor escura pensada para fundos claros de `inverseSurface`, resultando em texto escuro sobre `#071D2A`.
   - **Solução:** adicionar `actionTextColor: LoriTokens.accent` e `disabledActionTextColor: LoriTokens.textHint` globalmente em `LoriTheme.darkTheme.snackBarTheme` (`lib/core/theme/app_theme.dart:34-42`) **e** reforçar `textColor: LoriTokens.accent` no `SnackBarAction` de `TasksScreen`.

---

### 1.2. Estatísticas de Conversa e Telemetria de CPU/RAM (`SettingsScreen`, `ChatScreen`, `MainActivity.kt`)

1. **Configurações (`lib/features/settings/settings_screen.dart`):**
   - Atualmente persiste `temperature`, `context_length`, `max_new_tokens`, `compute_backend_mode`, `compute_gpu_layers`, `custom_persona` e `hf_token`, mas não possui chave nem toggle para exibir estatísticas no chat.
2. **Telemetria Nativa (`android/app/src/main/kotlin/br/dev/lori/lori/MainActivity.kt`, `lib/data/telemetry/device_telemetry_service.dart`):**
   - Já coleta `processPssKb` (RAM do processo em MB) e `batteryTempCelsius`, mas **ainda não lê sensores térmicos de CPU (`/sys/class/thermal/thermal_zone*/temp`)**.
   - Importante: em aparelhos Android recentes com SELinux restrito para apps de terceiros, `/sys/class/thermal/` pode estar inacessível; por isso, deve tentar sensores de CPU primeiro (`cpu`, `tsens`, `soc`, `ap`, `cluster`, `big`, `little`) e cair de forma limpa para `batteryTempCelsius` (identificado na UI) ou `N/D` sem falhar.
3. **Header do Chat (`lib/features/chat/chat_screen.dart`):**
   - `_buildHeader` ocupa a barra superior e abaixo dela ficam apenas `_buildNoModelBanner()` e `_buildActiveTimerBanner()` (`linhas 520-529`), seguidos imediatamente pela `ListView.separated(reverse: true, ...)` de mensagens.
   - Um segundo header fino (~28–40 px), exibido apenas quando a opção estiver ligada, não compromete a área útil de mensagens.

---

### 1.3. Aba "Sobre o Lori" (`lib/features/about/about_screen.dart:68-167`)

- Linha `73`: `const SectionTitle('CRÉDITOS E AUTORIA')` → deve virar `const SectionTitle('CRÉDITOS')`.
- Linhas `112-116`: remover o `const SizedBox(height: 10)` e o texto `'Autor e criador da Lori — assistente pessoal offline com inferência local em dispositivos Android.'`.

---

## 2. Regras de Operação para o Agente Executor

1. **Commits incrementais obrigatórios:** faça **1 commit atômico por etapa** (Etapas 1 a 4), rodando `dart analyze` e `flutter test` antes de cada commit.
2. **Convenções obrigatórias do projeto:**
   - Sempre importar `package:material_ui/material_ui.dart` e `package:cupertino_ui/cupertino_ui.dart` (nunca `package:flutter/material.dart`);
   - Usar exclusivamente tokens centralizados de `LoriTokens` (`lib/core/theme/app_tokens.dart`) e `LoriTypography` (`lib/core/theme/app_typography.dart`);
   - Textos de UI e documentação em **pt-BR**; identificadores de código e commits em **inglês**.
3. **Compacidade visual do segundo header:** nunca expandir acima de 2 linhas compactas em telas estreitas (`360–412 px`); usar fontes pequenas (`10.5–11 px`) e abreviações claras para preservar o máximo espaço para o chat.

---

## 3. Plano de Implementação em Etapas

### Etapa 1 — Correção Global de `SnackBarTheme`, Timeout de 5s na Aba de Tarefas e Ajuste na Aba "Sobre"

**Arquivos:**
- `lib/core/theme/app_theme.dart`
- `lib/features/tasks/tasks_screen.dart`
- `lib/features/models/models_screen.dart`
- `lib/features/about/about_screen.dart`
- `test/tasks_screen_test.dart`
- `test/widget_test.dart`

**Ações:**
1. **`lib/core/theme/app_theme.dart` (`linhas 34-42`):**
   - Adicionar `actionTextColor: LoriTokens.accent` e `disabledActionTextColor: LoriTokens.textHint` dentro de `SnackBarThemeData`.
2. **`lib/features/tasks/tasks_screen.dart` (`linhas 103-116`):**
   - No `SnackBar` de `_changeTaskStatus`:
     - Definir `duration: const Duration(seconds: 5),`
     - Definir `persist: false,` (imprescindível no `material_ui-1.11.1` para não ignorar o timeout quando há `action`)
     - Definir `textColor: LoriTokens.accent` no `SnackBarAction(label: 'Desfazer', ...)`.
3. **`lib/features/models/models_screen.dart` (`linhas 161-170`):**
   - Garantir também `duration: const Duration(seconds: 5)` e `persist: false` no `SnackBar` de permissão com `SnackBarAction`.
4. **`lib/features/about/about_screen.dart` (`linhas 73 e 112-117`):**
   - Alterar `SectionTitle('CRÉDITOS E AUTORIA')` para `SectionTitle('CRÉDITOS')`.
   - Remover o `SizedBox(height: 10)` e o texto `'Autor e criador da Lori — assistente pessoal offline com inferência local em dispositivos Android.'`.
5. **Testes:**
   - Em `test/tasks_screen_test.dart`: testar que o `SnackBar` `'Tarefa movida para o Histórico como Feito.'` exibe o botão `'Desfazer'` com cor `LoriTokens.accent`, permanece visível antes dos 5s (ex.: após 4s) e **desaparece automaticamente após 5s** (`tester.pump(const Duration(seconds: 5))` + `pumpAndSettle`).
   - Em `test/widget_test.dart`: atualizar a asserção da `AboutScreen` de `'CRÉDITOS E AUTORIA'` para `'CRÉDITOS'` e garantir `findsNothing` para `'Autor e criador da Lori'`.

---

### Etapa 2 — Temperatura da CPU na Telemetria Nativa e Chave `show_chat_stats`

**Arquivos:**
- `android/app/src/main/kotlin/br/dev/lori/lori/MainActivity.kt`
- `lib/data/telemetry/device_telemetry_service.dart`
- `lib/engine/compute_config.dart` (ou novo constante em `ComputeSettingsKeys` / `ChatStatsSettingsKeys`)
- `test/compute_and_vulkan_fallback_test.dart`

**Ações:**
1. **Sensor de temperatura da CPU em `MainActivity.kt` (`readTelemetrySnapshot`):**
   - Implementar `readCpuTempCelsius(): Double?`:
     - Percorrer `/sys/class/thermal/thermal_zone0..49`;
     - Ler `type` e `temp`; priorizar zonas cujo `type` contenha `cpu`, `tsens`, `soc`, `ap`, `cluster`, `big` ou `little`;
     - Normalizar leituras brutas: se `abs(raw) > 200`, dividir por `1000.0` (millicelsius → °C); validar faixa plausível (`5.0..120.0` °C);
     - Capturar exceções/SELinux silenciosamente retornando `null` caso o sistema restrinja `/sys/class/thermal`.
   - Incluir `"cpuTempCelsius"` no mapa retornado por `getTelemetrySnapshot`.
2. **`lib/data/telemetry/device_telemetry_service.dart`:**
   - Adicionar `final double? cpuTempCelsius;` e `final bool isCpuTempFromBatteryFallback;` (ou getter `double? get effectiveCpuTempCelsius => cpuTempCelsius ?? batteryTempCelsius;` + `bool get hasDedicatedCpuTemp => cpuTempCelsius != null;`) em `DeviceTelemetrySnapshot`.
   - No fallback Linux/desktop (`getSnapshot` fora do Android), tentar também ler `/sys/class/thermal/thermal_zone0/temp` opcionalmente sem nunca falhar.
3. **Chave de configuração (`lib/engine/compute_config.dart`):**
   - Adicionar `static const String showChatStats = 'show_chat_stats';` em `ComputeSettingsKeys` (padrão `'false'`).
4. **Testes em `test/compute_and_vulkan_fallback_test.dart`:**
   - Validar parsing de `cpuTempCelsius` presente vs. fallback para `batteryTempCelsius` quando `cpuTempCelsius` é `null`.

---

### Etapa 3 — Switch `'Mostrar estatísticas nas conversas'` em Configurações + Segundo Header Compacto no `ChatScreen`

**Arquivos:**
- `lib/features/settings/settings_screen.dart`
- `lib/domain/prompt_builder.dart` (expor `static int estimateTokens(String text)`)
- `lib/features/chat/chat_screen.dart`
- `lib/features/chat/widgets/chat_stats_bar.dart` (novo widget dedicado e enxuto)

**Ações:**
1. **`lib/features/settings/settings_screen.dart`:**
   - Carregar `bool _showChatStats = (settings[ComputeSettingsKeys.showChatStats] ?? 'false').toLowerCase() == 'true';` em `_loadSettings()`.
   - Na seção **`PARÂMETROS DE GERAÇÃO`** (ou logo abaixo da barra de contexto máximo), adicionar uma linha limpa com `Switch`:
     - Título: **`Mostrar estatísticas nas conversas`** (`Key('settings_show_chat_stats_switch')`)
     - Subtítulo discreto: *Exibe tok/s, tokens, temperatura, RAM e modelo abaixo do topo do chat.*
   - Persistir `ComputeSettingsKeys.showChatStats` em `_saveSettings()`.
2. **`lib/domain/prompt_builder.dart`:**
   - Extrair o estimador já existente (`_estimateTokens`, linha 80) para método estático reutilizável `static int estimateTokens(String text)`.
3. **Widget `ChatStatsBar` (`lib/features/chat/widgets/chat_stats_bar.dart`):**
   - Faixa compacta horizontal abaixo de `_buildHeader` no `ChatScreen` (`key: const Key('chat_stats_header')`):
     - Fundo `LoriTokens.surfaceElevated.withValues(alpha: 0.72)`, padding `symmetric(horizontal: 12, vertical: 5)`, borda inferior `1px` `LoriTokens.borderSubtle`.
     - Conteúdo organizado em `Wrap(spacing: 10, runSpacing: 3)` com itens curtos em `LoriTypography.messageTime` (`fontSize: 10.5`):
       1. **Velocidade:** `'${tps.toStringAsFixed(1)} tok/s'` (ou `'-- tok/s'` antes da primeira geração) — prioriza `engine.lastPerfMetrics?.evalTokensPerSec ?? engine.lastTokensPerSecond`.
       2. **Tokens totais no chat:** `'Chat: $totalChatTokens tok'` (soma de `PromptBuilder.estimateTokens(m.content)` para mensagens não vazias da conversa atual).
       3. **Tokens na última pergunta:** `'Perg: $lastPromptTokens tok'` — contagem da última mensagem `MessageRole.user` em `_messages` (usando `PromptBuilder.estimateTokens` para consistência imediata com o total, ou `0 tok` quando vazia).
       4. **Temperatura CPU:** `'CPU: ${temp.toStringAsFixed(0)}°C'` (se `telemetry.cpuTempCelsius != null`), `'Temp: ${temp.toStringAsFixed(0)}°C'` (se fallback de bateria) ou `'CPU: N/D'`.
       5. **Consumo de RAM:** `'RAM: ${pssMb.toStringAsFixed(0)} MB'` (de `telemetry.processPssMb`, ou `'RAM: N/D'` fora do Android).
       6. **Modelo carregado:** nome compacto do modelo ativo + estado/backend (ex.: `'Qwen3.5 0.8B • CPU'`, `'Qwen3 1.7B • Vulkan'`, ou `'Sem modelo'`/`'Não carregado'`).
4. **`lib/features/chat/chat_screen.dart`:**
   - Adicionar estado `_showChatStats` (`false` por padrão), `_loadedModelLabel`, `_telemetrySnapshot`, e `Timer? _statsRefreshTimer`.
   - Ao carregar conversa (`_initConversationFromDb`), voltar de `/models` ou `/settings`, e ao concluir geração/envio de mensagem:
     - Ler `show_chat_stats` e `active_model_id` do DB;
     - Resolver nome amigável do modelo atual via `catalogRepositoryProvider` + `llmEngineProvider.isLoaded` / `lastLoadResult`;
     - Atualizar `deviceTelemetryServiceProvider.getSnapshot()`;
     - Manter timer periódico leve de **4 segundos** *somente enquanto `_showChatStats == true`*, cancelado em `dispose()` e quando `_showChatStats == false`.
   - Renderizar `if (_showChatStats) ChatStatsBar(...)` imediatamente abaixo de `_buildHeader(context)` e antes da `Divider` / banners / `Expanded`.

---

### Etapa 4 — Testes Completos, Documentação e Verificação

**Arquivos:**
- `test/benchmark_and_settings_test.dart`
- `test/widget_test.dart`
- `docs/DECISIONS.md`

**Ações:**
1. **Testes em `test/benchmark_and_settings_test.dart`:**
   - Verificar que o switch **`Mostrar estatísticas nas conversas`** inicia desligado (`false`) em `SettingsScreen` e persiste `'true'` ao alternar e salvar.
2. **Testes em `test/widget_test.dart`:**
   - Verificar que no `ChatScreen` com `show_chat_stats` desligado (padrão), `Key('chat_stats_header')` **não aparece** (`findsNothing`).
   - Verificar que com `show_chat_stats = 'true'`, `Key('chat_stats_header')` aparece logo abaixo do header da Lori exibindo `tok/s`, `Chat:`, `Perg:`, `CPU:` (ou `Temp:`), `RAM:` e nome do modelo atual.
3. **Documentação (`docs/DECISIONS.md`):**
   - Registrar seção 22 documentando o comportamento de `persist: false` + `actionTextColor` no `SnackBar` em `material_ui`, o segundo header opt-in de estatísticas do chat e os limites de leitura térmica em Android.
4. **Validação final antes de fechar:**
   - `dart analyze` (0 issues)
   - `flutter test` (100% passando)
   - `flutter build apk --release` e atualizar cópia na raiz (`lori-release.apk`) se solicitado.

---

## 4. Critérios de Aceite

- [ ] Na aba de Tarefas, mover uma tarefa para `Histórico` ou reabri-la exibe o `SnackBar` com o botão **`Desfazer` em ciano (`LoriTokens.accent`)** e **desaparece sozinho após 5 segundos**.
- [ ] Em Configurações, o switch **`Mostrar estatísticas nas conversas`** inicia **desligado** por padrão.
- [ ] Quando ativado, o `ChatScreen` exibe um segundo header discreto e compacto logo abaixo do topo da Lori com `tok/s`, tokens totais no chat, tokens na última pergunta, temperatura da CPU/aparelho, consumo de RAM e modelo carregado.
- [ ] Na aba `Sobre o Lori`, o título da seção é apenas **`CRÉDITOS`** e a linha abaixo do nome (`Autor e criador da Lori...`) foi removida.
- [ ] `dart analyze` e `flutter test` passam com 100% de sucesso.
