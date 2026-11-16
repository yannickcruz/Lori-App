import 'package:flutter_test/flutter_test.dart';
import 'package:lori/actions/action_router.dart';
import 'package:lori/actions/pt_br_time_parser.dart';
import 'package:lori/actions/tools/lori_tools.dart';
import 'package:lori/core/clock/app_clock.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/domain/chat_service.dart';
import 'package:lori/domain/models/task_event_models.dart';
import 'package:lori/engine/fake_engine.dart';

class RecordingIntentLauncher implements SystemIntentLauncher {
  int? lastAlarmHour;
  int? lastAlarmMinute;
  bool? lastAlarmSkipUi;
  int? lastTimerSeconds;

  @override
  Future<void> setAlarm({
    required int hour,
    required int minute,
    String? label,
    bool skipUi = true,
    List<int>? days,
  }) async {
    lastAlarmHour = hour;
    lastAlarmMinute = minute;
    lastAlarmSkipUi = skipUi;
  }

  @override
  Future<void> setTimer({
    required int seconds,
    String? label,
    bool skipUi = false,
  }) async {
    lastTimerSeconds = seconds;
  }

  @override
  Future<void> insertCalendarEvent({
    required String title,
    required DateTime start,
    DateTime? end,
    String? notes,
  }) async {}
}

void main() {
  // Monday, 2026-11-16 at 09:41
  final fixedNow = DateTime(2026, 11, 16, 9, 41);
  final fixedClock = AppClock(() => fixedNow);
  final parser = PtBrTimeParser(clock: fixedClock);

  group('Phase 8 PtBrTimeParser Specification Tests (Section 7.3)', () {
    test('Parses "amanhã às 7 da manhã" -> tomorrow 07:00', () {
      final res = parser.parseDateTime('Definir um alarme para amanhã às 7 da manhã')!;
      expect(res.hour, 7);
      expect(res.minute, 0);
      expect(res.dayReference, 'amanhã');
      expect(res.isAmbiguousPeriod, isFalse);
      expect(res.dateTime, DateTime(2026, 11, 17, 7, 0));
    });

    test('Parses "hoje às 18h30" and "às 18:30" -> today 18:30', () {
      final res1 = parser.parseDateTime('hoje às 18h30')!;
      expect(res1.hour, 18);
      expect(res1.minute, 30);
      expect(res1.dateTime, DateTime(2026, 11, 16, 18, 30));

      final res2 = parser.parseDateTime('às 18:30')!;
      expect(res2.hour, 18);
      expect(res2.minute, 30);
    });

    test('Parses "às 8 da noite" -> 20:00', () {
      final res = parser.parseDateTime('às 8 da noite')!;
      expect(res.hour, 20);
      expect(res.minute, 0);
      expect(res.isAmbiguousPeriod, isFalse);
    });

    test('Parses "depois de amanhã às 9" -> +2 days 09:00', () {
      final res = parser.parseDateTime('depois de amanhã às 9')!;
      expect(res.dateTime, DateTime(2026, 11, 18, 9, 0));
      expect(res.isAmbiguousPeriod, isFalse);
    });

    test('Parses "segunda às 6h" -> next Monday 06:00', () {
      final res = parser.parseDateTime('segunda às 6h')!;
      expect(res.dateTime, DateTime(2026, 11, 23, 6, 0));
      expect(res.hour, 6);
    });

    test('Parses "daqui a 20 minutos" and "em 1 hora e meia"', () {
      final res20 = parser.parseDateTime('daqui a 20 minutos')!;
      expect(res20.dateTime, fixedNow.add(const Duration(minutes: 20)));

      final res90 = parser.parseDateTime('em 1 hora e meia')!;
      expect(res90.dateTime, fixedNow.add(const Duration(minutes: 90)));
    });

    test('Parses "timer de 5 minutos" -> 300 s', () {
      final d = parser.parseDuration('timer de 5 minutos')!;
      expect(d.inSeconds, 300);
    });

    test('Ambiguous hour without period ("alarme às 7") flags isAmbiguousPeriod', () {
      final res = parser.parseDateTime('alarme às 7')!;
      expect(res.isAmbiguousPeriod, isTrue);
    });
  });

  group('Phase 8 End-to-End Acceptance Flow (Section 7.5)', () {
    late AppDatabase db;
    late RecordingIntentLauncher launcher;
    late ChatService chatService;

    setUp(() {
      db = AppDatabase.inMemory();
      launcher = RecordingIntentLauncher();
      final router = ActionRouter(
        timeParser: parser,
        intentLauncher: launcher,
        dataStore: db,
        clock: fixedClock,
      );
      chatService = ChatService(
        db: db,
        engine: FakeEngine(tokenDelay: Duration.zero),
        actionRouter: router,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('Reproduces exact reference alarm conversation + Sim chip resolution', () async {
      final conv = await db.createConversation(
        title: 'Nova conversa',
        modelId: 'qwen3-1.7b-q4km',
      );

      // Step 1: User sends "Definir um alarme para amanhã às 7 da manhã"
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Definir um alarme para amanhã às 7 da manhã',
      );

      var msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.length, 2);
      expect(
        msgs.last.content,
        'Beleza! Vou configurar um alarme para amanhã, às 07:00.\n\n'
        'Você gostaria de usar o som padrão do sistema?',
      );
      expect(msgs.last.quickReplies, ['✓ Sim', '✕ Não']);
      expect(msgs.last.pendingAction?.tool, 'set_alarm');

      // Step 2: User taps "✓ Sim"
      await chatService.sendMessage(
        conversationId: conv.id,
        text: '✓ Sim',
        isQuickReply: true,
      );

      msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.length, 4);
      // Chips on message 2 must be cleared after tapping
      expect(msgs[1].quickReplies, isEmpty);
      expect(msgs[2].content, 'Sim');
      expect(
        msgs.last.content,
        'Pronto! Alarme definido para amanhã às 07:00.',
      );
      expect(launcher.lastAlarmHour, 7);
      expect(launcher.lastAlarmMinute, 0);
      expect(launcher.lastAlarmSkipUi, isTrue);
    });

    test('Handles "timer de 10 minutos", "anotar tarefa comprar pão", "quanto é 15% de 240"', () async {
      final conv = await db.createConversation(
        title: 'Testes',
        modelId: 'qwen3-1.7b-q4km',
      );

      // Timer
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'timer de 10 minutos',
      );
      expect(launcher.lastTimerSeconds, 600);

      // Task
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'anotar tarefa comprar pão',
      );
      final List<TaskItem> tasks = await db.listTasks(onlyPending: true);
      expect(tasks.length, 1);
      expect(tasks.first.title, 'comprar pão');

      // Calculator
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'quanto é 15% de 240',
      );
      final msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.content, 'O resultado é **36**.');
    });
  });
}
