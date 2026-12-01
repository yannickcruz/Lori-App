import 'package:flutter_test/flutter_test.dart';
import 'package:lori/actions/pending_action.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:lori/domain/models/chat_models.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.inMemory();
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 3 Drift Persistence Tests', () {
    test('Conversations and messages CRUD + FK cascade delete', () async {
      final conv = await db.createConversation(
        title: 'Conversa de Teste',
        modelId: 'qwen3-1.7b-q4km',
      );

      await db.insertMessage(
        conversationId: conv.id,
        role: MessageRole.user,
        content: 'Olá Lori',
        status: MessageStatus.sent,
      );

      await db.insertMessage(
        conversationId: conv.id,
        role: MessageRole.assistant,
        content: 'Oi! Posso ajudar?',
        status: MessageStatus.done,
        quickReplies: const ['✓ Sim', '✕ Não'],
        pendingAction: const PendingAction(
          tool: 'set_alarm',
          step: 'confirm_sound',
          args: {'hour': 7, 'minute': 0},
        ),
      );

      final msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs.length, 2);
      expect(msgs.last.quickReplies, ['✓ Sim', '✕ Não']);
      expect(msgs.last.pendingAction?.tool, 'set_alarm');

      // Delete conversation and verify cascade on messages
      await db.deleteConversation(conv.id);
      final afterDelete = await db.getMessagesForConversation(conv.id);
      expect(afterDelete, isEmpty);
    });

    test('Tasks, events, installed_models and app_settings CRUD', () async {
      final task = await db.addTask('Comprar café');
      expect(task.done, isFalse);

      await db.completeTask(task.id);
      final pending = await db.listTasks(onlyPending: true);
      expect(pending, isEmpty);

      final event = await db.addEvent(
        'Dentista',
        DateTime(2026, 11, 17, 14, 0),
        notes: 'Levar exames',
      );
      final events = await db.listEvents();
      expect(events.length, 1);
      expect(events.first.id, event.id);

      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: 'qwen3-1.7b-q4km',
          path: '/data/models/Qwen3.gguf',
          sizeBytes: 1000,
          status: InstalledModelStatus.ready,
          downloadedBytes: 1000,
          downloadedAt: DateTime(2026, 11, 16),
        ),
      );
      final installed = await db.getInstalledModel('qwen3-1.7b-q4km');
      expect(installed?.status, InstalledModelStatus.ready);

      await db.setSetting('temperature', '0.6');
      expect(await db.getSetting('temperature'), '0.6');
    });

    test('ensureInitialConversation creates an empty clean conversation without seed messages', () async {
      final conv = await db.ensureInitialConversation();
      expect(conv.title, 'Nova conversa');
      final msgs = await db.getMessagesForConversation(conv.id);
      expect(msgs, isEmpty);

      final sameConv = await db.ensureInitialConversation();
      expect(sameConv.id, conv.id);
    });
  });
}
