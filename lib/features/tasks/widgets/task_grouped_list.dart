import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_typography.dart';
import '../../../domain/models/task_event_models.dart';
import 'task_card.dart';

/// Supported sorting and grouping filters on "Minhas Tarefas".
enum TaskSortFilter {
  createdDate,
  dueDate,
  alphabetical;

  /// Human-readable label in Brazilian Portuguese.
  String get labelPt => switch (this) {
        TaskSortFilter.createdDate => 'Data de criação',
        TaskSortFilter.dueDate => 'Prazo de conclusão',
        TaskSortFilter.alphabetical => 'Ordem alfabética',
      };
}

/// Renders a list of [TaskItem]s according to [sortFilter].
///
/// When [sortFilter] is [TaskSortFilter.createdDate] (the default), tasks are
/// grouped by their local creation day with an explicit date header and a
/// generous vertical gap between day groups.
class TaskGroupedList extends StatelessWidget {
  final List<TaskItem> tasks;
  final TaskSortFilter sortFilter;
  final String emptyMessage;
  final void Function(TaskItem task, TaskStatus newStatus) onStatusChanged;
  final ValueChanged<TaskItem> onEdit;
  final ValueChanged<TaskItem> onDelete;

  const TaskGroupedList({
    super.key,
    required this.tasks,
    required this.sortFilter,
    required this.emptyMessage,
    required this.onStatusChanged,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    if (tasks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyMessage,
            style: LoriTypography.ctaSubtitle,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (sortFilter == TaskSortFilter.createdDate) {
      return _buildGroupedByCreatedDate();
    }

    final sorted = [...tasks];
    if (sortFilter == TaskSortFilter.dueDate) {
      sorted.sort((a, b) {
        if (a.dueAt == null && b.dueAt == null) {
          return b.createdAt.compareTo(a.createdAt);
        }
        if (a.dueAt == null) return 1;
        if (b.dueAt == null) return -1;
        return a.dueAt!.compareTo(b.dueAt!);
      });
    } else {
      sorted.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        LoriTokens.screenPaddingH,
        8,
        LoriTokens.screenPaddingH,
        24,
      ),
      itemCount: sorted.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final task = sorted[index];
        return TaskCard(
          task: task,
          onStatusChanged: (st) => onStatusChanged(task, st),
          onEdit: () => onEdit(task),
          onDelete: () => onDelete(task),
        );
      },
    );
  }

  Widget _buildGroupedByCreatedDate() {
    final Map<DateTime, List<TaskItem>> grouped = {};
    for (final task in tasks) {
      final dayKey = DateTime(
        task.createdAt.year,
        task.createdAt.month,
        task.createdAt.day,
      );
      grouped.putIfAbsent(dayKey, () => []).add(task);
    }

    final sortedDays = grouped.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    for (final day in sortedDays) {
      grouped[day]!.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        LoriTokens.screenPaddingH,
        8,
        LoriTokens.screenPaddingH,
        24,
      ),
      itemCount: sortedDays.length,
      itemBuilder: (context, groupIndex) {
        final day = sortedDays[groupIndex];
        final dayTasks = grouped[day]!;
        final isLastGroup = groupIndex == sortedDays.length - 1;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CreatedDateHeader(day: day, count: dayTasks.length),
            const SizedBox(height: 8),
            for (int i = 0; i < dayTasks.length; i++) ...[
              TaskCard(
                task: dayTasks[i],
                onStatusChanged: (st) => onStatusChanged(dayTasks[i], st),
                onEdit: () => onEdit(dayTasks[i]),
                onDelete: () => onDelete(dayTasks[i]),
              ),
              if (i < dayTasks.length - 1) const SizedBox(height: 10),
            ],
            if (!isLastGroup) const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

class _CreatedDateHeader extends StatelessWidget {
  final DateTime day;
  final int count;

  const _CreatedDateHeader({required this.day, required this.count});

  String _formatDayLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final datePart = DateFormat('dd/MM/yyyy').format(day);

    if (day == today) {
      return 'Criadas hoje • $datePart';
    }
    if (day == yesterday) {
      return 'Criadas ontem • $datePart';
    }
    String weekday;
    try {
      weekday = DateFormat('EEEE', 'pt_BR').format(day);
      weekday = weekday[0].toUpperCase() + weekday.substring(1);
    } catch (_) {
      weekday = DateFormat('EEEE').format(day);
    }
    return 'Criadas em $datePart • $weekday';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.calendar_today_rounded,
          size: 14,
          color: LoriTokens.accent,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            _formatDayLabel(day),
            overflow: TextOverflow.ellipsis,
            style: LoriTypography.ctaSubtitle.copyWith(
              color: LoriTokens.accentSoft,
              fontWeight: FontWeight.w600,
              fontSize: 12.5,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 1,
            color: LoriTokens.borderSubtle,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$count',
          style: LoriTypography.messageTime.copyWith(
            color: LoriTokens.accent,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
