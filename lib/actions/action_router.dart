import 'dart:convert';
import '../core/clock/app_clock.dart';
import '../domain/models/task_event_models.dart';
import '../domain/timer_service.dart';
import 'pending_action.dart';
import 'pt_br_time_parser.dart';
import 'task_semantics.dart';
import 'tools/lori_tools.dart';

/// Hybrid router (Section 7.2 & 7.4):
/// 1. Deterministic PT-BR rules first
/// 2. PendingAction resolution via Quick Reply chips or follow-up replies
/// 3. Validated `<tool>{...}</tool>` fallback extraction
class ActionRouter {
  final PtBrTimeParser timeParser;
  final SystemIntentLauncher intentLauncher;
  final ToolDataStore dataStore;
  final LoriTimerService? timerService;
  final CalculatorTool calculator;
  final AppClock clock;

  const ActionRouter({
    required this.timeParser,
    required this.intentLauncher,
    required this.dataStore,
    this.timerService,
    this.calculator = const CalculatorTool(),
    this.clock = const AppClock(),
  });

  /// Resolves a user tap on a Quick Reply chip or direct reply to a [PendingAction].
  Future<ActionRouteResult> resolvePendingAction({
    required PendingAction pending,
    required String userReply,
  }) async {
    final normalized = userReply
        .replaceFirst(RegExp(r'^[✓✕]\s*'), '')
        .trim()
        .toLowerCase();

    if (pending.tool == 'set_alarm') {
      if (pending.step == 'clarify_period') {
        final baseHour = (pending.args['hour'] as num).toInt();
        final minute = (pending.args['minute'] as num? ?? 0).toInt();
        final dayLabel = pending.args['dayLabel'] as String? ?? 'hoje';

        int finalHour = baseHour;
        if (normalized.contains('noite') || normalized.contains('tarde')) {
          if (finalHour < 12) finalHour += 12;
        } else if (normalized.contains('manhã') || normalized.contains('manha')) {
          if (finalHour == 12) finalHour = 0;
        } else {
          return ActionRouteResult.unhandled;
        }

        final hhmm =
            '${finalHour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
        return ActionRouteResult(
          handled: true,
          responseText:
              'Beleza! Vou configurar um alarme para $dayLabel, às $hhmm.\n\n'
              'Você gostaria de usar o som padrão do sistema?',
          quickReplies: const ['✓ Sim', '✕ Não'],
          pendingAction: PendingAction(
            tool: 'set_alarm',
            step: 'confirm_sound',
            args: {
              ...pending.args,
              'hour': finalHour,
              'minute': minute,
            },
          ),
        );
      }

      if (pending.step == 'confirm_sound') {
        final hour = (pending.args['hour'] as num).toInt();
        final minute = (pending.args['minute'] as num? ?? 0).toInt();
        final dayLabel = pending.args['dayLabel'] as String? ?? 'amanhã';
        final label = pending.args['label'] as String?;
        final hhmm =
            '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

        final warningSuffix = _buildNextOccurrenceNote(
          dayLabel: dayLabel,
          hour: hour,
          minute: minute,
        );

        if (normalized == 'sim' || normalized.startsWith('sim')) {
          await intentLauncher.setAlarm(
            hour: hour,
            minute: minute,
            label: label,
            skipUi: true,
          );
          await dataStore.saveLastAlarm(
            hour: hour,
            minute: minute,
            label: label,
          );
          return ActionRouteResult(
            handled: true,
            responseText:
                'Pronto! Alarme definido para $dayLabel às $hhmm.$warningSuffix',
          );
        } else if (normalized == 'não' ||
            normalized == 'nao' ||
            normalized.startsWith('não') ||
            normalized.startsWith('nao')) {
          await intentLauncher.setAlarm(
            hour: hour,
            minute: minute,
            label: label,
            skipUi: false,
          );
          await dataStore.saveLastAlarm(
            hour: hour,
            minute: minute,
            label: label,
          );
          return ActionRouteResult(
            handled: true,
            responseText:
                'Abri o Relógio para você escolher o som.$warningSuffix',
          );
        }
      }
    }

    if (pending.tool == 'timer_control') {
      if (normalized == 'pausar timer') {
        return _handlePauseTimer();
      }
      if (normalized == 'retomar timer') {
        return _handleResumeTimer();
      }
      if (normalized == 'encerrar timer' || normalized == 'cancelar timer') {
        return _handleCancelTimer();
      }
      if (normalized == 'abrir timers') {
        final opened = await intentLauncher.showTimers();
        return ActionRouteResult(
          handled: true,
          responseText: opened
              ? 'Abri a lista de timers do Relógio.'
              : 'Não encontrei um app de Relógio compatível neste aparelho.',
        );
      }
      return ActionRouteResult.unhandled;
    }

    if (pending.tool == 'task_disambiguation') {
      return _resolveTaskDisambiguation(pending, userReply);
    }

    if (pending.tool == 'open_clock') {
      if (normalized == 'abrir alarmes' || normalized == 'abrir alarme') {
        final opened = await intentLauncher.showAlarms();
        return ActionRouteResult(
          handled: true,
          responseText: opened
              ? 'Abri a lista de alarmes do Relógio.'
              : 'Não encontrei um app de Relógio compatível neste aparelho.',
        );
      }
      if (normalized == 'abrir timers' || normalized == 'abrir timer') {
        final opened = await intentLauncher.showTimers();
        return ActionRouteResult(
          handled: true,
          responseText: opened
              ? 'Abri a lista de timers do Relógio.'
              : 'Não encontrei um app de Relógio compatível neste aparelho.',
        );
      }
      return ActionRouteResult.unhandled;
    }

    if (pending.tool == 'add_event') {
      final title = (pending.args['title'] as String?) ?? 'Compromisso';
      final notes = pending.args['notes'] as String?;

      if (pending.step == 'clarify_period') {
        final baseHour = (pending.args['hour'] as num).toInt();
        final minute = (pending.args['minute'] as num? ?? 0).toInt();
        final baseDate = DateTime.tryParse(
              pending.args['baseDateIso'] as String? ?? '',
            ) ??
            clock.now();

        int finalHour = baseHour;
        if (normalized.contains('noite') || normalized.contains('tarde')) {
          if (finalHour < 12) finalHour += 12;
        } else if (normalized.contains('manhã') || normalized.contains('manha')) {
          if (finalHour == 12) finalHour = 0;
        } else {
          return ActionRouteResult.unhandled;
        }

        final startsAt = DateTime(
          baseDate.year,
          baseDate.month,
          baseDate.day,
          finalHour,
          minute,
        );
        final event = await dataStore.addEvent(title, startsAt, notes: notes);
        return ActionRouteResult(
          handled: true,
          responseText: _formatEventConfirmation(event),
        );
      }

      if (pending.step == 'clarify_time') {
        final dateBase = DateTime.tryParse(
              pending.args['dateIso'] as String? ?? '',
            ) ??
            clock.now();
        final parsed = timeParser.parseDateTime(userReply) ??
            timeParser.parseDateTime('às $userReply');
        if (parsed == null) {
          return ActionRouteResult.unhandled;
        }
        if (parsed.isAmbiguousPeriod) {
          final hMorning = parsed.hour.toString().padLeft(2, '0');
          final hNight = (parsed.hour < 12 ? parsed.hour + 12 : parsed.hour)
              .toString()
              .padLeft(2, '0');
          final mm = parsed.minute.toString().padLeft(2, '0');
          return ActionRouteResult(
            handled: true,
            responseText:
                'Você prefere agendar **$title** para **$hMorning:$mm** (manhã) ou **$hNight:$mm** (noite)?',
            quickReplies: const ['Manhã', 'Noite'],
            pendingAction: PendingAction(
              tool: 'add_event',
              step: 'clarify_period',
              args: {
                'title': title,
                'hour': parsed.hour,
                'minute': parsed.minute,
                'baseDateIso': DateTime(
                  dateBase.year,
                  dateBase.month,
                  dateBase.day,
                ).toIso8601String(),
                'notes': ?notes,
              },
            ),
          );
        }

        final startsAt = DateTime(
          dateBase.year,
          dateBase.month,
          dateBase.day,
          parsed.hour,
          parsed.minute,
        );
        final event = await dataStore.addEvent(title, startsAt, notes: notes);
        return ActionRouteResult(
          handled: true,
          responseText: _formatEventConfirmation(event),
        );
      }

      if (pending.step == 'clarify_datetime') {
        final parsed = timeParser.parseDateTime(userReply);
        if (parsed == null) return ActionRouteResult.unhandled;
        if (parsed.isAmbiguousPeriod) {
          final hMorning = parsed.hour.toString().padLeft(2, '0');
          final hNight = (parsed.hour < 12 ? parsed.hour + 12 : parsed.hour)
              .toString()
              .padLeft(2, '0');
          final mm = parsed.minute.toString().padLeft(2, '0');
          return ActionRouteResult(
            handled: true,
            responseText:
                'Você prefere agendar **$title** para **$hMorning:$mm** (manhã) ou **$hNight:$mm** (noite)?',
            quickReplies: const ['Manhã', 'Noite'],
            pendingAction: PendingAction(
              tool: 'add_event',
              step: 'clarify_period',
              args: {
                'title': title,
                'hour': parsed.hour,
                'minute': parsed.minute,
                'baseDateIso': DateTime(
                  parsed.dateTime.year,
                  parsed.dateTime.month,
                  parsed.dateTime.day,
                ).toIso8601String(),
                'notes': ?notes,
              },
            ),
          );
        }
        final event =
            await dataStore.addEvent(title, parsed.dateTime, notes: notes);
        return ActionRouteResult(
          handled: true,
          responseText: _formatEventConfirmation(event),
        );
      }
    }

    return ActionRouteResult.unhandled;
  }

