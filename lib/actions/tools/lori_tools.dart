import 'dart:io';
import 'package:android_intent_plus/android_intent.dart';
import 'package:math_expressions/math_expressions.dart';
import '../../domain/models/task_event_models.dart';

/// Interface for Android system intents so tests can verify calls without
/// launching native activities.
abstract class SystemIntentLauncher {
  Future<void> setAlarm({
    required int hour,
    required int minute,
    String? label,
    bool skipUi = true,
    List<int>? days,
  });

  Future<void> setTimer({
    required int seconds,
    String? label,
    bool skipUi = false,
  });

  Future<void> insertCalendarEvent({
    required String title,
    required DateTime start,
    DateTime? end,
    String? notes,
  });
}

class AndroidSystemIntentLauncher implements SystemIntentLauncher {
  const AndroidSystemIntentLauncher();

  @override
  Future<void> setAlarm({
    required int hour,
    required int minute,
    String? label,
    bool skipUi = true,
    List<int>? days,
  }) async {
    if (!Platform.isAndroid) return;
    final arguments = <String, dynamic>{
      'android.intent.extra.alarm.HOUR': hour,
      'android.intent.extra.alarm.MINUTES': minute,
      'android.intent.extra.alarm.SKIP_UI': skipUi,
      if (label != null && label.isNotEmpty)
        'android.intent.extra.alarm.MESSAGE': label,
      if (days != null && days.isNotEmpty)
        'android.intent.extra.alarm.DAYS': days,
    };
    final intent = AndroidIntent(
      action: 'android.intent.action.SET_ALARM',
      arguments: arguments,
    );
    await intent.launch();
  }

  @override
  Future<void> setTimer({
    required int seconds,
    String? label,
    bool skipUi = false,
  }) async {
    if (!Platform.isAndroid) return;
    final intent = AndroidIntent(
      action: 'android.intent.action.SET_TIMER',
      arguments: <String, dynamic>{
        'android.intent.extra.alarm.LENGTH': seconds,
        'android.intent.extra.alarm.SKIP_UI': skipUi,
        if (label != null && label.isNotEmpty)
          'android.intent.extra.alarm.MESSAGE': label,
      },
    );
    await intent.launch();
  }

  @override
  Future<void> insertCalendarEvent({
    required String title,
    required DateTime start,
    DateTime? end,
    String? notes,
  }) async {
    if (!Platform.isAndroid) return;
    final endTime = end ?? start.add(const Duration(hours: 1));
    final intent = AndroidIntent(
      action: 'android.intent.action.INSERT',
      data: 'content://com.android.calendar/events',
      type: 'vnd.android.cursor.dir/event',
      arguments: <String, dynamic>{
        'title': title,
        'beginTime': start.millisecondsSinceEpoch,
        'endTime': endTime.millisecondsSinceEpoch,
        if (notes != null && notes.isNotEmpty) 'description': notes,
      },
    );
    await intent.launch();
  }
}

/// Interface for persistence operations invoked by Lori's tools.
abstract class ToolDataStore {
  /// Adds a new To-Do task in "Minhas Tarefas".
  Future<TaskItem> addTask(
    String title, {
    String? description,
    DateTime? dueAt,
    TaskStatus status = TaskStatus.inProgress,
  });

  /// Lists tasks, optionally filtered by active ([onlyPending]) or archived ([onlyHistory]).
  Future<List<TaskItem>> listTasks({
    bool onlyPending = true,
    bool onlyHistory = false,
  });

  /// Marks the given task as [TaskStatus.done].
  Future<bool> completeTask(int id);

  /// Updates the lifecycle status of a task.
  Future<bool> updateTaskStatus(int id, TaskStatus status);

  /// Adds a scheduled appointment in "Agenda e Alarmes".
  Future<AgendaEvent> addEvent(
    String title,
    DateTime startsAt, {
    DateTime? endsAt,
    String? notes,
  });
}

/// Deterministic calculator tool powered by `math_expressions` (Section 7.1).
/// The app always computes the math; never the LLM.
class CalculatorTool {
  const CalculatorTool();

  String? evaluatePtBr(String rawInput) {
    final text = rawInput.toLowerCase().trim();

    // 1. Handle percentage expressions: "quanto é 15% de 240" or "20% de 150"
    final pctMatch = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*%\s*de\s*(\d+(?:[.,]\d+)?)',
    ).firstMatch(text);
    if (pctMatch != null) {
      final pct = double.parse(pctMatch.group(1)!.replaceAll(',', '.'));
      final base = double.parse(pctMatch.group(2)!.replaceAll(',', '.'));
      final val = (pct / 100.0) * base;
      return _formatNumber(val);
    }

    // 2. Clean conversational wrappers ("quanto é", "calcule", "calcular", "?")
    var expr = text
        .replaceAll(RegExp(r'^(?:quanto\s+é|quanto\s+e|calcule|calcular|resultado\s+de)\s*'), '')
        .replaceAll('?', '')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('x', '*')
        .replaceAll(',', '.')
        .trim();

    // Ensure expression contains at least one number and one operator
    if (!RegExp(r'\d').hasMatch(expr) ||
        !RegExp(r'[\+\-\*\/\^\%]').hasMatch(expr)) {
      return null;
    }

    // Strip any remaining non-math characters
    expr = expr.replaceAll(RegExp(r'[^0-9\.\+\-\*\/\^\(\)\s]'), '').trim();
    if (expr.isEmpty) return null;

    try {
      final parser = GrammarParser();
      final parsed = parser.parse(expr);
      final evaluator = RealEvaluator();
      final result = evaluator.evaluate(parsed);
      if (result.isNaN || result.isInfinite) return null;
      return _formatNumber(result.toDouble());
    } catch (_) {
      return null;
    }
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value
        .toStringAsFixed(2)
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '')
        .replaceAll('.', ',');
  }
}
