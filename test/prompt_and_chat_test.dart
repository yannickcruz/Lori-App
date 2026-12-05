import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lori/actions/action_router.dart';
import 'package:lori/actions/pt_br_time_parser.dart';
import 'package:lori/actions/tools/lori_tools.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/domain/chat_service.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:lori/domain/models/chat_models.dart';
import 'package:lori/domain/models/task_event_models.dart';
import 'package:lori/domain/persona/persona_provider.dart';
import 'package:lori/domain/prompt_builder.dart';
import 'package:lori/domain/timer_service.dart';
import 'package:lori/engine/compute_config.dart';
import 'package:lori/engine/fake_engine.dart';

class _NoOpIntentLauncher implements SystemIntentLauncher {
  int dismissAlarmCalls = 0;
  int? lastDismissHour;
  int? lastDismissMinute;
  int dismissTimerCalls = 0;

  @override
  Future<void> insertCalendarEvent({
    required String title,
    required DateTime start,
    DateTime? end,
    String? notes,
  }) async {}

  @override
  Future<void> setAlarm({
    required int hour,
    required int minute,
    String? label,
    bool skipUi = true,
    List<int>? days,
  }) async {}

  @override
  Future<ClockActionOutcome> dismissAlarm({
    int? hour,
    int? minute,
    String? label,
    bool all = false,
  }) async {
    dismissAlarmCalls++;
    lastDismissHour = hour;
    lastDismissMinute = minute;
    return ClockActionOutcome.dismissed;
  }

  @override
  Future<void> setTimer({
    required int seconds,
    String? label,
    bool skipUi = false,
  }) async {}

  @override
  Future<ClockActionOutcome> dismissTimer() async {
    dismissTimerCalls++;
    return ClockActionOutcome.dismissed;
  }

  @override
  Future<bool> showAlarms() async => true;

  @override
  Future<bool> showTimers() async => true;
}