  /// Evaluates incoming user message against deterministic PT-BR rules.
  Future<ActionRouteResult> routeUserMessage(String message) async {
    final text = message.trim();
    final lower = text.toLowerCase();

    // 1. Calculator rules ("quanto é...", "15% de 240", math expressions)
    if (lower.startsWith('quanto é') ||
        lower.startsWith('quanto e') ||
        lower.startsWith('calcule') ||
        lower.startsWith('calcular') ||
        RegExp(r'\d+\s*%\s*de\s*\d+').hasMatch(lower) ||
        RegExp(r'^\s*\d+(?:[.,]\d+)?\s*[\+\-\*\/×÷]\s*\d+').hasMatch(lower)) {
      final result = calculator.evaluatePtBr(text);
      if (result != null) {
        return ActionRouteResult(
          handled: true,
          responseText: 'O resultado é **$result**.',
        );
      }
    }

    // 2. Timer control & dismissal rules MUST run before creation rules,
    // unless the user is explicitly referring to a task in "Minhas Tarefas".
    final mentionsTask = RegExp(r'\btarefas?\b').hasMatch(lower);
    final hasTimerKeyword = RegExp(
      r'\b(timer|timers|cronômetro|cronometro|cronômetros|cronometros|contagem)\b',
    ).hasMatch(lower);

    if (!mentionsTask && hasTimerKeyword) {
      final hasPauseVerb = RegExp(
        r'\b(pausar|pause|pausa|congelar|congele|segurar|segure|dar\s+uma\s+pausa|colocar\s+em\s+pausa)\b',
      ).hasMatch(lower);
      if (hasPauseVerb) {
        return _handlePauseTimer();
      }

      final hasResumeVerb = RegExp(
        r'\b(retomar|retome|retoma|continuar|continue|continua|despausar|despause|voltar)\b',
      ).hasMatch(lower);
      if (hasResumeVerb) {
        return _handleResumeTimer();
      }

      final isStatusQuery = RegExp(
        r'(quanto\s+tempo\s+falta|quanto\s+falta|status\s+do\s+timer|como\s+est[áa]\s+o\s+timer|tempo\s+restante)',
      ).hasMatch(lower);
      if (isStatusQuery) {
        return _handleTimerStatus();
      }
    }

    final hasDismissVerb = RegExp(
      r'\b(desativar|desative|desativa|desligar|desligue|desliga|cancelar|cancele|cancela|apagar|apague|apaga|remover|remova|excluir|exclua|parar|pare|silenciar|silencie|dispensar|dispense|tirar|tire|encerrar|encerre|encerra|finalizar|finalize|finaliza|terminar|termine|termina|interromper|interrompa|fechar|feche|zerar|zere|resetar|resete)\b|\bpara\s+(?:o|os|esse|este|meu)\s+(?:alarme|alarmes|despertador|timer|timers|cron[ôo]metro|cron[ôo]metros)\b',
    ).hasMatch(lower);

    if (!mentionsTask && hasDismissVerb && hasTimerKeyword) {
      return _handleCancelTimer();
    }

    if (!mentionsTask &&
        hasDismissVerb &&
        RegExp(r'\b(alarme|alarmes|despertador|despertadores)\b')
            .hasMatch(lower)) {
      final dismissAll = RegExp(r'\b(todos|todas|tudo)\b').hasMatch(lower);
      if (dismissAll) {
        final outcome = await intentLauncher.dismissAlarm(all: true);
        return _buildDismissAlarmResult(outcome, all: true);
      }

      final parsed = timeParser.parseDateTime(text);
      if (parsed != null) {
        final outcome = await intentLauncher.dismissAlarm(
          hour: parsed.hour,
          minute: parsed.minute,
        );
        return _buildDismissAlarmResult(
          outcome,
          hour: parsed.hour,
          minute: parsed.minute,
        );
      }

      final lastAlarm = await dataStore.getLastAlarm();
      final lastHour = (lastAlarm?['hour'] as num?)?.toInt();
      final lastMinute = (lastAlarm?['minute'] as num?)?.toInt();
      final lastLabel = lastAlarm?['label'] as String?;
      final outcome = await intentLauncher.dismissAlarm(
        hour: lastHour,
        minute: lastMinute,
        label: lastLabel,
      );
      return _buildDismissAlarmResult(
        outcome,
        hour: lastHour,
        minute: lastMinute,
      );
    }

    // 3. Timer creation rules ("timer de 10 minutos", "cronômetro de 5 min")
    if (!mentionsTask && hasTimerKeyword) {
      final duration = timeParser.parseDuration(text);
      if (duration != null && duration.inSeconds > 0) {
        final useAndroidClock =
            RegExp(r'\b(rel[óo]gio(?:\s+do\s+android)?|sistema)\b')
                .hasMatch(lower);
        return _handleStartTimer(duration, useAndroidClock: useAndroidClock);
      }
    }

    // 3. Alarm rules ("definir um alarme para amanhã às 7 da manhã")
    if (!mentionsTask &&
        RegExp(r'\b(alarme|despertador|me\s+acorda|acordar)\b').hasMatch(lower)) {
      final parsed = timeParser.parseDateTime(text);
      if (parsed != null) {
        if (parsed.isAmbiguousPeriod) {
          final hMorning = parsed.hour.toString().padLeft(2, '0');
          final hNight = (parsed.hour < 12 ? parsed.hour + 12 : parsed.hour)
              .toString()
              .padLeft(2, '0');
          final mm = parsed.minute.toString().padLeft(2, '0');
          return ActionRouteResult(
            handled: true,
            responseText:
                'Você prefere definir o alarme para **$hMorning:$mm** (manhã) ou **$hNight:$mm** (noite)?',
            quickReplies: const ['Manhã', 'Noite'],
            pendingAction: PendingAction(
              tool: 'set_alarm',
              step: 'clarify_period',
              args: {
                'hour': parsed.hour,
                'minute': parsed.minute,
                'dayLabel': parsed.dayReference,
                'targetIso': parsed.dateTime.toIso8601String(),
              },
            ),
          );
        }

        final hhmm = parsed.formattedHourMinute;
        return ActionRouteResult(
          handled: true,
          responseText:
              'Beleza! Vou configurar um alarme para ${parsed.dayReference}, às $hhmm.\n\n'
              'Você gostaria de usar o som padrão do sistema?',
          quickReplies: const ['✓ Sim', '✕ Não'],
          pendingAction: PendingAction(
            tool: 'set_alarm',
            step: 'confirm_sound',
            args: {
              'hour': parsed.hour,
              'minute': parsed.minute,
              'dayLabel': parsed.dayReference,
              'targetIso': parsed.dateTime.toIso8601String(),
            },
          ),
        );
      }
    }

    // 4. Task CRUD rules (mutations MUST run before listing so phrases like
    // "excluir X das minhas tarefas" are never hijacked as list_tasks).
    final deleteTaskResult = await _tryHandleDeleteTask(text);
    if (deleteTaskResult != null) return deleteTaskResult;

    final updateStatusResult = await _tryHandleUpdateTaskStatus(text);
    if (updateStatusResult != null) return updateStatusResult;

    final editTaskResult = await _tryHandleUpdateTask(text);
    if (editTaskResult != null) return editTaskResult;

    // 5. Add task ("Lori, cria uma tarefa...", "anotar tarefa comprar pão")
    final taskResult = await _tryHandleAddTask(text);
    if (taskResult != null) return taskResult;

    // 6. List tasks (runs after task mutations)
    final listTasksResult = await _tryHandleListTasks(text);
    if (listTasksResult != null) return listTasksResult;

    // 6. Add event / agenda ("Lori, pode agendar um compromisso no dentista amanhã às 14h?")
    final eventResult = await _tryHandleAddEvent(text);
    if (eventResult != null) return eventResult;

    return ActionRouteResult.unhandled;
  }

