import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_typography.dart';
import '../../../domain/models/task_event_models.dart';
import '../../shared_widgets/lori_card.dart';

/// Displays a single To-Do [TaskItem] with status controls, optional description,
/// optional deadline indicator, and edit/delete actions.
class TaskCard extends StatelessWidget {
  final TaskItem task;
  final ValueChanged<TaskStatus> onStatusChanged;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const TaskCard({
    super.key,
    required this.task,
    required this.onStatusChanged,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isOverdue = task.status == TaskStatus.inProgress &&
        task.dueAt != null &&
        task.dueAt!.isBefore(now);

    final (Color badgeColor, IconData badgeIcon) = switch (task.status) {
      TaskStatus.inProgress => (LoriTokens.accent, Icons.timelapse_rounded),
      TaskStatus.done => (LoriTokens.success, Icons.check_circle_outline_rounded),
      TaskStatus.notCompleted => (LoriTokens.danger, Icons.cancel_outlined),
    };

    return LoriCard(
      onTap: onEdit,
      padding: const EdgeInsets.all(14),
      borderColor: task.status == TaskStatus.inProgress
          ? LoriTokens.borderSubtle
          : badgeColor.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      style: LoriTypography.modelName.copyWith(
                        fontSize: 16,
                        decoration: task.status == TaskStatus.done
                            ? TextDecoration.lineThrough
                            : null,
                        color: task.status == TaskStatus.inProgress
                            ? LoriTokens.textPrimary
                            : LoriTokens.textPrimary.withValues(alpha: 0.82),
                      ),
                    ),
                    if (task.description != null &&
                        task.description!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        task.description!,
                        style: LoriTypography.ctaSubtitle.copyWith(
                          color: LoriTokens.accentSoft,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusBadge(
                label: task.status.labelPt,
                color: badgeColor,
                icon: badgeIcon,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (task.dueAt != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.flag_outlined,
                      size: 14,
                      color: isOverdue
                          ? LoriTokens.danger
                          : LoriTokens.accentSoft,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Prazo: ${_formatDue(task.dueAt!)}',
                      style: LoriTypography.messageTime.copyWith(
                        color: isOverdue
                            ? LoriTokens.danger
                            : LoriTokens.accentSoft,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              if (task.completedAt != null && task.isInHistory)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      size: 14,
                      color: LoriTokens.textHint,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Finalizada: ${DateFormat('dd/MM/yyyy HH:mm').format(task.completedAt!)}',
                      style: LoriTypography.messageTime.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(color: LoriTokens.borderSubtle, height: 1),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (task.status == TaskStatus.inProgress) ...[
                      _ActionChipButton(
                        label: 'Feito',
                        icon: Icons.check_circle_outline_rounded,
                        color: LoriTokens.success,
                        onTap: () => onStatusChanged(TaskStatus.done),
                      ),
                      _ActionChipButton(
                        label: 'Não concluído',
                        icon: Icons.cancel_outlined,
                        color: LoriTokens.danger,
                        onTap: () => onStatusChanged(TaskStatus.notCompleted),
                      ),
                    ] else
                      _ActionChipButton(
                        label: 'Reabrir',
                        icon: Icons.replay_rounded,
                        color: LoriTokens.accent,
                        onTap: () => onStatusChanged(TaskStatus.inProgress),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Editar',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.edit_outlined,
                  size: 19,
                  color: LoriTokens.accentSoft,
                ),
                onPressed: onEdit,
              ),
              IconButton(
                tooltip: 'Excluir',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: LoriTokens.danger,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatDue(DateTime due) {
    if (due.hour == 23 && due.minute == 59) {
      return DateFormat('dd/MM/yyyy').format(due);
    }
    return DateFormat('dd/MM/yyyy • HH:mm').format(due);
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const _StatusBadge({
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: LoriTypography.messageTime.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ActionChipButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: LoriTypography.messageTime.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