void main() {
  group('Phase 7 Persona & PromptBuilder Tests', () {
    test('PromptBuilder always keeps system prompt at index 0 even when history overflows budget', () {
      const builder = PromptBuilder();
      final longHistory = List.generate(30, (i) {
        return ChatMessageRecord(
          id: i + 1,
          conversationId: 1,
          role: i.isEven ? MessageRole.user : MessageRole.assistant,
          content: 'Mensagem longa número $i ' * 20,
          status: MessageStatus.done,
          createdAt: DateTime(2026, 11, 16, 10, i),
        );
      });

      final turns = builder.buildTurns(
        history: longHistory,
        newUserMessage: 'Nova pergunta final',
        maxContextTokens: 600,
        reservedGenerationTokens: 200,
      );

      expect(turns.first.role, MessageRole.system);
      expect(turns.first.content, contains('Você é a Lori'));
      expect(turns.last.role, MessageRole.user);
      expect(turns.last.content, 'Nova pergunta final');
      expect(turns.length, lessThan(longHistory.length));
    });

    test('Regression test: "Quem é você?" cites "Lori"', () async {
      final engine = FakeEngine(tokenDelay: Duration.zero);
      const builder = PromptBuilder(personaProvider: PersonaProvider());

      final turns = builder.buildTurns(
        history: const [],
        newUserMessage: 'Quem é você?',
      );

      final response = await engine
          .generate(turns, const GenerationParams())
          .join();

      expect(response, contains('Lori'));
    });

    test('ChatService returns actionable error when no GGUF model is installed on disk', () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final engine = FakeEngine(tokenDelay: Duration.zero);
      final chatService = ChatService(
        db: db,
        engine: engine,
        actionRouter: ActionRouter(
          timeParser: const PtBrTimeParser(),
          intentLauncher: _NoOpIntentLauncher(),
          dataStore: db,
        ),
      );

      final conv = await db.createConversation(
        title: 'Teste sem modelo',
        modelId: 'qwen3-1.7b-q4km',
      );

      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Escreva um hello world em C',
      );

      final msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.length, 2);
      expect(msgs.last.status, MessageStatus.error);
      expect(msgs.last.content, contains('Nenhum modelo local instalado'));
      expect(engine.isLoaded, isFalse);
    });

    test('ChatService automatically loads installed GGUF model and streams response', () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final tempDir = await Directory.systemTemp.createTemp('lori_chat_svc');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final modelFile = File('${tempDir.path}/Qwen3-0.6B-Q4_K_M.gguf');
      await modelFile.writeAsBytes([1, 2, 3, 4]);

      await db.setSetting('active_model_id', 'qwen3-0.6b-q4km');
      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: 'qwen3-0.6b-q4km',
          path: modelFile.path,
          sizeBytes: 4,
          status: InstalledModelStatus.ready,
          downloadedBytes: 4,
          downloadedAt: DateTime(2026, 11, 25),
        ),
      );

      final engine = FakeEngine(
        tokenDelay: Duration.zero,
        customResponder: (_) => '```c\n#include <stdio.h>\n```',
      );
      final chatService = ChatService(
        db: db,
        engine: engine,
        actionRouter: ActionRouter(
          timeParser: const PtBrTimeParser(),
          intentLauncher: _NoOpIntentLauncher(),
          dataStore: db,
        ),
      );

      final conv = await db.createConversation(
        title: 'Teste com modelo',
        modelId: 'qwen3-0.6b-q4km',
      );

      final observedStatuses = <ChatStatus>[];
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Escreva um hello world em C',
        onUpdate: (_, status) => observedStatuses.add(status),
      );

      expect(observedStatuses, contains(ChatStatus.loadingModel));
      expect(observedStatuses, contains(ChatStatus.generating));
      expect(engine.isLoaded, isTrue);
      expect(engine.loadedModelPath, modelFile.path);

      final msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.status, MessageStatus.done);
      expect(msgs.last.content, contains('#include <stdio.h>'));
    });

    test('ChatService executes <tool> add_event and add_task fallbacks emitted by LLM', () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final tempDir = await Directory.systemTemp.createTemp('lori_tool_fb');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final modelFile = File('${tempDir.path}/Qwen3-0.6B-Q4_K_M.gguf');
      await modelFile.writeAsBytes([1, 2, 3, 4]);

      await db.setSetting('active_model_id', 'qwen3-0.6b-q4km');
      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: 'qwen3-0.6b-q4km',
          path: modelFile.path,
          sizeBytes: 4,
          status: InstalledModelStatus.ready,
          downloadedBytes: 4,
          downloadedAt: DateTime(2026, 11, 25),
        ),
      );

      var replyNext =
          '<tool>{"name":"add_event","args":{"title":"Consulta","starts_at":"2026-11-18T15:00:00"}}</tool>';
      final engine = FakeEngine(
        tokenDelay: Duration.zero,
        customResponder: (_) => replyNext,
      );
      final launcher = _NoOpIntentLauncher();
      final chatService = ChatService(
        db: db,
        engine: engine,
        actionRouter: ActionRouter(
          timeParser: const PtBrTimeParser(),
          intentLauncher: launcher,
          dataStore: db,
        ),
      );

      final conv = await db.createConversation(
        title: 'Tool fallback',
        modelId: 'qwen3-0.6b-q4km',
      );

      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Preciso ir ao médico dia 18 às 15h',
      );
      final events = await db.listEvents();
      expect(events.length, 1);
      expect(events.first.title, 'Consulta');
      expect(events.first.startsAt, DateTime(2026, 11, 18, 15, 0));

      replyNext =
          '<tool>{"name":"add_task","args":{"title":"Estudar Dart","description":"Capítulo 4","due_at":"amanhã"}}</tool>';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Quero estudar Dart depois',
      );
      final tasks = await db.listTasks(onlyPending: true);
      expect(tasks.length, 1);
      expect(tasks.first.title, 'Estudar Dart');
      expect(tasks.first.description, 'Capítulo 4');
      expect(tasks.first.status, TaskStatus.inProgress);
      expect(tasks.first.dueAt, isNotNull);

      replyNext =
          '<tool>{"name":"dismiss_alarm","args":{"hour":7,"minute":0}}</tool>';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Não quero mais acordar às sete da manhã',
      );
      expect(launcher.dismissAlarmCalls, 1);
      expect(launcher.lastDismissHour, 7);
      expect(launcher.lastDismissMinute, 0);

      replyNext = '<tool>{"name":"dismiss_timer","args":{}}</tool>';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Pode parar aquilo que está marcando o tempo agora?',
      );
      expect(launcher.dismissTimerCalls, 1);

      // Also verify pause_timer, resume_timer and dismiss_timer on an active LoriTimerService
      final timerService = LoriTimerService();
      addTearDown(timerService.dispose);
      timerService.start(const Duration(minutes: 3));

      final timerChatService = ChatService(
        db: db,
        engine: engine,
        actionRouter: ActionRouter(
          timeParser: const PtBrTimeParser(),
          intentLauncher: launcher,
          dataStore: db,
          timerService: timerService,
        ),
      );

      replyNext = '<tool>{"name":"pause_timer","args":{}}</tool>';
      await timerChatService.sendMessage(
        conversationId: conv.id,
        text: 'Segura isso um instante',
      );
      expect(timerService.state.status, LoriTimerStatus.paused);

      replyNext = '<tool>{"name":"resume_timer","args":{}}</tool>';
      await timerChatService.sendMessage(
        conversationId: conv.id,
        text: 'Pode seguir daí',
      );
      expect(timerService.state.status, LoriTimerStatus.running);

      replyNext = '<tool>{"name":"dismiss_timer","args":{}}</tool>';
      await timerChatService.sendMessage(
        conversationId: conv.id,
        text: 'Chega, pode desligar aquilo',
      );
      expect(timerService.state.status, LoriTimerStatus.idle);
    });

    test('ChatService injects existing tasks into LLM prompt and executes CRUD <tool> calls', () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final tempDir = await Directory.systemTemp.createTemp('lori_task_crud_llm');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final modelFile = File('${tempDir.path}/Qwen3-0.6B-Q4_K_M.gguf');
      await modelFile.writeAsBytes([1, 2, 3, 4]);

      await db.setSetting('active_model_id', 'qwen3-0.6b-q4km');
      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: 'qwen3-0.6b-q4km',
          path: modelFile.path,
          sizeBytes: 4,
          status: InstalledModelStatus.ready,
          downloadedBytes: 4,
          downloadedAt: DateTime(2026, 11, 25),
        ),
      );

      await db.addTask('Comprar pão');

      List<ChatTurn>? capturedTurns;
      var replyNext =
          '<tool>{"name":"update_task_status","args":{"query":"Comprar pão","status":"concluído"}}</tool>';
      final engine = FakeEngine(
        tokenDelay: Duration.zero,
        customResponder: (turns) {
          capturedTurns = turns;
          return replyNext;
        },
      );
      final chatService = ChatService(
        db: db,
        engine: engine,
        actionRouter: ActionRouter(
          timeParser: const PtBrTimeParser(),
          intentLauncher: _NoOpIntentLauncher(),
          dataStore: db,
        ),
      );

      final conv = await db.createConversation(
        title: 'Task CRUD LLM',
        modelId: 'qwen3-0.6b-q4km',
      );

      // Semantic status translation from LLM <tool> + system prompt context injection
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Já resolvi aquilo da padaria',
      );
      expect(capturedTurns, isNotNull);
      expect(capturedTurns!.first.content, contains('Comprar pão'));

      var allTasks = await db.listTasks();
      expect(allTasks.single.status, TaskStatus.done);

      // Edit title & description via LLM <tool>
      replyNext =
          '<tool>{"name":"update_task","args":{"query":"Comprar pão","new_title":"Comprar pão francês","description":"Padaria da esquina"}}</tool>';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Mude os detalhes daquele item da padaria',
      );
      allTasks = await db.listTasks();
      expect(allTasks.single.title, 'Comprar pão francês');
      expect(allTasks.single.description, 'Padaria da esquina');

      // Delete via LLM <tool>
      replyNext =
          '<tool>{"name":"delete_task","args":{"query":"Comprar pão francês"}}</tool>';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Tira aquele item da lista agora',
      );
      expect(await db.listTasks(), isEmpty);

      // Delete via <tool_call> with "arguments" and string id
      final t2 = await db.addTask('Enviar proposta');
      replyNext =
          '<tool_call>{"name":"delete_task","arguments":{"id":"${t2.id}"}}</tool_call>';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Remove o item da proposta',
      );
      expect(await db.listTasks(), isEmpty);

      // Anti-hallucination guard: LLM claims deletion in plain text without <tool>
      await db.addTask('Comprar leite');
      replyNext = 'Pronto! A tarefa Comprar leite foi excluída com sucesso.';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Lori, dê fim naquela anotação do leite',
      );
      expect(await db.listTasks(), isEmpty);

      // Anti-hallucination guard when task doesn't exist: never claim fake deletion
      replyNext = 'Pronto! Excluí a tarefa Inexistente.';
      await chatService.sendMessage(
        conversationId: conv.id,
        text: 'Dê fim naquela anotação fantasma agora',
      );
      final msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.last.content, contains('Nenhuma tarefa foi removida'));
    });

    test('ChatService clears Vulkan sentinel, recovers to CPU on stale sentinel, and reloads on backend switch', () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      final tempDir = await Directory.systemTemp.createTemp('lori_chat_vk_');
      addTearDown(() async {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final modelFile = File('${tempDir.path}/qwen3-0.6b.gguf')
        ..writeAsBytesSync([1, 2, 3]);

      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: 'qwen3-1.7b-q4km',
          path: modelFile.path,
          sizeBytes: 3,
          status: InstalledModelStatus.ready,
          downloadedBytes: 3,
          downloadedAt: DateTime.now(),
        ),
      );
      await db.setSetting(ComputeSettingsKeys.backendMode, 'vulkan');
      await db.setSetting(ComputeSettingsKeys.gpuLayers, '16');
      await db.setSetting(
        ComputeSettingsKeys.vulkanLoadSentinel,
        'stale-crash-sentinel',
      );

      final engine = FakeEngine(
        tokenDelay: Duration.zero,
        fakeProbeResult: const ComputeProbeResult(
          vulkanAvailable: true,
          devices: [
            GpuDeviceSnapshot(
              name: 'Vulkan0',
              description: 'Adreno (TM) 740',
              backendName: 'vulkan',
              isSoftwareRenderer: false,
            ),
          ],
        ),
      );
      final chatService = ChatService(
        db: db,
        engine: engine,
        actionRouter: ActionRouter(
          timeParser: PtBrTimeParser(),
          intentLauncher: _NoOpIntentLauncher(),
          dataStore: db,
          timerService: LoriTimerService(),
        ),
      );

      // 1. Stale sentinel forces recovery to CPU and clears sentinel
      expect(await chatService.ensureActiveModelLoaded(), isNull);
      expect(engine.lastLoadResult?.effectiveBackend, 'CPU');
      expect(
        await db.getSetting(ComputeSettingsKeys.backendMode),
        'cpu',
      );
      expect(
        await db.getSetting(ComputeSettingsKeys.vulkanLoadSentinel),
        '',
      );
      expect(
        await db.getSetting(ComputeSettingsKeys.vulkanBlockedReason),
        isNotEmpty,
      );

      // 2. Reactivating Vulkan reloads engine cleanly with hybrid layers and clears sentinel
      await db.setSetting(ComputeSettingsKeys.vulkanBlockedReason, '');
      await db.setSetting(ComputeSettingsKeys.backendMode, 'vulkan');
      await db.setSetting(ComputeSettingsKeys.gpuLayers, '16');

      expect(await chatService.ensureActiveModelLoaded(), isNull);
      expect(engine.lastLoadResult?.isVulkanActive, isTrue);
      expect(engine.lastLoadResult?.resolvedGpuLayers, 16);
      expect(
        await db.getSetting(ComputeSettingsKeys.vulkanLoadSentinel),
        '',
      );
    });
  });
}