  /// Fallback parser for `<tool>{...}</tool>` or `<tool_call>{...}</tool_call>`
  /// output from the local LLM.
  Future<ActionRouteResult> tryHandleLlmToolCall(String llmOutput) async {
    final tagMatch = RegExp(
      r'<tool(?:_call)?>\s*(\{.*?\})\s*</tool(?:_call)?>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(llmOutput);

    final rawJson = tagMatch?.group(1) ?? _extractRawToolJson(llmOutput);
    if (rawJson == null) return ActionRouteResult.unhandled;

    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final name = decoded['name'] as String?;
      final dynamic rawArgs = decoded['args'] ?? decoded['arguments'];
      final Map<String, dynamic> args;
      if (rawArgs is Map<String, dynamic>) {
        args = rawArgs;
      } else if (rawArgs is Map) {
        args = Map<String, dynamic>.from(rawArgs);
      } else if (rawArgs is String && rawArgs.trim().isNotEmpty) {
        final parsedArgs = jsonDecode(rawArgs);
        args = parsedArgs is Map
            ? Map<String, dynamic>.from(parsedArgs)
            : const {};
      } else {
        args = const {};
      }
      if (name == null) return ActionRouteResult.unhandled;

      switch (name) {
        case 'set_alarm':
          final hour = (args['hour'] as num?)?.toInt();
          final minute = (args['minute'] as num? ?? 0).toInt();
          if (hour == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
            return ActionRouteResult.unhandled;
          }
          final hhmm =
              '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
          return ActionRouteResult(
            handled: true,
            responseText:
                'Beleza! Vou configurar um alarme para às $hhmm.\n\n'
                'Você gostaria de usar o som padrão do sistema?',
            quickReplies: const ['✓ Sim', '✕ Não'],
            pendingAction: PendingAction(
              tool: 'set_alarm',
              step: 'confirm_sound',
              args: {'hour': hour, 'minute': minute, 'dayLabel': 'hoje'},
            ),
          );
        case 'set_timer':
          final seconds = (args['seconds'] as num?)?.toInt();
          if (seconds == null || seconds <= 0) return ActionRouteResult.unhandled;
          return await _handleStartTimer(
            Duration(seconds: seconds),
            useAndroidClock: false,
          );
        case 'pause_timer':
          return await _handlePauseTimer();
        case 'resume_timer':
          return _handleResumeTimer();
        case 'timer_status':
          return _handleTimerStatus();
        case 'dismiss_alarm':
          final all = args['all'] as bool? ?? false;
          final hour = (args['hour'] as num?)?.toInt();
          final minute = (args['minute'] as num?)?.toInt();
          final label = args['label'] as String?;
          final outcome = await intentLauncher.dismissAlarm(
            hour: hour,
            minute: minute,
            label: label,
            all: all,
          );
          return _buildDismissAlarmResult(
            outcome,
            hour: hour,
            minute: minute,
            all: all,
          );
        case 'dismiss_timer':
          return await _handleCancelTimer();
        case 'add_task':
          final title = (args['title'] as String?)?.trim();
          if (title == null || title.isEmpty) return ActionRouteResult.unhandled;
          final rawDesc = (args['description'] as String?)?.trim();
          final description =
              (rawDesc == null || rawDesc.isEmpty) ? null : rawDesc;
          final rawDue = (args['due_at'] as String?)?.trim();
          DateTime? dueAt;
          if (rawDue != null && rawDue.isNotEmpty) {
            dueAt = DateTime.tryParse(rawDue) ??
                timeParser.parseDateTime(rawDue)?.dateTime ??
                timeParser.parseDateOnly(rawDue);
          }
          final task = await dataStore.addTask(
            title,
            description: description,
            dueAt: dueAt,
            status: TaskStatus.inProgress,
          );
          return ActionRouteResult(
            handled: true,
            responseText: _formatTaskConfirmation(task),
          );
        case 'list_tasks':
          final rawFilter = (args['filter'] as String?)?.trim() ?? 'in_progress';
          return await _listTasksByFilter(rawFilter);
        case 'update_task_status':
          final query = _extractTaskQueryArg(args);
          final id = _parseFlexibleInt(args['id'] ?? args['task_id']);
          final rawStatus = (args['status'] as String?)?.trim();
          if (rawStatus == null || rawStatus.isEmpty) {
            return ActionRouteResult.unhandled;
          }
          final targetStatus = TaskStatusResolver.parse(rawStatus);
          if (targetStatus == null) return ActionRouteResult.unhandled;
          return await _executeUpdateTaskStatus(
            id: id,
            query: query,
            targetStatus: targetStatus,
          );
        case 'complete_task':
          final query = _extractTaskQueryArg(args);
          final id = _parseFlexibleInt(args['id'] ?? args['task_id']);
          return await _executeUpdateTaskStatus(
            id: id,
            query: query,
            targetStatus: TaskStatus.done,
          );
        case 'update_task':
          final id = _parseFlexibleInt(args['id'] ?? args['task_id']);
          final query = _extractTaskQueryArg(args);
          final newTitle = (args['new_title'] ?? args['title']) as String?;
          final hasDesc = args.containsKey('description');
          final rawDesc = (args['description'] as String?)?.trim();
          final hasDue = args.containsKey('due_at');
          final rawDue = (args['due_at'] as String?)?.trim();
          DateTime? parsedDue;
          if (rawDue != null && rawDue.isNotEmpty) {
            parsedDue = DateTime.tryParse(rawDue) ??
                timeParser.parseDateTime(rawDue)?.dateTime ??
                timeParser.parseDateOnly(rawDue);
          }
          final rawStatus = (args['status'] as String?)?.trim();
          final parsedStatus =
              rawStatus != null ? TaskStatusResolver.parse(rawStatus) : null;
          return await _executeUpdateTask(
            id: id,
            query: query,
            newTitle: id == null && args['new_title'] == null
                ? null
                : newTitle?.trim(),
            updateDescription: hasDesc,
            newDescription: rawDesc,
            updateDueAt: hasDue,
            newDueAt: parsedDue,
            newStatus: parsedStatus,
          );
        case 'delete_task':
          final id = _parseFlexibleInt(args['id'] ?? args['task_id']);
          final query = _extractTaskQueryArg(args);
          return await _executeDeleteTask(id: id, query: query);
        case 'add_event':
          final title = (args['title'] as String?)?.trim();
          final rawStart = (args['starts_at'] as String?)?.trim();
          if (title == null || title.isEmpty || rawStart == null || rawStart.isEmpty) {
            return ActionRouteResult.unhandled;
          }
          final startsAt = DateTime.tryParse(rawStart) ??
              timeParser.parseDateTime(rawStart)?.dateTime;
          if (startsAt == null) return ActionRouteResult.unhandled;

          final rawEnd = (args['ends_at'] as String?)?.trim();
          final endsAt = rawEnd != null && rawEnd.isNotEmpty
              ? (DateTime.tryParse(rawEnd) ??
                  timeParser.parseDateTime(rawEnd)?.dateTime)
              : null;
          final rawNotes = (args['notes'] as String?)?.trim();
          final notes =
              (rawNotes == null || rawNotes.isEmpty) ? null : rawNotes;

          final event = await dataStore.addEvent(
            title,
            startsAt,
            endsAt: endsAt,
            notes: notes,
          );
          return ActionRouteResult(
            handled: true,
            responseText: _formatEventConfirmation(event),
          );
        case 'calculate':
          final expr = args['expression'] as String?;
          if (expr == null) return ActionRouteResult.unhandled;
          final res = calculator.evaluatePtBr(expr);
          if (res == null) return ActionRouteResult.unhandled;
          return ActionRouteResult(
            handled: true,
            responseText: 'O resultado é **$res**.',
          );
      }
    } catch (_) {
      return ActionRouteResult.unhandled;
    }

    return ActionRouteResult.unhandled;
  }

  Future<ActionRouteResult?> _tryHandleListTasks(String originalText) async {
    final lower = _stripConversationalLead(originalText).toLowerCase();
    final norm = normalizePtBr(lower);

    // Guard: never hijack explicit task mutation requests as list_tasks.
    if (RegExp(
      r'\b(excluir|exclua|exclui|apagar|apague|apaga|deletar|delete|deleta|remover|remova|remove|tirar|tire|tira|descartar|descarte|eliminar|elimine|limpar|limpe|criar|crie|cria|adicionar|adicione|adiciona|anotar|anote|anota|editar|edite|edita|renomear|renomeie|alterar|altere|mudar|mude|concluir|conclua|finalizar|finalize|marcar|marque)\b',
    ).hasMatch(norm)) {
      return null;
    }

    final asksHistory = RegExp(
      r'\b(historico de tarefas|tarefas antigas|tarefas arquivadas|ver historico)\b',
    ).hasMatch(norm);
    if (asksHistory) {
      return _listTasksByFilter('history');
    }

    final asksNotCompleted = RegExp(
      r'\b(tarefas nao concluidas|tarefas fracassadas|tarefas incompletas)\b',
    ).hasMatch(norm);
    if (asksNotCompleted) {
      return _listTasksByFilter('not_completed');
    }

    final asksDone = RegExp(
      r'\b(tarefas feitas|tarefas concluidas|tarefas finalizadas)\b',
    ).hasMatch(norm);
    if (asksDone) {
      return _listTasksByFilter('done');
    }

    final asksAll = RegExp(
      r'\b(todas as minhas tarefas|todas as tarefas|listar todas)\b',
    ).hasMatch(norm) &&
        norm.contains('tarefa');
    if (asksAll) {
      return _listTasksByFilter('all');
    }

    final asksPending = RegExp(
      r'\b(listar tarefas|minhas tarefas|quais sao minhas tarefas|tarefas em andamento|tarefas pendentes|ver tarefas)\b',
    ).hasMatch(norm);
    if (asksPending) {
      return _listTasksByFilter('in_progress');
    }

    return null;
  }

  Future<ActionRouteResult> _listTasksByFilter(String rawFilter) async {
    final norm = normalizePtBr(rawFilter);
    final List<TaskItem> tasks;
    final String header;
    final String emptyMsg;
    final bool includeStatus;

    if (norm == 'history' || norm == 'historico') {
      tasks = await dataStore.listTasks(onlyPending: false, onlyHistory: true);
      header = 'Aqui estão suas tarefas no **Histórico**:';
      emptyMsg = 'Nenhuma tarefa no histórico no momento.';
      includeStatus = true;
    } else if (norm == 'all' || norm == 'todas') {
      tasks = await dataStore.listTasks(onlyPending: false, onlyHistory: false);
      header = 'Aqui estão todas as suas tarefas:';
      emptyMsg = 'Você ainda não tem tarefas cadastradas.';
      includeStatus = true;
    } else {
      final parsedStatus = TaskStatusResolver.parse(rawFilter);
      if (parsedStatus == TaskStatus.done) {
        final history =
            await dataStore.listTasks(onlyPending: false, onlyHistory: true);
        tasks = history.where((t) => t.status == TaskStatus.done).toList();
        header = 'Aqui estão suas tarefas marcadas como **Feito**:';
        emptyMsg = 'Nenhuma tarefa marcada como Feito no momento.';
        includeStatus = false;
      } else if (parsedStatus == TaskStatus.notCompleted) {
        final history =
            await dataStore.listTasks(onlyPending: false, onlyHistory: true);
        tasks =
            history.where((t) => t.status == TaskStatus.notCompleted).toList();
        header = 'Aqui estão suas tarefas marcadas como **Não concluído**:';
        emptyMsg = 'Nenhuma tarefa marcada como Não concluído no momento.';
        includeStatus = false;
      } else {
        tasks = await dataStore.listTasks(onlyPending: true);
        header = 'Aqui estão suas tarefas em andamento:';
        emptyMsg = 'Você não tem nenhuma tarefa em andamento no momento.';
        includeStatus = false;
      }
    }

    if (tasks.isEmpty) {
      return ActionRouteResult(handled: true, responseText: emptyMsg);
    }

    final lines = tasks.map((t) {
      final statusSuffix = includeStatus ? ' [${t.status.labelPt}]' : '';
      final dueSuffix = t.dueAt != null
          ? ' (prazo: ${_formatDateDdMmYyyy(t.dueAt!)})'
          : '';
      return '• **${t.title}**$statusSuffix$dueSuffix';
    }).join('\n');

    return ActionRouteResult(
      handled: true,
      responseText: '$header\n\n$lines',
    );
  }

