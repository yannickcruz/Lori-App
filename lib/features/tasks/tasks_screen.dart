import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../domain/models/task_event_models.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  final TextEditingController _newTaskController = TextEditingController();
  List<TaskItem> _tasks = const [];

  @override
  void initState() {
    super.initState();
    _loadTasks();
  }

  @override
  void dispose() {
    _newTaskController.dispose();
    super.dispose();
  }

  Future<void> _loadTasks() async {
    final items = await ref.read(appDatabaseProvider).listTasks();
    if (!mounted) return;
    setState(() => _tasks = items);
  }

  Future<void> _addTask() async {
    final title = _newTaskController.text.trim();
    if (title.isEmpty) return;
    _newTaskController.clear();
    await ref.read(appDatabaseProvider).addTask(title);
    await _loadTasks();
  }

  @override
  Widget build(BuildContext context) {
    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('MINHAS TAREFAS'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(LoriTokens.screenPaddingH),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _newTaskController,
                    style: LoriTypography.messageBody,
                    onSubmitted: (_) => _addTask(),
                    decoration: InputDecoration(
                      hintText: 'Nova tarefa (ex: Comprar pão)',
                      hintStyle: LoriTypography.inputHint,
                      filled: true,
                      fillColor: LoriTokens.surfaceInputInner,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide:
                            const BorderSide(color: LoriTokens.borderAccent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                NeonOutlinedButton(
                  label: 'Criar',
                  icon: Icons.add_rounded,
                  onPressed: _addTask,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _tasks.isEmpty
                  ? const Center(
                      child: Text(
                        'Nenhuma tarefa cadastrada.',
                        style: LoriTypography.ctaSubtitle,
                      ),
                    )
                  : ListView.separated(
                      itemCount: _tasks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final task = _tasks[index];
                        return LoriCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: task.done,
                                activeColor: LoriTokens.accent,
                                checkColor: LoriTokens.bgDeep,
                                onChanged: (val) async {
                                  await ref
                                      .read(appDatabaseProvider)
                                      .toggleTask(task.id, val ?? false);
                                  await _loadTasks();
                                },
                              ),
                              Expanded(
                                child: Text(
                                  task.title,
                                  style: LoriTypography.messageBody.copyWith(
                                    decoration: task.done
                                        ? TextDecoration.lineThrough
                                        : null,
                                    color: task.done
                                        ? LoriTokens.textHint
                                        : LoriTokens.textPrimary,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: LoriTokens.danger,
                                ),
                                onPressed: () async {
                                  await ref
                                      .read(appDatabaseProvider)
                                      .deleteTask(task.id);
                                  await _loadTasks();
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
