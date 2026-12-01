/// Lifecycle status of a To-Do item in "Minhas Tarefas".
enum TaskStatus {
  inProgress,
  done,
  notCompleted;

  /// Human-readable label in Brazilian Portuguese.
  String get labelPt => switch (this) {
        TaskStatus.inProgress => 'Em Andamento',
        TaskStatus.done => 'Feito',
        TaskStatus.notCompleted => 'Não concluído',
      };

  /// Whether this status belongs to the History tab.
  bool get isArchived =>
      this == TaskStatus.done || this == TaskStatus.notCompleted;

  /// Parses the persisted database string, falling back to [legacyDone].
  static TaskStatus fromStorage(String? value, {bool legacyDone = false}) {
    return switch (value) {
      'in_progress' || 'inProgress' => TaskStatus.inProgress,
      'done' => TaskStatus.done,
      'not_completed' || 'notCompleted' => TaskStatus.notCompleted,
      _ => legacyDone ? TaskStatus.done : TaskStatus.inProgress,
    };
  }

  /// Canonical storage value persisted in SQLite.
  String get storageValue => switch (this) {
        TaskStatus.inProgress => 'in_progress',
        TaskStatus.done => 'done',
        TaskStatus.notCompleted => 'not_completed',
      };
}

/// Represents a personal To-Do item managed in "Minhas Tarefas".
class TaskItem {
  final int id;
  final String title;
  final String? description;
  final TaskStatus status;
  final DateTime? dueAt;
  final DateTime createdAt;
  final DateTime? completedAt;

  const TaskItem({
    required this.id,
    required this.title,
    this.description,
    this.status = TaskStatus.inProgress,
    this.dueAt,
    required this.createdAt,
    this.completedAt,
  });

  /// Convenience flag indicating whether the task was completed as [TaskStatus.done].
  bool get done => status == TaskStatus.done;

  /// Convenience flag indicating whether the task is archived in the History tab.
  bool get isInHistory => status.isArchived;

  TaskItem copyWith({
    String? title,
    String? description,
    TaskStatus? status,
    DateTime? dueAt,
    DateTime? completedAt,
    bool clearDescription = false,
    bool clearDueAt = false,
    bool clearCompletedAt = false,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      description: clearDescription ? null : (description ?? this.description),
      status: status ?? this.status,
      dueAt: clearDueAt ? null : (dueAt ?? this.dueAt),
      createdAt: createdAt,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
    );
  }
}

/// Represents a dated appointment or event stored in "Agenda e Alarmes".
class AgendaEvent {
  final int id;
  final String title;
  final DateTime startsAt;
  final DateTime? endsAt;
  final String? notes;
  final DateTime createdAt;

  const AgendaEvent({
    required this.id,
    required this.title,
    required this.startsAt,
    this.endsAt,
    this.notes,
    required this.createdAt,
  });
}
