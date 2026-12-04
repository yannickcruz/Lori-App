import 'package:flutter_test/flutter_test.dart';
import 'package:lori/actions/action_router.dart';
import 'package:lori/actions/pt_br_time_parser.dart';
import 'package:lori/actions/tools/lori_tools.dart';
import 'package:lori/core/clock/app_clock.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/domain/chat_service.dart';
import 'package:lori/domain/models/task_event_models.dart';
import 'package:lori/domain/timer_service.dart';
import 'package:lori/engine/fake_engine.dart';

class RecordingIntentLauncher implements SystemIntentLauncher {
  int? lastAlarmHour;
  int? lastAlarmMinute;
  bool? lastAlarmSkipUi;
  int setAlarmCalls = 0;

  int? lastTimerSeconds;
  int setTimerCalls = 0;

  int dismissAlarmCalls = 0;
  int? lastDismissAlarmHour;
  int? lastDismissAlarmMinute;
  String? lastDismissAlarmLabel;
  bool? lastDismissAlarmAll;

  int dismissTimerCalls = 0;
  int showAlarmsCalls = 0;
  int showTimersCalls = 0;

  ClockActionOutcome nextAlarmOutcome = ClockActionOutcome.dismissed;
  ClockActionOutcome nextTimerOutcome = ClockActionOutcome.dismissed;
  bool showClockResult = true;

  @override
  Future<void> setAlarm({
    required int hour,
    required int minute,
    String? label,
    bool skipUi = true,
    List<int>? days,
  }) async {
    setAlarmCalls++;
    lastAlarmHour = hour;
    lastAlarmMinute = minute;
    lastAlarmSkipUi = skipUi;
  }

  @override
  Future<ClockActionOutcome> dismissAlarm({
    int? hour,
    int? minute,
    String? label,
    bool all = false,
  }) async {
    dismissAlarmCalls++;
    lastDismissAlarmHour = hour;
    lastDismissAlarmMinute = minute;
    lastDismissAlarmLabel = label;
    lastDismissAlarmAll = all;
    return nextAlarmOutcome;
  }

  @override
  Future<void> setTimer({
    required int seconds,
    String? label,
    bool skipUi = false,
  }) async {
    setTimerCalls++;
    lastTimerSeconds = seconds;
  }

  @override
  Future<ClockActionOutcome> dismissTimer() async {
    dismissTimerCalls++;
    return nextTimerOutcome;
  }

  @override
  Future<bool> showAlarms() async {
    showAlarmsCalls++;
    return showClockResult;
  }