  Future<ActionRouteResult?> _tryHandleDeleteTask(String originalText) async {
    final cleanedLead = _stripConversationalLead(originalText);

    const deleteVerbs =
        r'(?:excluir|exclua|exclui|apagar|apague|apaga|deletar|delete|deleta|remover|remova|remove|tirar|tire|tira|descartar|descarte|eliminar|elimine|limpar|limpe)';
    const optForMe = r'(?:\s+(?:pra|para)\s+mim)?';
    const determiners =
        r'(?:(?:a|o|as|os)\s+)?(?:(?:minha|meu|minhas|meus|essa|esse|esta|este|aquela|aquele)\s+)?';

    // 1. Explicit "tarefa" + target query: "exclua a minha tarefa comprar pão, por favor"
    final deleteWithTaskRegex = RegExp(
      '^$deleteVerbs$optForMe\\s+${determiners}tarefa\\s*(?:chamada\\s+|com\\s+(?:o\\s+)?nome\\s+|intitulada\\s+|n[úu]mero\\s+|n[º°]\\s*|de\\s+)?[:\\-]?\\s*(.+)\$',
      caseSensitive: false,
    );
    // 2. "... das (minhas) tarefas" / "... da (minha) lista de tarefas"
    final deleteFromTasksRegex = RegExp(
      '^$deleteVerbs$optForMe\\s+(?:a\\s+|o\\s+)?(.+?)\\s+(?:das?\\s+(?:minhas?\\s+)?(?:lista\\s+de\\s+)?tarefas?|de\\s+minhas\\s+tarefas?)\$',
      caseSensitive: false,
    );

    String? rawQuery;
    final m1 = deleteWithTaskRegex.firstMatch(cleanedLead);
    if (m1 != null) {
      rawQuery = m1.group(1)?.trim();
    } else {
      final m2 = deleteFromTasksRegex.firstMatch(cleanedLead);
      if (m2 != null) {
        rawQuery = m2.group(1)?.trim();
      }
    }

    if (rawQuery != null && rawQuery.isNotEmpty) {
      final query = _stripTaskQueryNoise(rawQuery);
      if (query.isNotEmpty) {
        return _executeDeleteTask(query: query);
      }
    }

    // 3. Generic delete command without specifying which task ("excluir tarefa", "apagar uma tarefa")
    final genericDeleteTaskRegex = RegExp(
      '^$deleteVerbs$optForMe\\s+(?:(?:a|uma|essa|esta|aquela|minha)\\s+)?tarefa(?:\\s+(?:por\\s+favor|pfv|agora))?[?!.]*\$',
      caseSensitive: false,
    );
    if (genericDeleteTaskRegex.hasMatch(cleanedLead)) {
      final allTasks =
          await dataStore.listTasks(onlyPending: false, onlyHistory: false);
      if (allTasks.isEmpty) {
        return const ActionRouteResult(
          handled: true,
          responseText: 'Você não tem nenhuma tarefa cadastrada para excluir.',
        );
      }
      final candidates = allTasks.take(6).toList();
      return ActionRouteResult(
        handled: true,
        responseText: 'Qual tarefa você quer excluir?',
        quickReplies: candidates.map((t) => t.title).toList(),
        pendingAction: PendingAction(
          tool: 'task_disambiguation',
          step: 'delete_task',
          args: {
            'candidateIds': candidates.map((t) => t.id).toList(),
          },
        ),
      );
    }

    // 4. Implicit delete without the word "tarefa" ("apaga comprar pão"):
    // only triggers when an existing task in SQLite matches!
    final implicitDeleteRegex = RegExp(
      '^$deleteVerbs$optForMe\\s+(?:a\\s+|o\\s+)?(.+)\$',
      caseSensitive: false,
    );
    final implicitMatch = implicitDeleteRegex.firstMatch(cleanedLead);
    if (implicitMatch != null) {
      final candidateQuery = _stripTaskQueryNoise(implicitMatch.group(1) ?? '');
      if (candidateQuery.isNotEmpty) {
        final allTasks =
            await dataStore.listTasks(onlyPending: false, onlyHistory: false);
        final matches = TaskMatcher.findMatches(allTasks, candidateQuery);
        if (matches.isNotEmpty) {
          return _executeDeleteTask(query: candidateQuery);
        }
      }
    }

    return null;
  }

