import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lori/actions/pending_action.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:lori/domain/models/chat_models.dart';
import 'package:lori/domain/models/task_event_models.dart';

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

    test('Tasks lifecycle: description, dueAt, 3-state TaskStatus, history & full update', () async {
      final due = DateTime(2026, 12, 10, 18, 0);
      final task1 = await db.addTask(
        'Revisar relatório',
        description: 'Conferir métricas do Q4',
        dueAt: due,
      );

      expect(task1.status, TaskStatus.inProgress);
      expect(task1.done, isFalse);
      expect(task1.isInHistory, isFalse);
      expect(task1.description, 'Conferir métricas do Q4');
      expect(task1.dueAt, due);
      expect(task1.completedAt, isNull);

      final task2 = await db.addTask('Comprar café');

      expect((await db.listTasks(onlyPending: true)).length, 2);
      expect((await db.listTasks(onlyHistory: true)), isEmpty);

      // Transition task1 -> done
      final updated1 = await db.updateTaskStatus(task1.id, TaskStatus.done);
      expect(updated1, isTrue);

      var pending = await db.listTasks(onlyPending: true);
      var history = await db.listTasks(onlyHistory: true);
      expect(pending.map((t) => t.id), [task2.id]);
      expect(history.length, 1);
      expect(history.first.status, TaskStatus.done);
      expect(history.first.done, isTrue);
      expect(history.first.completedAt, isNotNull);

      // Transition task2 -> notCompleted
      await db.updateTaskStatus(task2.id, TaskStatus.notCompleted);
      pending = await db.listTasks(onlyPending: true);
      history = await db.listTasks(onlyHistory: true);
      expect(pending, isEmpty);
      expect(history.length, 2);
      expect(
        history.map((t) => t.status),
        containsAll([TaskStatus.done, TaskStatus.notCompleted]),
      );

      // Reopen task2 -> inProgress
      await db.updateTaskStatus(task2.id, TaskStatus.inProgress);
      pending = await db.listTasks(onlyPending: true);
      expect(pending.length, 1);
      expect(pending.first.id, task2.id);
      expect(pending.first.completedAt, isNull);

      // Full update clearing optional fields
      final updatedOk = await db.updateTask(
        task1.id,
        title: 'Relatório final',
        description: '',
        dueAt: null,
        status: TaskStatus.inProgress,
      );
      expect(updatedOk, isTrue);
      final fetched = await db.getTaskById(task1.id);
      expect(fetched, isNotNull);
      expect(fetched!.title, 'Relatório final');
      expect(fetched.description, isNull);
      expect(fetched.dueAt, isNull);
      expect(fetched.status, TaskStatus.inProgress);
      expect(fetched.completedAt, isNull);

      final deletedOk = await db.deleteTask(task1.id);
      expect(deletedOk, isTrue);
      expect(await db.getTaskById(task1.id), isNull);
      expect(await db.deleteTask(99999), isFalse);
    });

    test('Upgrading schema v2 -> v3 migrates legacy max_new_tokens=512 to 1024 once', () async {
      final tempDir = await Directory.systemTemp.createTemp('lori_db_mig_');
      addTearDown(() async {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final dbFile = File('${tempDir.path}/legacy_v2.sqlite');

      // Simulate a pre-slider v2 database where max_new_tokens was stored as 512.
      final seedDb = _LegacyV2Database(NativeDatabase(dbFile));
      await seedDb.customStatement('''
        CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        );
      ''');
      await seedDb.customStatement(
        "INSERT INTO app_settings (key, value) VALUES ('max_new_tokens', '512')",
      );
      await seedDb.close();

      // Reopen via AppDatabase (schemaVersion 3) -> should migrate 512 -> 1024.
      final upgraded = AppDatabase(NativeDatabase(dbFile));
      expect(await upgraded.getSetting('max_new_tokens'), '1024');

      // Explicit user choice of 512 after v3 must persist across reopens.
      await upgraded.setSetting('max_new_tokens', '512');
      await upgraded.close();

      final reopened = AppDatabase(NativeDatabase(dbFile));
      expect(await reopened.getSetting('max_new_tokens'), '512');
      await reopened.close();
    });
  });
}

class _LegacyV2Database extends EmptyDatabase {
  _LegacyV2Database(super.executor);

  @override
  int get schemaVersion => 2;
}