  @override
  Future<bool> showTimers() async {
    showTimersCalls++;
    return showClockResult;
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

    test('Parses explicit dates: "15/12 às 14h", "dia 20 às 9h30", "10 de dezembro", "até amanhã"', () {
      final d1 = parser.parseDateTime('15/12 às 14h')!;
      expect(d1.dateTime, DateTime(2026, 12, 15, 14, 0));
      expect(d1.isAmbiguousPeriod, isFalse);

      final d2 = parser.parseDateTime('dia 20 às 9h30')!;
      expect(d2.dateTime, DateTime(2026, 11, 20, 9, 30));
      expect(d2.isAmbiguousPeriod, isFalse);

      final d3 = parser.parseDateOnly('10 de dezembro')!;
      expect(d3, DateTime(2026, 12, 10, 23, 59));

      final d4 = parser.parseDateOnly('até amanhã')!;
      expect(d4, DateTime(2026, 11, 17, 23, 59));
    });
  });

  group('Phase 8 End-to-End Acceptance Flow (Section 7.5)', () {
    late AppDatabase db;
    late RecordingIntentLauncher launcher;
    late LoriTimerService timerService;
    late ChatService chatService;

    setUp(() {
      db = AppDatabase.inMemory();
      launcher = RecordingIntentLauncher();
      timerService = LoriTimerService(clock: fixedClock);
      final router = ActionRouter(
        timeParser: parser,
        intentLauncher: launcher,
        dataStore: db,
        timerService: timerService,
        clock: fixedClock,
      );
      chatService = ChatService(
        db: db,
        engine: FakeEngine(tokenDelay: Duration.zero),
        actionRouter: router,
      );
    });

    tearDown(() async {
      timerService.dispose();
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

      // Timer starts inside controllable LoriTimerService by default
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'timer de 10 minutos',
      );
      expect(timerService.state.status, LoriTimerStatus.running);
      expect(timerService.state.totalDuration.inSeconds, 600);
      timerService.cancel();

      // Explicit request for Android Clock delegates to SystemIntentLauncher
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'timer de 5 minutos no relógio',
      );
      expect(launcher.lastTimerSeconds, 300);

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

    test('Schedules natural-language appointments into events table for Agenda', () async {
      final conv = await db.createConversation(
        title: 'Agenda',
        modelId: 'qwen3-1.7b-q4km',
      );

      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Lori, pode agendar um compromisso no dentista amanhã às 14h?',
      );
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Marque uma reunião sexta às 10h30',
      );

      final events = await db.listEvents();
      expect(events.length, 2);
      expect(events[0].title, 'Dentista');
      expect(events[0].startsAt, DateTime(2026, 11, 17, 14, 0));
      expect(events[1].title, 'Reunião');
      expect(events[1].startsAt, DateTime(2026, 11, 20, 10, 30));
    });

    test('Schedules appointment when date has no time by asking clarify_time first', () async {
      final conv = await db.createConversation(
        title: 'Agenda follow-up',
        modelId: 'qwen3-1.7b-q4km',
      );

      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'agendar dentista amanhã',
      );

      var events = await db.listEvents();
      expect(events, isEmpty);

      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'às 15h',
      );

      events = await db.listEvents();
      expect(events.length, 1);
      expect(events.first.title, 'Dentista');
      expect(events.first.startsAt, DateTime(2026, 11, 17, 15, 0));
    });

    test('Creates rich tasks from natural chat with optional deadline and description', () async {
      final conv = await db.createConversation(
        title: 'Tarefas',
        modelId: 'qwen3-1.7b-q4km',
      );

      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Lori, cria uma tarefa para revisar o relatório até amanhã',
      );
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Adicionar tarefa comprar café com descrição torra média',
      );

      final tasks = await db.listTasks(onlyPending: true);
      expect(tasks.length, 2);

      final coffee = tasks.firstWhere((t) => t.title.contains('comprar café'));
      expect(coffee.status, TaskStatus.inProgress);
      expect(coffee.description, 'torra média');

      final report = tasks.firstWhere((t) => t.title.contains('revisar o relatório'));
      expect(report.status, TaskStatus.inProgress);
      expect(report.dueAt, DateTime(2026, 11, 17, 23, 59));
    });

    test('Dismisses specific alarm, all alarms, last alarm and timers without triggering creation', () async {
      final conv = await db.createConversation(
        title: 'Desativar relógio',
        modelId: 'qwen3-1.7b-q4km',
      );

      // 1. Specific hour alarm dismissal ("desativar alarme das 7h")
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'desativar alarme das 7h',
      );
      expect(launcher.setAlarmCalls, 0);
      expect(launcher.dismissAlarmCalls, 1);
      expect(launcher.lastDismissAlarmHour, 7);
      expect(launcher.lastDismissAlarmMinute, 0);
      expect(launcher.lastDismissAlarmAll, isFalse);

      var msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.quickReplies, ['Abrir alarmes']);

      // Tapping Quick Reply 'Abrir alarmes' triggers showAlarms()
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Abrir alarmes',
        isQuickReply: true,
      );
      expect(launcher.showAlarmsCalls, 1);

      // 2. Dismiss all alarms
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'cancelar todos os alarmes',
      );
      expect(launcher.dismissAlarmCalls, 2);
      expect(launcher.lastDismissAlarmAll, isTrue);

      // 3. Dismiss alarm without hour uses last saved alarm if available, else android.next
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'desligar o alarme',
      );
      expect(launcher.dismissAlarmCalls, 3);
      expect(launcher.lastDismissAlarmHour, isNull);
      expect(launcher.lastDismissAlarmAll, isFalse);

      // Save a last alarm and repeat "desligar o alarme"
      await db.saveLastAlarm(hour: 6, minute: 30);
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'desligar o alarme',
      );
      expect(launcher.dismissAlarmCalls, 4);
      expect(launcher.lastDismissAlarmHour, 6);
      expect(launcher.lastDismissAlarmMinute, 30);

      // 4. Dismiss timer / cronômetro
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'parar o timer',
      );
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'cancelar cronômetro',
      );
      expect(launcher.setTimerCalls, 0);
      expect(launcher.dismissTimerCalls, 2);

      msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.quickReplies, ['Abrir timers']);
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Abrir timers',
        isQuickReply: true,
      );
      expect(launcher.showTimersCalls, 1);
    });

    test('Reports honest messages for openedClockApp and unavailable outcomes', () async {
      final conv = await db.createConversation(
        title: 'Fallback OEM',
        modelId: 'qwen3-1.7b-q4km',
      );

      launcher.nextAlarmOutcome = ClockActionOutcome.openedClockApp;
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'desativar alarme das 8h',
      );
      var msgs = await db.getMessagesForConversation(conv.id);
      expect(
        msgs.last.content,
        contains('abri a lista de alarmes para você desligar'),
      );
      expect(msgs.last.quickReplies, isEmpty);

      launcher.nextTimerOutcome = ClockActionOutcome.unavailable;
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'cancelar o timer',
      );
      msgs = await db.getMessagesForConversation(conv.id);
      expect(
        msgs.last.content,
        contains('Não encontrei um app de Relógio compatível'),
      );
    });

    test('Starts, pauses, resumes, queries status and cancels in-app timer via chat', () async {
      final conv = await db.createConversation(
        title: 'Controle de timer',
        modelId: 'qwen3-1.7b-q4km',
      );

      // Start
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'timer de 5 minutos',
      );
      expect(timerService.state.status, LoriTimerStatus.running);
      var msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.quickReplies, ['Pausar timer', 'Encerrar timer']);

      // Pause via natural chat command
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'pausar o timer',
      );
      expect(timerService.state.status, LoriTimerStatus.paused);
      msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.content, contains('Timer pausado'));
      expect(msgs.last.quickReplies, ['Retomar timer', 'Encerrar timer']);

      // Query status while paused
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'quanto tempo falta no timer?',
      );
      msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.content, contains('pausado'));

      // Resume via natural chat command
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'retomar o timer',
      );
      expect(timerService.state.status, LoriTimerStatus.running);
      msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.content, contains('Timer retomado'));

      // End/finish via natural chat command
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'encerrar o timer',
      );
      expect(timerService.state.status, LoriTimerStatus.idle);
      expect(launcher.dismissTimerCalls, 0);

      // When no Lori timer is active, "finalizar cronômetro" falls back to Android Clock
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'finalizar cronômetro',
      );
      expect(launcher.dismissTimerCalls, 1);
    });

    test('Full task CRUD via natural chat with semantic status mapping and disambiguation', () async {
      final conv = await db.createConversation(
        title: 'CRUD de tarefas',
        modelId: 'qwen3-1.7b-q4km',
      );

      // 1. Create tasks
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'criar tarefa Comprar pão',
      );
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'criar tarefa Revisar relatório',
      );
      expect((await db.listTasks(onlyPending: true)).length, 2);

      // 2. Semantic completion: "concluído" -> TaskStatus.done
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Marque a tarefa comprar pão como concluído',
      );
      var pending = await db.listTasks(onlyPending: true);
      var history = await db.listTasks(onlyHistory: true);
      expect(pending.map((t) => t.title), ['Revisar relatório']);
      expect(history.map((t) => t.title), ['Comprar pão']);
      expect(history.first.status, TaskStatus.done);

      // 3. Semantic failure: "não consegui fazer" / "fracassada" -> TaskStatus.notCompleted
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'não consegui fazer a tarefa revisar relatório',
      );
      pending = await db.listTasks(onlyPending: true);
      history = await db.listTasks(onlyHistory: true);
      expect(pending, isEmpty);
      expect(
        history.firstWhere((t) => t.title == 'Revisar relatório').status,
        TaskStatus.notCompleted,
      );

      // 4. List history & done/notCompleted filters
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'tarefas feitas',
      );
      var msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.content, contains('Comprar pão'));
      expect(msgs.last.content, isNot(contains('Revisar relatório')));

      // 5. Reopen task -> TaskStatus.inProgress
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Reabrir a tarefa comprar pão',
      );
      pending = await db.listTasks(onlyPending: true);
      expect(pending.map((t) => t.title), ['Comprar pão']);
      expect(pending.first.status, TaskStatus.inProgress);

      // 6. Rename and update deadline
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Editar tarefa comprar pão para Comprar pão integral',
      );
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Alterar prazo da tarefa comprar pão integral para amanhã',
      );
      pending = await db.listTasks(onlyPending: true);
      expect(pending.first.title, 'Comprar pão integral');
      expect(pending.first.dueAt, DateTime(2026, 11, 17, 23, 59));

      // 7. Delete task
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Excluir tarefa comprar pão integral',
      );
      expect(
        (await db.listTasks()).any((t) => t.title == 'Comprar pão integral'),
        isFalse,
      );

      // 8. Disambiguation when multiple tasks match
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'criar tarefa Estudar Flutter',
      );
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'criar tarefa Estudar Dart',
      );
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'marcar tarefa estudar como concluída',
      );
      msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.quickReplies, containsAll(['Estudar Flutter', 'Estudar Dart']));

      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Estudar Dart',
        isQuickReply: true,
      );
      history = await db.listTasks(onlyHistory: true);
      expect(
        history.any((t) => t.title == 'Estudar Dart' && t.status == TaskStatus.done),
        isTrue,
      );
    });

    test('Deletes tasks reliably across natural PT-BR phrasings, list suffixes, alarm-titled tasks and ordinal disambiguation', () async {
      final conv = await db.createConversation(
        title: 'Exclusão robusta de tarefas',
        modelId: 'qwen3-1.7b-q4km',
      );

      await db.addTask('Comprar pão');
      await db.addTask('Revisar relatório');
      await db.addTask('Configurar alarme matinal');
      await db.addTask('Pagar internet');
      await db.addTask('Limpar mesa');

      // 1. Phrase with "das minhas tarefas" (previously hijacked by _tryHandleListTasks!)
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Excluir comprar pão das minhas tarefas',
      );
      expect((await db.listTasks()).any((t) => t.title == 'Comprar pão'), isFalse);

      // 2. Conversational lead ("Eu quero excluir a minha tarefa ..., por favor")
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Eu quero excluir a minha tarefa revisar relatório, por favor',
      );
      expect(
        (await db.listTasks()).any((t) => t.title == 'Revisar relatório'),
        isFalse,
      );

      // 3. Task containing "alarme" in its title (must delete task, NOT dismiss alarm)
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Exclui pra mim a tarefa configurar alarme matinal da minha lista de tarefas',
      );
      expect(launcher.dismissAlarmCalls, 0);
      expect(
        (await db.listTasks()).any((t) => t.title == 'Configurar alarme matinal'),
        isFalse,
      );

      // 4. Implicit delete without the word "tarefa" when task exists in DB
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Apaga pagar internet',
      );
      expect(
        (await db.listTasks()).any((t) => t.title == 'Pagar internet'),
        isFalse,
      );

      // 5. Generic delete without target + ordinal disambiguation ("1")
      await db.addTask('Estudar Rust');
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Excluir tarefa',
      );
      var msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.content, contains('Qual tarefa você quer excluir?'));
      expect(msgs.last.quickReplies, containsAll(['Limpar mesa', 'Estudar Rust']));

      final firstCandidateTitle = msgs.last.quickReplies.first;
      await chatService.sendMessage(
        conversationId: conv.id,
        text: '1',
      );
      expect(
        (await db.listTasks()).any((t) => t.title == firstCandidateTitle),
        isFalse,
      );
    });
  });
}