  Future<ActionRouteResult?> _tryHandleUpdateTaskStatus(
    String originalText,
  ) async {
    final cleanedLead = _stripConversationalLead(originalText);

    // 1. Explicit status target: "marque a tarefa X como concluído"
    final explicitStatusRegex = RegExp(
      r'^(?:marcar|marque|marca|colocar|coloque|coloca|mudar|mude|muda|alterar|altere|altera|definir|defina|define|passar|passe|mover|mova)\s+(?:(?:a|minha|essa|esta)\s+tarefa\s+)?(.+?)\s+(?:como|para|pra)\s+(.+)$',
      caseSensitive: false,
    );
    final emAndamentoRegex = RegExp(
      r'^(?:marcar|marque|marca|colocar|coloque|coloca|mudar|mude|muda|alterar|altere|altera|passar|passe|mover|mova)\s+(?:(?:a|minha|essa|esta)\s+tarefa\s+)?(.+?)\s+(em\s+andamento|em\s+progresso)$',
      caseSensitive: false,
    );

    final statusMatch =
        explicitStatusRegex.firstMatch(cleanedLead) ??
        emAndamentoRegex.firstMatch(cleanedLead);
    if (statusMatch != null) {
      final rawQuery = statusMatch.group(1)?.trim() ?? '';
      final rawStatus = statusMatch.group(2)?.trim() ?? '';
      final isFieldEditPrefix = RegExp(
        r'^(?:o\s+nome|nome|a\s+descri[cç][aã]o|descri[cç][aã]o|o\s+prazo|prazo)\b',
        caseSensitive: false,
      ).hasMatch(rawQuery);
      final targetStatus = TaskStatusResolver.parse(rawStatus);
      if (!isFieldEditPrefix && targetStatus != null && rawQuery.isNotEmpty) {
        return _executeUpdateTaskStatus(
          query: rawQuery.replaceFirst(RegExp(r'[?!.]+$'), '').trim(),
          targetStatus: targetStatus,
        );
      }
    }

    // 2. Implicit completion verbs ("concluir a tarefa X", "já fiz a tarefa X")
    final implicitDoneWithTask = RegExp(
      r'^(?:concluir|conclua|conclui|finalizar|finalize|finaliza|terminar|termine|termina|completar|complete|completa|dar\s+baixa\s+(?:na|em)|j[áa]\s+fiz|terminei|completei|finalizei|conclu[íi])\s+(?:(?:a|minha|essa|esta)\s+)?tarefa\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(cleanedLead);
    if (implicitDoneWithTask != null) {
      final query = implicitDoneWithTask
          .group(1)!
          .replaceFirst(RegExp(r'[?!.]+$'), '')
          .trim();
      if (query.isNotEmpty) {
        return _executeUpdateTaskStatus(
          query: query,
          targetStatus: TaskStatus.done,
        );
      }
    }

    // Colloquial completion without the word "tarefa": only triggers if a task actually matches!
    final implicitDoneFree = RegExp(
      r'^(?:j[áa]\s+fiz|terminei|completei|finalizei|conclu[íi])\s+(?:o\s+|a\s+)?(.+)$',
      caseSensitive: false,
    ).firstMatch(cleanedLead);
    if (implicitDoneFree != null) {
      final query = implicitDoneFree
          .group(1)!
          .replaceFirst(RegExp(r'[?!.]+$'), '')
          .trim();
      if (query.isNotEmpty) {
        final allTasks =
            await dataStore.listTasks(onlyPending: false, onlyHistory: false);
        final matches = TaskMatcher.findMatches(
          allTasks,
          query,
          preferredStatus: TaskStatus.inProgress,
        );
        if (matches.isNotEmpty) {
          return _executeUpdateTaskStatus(
            query: query,
            targetStatus: TaskStatus.done,
          );
        }
      }
    }

    // 3. Implicit failure ("não consegui fazer a tarefa X", "fracassei na tarefa X")
    final implicitFail = RegExp(
      r'^(?:n[ãa]o\s+consegui(?:\s+(?:fazer|terminar|concluir))?|fracassei\s+(?:na|em)|desisti\s+(?:da|de))\s+(?:(?:a|da|minha|essa|esta)\s+)?tarefa\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(cleanedLead);
    if (implicitFail != null) {
      final query = implicitFail
          .group(1)!
          .replaceFirst(RegExp(r'[?!.]+$'), '')
          .trim();
      if (query.isNotEmpty) {
        return _executeUpdateTaskStatus(
          query: query,
          targetStatus: TaskStatus.notCompleted,
        );
      }
    }

    // 4. Implicit reopen ("reabrir a tarefa X", "retomar a tarefa X")
    final implicitReopen = RegExp(
      r'^(?:reabrir|reabra|reabri|retomar|retome|desmarcar|desmarque)\s+(?:(?:a|minha|essa|esta)\s+)?tarefa\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(cleanedLead);
    if (implicitReopen != null) {
      final query = implicitReopen
          .group(1)!
          .replaceFirst(RegExp(r'[?!.]+$'), '')
          .trim();
      if (query.isNotEmpty) {
        return _executeUpdateTaskStatus(
          query: query,
          targetStatus: TaskStatus.inProgress,
        );
      }
    }

    return null;
  }

  Future<ActionRouteResult?> _tryHandleUpdateTask(String originalText) async {
    final cleanedLead = _stripConversationalLead(originalText);

    // 1. Update deadline: "alterar prazo da tarefa X para sexta"
    final updateDueRegex = RegExp(
      r'^(?:alterar|altere|altera|mudar|mude|muda|editar|edite|definir|defina|atualizar|atualize)\s+(?:o\s+)?prazo\s+(?:da\s+tarefa\s+)(.+?)\s+(?:para|pra)\s+(.+)$',
      caseSensitive: false,
    );
    final dueMatch = updateDueRegex.firstMatch(cleanedLead);
    if (dueMatch != null) {
      final query =
          dueMatch.group(1)!.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
      final dateExpr =
          dueMatch.group(2)!.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
      final parsedDue = timeParser.parseDateTime(dateExpr)?.dateTime ??
          timeParser.parseDateOnly(dateExpr);
      if (parsedDue == null) {
        return ActionRouteResult(
          handled: true,
          responseText:
              'Não entendi a data "$dateExpr" para o novo prazo. Tente algo como "amanhã" ou "15/12".',
        );
      }
      return _executeUpdateTask(
        query: query,
        updateDueAt: true,
        newDueAt: parsedDue,
      );
    }

    final clearDueRegex = RegExp(
      r'^(?:remover|remova|limpar|limpe|tirar|tire)\s+(?:o\s+)?prazo\s+(?:da\s+tarefa\s+)(.+)$',
      caseSensitive: false,
    );
    final clearDueMatch = clearDueRegex.firstMatch(cleanedLead);
    if (clearDueMatch != null) {
      final query =
          clearDueMatch.group(1)!.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
      return _executeUpdateTask(
        query: query,
        updateDueAt: true,
        newDueAt: null,
      );
    }

    // 2. Update description: "alterar descrição da tarefa X para Y"
    final updateDescRegex = RegExp(
      r'^(?:alterar|altere|altera|mudar|mude|muda|editar|edite|adicionar|adicione|definir|defina|atualizar|atualize)\s+(?:a\s+)?descri[cç][aã]o\s+(?:da\s+tarefa\s+)(.+?)\s+(?:para|pra|como)\s+(.+)$',
      caseSensitive: false,
    );
    final descMatch = updateDescRegex.firstMatch(cleanedLead);
    if (descMatch != null) {
      final query =
          descMatch.group(1)!.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
      final newDesc =
          descMatch.group(2)!.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
      return _executeUpdateTask(
        query: query,
        updateDescription: true,
        newDescription: newDesc,
      );
    }

    // 3. Rename task: "editar tarefa X para Y" / "mudar nome da tarefa X para Y"
    final renameRegex = RegExp(
      r'^(?:editar|edite|edita|renomear|renomeie|renomeia|alterar|altere|altera|mudar|mude|muda|trocar|troque)\s+(?:(?:o\s+)?nome\s+(?:da\s+)?)?(?:(?:a|da|minha|essa|esta)\s+)?tarefa\s+(.+?)\s+(?:para|pra)\s+(.+)$',
      caseSensitive: false,
    );
    final renameMatch = renameRegex.firstMatch(cleanedLead);
    if (renameMatch != null) {
      final query =
          renameMatch.group(1)!.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
      final newTitle =
          renameMatch.group(2)!.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
      if (query.isNotEmpty && newTitle.isNotEmpty) {
        return _executeUpdateTask(query: query, newTitle: newTitle);
      }
    }

    return null;
  }

  Future<ActionRouteResult> _executeUpdateTaskStatus({
    int? id,
    String? query,
    required TaskStatus targetStatus,
  }) async {
    final TaskItem? resolved;
    if (id != null) {
      resolved = await dataStore.getTaskById(id);
      if (resolved == null) {
        return ActionRouteResult(
          handled: true,
          responseText: 'Não encontrei a tarefa #$id.',
        );
      }
    } else {
      final q = query?.trim() ?? '';
      if (q.isEmpty) return ActionRouteResult.unhandled;
      final allTasks =
          await dataStore.listTasks(onlyPending: false, onlyHistory: false);
      final matches = TaskMatcher.findMatches(
        allTasks,
        q,
        preferredStatus:
            targetStatus.isArchived ? TaskStatus.inProgress : null,
        preferArchived: targetStatus == TaskStatus.inProgress,
      );
      if (matches.isEmpty) {
        return ActionRouteResult(
          handled: true,
          responseText: 'Não encontrei nenhuma tarefa parecida com **$q**.',
          quickReplies: const ['Minhas tarefas'],
        );
      }
      if (matches.length > 1) {
        final candidates = matches.take(4).toList();
        return ActionRouteResult(
          handled: true,
          responseText:
              'Encontrei mais de uma tarefa para "$q". Qual delas você quer marcar como **${targetStatus.labelPt}**?',
          quickReplies: candidates.map((t) => t.title).toList(),
          pendingAction: PendingAction(
            tool: 'task_disambiguation',
            step: 'update_task_status',
            args: {
              'candidateIds': candidates.map((t) => t.id).toList(),
              'targetStatus': targetStatus.storageValue,
            },
          ),
        );
      }
      resolved = matches.first;
    }

    await dataStore.updateTaskStatus(resolved.id, targetStatus);
    final msg = targetStatus.isArchived
        ? 'Tarefa **${resolved.title}** marcada como **${targetStatus.labelPt}** e movida para a aba **Histórico** em Minhas Tarefas.'
        : 'Tarefa **${resolved.title}** reaberta em **Em Andamento** em Minhas Tarefas.';
    return ActionRouteResult(handled: true, responseText: msg);
  }

  Future<ActionRouteResult> _executeDeleteTask({
    int? id,
    String? query,
  }) async {
    final TaskItem? resolved;
    if (id != null) {
      resolved = await dataStore.getTaskById(id);
      if (resolved == null) {
        return ActionRouteResult(
          handled: true,
          responseText: 'Não encontrei a tarefa #$id.',
        );
      }
    } else {
      final q = query?.trim() ?? '';
      if (q.isEmpty) return ActionRouteResult.unhandled;
      final allTasks =
          await dataStore.listTasks(onlyPending: false, onlyHistory: false);
      final matches = TaskMatcher.findMatches(allTasks, q);
      if (matches.isEmpty) {
        return ActionRouteResult(
          handled: true,
          responseText: 'Não encontrei nenhuma tarefa parecida com **$q**.',
          quickReplies: const ['Minhas tarefas'],
        );
      }
      if (matches.length > 1) {
        final candidates = matches.take(4).toList();
        return ActionRouteResult(
          handled: true,
          responseText:
              'Encontrei mais de uma tarefa para "$q". Qual delas você quer excluir?',
          quickReplies: candidates.map((t) => t.title).toList(),
          pendingAction: PendingAction(
            tool: 'task_disambiguation',
            step: 'delete_task',
            args: {
              'candidateIds': candidates.map((t) => t.id).toList(),
            },
          ),
        );
      }
      resolved = matches.first;
    }

    final deleted = await dataStore.deleteTask(resolved.id);
    if (!deleted) {
      return ActionRouteResult(
        handled: true,
        responseText:
            'Não consegui excluir a tarefa **${resolved.title}** (ela pode já ter sido removida).',
      );
    }
    return ActionRouteResult(
      handled: true,
      responseText:
          'Tarefa **${resolved.title}** excluída de **Minhas Tarefas**.',
    );
  }

  Future<ActionRouteResult> _executeUpdateTask({
    int? id,
    String? query,
    String? newTitle,
    bool updateDescription = false,
    String? newDescription,
    bool updateDueAt = false,
    DateTime? newDueAt,
    TaskStatus? newStatus,
  }) async {
    final TaskItem? resolved;
    if (id != null) {
      resolved = await dataStore.getTaskById(id);
      if (resolved == null) {
        return ActionRouteResult(
          handled: true,
          responseText: 'Não encontrei a tarefa #$id.',
        );
      }
    } else {
      final q = query?.trim() ?? '';
      if (q.isEmpty) return ActionRouteResult.unhandled;
      final allTasks =
          await dataStore.listTasks(onlyPending: false, onlyHistory: false);
      final matches = TaskMatcher.findMatches(
        allTasks,
        q,
        preferredStatus: TaskStatus.inProgress,
      );
      if (matches.isEmpty) {
        return ActionRouteResult(
          handled: true,
          responseText: 'Não encontrei nenhuma tarefa parecida com **$q**.',
          quickReplies: const ['Minhas tarefas'],
        );
      }
      if (matches.length > 1) {
        final candidates = matches.take(4).toList();
        return ActionRouteResult(
          handled: true,
          responseText:
              'Encontrei mais de uma tarefa para "$q". Qual delas você quer editar?',
          quickReplies: candidates.map((t) => t.title).toList(),
          pendingAction: PendingAction(
            tool: 'task_disambiguation',
            step: 'update_task',
            args: {
              'candidateIds': candidates.map((t) => t.id).toList(),
              'newTitle': ?newTitle,
              'updateDescription': updateDescription,
              'newDescription': ?newDescription,
              'updateDueAt': updateDueAt,
              if (newDueAt != null) 'newDueAtIso': newDueAt.toIso8601String(),
              if (newStatus != null) 'newStatus': newStatus.storageValue,
            },
          ),
        );
      }
      resolved = matches.first;
    }

    final finalTitle =
        (newTitle != null && newTitle.isNotEmpty) ? newTitle : resolved.title;
    final finalDescription =
        updateDescription ? newDescription : resolved.description;
    final finalDueAt = updateDueAt ? newDueAt : resolved.dueAt;

    await dataStore.updateTask(
      resolved.id,
      title: finalTitle,
      description: finalDescription,
      dueAt: finalDueAt,
      status: newStatus,
    );

    final changes = <String>[
      'Tarefa **$finalTitle** atualizada em **Minhas Tarefas**.',
    ];
    if (updateDescription) {
      changes.add(
        finalDescription != null && finalDescription.isNotEmpty
            ? 'Descrição: $finalDescription.'
            : 'Descrição removida.',
      );
    }
    if (updateDueAt) {
      changes.add(
        finalDueAt != null
            ? 'Prazo: ${_formatDateDdMmYyyy(finalDueAt)}.'
            : 'Prazo removido.',
      );
    }
    if (newStatus != null) {
      changes.add('Status: **${newStatus.labelPt}**.');
    }
    return ActionRouteResult(
      handled: true,
      responseText: changes.join('\n'),
    );
  }

  Future<ActionRouteResult> _resolveTaskDisambiguation(
    PendingAction pending,
    String userReply,
  ) async {
    final ids = (pending.args['candidateIds'] as List<dynamic>? ?? const [])
        .map((e) => (e as num).toInt())
        .toList();
    if (ids.isEmpty) return ActionRouteResult.unhandled;

    final candidates = <TaskItem>[];
    for (final id in ids) {
      final item = await dataStore.getTaskById(id);
      if (item != null) candidates.add(item);
    }
    if (candidates.isEmpty) return ActionRouteResult.unhandled;

    TaskItem? chosen = _resolveOrdinalCandidate(candidates, userReply);
    if (chosen == null) {
      final matches = TaskMatcher.findMatches(candidates, userReply);
      if (matches.isEmpty) return ActionRouteResult.unhandled;
      chosen = matches.first;
    }

    switch (pending.step) {
      case 'update_task_status':
        final rawStatus = pending.args['targetStatus'] as String?;
        final target = TaskStatusResolver.parse(rawStatus ?? '');
        if (target == null) return ActionRouteResult.unhandled;
        return _executeUpdateTaskStatus(id: chosen.id, targetStatus: target);
      case 'delete_task':
        return _executeDeleteTask(id: chosen.id);
      case 'update_task':
        final dueIso = pending.args['newDueAtIso'] as String?;
        final statusStr = pending.args['newStatus'] as String?;
        return _executeUpdateTask(
          id: chosen.id,
          newTitle: pending.args['newTitle'] as String?,
          updateDescription:
              pending.args['updateDescription'] as bool? ?? false,
          newDescription: pending.args['newDescription'] as String?,
          updateDueAt: pending.args['updateDueAt'] as bool? ?? false,
          newDueAt: dueIso != null ? DateTime.tryParse(dueIso) : null,
          newStatus: statusStr != null
              ? TaskStatusResolver.parse(statusStr)
              : null,
        );
    }
    return ActionRouteResult.unhandled;
  }

  Future<ActionRouteResult?> _tryHandleAddTask(String originalText) async {
    final cleanedLead = _stripConversationalLead(originalText);

    final explicitTaskRegex = RegExp(
      r'^(?:(?:anotar|anote|anota|criar|crie|cria|adicionar|adicione|adiciona|colocar|coloque|incluir|inclua)\s+(?:uma\s+|a\s+)?(?:tarefa|na\s+lista\s+de\s+tarefas|nas?\s+minhas?\s+tarefas?|to-do)|(?:nova|novo)\s+tarefa|tarefa)\b(?:\s+(?:chamada|com\s+nome|de|para))?\s*[:\-]?\s*(.+)$',
      caseSensitive: false,
    );

    final reminderTaskRegex = RegExp(
      r'^(?:me\s+lembre\s+de|lembrar\s+de|lembre-me\s+de)\s+(.+)$',
      caseSensitive: false,
    );

    String? body;
    final explicitMatch = explicitTaskRegex.firstMatch(cleanedLead);
    if (explicitMatch != null) {
      body = explicitMatch.group(1)?.trim();
    } else {
      final reminderMatch = reminderTaskRegex.firstMatch(cleanedLead);
      if (reminderMatch != null) {
        final lowerLead = cleanedLead.toLowerCase();
        final isAppointmentContext = RegExp(
          r'\b(compromisso|reuni[aã]o|consulta|evento|agenda)\b',
        ).hasMatch(lowerLead);
        if (!isAppointmentContext) {
          body = reminderMatch.group(1)?.trim();
        }
      }
    }

    if (body == null || body.isEmpty) return null;

    // Extract optional description ("com descrição ...", "descrição: ...", "detalhes: ...")
    String? description;
    final descMatch = RegExp(
      r'\s*(?:,|\.|;|-)?\s*(?:com\s+(?:a\s+)?descri[cç][aã]o|descri[cç][aã]o\s*:|detalhes\s*:)\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(body);
    if (descMatch != null) {
      final rawDesc = descMatch.group(1)?.trim();
      if (rawDesc != null && rawDesc.isNotEmpty) {
        description = rawDesc.replaceFirst(RegExp(r'[.?!]+$'), '').trim();
      }
      body = body.substring(0, descMatch.start).trim();
    }

    // Extract optional deadline from the remaining body or full text
    final parsedDateTime = timeParser.parseDateTime(body);
    final dueAt = parsedDateTime?.dateTime ?? timeParser.parseDateOnly(body);
    if (dueAt != null) {
      body = _stripDeadlinePhrase(body);
    }

    final title = body.replaceFirst(RegExp(r'[?!.]+$'), '').trim();
    if (title.isEmpty) return null;

    final task = await dataStore.addTask(
      title,
      description: description,
      dueAt: dueAt,
      status: TaskStatus.inProgress,
    );
    return ActionRouteResult(
      handled: true,
      responseText: _formatTaskConfirmation(task),
    );
  }

  Future<ActionRouteResult?> _tryHandleAddEvent(String originalText) async {
    final cleanedLead = _stripConversationalLead(originalText);
    final lowerLead = cleanedLead.toLowerCase();

    final isDirectCommand = RegExp(
      r'^(?:agendar|agende|agenda|marcar\s+compromisso|marque\s+(?:um\s+)?compromisso|marcar\s+reuni[aã]o|marque\s+(?:uma\s+)?reuni[aã]o|marcar\s+consulta|marque\s+(?:uma\s+)?consulta|marcar\s+evento|marque\s+(?:um\s+)?evento|criar\s+evento|crie\s+(?:um\s+)?evento|novo\s+evento|colocar\s+na\s+agenda|adicionar\s+na\s+agenda)\b',
    ).hasMatch(lowerLead);

    final isContextualCommand = RegExp(
      r'\b(?:agendar|agende|marcar|marque|criar|crie|colocar|coloque|adicionar|adicione)\s+(?:(?:um|uma|o|a)\s+)?(?:compromisso|evento|reuni[aã]o|consulta|dentista|m[eé]dico|exame|entrevista|encontro)\b',
    ).hasMatch(lowerLead);

    final isOnAgenda = RegExp(r'\bna\s+agenda\b').hasMatch(lowerLead) &&
        RegExp(r'\b(colocar|coloque|adicionar|adicione|marcar|marque|agendar|agende|criar|crie)\b')
            .hasMatch(lowerLead);

    if (!isDirectCommand && !isContextualCommand && !isOnAgenda) {
      return null;
    }

    final title = _extractEventTitle(cleanedLead);
    final parsedTime = timeParser.parseDateTime(cleanedLead);

    if (parsedTime != null) {
      if (parsedTime.isAmbiguousPeriod) {
        final hMorning = parsedTime.hour.toString().padLeft(2, '0');
        final hNight = (parsedTime.hour < 12 ? parsedTime.hour + 12 : parsedTime.hour)
            .toString()
            .padLeft(2, '0');
        final mm = parsedTime.minute.toString().padLeft(2, '0');
        return ActionRouteResult(
          handled: true,
          responseText:
              'Você prefere agendar **$title** para **$hMorning:$mm** (manhã) ou **$hNight:$mm** (noite)?',
          quickReplies: const ['Manhã', 'Noite'],
          pendingAction: PendingAction(
            tool: 'add_event',
            step: 'clarify_period',
            args: {
              'title': title,
              'hour': parsedTime.hour,
              'minute': parsedTime.minute,
              'baseDateIso': DateTime(
                parsedTime.dateTime.year,
                parsedTime.dateTime.month,
                parsedTime.dateTime.day,
              ).toIso8601String(),
            },
          ),
        );
      }

      final event = await dataStore.addEvent(title, parsedTime.dateTime);
      return ActionRouteResult(
        handled: true,
        responseText: _formatEventConfirmation(event),
      );
    }

    final dateOnly = timeParser.parseDateOnly(cleanedLead);
    if (dateOnly != null) {
      return ActionRouteResult(
        handled: true,
        responseText:
            'Para qual horário você quer agendar **$title** (${_formatDateDdMmYyyy(dateOnly)})?',
        pendingAction: PendingAction(
          tool: 'add_event',
          step: 'clarify_time',
          args: {
            'title': title,
            'dateIso': dateOnly.toIso8601String(),
          },
        ),
      );
    }

    return ActionRouteResult(
      handled: true,
      responseText: 'Para qual dia e horário você quer agendar **$title**?',
      pendingAction: PendingAction(
        tool: 'add_event',
        step: 'clarify_datetime',
        args: {'title': title},
      ),
    );
  }

  /// Recovers a real task deletion when the local LLM claimed to have deleted
  /// a task in plain text without emitting a `<tool>` block, preventing false
  /// confirmations in chat.
  Future<ActionRouteResult?> recoverTaskDeletionFromContext({
    required String userText,
    required String llmText,
  }) async {
    final allTasks =
        await dataStore.listTasks(onlyPending: false, onlyHistory: false);
    if (allTasks.isEmpty) {
      return const ActionRouteResult(
        handled: true,
        responseText:
            'Não encontrei nenhuma tarefa cadastrada para excluir. Nenhuma tarefa foi removida.',
      );
    }

    final normUser = normalizePtBr(userText);
    final normLlm = normalizePtBr(llmText);
    final matched = <TaskItem>[];

    for (final task in allTasks) {
      final normTitle = normalizePtBr(task.title);
      if (normTitle.isEmpty) continue;
      final inUser = normTitle.length >= 2 && normUser.contains(normTitle);
      final inLlm = normTitle.length >= 2 && normLlm.contains(normTitle);
      if (inUser || inLlm) {
        matched.add(task);
      }
    }

    if (matched.length == 1) {
      return _executeDeleteTask(id: matched.first.id);
    }

    final candidates = (matched.isNotEmpty ? matched : allTasks).take(6).toList();
    return ActionRouteResult(
      handled: true,
      responseText: matched.length > 1
          ? 'Encontrei mais de uma tarefa compatível. Qual delas você quer excluir?'
          : 'Não consegui identificar exatamente qual tarefa excluir. Escolha uma abaixo:',
      quickReplies: candidates.map((t) => t.title).toList(),
      pendingAction: PendingAction(
        tool: 'task_disambiguation',
        step: 'delete_task',
        args: {
          'candidateIds': candidates.map((t) => t.id).toList(),
        },
      ),
    );
  }

  TaskItem? _resolveOrdinalCandidate(
    List<TaskItem> candidates,
    String userReply,
  ) {
    final norm = normalizePtBr(userReply)
        .replaceFirst(RegExp(r'^(?:a|o|op[cç][aã]o|n[uú]mero|tarefa)\s+'), '')
        .trim();
    if (norm == 'ultima' || norm == 'ultimo') {
      return candidates.last;
    }

    final numMatch = RegExp(r'^#?(\d+)(?:a|o)?$').firstMatch(norm);
    if (numMatch != null) {
      final idx = int.tryParse(numMatch.group(1)!);
      if (idx != null && idx >= 1 && idx <= candidates.length) {
        return candidates[idx - 1];
      }
    }

    const ordinals = <String, int>{
      'primeira': 1,
      'primeiro': 1,
      'segunda': 2,
      'segundo': 2,
      'terceira': 3,
      'terceiro': 3,
      'quarta': 4,
      'quarto': 4,
      'quinta': 5,
      'quinto': 5,
      'sexta': 6,
      'sexto': 6,
    };
    final ordIdx = ordinals[norm];
    if (ordIdx != null && ordIdx <= candidates.length) {
      return candidates[ordIdx - 1];
    }
    return null;
  }

  String? _extractRawToolJson(String llmOutput) {
    final trimmed = llmOutput.trim();
    final fenceMatch = RegExp(
      r'```(?:json)?\s*(\{.*?\})\s*```',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(trimmed);
    if (fenceMatch != null) {
      final candidate = fenceMatch.group(1)!;
      if (candidate.contains('"name"')) return candidate;
    }
    if (trimmed.startsWith('{') && trimmed.endsWith('}') && trimmed.contains('"name"')) {
      return trimmed;
    }
    return null;
  }

  int? _parseFlexibleInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) {
      final cleaned = value.replaceAll('#', '').trim();
      return int.tryParse(cleaned);
    }
    return null;
  }

  String? _extractTaskQueryArg(Map<String, dynamic> args) {
    final raw = args['query'] ??
        args['title'] ??
        args['name'] ??
        args['task'] ??
        args['task_name'];
    if (raw is String) {
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    return null;
  }

  String _stripTaskQueryNoise(String raw) {
    var current = raw.trim();
    for (int i = 0; i < 4; i++) {
      final next = current
          .replaceFirst(RegExp(r'[?!.]+$'), '')
          .replaceFirst(
            RegExp(
              r',?\s*(?:por\s+favor|por\s+gentileza|pfv|pls|pra\s+mim|para\s+mim|agora|j[áa])$',
              caseSensitive: false,
            ),
            '',
          )
          .replaceFirst(
            RegExp(
              r'\s+(?:da\s+minha\s+lista\s+de\s+tarefas|da\s+lista\s+de\s+tarefas|das?\s+minhas?\s+tarefas?|de\s+minhas?\s+tarefas?|das?\s+tarefas?|do\s+hist[óo]rico(?:\s+de\s+tarefas)?)$',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      if (next == current) break;
      current = next;
    }
    if ((current.startsWith('"') && current.endsWith('"')) ||
        (current.startsWith("'") && current.endsWith("'"))) {
      if (current.length >= 2) {
        current = current.substring(1, current.length - 1).trim();
      }
    }
    return current;
  }

  String _stripConversationalLead(String input) {
    var current = input.trim();
    final leadPattern = RegExp(
      r'^(?:(?:oi|ol[áa]|ei|e\s+a[íi]|bom\s+dia|boa\s+tarde|boa\s+noite)[,!.\s]+)?(?:lori[,!:\s]+)?(?:por\s+favor[,!\s]+)?(?:(?:eu\s+)?(?:voc[êe]\s+pode|vc\s+pode|voc[êe]\s+poderia|vc\s+poderia|voc[êe]\s+consegue|vc\s+consegue|pode|poderia|consegue|quero|preciso|gostaria\s+de|me\s+ajude\s+a|me\s+ajuda\s+a)|(?:ser[áa]\s+que\s+(?:voc[êe]|vc)\s+pode|tem\s+como|d[áa]\s+pra|da\s+pra|d[áa]\s+para|da\s+para|faz\s+(?:o\s+)?favor\s+de)|me\s+(?=(?:exclui|excluir|apaga|apagar|deleta|deletar|remove|remover|tira|tirar|elimina|eliminar|descart|limp)))\s+',
      caseSensitive: false,
    );
    final greetingOnlyPattern = RegExp(
      r'^(?:(?:oi|ol[áa]|ei)[,!.\s]+)?lori[,!:\s]+',
      caseSensitive: false,
    );

    for (int i = 0; i < 4; i++) {
      final next = current
          .replaceFirst(leadPattern, '')
          .replaceFirst(greetingOnlyPattern, '')
          .trim();
      if (next == current) break;
      current = next;
    }
    return current;
  }

  String _stripDeadlinePhrase(String input) {
    var text = input.trim();
    text = text.replaceAll(
      RegExp(
        r'\s*(?:at[eé]|para(?:\s+o\s+dia)?|pro\s+dia|no\s+dia|em)\s+(?:hoje|amanh[aã]|depois\s+de\s+amanh[aã]|(?:segunda|ter[cç]a|quarta|quinta|sexta)(?:-feira)?|s[aá]bado|domingo|\d{1,2}/\d{1,2}(?:/\d{2,4})?|\d{1,2}\s+de\s+[a-zç]+(?:\s+de\s+\d{4})?|dia\s+\d{1,2})(?:\s+[àa]s\s+\d{1,2}(?:(?::|h)\d{0,2})?(?:\s+da\s+(?:manh[aã]|tarde|noite|madrugada))?)?(?=$|\s|[,;?!.])',
        caseSensitive: false,
      ),
      '',
    );
    text = text.replaceAll(
      RegExp(
        r'\s*(?:at[eé]\s+)?(?:[àa]s\s+\d{1,2}(?:(?::|h)\d{0,2})?(?:\s+da\s+(?:manh[aã]|tarde|noite|madrugada))?)(?=$|\s|[,;?!.])',
        caseSensitive: false,
      ),
      '',
    );
    return text.trim();
  }

  String _extractEventTitle(String cleanedLead) {
    var title = cleanedLead
        .replaceFirst(
          RegExp(
            r'^(?:agendar|agende|agenda|marcar|marque|marca|criar|crie|colocar|coloque|adicionar|adicione)\s+(?:(?:um|uma|o|a)\s+)?(?:(?:compromisso|evento)\s+(?:(?:no|na|em|com|de|para|sobre)\s+)?)?',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\bna\s+agenda\b', caseSensitive: false), '')
        .trim();

    // Remove date/time phrases cleanly (avoid ASCII-only \b around accented chars)
    title = title.replaceAll(
      RegExp(
        r'(?:^|\s)(?:para\s+)?(?:depois\s+de\s+amanh[aã]|amanh[aã]|hoje|(?:na\s+|nesta\s+|pr[óo]xima\s+)?(?:segunda|ter[cç]a|quarta|quinta|sexta)(?:-feira)?|(?:no\s+)?s[aá]bado|(?:no\s+)?domingo)(?=$|\s|[,;?!.])',
        caseSensitive: false,
      ),
      ' ',
    );
    title = title.replaceAll(
      RegExp(
        r'(?:^|\s)(?:para\s+o\s+dia|no\s+dia|dia)\s+\d{1,2}(?:\s+de\s+[a-zç]+(?:\s+de\s+\d{4})?)?(?=$|\s|[,;?!.])',
        caseSensitive: false,
      ),
      ' ',
    );
    title = title.replaceAll(
      RegExp(
        r'(?:^|\s)(?:em\s+)?\d{1,2}/\d{1,2}(?:/\d{2,4})?(?=$|\s|[,;?!.])',
        caseSensitive: false,
      ),
      ' ',
    );
    title = title.replaceAll(
      RegExp(
        r'(?:^|\s)(?:para\s+as|para\s+[àa]s|[àa]s|as)\s+\d{1,2}(?:\s*(?:h|:)\s*\d{0,2}|\s*horas?)?(?:\s+da\s+(?:manh[aã]|tarde|noite|madrugada))?(?=$|\s|[,;?!.])',
        caseSensitive: false,
      ),
      ' ',
    );
    title = title.replaceAll(
      RegExp(
        r'(?:^|\s)\d{1,2}(?:h\d{0,2}|:\d{2})(?:\s+da\s+(?:manh[aã]|tarde|noite|madrugada))?(?=$|\s|[,;?!.])',
        caseSensitive: false,
      ),
      ' ',
    );
    title = title
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .replaceFirst(RegExp(r'^(?:no|na|em|de|para|com)\s+', caseSensitive: false), '')
        .replaceFirst(RegExp(r'[,;?!.\s]+$'), '')
        .trim();

    if (title.isEmpty) return 'Compromisso';
    return title[0].toUpperCase() + title.substring(1);
  }

  String _formatTaskConfirmation(TaskItem task) {
    final parts = <String>[
      'Tarefa adicionada em **Minhas Tarefas** (${task.status.labelPt}): **${task.title}**',
    ];
    if (task.dueAt != null) {
      final due = task.dueAt!;
      final dateStr = _formatDateDdMmYyyy(due);
      if (due.hour == 23 && due.minute == 59) {
        parts.add('Prazo: $dateStr.');
      } else {
        final hhmm =
            '${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';
        parts.add('Prazo: $dateStr às $hhmm.');
      }
    }
    if (task.description != null && task.description!.isNotEmpty) {
      parts.add('Descrição: ${task.description}.');
    }
    return parts.join('\n');
  }

  String _formatEventConfirmation(AgendaEvent event) {
    final dateStr = _formatDateDdMmYyyy(event.startsAt);
    final hhmm =
        '${event.startsAt.hour.toString().padLeft(2, '0')}:${event.startsAt.minute.toString().padLeft(2, '0')}';
    return 'Compromisso **${event.title}** agendado para **$dateStr às $hhmm**.\n'
        'Você pode vê-lo em **Agenda e Alarmes → Seus Compromissos**.';
  }

  Future<ActionRouteResult> _handleStartTimer(
    Duration duration, {
    required bool useAndroidClock,
  }) async {
    final formatted = _formatDurationPt(duration);
    if (!useAndroidClock && timerService != null) {
      timerService!.start(duration, label: 'Lori Timer');
      return ActionRouteResult(
        handled: true,
        responseText: 'Pronto! Iniciei um timer de $formatted.',
        quickReplies: const ['Pausar timer', 'Encerrar timer'],
        pendingAction: const PendingAction(
          tool: 'timer_control',
          step: 'active_actions',
          args: {},
        ),
      );
    }

    await intentLauncher.setTimer(
      seconds: duration.inSeconds,
      label: 'Lori Timer',
      skipUi: true,
    );
    return ActionRouteResult(
      handled: true,
      responseText: 'Pronto! Iniciei um timer de $formatted no Relógio.',
    );
  }

  Future<ActionRouteResult> _handlePauseTimer() async {
    final service = timerService;
    if (service != null) {
      service.sync();
      final current = service.state;
      if (current.status == LoriTimerStatus.running) {
        final paused = service.pause();
        if (paused != null) {
          return ActionRouteResult(
            handled: true,
            responseText:
                'Timer pausado com **${paused.formattedRemaining}** restantes.',
            quickReplies: const ['Retomar timer', 'Encerrar timer'],
            pendingAction: const PendingAction(
              tool: 'timer_control',
              step: 'paused_actions',
              args: {},
            ),
          );
        }
      }
      if (current.status == LoriTimerStatus.paused) {
        return ActionRouteResult(
          handled: true,
          responseText:
              'O timer já está pausado com **${current.formattedRemaining}** restantes.',
          quickReplies: const ['Retomar timer', 'Encerrar timer'],
          pendingAction: const PendingAction(
            tool: 'timer_control',
            step: 'paused_actions',
            args: {},
          ),
        );
      }
    }

    final opened = await intentLauncher.showTimers();
    return ActionRouteResult(
      handled: true,
      responseText: opened
          ? 'Não há nenhum timer da Lori ativo no momento. Abri os timers do Relógio caso você queira pausar um por lá.'
          : 'Não há nenhum timer ativo ou pausado no momento.',
    );
  }

  ActionRouteResult _handleResumeTimer() {
    final service = timerService;
    if (service != null) {
      final current = service.state;
      if (current.status == LoriTimerStatus.paused) {
        final resumed = service.resume();
        if (resumed != null) {
          return ActionRouteResult(
            handled: true,
            responseText:
                'Timer retomado! Faltam **${resumed.formattedRemaining}**.',
            quickReplies: const ['Pausar timer', 'Encerrar timer'],
            pendingAction: const PendingAction(
              tool: 'timer_control',
              step: 'active_actions',
              args: {},
            ),
          );
        }
      }
      if (current.status == LoriTimerStatus.running) {
        service.sync();
        return ActionRouteResult(
          handled: true,
          responseText:
              'O timer já está em andamento, com **${service.state.formattedRemaining}** restantes.',
          quickReplies: const ['Pausar timer', 'Encerrar timer'],
          pendingAction: const PendingAction(
            tool: 'timer_control',
            step: 'active_actions',
            args: {},
          ),
        );
      }
    }

    return const ActionRouteResult(
      handled: true,
      responseText: 'Não há nenhum timer pausado para retomar no momento.',
    );
  }

  ActionRouteResult _handleTimerStatus() {
    final service = timerService;
    if (service != null) {
      service.sync();
      final current = service.state;
      switch (current.status) {
        case LoriTimerStatus.running:
          return ActionRouteResult(
            handled: true,
            responseText:
                'Seu timer está **em andamento**, faltam **${current.formattedRemaining}**.',
            quickReplies: const ['Pausar timer', 'Encerrar timer'],
            pendingAction: const PendingAction(
              tool: 'timer_control',
              step: 'active_actions',
              args: {},
            ),
          );
        case LoriTimerStatus.paused:
          return ActionRouteResult(
            handled: true,
            responseText:
                'Seu timer está **pausado** com **${current.formattedRemaining}** restantes.',
            quickReplies: const ['Retomar timer', 'Encerrar timer'],
            pendingAction: const PendingAction(
              tool: 'timer_control',
              step: 'paused_actions',
              args: {},
            ),
          );
        case LoriTimerStatus.finished:
          return const ActionRouteResult(
            handled: true,
            responseText: 'O seu timer acabou de terminar!',
            quickReplies: ['Encerrar timer'],
            pendingAction: PendingAction(
              tool: 'timer_control',
              step: 'finished_actions',
              args: {},
            ),
          );
        case LoriTimerStatus.idle:
          break;
      }
    }

    return const ActionRouteResult(
      handled: true,
      responseText: 'Não há nenhum timer ativo no momento.',
    );
  }

  Future<ActionRouteResult> _handleCancelTimer() async {
    final service = timerService;
    if (service != null && service.state.status != LoriTimerStatus.idle) {
      service.cancel();
      return const ActionRouteResult(
        handled: true,
        responseText: 'Pronto! O timer foi encerrado.',
      );
    }

    final outcome = await intentLauncher.dismissTimer();
    return _buildDismissTimerResult(outcome);
  }

  ActionRouteResult _buildDismissAlarmResult(
    ClockActionOutcome outcome, {
    int? hour,
    int? minute,
    bool all = false,
  }) {
    final targetLabel = all
        ? 'todos os alarmes'
        : hour != null
            ? 'o alarme das ${hour.toString().padLeft(2, '0')}:${(minute ?? 0).toString().padLeft(2, '0')}'
            : 'o próximo alarme';

    return switch (outcome) {
      ClockActionOutcome.dismissed => ActionRouteResult(
          handled: true,
          responseText:
              'Enviei o comando para desativar $targetLabel no Relógio do Android. '
              'Se o seu aparelho pedir confirmação ou não desligar automaticamente, você pode abrir a lista abaixo.',
          quickReplies: const ['Abrir alarmes'],
          pendingAction: const PendingAction(
            tool: 'open_clock',
            step: 'show_alarms',
            args: {},
          ),
        ),
      ClockActionOutcome.openedClockApp => const ActionRouteResult(
          handled: true,
          responseText:
              'O app de Relógio deste aparelho não permite desativar diretamente em segundo plano, '
              'então abri a lista de alarmes para você desligar com um toque.',
        ),
      ClockActionOutcome.unavailable => const ActionRouteResult(
          handled: true,
          responseText:
              'Não encontrei um app de Relógio compatível neste aparelho para gerenciar alarmes.',
        ),
    };
  }

  ActionRouteResult _buildDismissTimerResult(ClockActionOutcome outcome) {
    return switch (outcome) {
      ClockActionOutcome.dismissed => const ActionRouteResult(
          handled: true,
          responseText:
              'Enviei o comando para cancelar o timer no Relógio do Android.',
          quickReplies: ['Abrir timers'],
          pendingAction: PendingAction(
            tool: 'open_clock',
            step: 'show_timers',
            args: {},
          ),
        ),
      ClockActionOutcome.openedClockApp => const ActionRouteResult(
          handled: true,
          responseText:
              'O app de Relógio deste aparelho não permite cancelar timers diretamente em segundo plano, '
              'então abri a lista de timers para você parar com um toque.',
        ),
      ClockActionOutcome.unavailable => const ActionRouteResult(
          handled: true,
          responseText:
              'Não encontrei um app de Relógio compatível neste aparelho para gerenciar timers.',
        ),
    };
  }

  String _formatDateDdMmYyyy(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    return '$dd/$mm/${dt.year}';
  }

  /// Section 7.4: Checks if the user asked for "amanhã" when the target time
  /// hasn't passed today yet (since Android's SET_ALARM sets the next occurrence).
  String _buildNextOccurrenceNote({
    required String dayLabel,
    required int hour,
    required int minute,
  }) {
    final now = clock.now();
    if (dayLabel == 'amanhã') {
      final todayOccurrence = DateTime(
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      );
      if (todayOccurrence.isAfter(now)) {
        return '\n\n*(Nota: como ainda não passou das '
            '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')} '
            'hoje, o Relógio do Android agenda a próxima ocorrência deste horário.)*';
      }
    }
    return '';
  }

  String _formatDurationPt(Duration d) {
    final parts = <String>[];
    if (d.inHours > 0) {
      parts.add('${d.inHours} ${d.inHours == 1 ? 'hora' : 'horas'}');
    }
    final mins = d.inMinutes.remainder(60);
    if (mins > 0) {
      parts.add('$mins ${mins == 1 ? 'minuto' : 'minutos'}');
    }
    final secs = d.inSeconds.remainder(60);
    if (secs > 0 && d.inHours == 0) {
      parts.add('$secs ${secs == 1 ? 'segundo' : 'segundos'}');
    }
    return parts.isEmpty ? '${d.inSeconds} segundos' : parts.join(' e ');
  }
}
