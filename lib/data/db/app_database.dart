import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../actions/pending_action.dart';
import '../../actions/tools/lori_tools.dart';
import '../../domain/models/catalog_model.dart';
import '../../domain/models/chat_models.dart';
import '../../domain/models/task_event_models.dart';

class EmptyDatabase extends GeneratedDatabase {
  EmptyDatabase(super.executor);

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
        onCreate: (m) async {
          await _createCurrentSchema();
        },
        onUpgrade: (m, from, to) async {
          if (from < 1) {
            await _createCurrentSchema();
          }
          if (from < 2) {
            await _upgradeToV2();
          }
          if (from < 3) {
            await _upgradeToV3();
          }
        },
      );

  /// Creates the full current database schema (v2) for fresh installations.
  Future<void> _createCurrentSchema() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS conversations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        model_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        conversation_id INTEGER NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        status TEXT NOT NULL,
        quick_replies TEXT,
        pending_action TEXT,
        created_at INTEGER NOT NULL
      );
    ''');

    await customStatement('''
      CREATE INDEX IF NOT EXISTS idx_messages_conv_created
      ON messages(conversation_id, created_at);
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS installed_models (
        id TEXT PRIMARY KEY,
        path TEXT NOT NULL,
        size_bytes INTEGER NOT NULL,
        status TEXT NOT NULL,
        downloaded_bytes INTEGER NOT NULL,
        downloaded_at INTEGER NOT NULL
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS tasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        description TEXT,
        status TEXT NOT NULL DEFAULT 'in_progress',
        done INTEGER NOT NULL DEFAULT 0,
        due_at INTEGER,
        created_at INTEGER NOT NULL,
        completed_at INTEGER
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        starts_at INTEGER NOT NULL,
        ends_at INTEGER,
        notes TEXT,
        created_at INTEGER NOT NULL
      );
    ''');

    await customStatement('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');
  }

  /// Idempotent migration from schema v1 to v2 adding task description, status and completion timestamp.
  Future<void> _upgradeToV2() async {
    final cols = await customSelect('PRAGMA table_info(tasks)').get();
    final existingNames = cols.map((r) => r.read<String>('name')).toSet();

    if (!existingNames.contains('description')) {
      await customStatement('ALTER TABLE tasks ADD COLUMN description TEXT');
    }
    if (!existingNames.contains('status')) {
      await customStatement(
        "ALTER TABLE tasks ADD COLUMN status TEXT NOT NULL DEFAULT 'in_progress'",
      );
    }
    if (!existingNames.contains('completed_at')) {
      await customStatement('ALTER TABLE tasks ADD COLUMN completed_at INTEGER');
    }

    await customStatement('''
      UPDATE tasks
      SET status = CASE WHEN done != 0 THEN 'done' ELSE 'in_progress' END
    ''');
  }

  /// Migrates the legacy hidden `max_new_tokens = 512` default to `1024` once
  /// when upgrading pre-slider databases to schema v3.
  Future<void> _upgradeToV3() async {
    await customStatement('''
      UPDATE app_settings
      SET value = '1024'
      WHERE key = 'max_new_tokens' AND value = '512'
    ''');
  }
}

/// Main local Drift/SQLite database for Lori (Section 5.2).
class AppDatabase extends EmptyDatabase implements ToolDataStore {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  factory AppDatabase.inMemory() {
    return AppDatabase(NativeDatabase.memory());
  }

  static QueryExecutor _openConnection() {
    return LazyDatabase(() async {
      final dir = await getApplicationDocumentsDirectory();
      final file = File(p.join(dir.path, 'lori_db.sqlite'));
      return NativeDatabase.createInBackground(file);
    });
  }

  // ===========================================================================
  // Conversations & Messages
  // ===========================================================================

  Future<ConversationRecord> createConversation({
    required String title,
    required String modelId,
    DateTime? now,
  }) async {
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final id = await customInsert(
      'INSERT INTO conversations (title, model_id, created_at, updated_at) VALUES (?, ?, ?, ?)',
      variables: [
        Variable.withString(title),
        Variable.withString(modelId),
        Variable.withInt(ts),
        Variable.withInt(ts),
      ],
    );
    return ConversationRecord(
      id: id,
      title: title,
      modelId: modelId,
      createdAt: DateTime.fromMillisecondsSinceEpoch(ts),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(ts),
    );
  }

  Future<List<ConversationRecord>> listConversations() async {
    final rows = await customSelect(
      'SELECT * FROM conversations ORDER BY updated_at DESC, id DESC',
    ).get();
    return rows.map(_mapConversation).toList();
  }

  Future<ConversationRecord?> getLatestConversation() async {
    final rows = await customSelect(
      'SELECT * FROM conversations ORDER BY updated_at DESC, id DESC LIMIT 1',
    ).get();
    if (rows.isEmpty) return null;
    return _mapConversation(rows.first);
  }

  Future<void> updateConversationTitle(int id, String title) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    await customUpdate(
      'UPDATE conversations SET title = ?, updated_at = ? WHERE id = ?',
      variables: [
        Variable.withString(title),
        Variable.withInt(ts),
        Variable.withInt(id),
      ],
    );
  }

  Future<void> deleteConversation(int id) async {
    await customUpdate(
      'DELETE FROM conversations WHERE id = ?',
      variables: [Variable.withInt(id)],
    );
  }

  Future<void> clearConversationMessages(int conversationId) async {
    await customUpdate(
      'DELETE FROM messages WHERE conversation_id = ?',
      variables: [Variable.withInt(conversationId)],
    );
  }

  Future<ChatMessageRecord> insertMessage({
    required int conversationId,
    required MessageRole role,
    required String content,
    required MessageStatus status,
    List<String> quickReplies = const [],
    PendingAction? pendingAction,
    DateTime? createdAt,
  }) async {
    final ts = (createdAt ?? DateTime.now()).millisecondsSinceEpoch;
    final qrJson = quickReplies.isEmpty ? null : jsonEncode(quickReplies);
    final paJson = pendingAction?.toJsonString();

    final id = await customInsert(
      '''
      INSERT INTO messages (
        conversation_id, role, content, status, quick_replies, pending_action, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ''',
      variables: [
        Variable.withInt(conversationId),
        Variable.withString(role.name),
        Variable.withString(content),
        Variable.withString(status.name),
        Variable<String>(qrJson),
        Variable<String>(paJson),
        Variable.withInt(ts),
      ],
    );

    await customUpdate(
      'UPDATE conversations SET updated_at = ? WHERE id = ?',
      variables: [Variable.withInt(ts), Variable.withInt(conversationId)],
    );

    return ChatMessageRecord(
      id: id,
      conversationId: conversationId,
      role: role,
      content: content,
      status: status,
      quickReplies: quickReplies,
      pendingAction: pendingAction,
      createdAt: DateTime.fromMillisecondsSinceEpoch(ts),
    );
  }

  Future<void> updateMessage({
    required int id,
    String? content,
    MessageStatus? status,
    List<String>? quickReplies,
    PendingAction? pendingAction,
    bool clearQuickReplies = false,
    bool clearPendingAction = false,
  }) async {
    final currentRows = await customSelect(
      'SELECT * FROM messages WHERE id = ?',
      variables: [Variable.withInt(id)],
    ).get();
    if (currentRows.isEmpty) return;
    final current = _mapMessage(currentRows.first);
    final updated = current.copyWith(
      content: content,
      status: status,
      quickReplies: quickReplies,
      pendingAction: pendingAction,
      clearQuickReplies: clearQuickReplies,
      clearPendingAction: clearPendingAction,
    );

    final qrJson =
        updated.quickReplies.isEmpty ? null : jsonEncode(updated.quickReplies);
    final paJson = updated.pendingAction?.toJsonString();

    await customUpdate(
      '''
      UPDATE messages
      SET content = ?, status = ?, quick_replies = ?, pending_action = ?
      WHERE id = ?
      ''',
      variables: [
        Variable.withString(updated.content),
        Variable.withString(updated.status.name),
        Variable<String>(qrJson),
        Variable<String>(paJson),
        Variable.withInt(id),
      ],
    );
  }

  Future<List<ChatMessageRecord>> getMessagesForConversation(
    int conversationId,
  ) async {
    final rows = await customSelect(
      'SELECT * FROM messages WHERE conversation_id = ? ORDER BY created_at ASC, id ASC',
      variables: [Variable.withInt(conversationId)],
    ).get();
    return rows.map(_mapMessage).toList();
  }

  // ===========================================================================
  // Installed Models
  // ===========================================================================

  Future<void> upsertInstalledModel(InstalledModelRecord record) async {
    await customInsert(
      '''
      INSERT OR REPLACE INTO installed_models (
        id, path, size_bytes, status, downloaded_bytes, downloaded_at
      ) VALUES (?, ?, ?, ?, ?, ?)
      ''',
      variables: [
        Variable.withString(record.id),
        Variable.withString(record.path),
        Variable.withInt(record.sizeBytes),
        Variable.withString(record.status.name),
        Variable.withInt(record.downloadedBytes),
        Variable.withInt(record.downloadedAt.millisecondsSinceEpoch),
      ],
    );
  }

  Future<InstalledModelRecord?> getInstalledModel(String id) async {
    final rows = await customSelect(
      'SELECT * FROM installed_models WHERE id = ?',
      variables: [Variable.withString(id)],
    ).get();
    if (rows.isEmpty) return null;
    return _mapInstalledModel(rows.first);
  }

  Future<List<InstalledModelRecord>> listInstalledModels() async {
    final rows = await customSelect(
      'SELECT * FROM installed_models ORDER BY downloaded_at DESC',
    ).get();
    return rows.map(_mapInstalledModel).toList();
  }

  Future<void> deleteInstalledModel(String id) async {
    await customUpdate(
      'DELETE FROM installed_models WHERE id = ?',
      variables: [Variable.withString(id)],
    );
  }

  // ===========================================================================
  // Tasks & Events (ToolDataStore implementation)
  // ===========================================================================

  @override
  Future<TaskItem> addTask(
    String title, {
    String? description,
    DateTime? dueAt,
    TaskStatus status = TaskStatus.inProgress,
    DateTime? createdAt,
  }) async {
    final created = createdAt ?? DateTime.now();
    final ts = created.millisecondsSinceEpoch;
    final normalizedDescription =
        (description != null && description.trim().isNotEmpty)
            ? description.trim()
            : null;
    final completedAt = status.isArchived ? created : null;
    final doneFlag = status == TaskStatus.done ? 1 : 0;

    final id = await customInsert(
      '''
      INSERT INTO tasks (
        title, description, status, done, due_at, created_at, completed_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
      ''',
      variables: [
        Variable.withString(title),
        Variable<String>(normalizedDescription),
        Variable.withString(status.storageValue),
        Variable.withInt(doneFlag),
        Variable<int>(dueAt?.millisecondsSinceEpoch),
        Variable.withInt(ts),
        Variable<int>(completedAt?.millisecondsSinceEpoch),
      ],
    );
    return TaskItem(
      id: id,
      title: title,
      description: normalizedDescription,
      status: status,
      dueAt: dueAt,
      createdAt: DateTime.fromMillisecondsSinceEpoch(ts),
      completedAt: completedAt,
    );
  }

  @override
  Future<List<TaskItem>> listTasks({
    bool onlyPending = false,
    bool onlyHistory = false,
  }) async {
    final String sql;
    if (onlyPending) {
      sql =
          "SELECT * FROM tasks WHERE status = 'in_progress' ORDER BY created_at DESC, id DESC";
    } else if (onlyHistory) {
      sql =
          "SELECT * FROM tasks WHERE status IN ('done', 'not_completed') ORDER BY created_at DESC, id DESC";
    } else {
      sql = 'SELECT * FROM tasks ORDER BY created_at DESC, id DESC';
    }
    final rows = await customSelect(sql).get();
    return rows.map(_mapTask).toList();
  }

  @override
  Future<bool> completeTask(int id) {
    return updateTaskStatus(id, TaskStatus.done);
  }

  @override
  Future<bool> updateTaskStatus(int id, TaskStatus status) async {
    final doneFlag = status == TaskStatus.done ? 1 : 0;
    final completedAtMs =
        status.isArchived ? DateTime.now().millisecondsSinceEpoch : null;
    final updated = await customUpdate(
      'UPDATE tasks SET status = ?, done = ?, completed_at = ? WHERE id = ?',
      variables: [
        Variable.withString(status.storageValue),
        Variable.withInt(doneFlag),
        Variable<int>(completedAtMs),
        Variable.withInt(id),
      ],
    );
    return updated > 0;
  }

  /// Legacy convenience toggle mapping boolean [done] to [TaskStatus].
  Future<void> toggleTask(int id, bool done) async {
    await updateTaskStatus(
      id,
      done ? TaskStatus.done : TaskStatus.inProgress,
    );
  }

  @override
  Future<TaskItem?> getTaskById(int id) async {
    final rows = await customSelect(
      'SELECT * FROM tasks WHERE id = ?',
      variables: [Variable.withInt(id)],
    ).get();
    if (rows.isEmpty) return null;
    return _mapTask(rows.first);
  }

  /// Updates all editable fields of an existing task.
  @override
  Future<bool> updateTask(
    int id, {
    required String title,
    String? description,
    DateTime? dueAt,
    TaskStatus? status,
  }) async {
    final normalizedDescription =
        (description != null && description.trim().isNotEmpty)
            ? description.trim()
            : null;
    if (status != null) {
      final doneFlag = status == TaskStatus.done ? 1 : 0;
      final completedAtMs =
          status.isArchived ? DateTime.now().millisecondsSinceEpoch : null;
      final updated = await customUpdate(
        '''
        UPDATE tasks
        SET title = ?, description = ?, due_at = ?, status = ?, done = ?, completed_at = ?
        WHERE id = ?
        ''',
        variables: [
          Variable.withString(title),
          Variable<String>(normalizedDescription),
          Variable<int>(dueAt?.millisecondsSinceEpoch),
          Variable.withString(status.storageValue),
          Variable.withInt(doneFlag),
          Variable<int>(completedAtMs),
          Variable.withInt(id),
        ],
      );
      return updated > 0;
    } else {
      final updated = await customUpdate(
        'UPDATE tasks SET title = ?, description = ?, due_at = ? WHERE id = ?',
        variables: [
          Variable.withString(title),
          Variable<String>(normalizedDescription),
          Variable<int>(dueAt?.millisecondsSinceEpoch),
          Variable.withInt(id),
        ],
      );
      return updated > 0;
    }
  }

  @override
  Future<bool> deleteTask(int id) async {
    final deleted = await customUpdate(
      'DELETE FROM tasks WHERE id = ?',
      variables: [Variable.withInt(id)],
    );
    return deleted > 0;
  }

  @override
  Future<AgendaEvent> addEvent(
    String title,
    DateTime startsAt, {
    DateTime? endsAt,
    String? notes,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final id = await customInsert(
      'INSERT INTO events (title, starts_at, ends_at, notes, created_at) VALUES (?, ?, ?, ?, ?)',
      variables: [
        Variable.withString(title),
        Variable.withInt(startsAt.millisecondsSinceEpoch),
        Variable<int>(endsAt?.millisecondsSinceEpoch),
        Variable<String>(notes),
        Variable.withInt(ts),
      ],
    );
    return AgendaEvent(
      id: id,
      title: title,
      startsAt: startsAt,
      endsAt: endsAt,
      notes: notes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(ts),
    );
  }

  Future<List<AgendaEvent>> listEvents() async {
    final rows = await customSelect(
      'SELECT * FROM events ORDER BY starts_at ASC, id ASC',
    ).get();
    return rows.map(_mapEvent).toList();
  }

  Future<void> deleteEvent(int id) async {
    await customUpdate(
      'DELETE FROM events WHERE id = ?',
      variables: [Variable.withInt(id)],
    );
  }

  @override
  Future<void> saveLastAlarm({
    required int hour,
    required int minute,
    String? label,
  }) async {
    await setSetting(
      'last_lori_alarm',
      jsonEncode({
        'hour': hour,
        'minute': minute,
        'label': ?label,
      }),
    );
  }

  @override
  Future<Map<String, dynamic>?> getLastAlarm() async {
    final raw = await getSetting('last_lori_alarm');
    if (raw == null || raw.isEmpty) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  // ===========================================================================
  // Settings & Seed
  // ===========================================================================

  Future<void> setSetting(String key, String value) async {
    await customInsert(
      'INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)',
      variables: [
        Variable.withString(key),
        Variable.withString(value),
      ],
    );
  }

  Future<String?> getSetting(String key) async {
    final rows = await customSelect(
      'SELECT value FROM app_settings WHERE key = ?',
      variables: [Variable.withString(key)],
    ).get();
    if (rows.isEmpty) return null;
    return rows.first.read<String>('value');
  }

  Future<Map<String, String>> getAllSettings() async {
    final rows = await customSelect('SELECT * FROM app_settings').get();
    return {
      for (final row in rows)
        row.read<String>('key'): row.read<String>('value'),
    };
  }

  Future<void> clearAllUserData() async {
    await customUpdate('DELETE FROM conversations');
    await customUpdate('DELETE FROM tasks');
    await customUpdate('DELETE FROM events');
    await customUpdate('DELETE FROM app_settings');
  }

  /// Returns the latest conversation or creates a clean empty one if none exists yet.
  Future<ConversationRecord> ensureInitialConversation({
    String defaultModelId = 'qwen3-1.7b-q4km',
  }) async {
    final existing = await getLatestConversation();
    if (existing != null) return existing;

    return createConversation(
      title: 'Nova conversa',
      modelId: defaultModelId,
    );
  }

  // ===========================================================================
  // Row Mappers
  // ===========================================================================

  ConversationRecord _mapConversation(QueryRow row) {
    return ConversationRecord(
      id: row.read<int>('id'),
      title: row.read<String>('title'),
      modelId: row.read<String>('model_id'),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('created_at')),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('updated_at')),
    );
  }

  ChatMessageRecord _mapMessage(QueryRow row) {
    final roleStr = row.read<String>('role');
    final statusStr = row.read<String>('status');
    final qrStr = row.readNullable<String>('quick_replies');
    final paStr = row.readNullable<String>('pending_action');

    List<String> quickReplies = const [];
    if (qrStr != null && qrStr.isNotEmpty) {
      try {
        quickReplies = (jsonDecode(qrStr) as List<dynamic>)
            .map((e) => e.toString())
            .toList();
      } catch (_) {}
    }

    return ChatMessageRecord(
      id: row.read<int>('id'),
      conversationId: row.read<int>('conversation_id'),
      role: MessageRole.values.firstWhere(
        (e) => e.name == roleStr,
        orElse: () => MessageRole.assistant,
      ),
      content: row.read<String>('content'),
      status: MessageStatus.values.firstWhere(
        (e) => e.name == statusStr,
        orElse: () => MessageStatus.done,
      ),
      quickReplies: quickReplies,
      pendingAction: PendingAction.tryParse(paStr),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('created_at')),
    );
  }

  InstalledModelRecord _mapInstalledModel(QueryRow row) {
    final statusStr = row.read<String>('status');
    return InstalledModelRecord(
      id: row.read<String>('id'),
      path: row.read<String>('path'),
      sizeBytes: row.read<int>('size_bytes'),
      status: InstalledModelStatus.values.firstWhere(
        (e) => e.name == statusStr,
        orElse: () => InstalledModelStatus.ready,
      ),
      downloadedBytes: row.read<int>('downloaded_bytes'),
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(
        row.read<int>('downloaded_at'),
      ),
    );
  }

  TaskItem _mapTask(QueryRow row) {
    final dueMs = row.readNullable<int>('due_at');
    final completedMs = row.readNullable<int>('completed_at');
    final legacyDone = row.read<int>('done') != 0;
    final statusStr = row.readNullable<String>('status');
    return TaskItem(
      id: row.read<int>('id'),
      title: row.read<String>('title'),
      description: row.readNullable<String>('description'),
      status: TaskStatus.fromStorage(statusStr, legacyDone: legacyDone),
      dueAt: dueMs != null ? DateTime.fromMillisecondsSinceEpoch(dueMs) : null,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('created_at')),
      completedAt: completedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(completedMs)
          : null,
    );
  }

  AgendaEvent _mapEvent(QueryRow row) {
    final endMs = row.readNullable<int>('ends_at');
    return AgendaEvent(
      id: row.read<int>('id'),
      title: row.read<String>('title'),
      startsAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('starts_at')),
      endsAt: endMs != null ? DateTime.fromMillisecondsSinceEpoch(endMs) : null,
      notes: row.readNullable<String>('notes'),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.read<int>('created_at')),
    );
  }
}
