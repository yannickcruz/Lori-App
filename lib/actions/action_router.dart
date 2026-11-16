import 'dart:convert';
import '../core/clock/app_clock.dart';
import 'pending_action.dart';
import 'pt_br_time_parser.dart';
import 'tools/lori_tools.dart';

/// Hybrid router (Section 7.2 & 7.4):
/// 1. Deterministic PT-BR rules first
/// 2. PendingAction resolution via Quick Reply chips
/// 3. Validated `<tool>{...}</tool>` fallback extraction
class ActionRouter {
  final PtBrTimeParser timeParser;
  final SystemIntentLauncher intentLauncher;
  final ToolDataStore dataStore;
  final CalculatorTool calculator;
  final AppClock clock;

  const ActionRouter({
    required this.timeParser,
    required this.intentLauncher,
    required this.dataStore,
    this.calculator = const CalculatorTool(),
    this.clock = const AppClock(),
  });

  /// Resolves a user tap on a Quick Reply chip or direct reply to a `PendingAction`.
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
          return ActionRouteResult(
            handled: true,
            responseText:
                'Abri o Relógio para você escolher o som.$warningSuffix',
          );
        }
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

    // 2. Timer rules ("timer de 10 minutos", "cronômetro de 5 min")
    if (RegExp(r'\b(timer|cronômetro|cronometro|contagem)\b').hasMatch(lower)) {
      final duration = timeParser.parseDuration(text);
      if (duration != null && duration.inSeconds > 0) {
        await intentLauncher.setTimer(
          seconds: duration.inSeconds,
          label: 'Lori Timer',
          skipUi: true,
        );
        final formatted = _formatDurationPt(duration);
        return ActionRouteResult(
          handled: true,
          responseText: 'Pronto! Iniciei um timer de $formatted.',
        );
      }
    }

    // 3. Alarm rules ("definir um alarme para amanhã às 7 da manhã")
    if (RegExp(r'\b(alarme|despertador|me\s+acorda|acordar)\b').hasMatch(lower)) {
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

    // 4. List tasks ("listar tarefas", "minhas tarefas")
    if (RegExp(r'\b(listar\s+tarefas|minhas\s+tarefas|quais\s+são\s+minhas\s+tarefas)\b')
        .hasMatch(lower)) {
      final tasks = await dataStore.listTasks(onlyPending: true);
      if (tasks.isEmpty) {
        return const ActionRouteResult(
          handled: true,
          responseText: 'Você não tem nenhuma tarefa pendente no momento.',
        );
      }
      final listText = tasks.map((t) => '• ${t.title}').join('\n');
      return ActionRouteResult(
        handled: true,
        responseText: 'Aqui estão suas tarefas pendentes:\n\n$listText',
      );
    }

    // 5. Add task ("anotar tarefa comprar pão", "lembrar de ligar para o médico")
    final taskMatch = RegExp(
      r'^(?:anotar\s+tarefa|criar\s+tarefa|adicionar\s+tarefa|nova\s+tarefa|tarefa|me\s+lembre\s+de|lembrar\s+de)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (taskMatch != null) {
      final rawTitle = taskMatch.group(1)!.trim();
      if (rawTitle.isNotEmpty) {
        final task = await dataStore.addTask(rawTitle);
        return ActionRouteResult(
          handled: true,
          responseText: 'Tarefa adicionada: **${task.title}**.',
        );
      }
    }

    // 6. Add event / agenda ("agendar reunião amanhã às 14h", "marcar compromisso...")
    if (RegExp(r'^(?:agendar|marcar\s+compromisso|criar\s+evento|novo\s+evento)\b')
        .hasMatch(lower)) {
      final parsedTime = timeParser.parseDateTime(text);
      final eventStart =
          parsedTime?.dateTime ?? clock.now().add(const Duration(hours: 1));
      final cleanTitle = text
          .replaceFirst(
            RegExp(
              r'^(?:agendar|marcar\s+compromisso|criar\s+evento|novo\s+evento)\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      final title = cleanTitle.isEmpty ? 'Compromisso' : cleanTitle;
      final event = await dataStore.addEvent(title, eventStart);
      final hhmm =
          '${eventStart.hour.toString().padLeft(2, '0')}:${eventStart.minute.toString().padLeft(2, '0')}';
      return ActionRouteResult(
        handled: true,
        responseText:
            'Evento **${event.title}** agendado para ${parsedTime?.dayReference ?? 'hoje'} às $hhmm.',
      );
    }

    return ActionRouteResult.unhandled;
  }

  /// Fallback parser for `<tool>{"name":"...","args":{...}}</tool>` output from the LLM.
  Future<ActionRouteResult> tryHandleLlmToolCall(String llmOutput) async {
    final match = RegExp(r'<tool>\s*(\{.*?\})\s*</tool>', dotAll: true)
        .firstMatch(llmOutput);
    if (match == null) return ActionRouteResult.unhandled;

    try {
      final decoded = jsonDecode(match.group(1)!) as Map<String, dynamic>;
      final name = decoded['name'] as String?;
      final args = decoded['args'] as Map<String, dynamic>? ?? const {};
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
          await intentLauncher.setTimer(seconds: seconds, skipUi: true);
          return ActionRouteResult(
            handled: true,
            responseText:
                'Pronto! Iniciei um timer de ${_formatDurationPt(Duration(seconds: seconds))}.',
          );
        case 'add_task':
          final title = (args['title'] as String?)?.trim();
          if (title == null || title.isEmpty) return ActionRouteResult.unhandled;
          final task = await dataStore.addTask(title);
          return ActionRouteResult(
            handled: true,
            responseText: 'Tarefa adicionada: **${task.title}**.',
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
