class TaskItem {
  final int id;
  final String title;
  final bool done;
  final DateTime? dueAt;
  final DateTime createdAt;

  const TaskItem({
    required this.id,
    required this.title,
    required this.done,
    this.dueAt,
    required this.createdAt,
  });

  TaskItem copyWith({
    String? title,
    bool? done,
    DateTime? dueAt,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      done: done ?? this.done,
      dueAt: dueAt ?? this.dueAt,
      createdAt: createdAt,
    );
  }
}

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
