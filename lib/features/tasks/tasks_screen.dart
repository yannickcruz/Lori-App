import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../domain/models/task_event_models.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';
import 'widgets/task_form_sheet.dart';
import 'widgets/task_grouped_list.dart';

/// Filter options within the History tab of "Minhas Tarefas".
enum _HistoryOutcomeFilter {
  all('Todas'),
  done('Feitas'),
  notCompleted('Não concluídas');

  final String labelPt;
  const _HistoryOutcomeFilter(this.labelPt);
}

/// Personal To-Do List screen separated from appointments ("Agenda e Alarmes").
///
/// Supports active tasks ([TaskStatus.inProgress]) and an archived History tab
/// ([TaskStatus.done] and [TaskStatus.notCompleted]), grouped by creation date
/// by default.
class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  List<TaskItem> _pendingTasks = const [];
  List<TaskItem> _historyTasks = const [];
  TaskSortFilter _sortFilter = TaskSortFilter.createdDate;
  _HistoryOutcomeFilter _historyFilter = _HistoryOutcomeFilter.all;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadTasks();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadTasks() async {
    final db = ref.read(appDatabaseProvider);
    final pending = await db.listTasks(onlyPending: true);
    final history = await db.listTasks(onlyHistory: true);
    if (!mounted) return;
    setState(() {
      _pendingTasks = pending;
      _historyTasks = history;
    });
  }

  Future<void> _openCreateTaskSheet() async {
    final result = await TaskFormSheet.show(context);
    if (result == null) return;
    await ref.read(appDatabaseProvider).addTask(
          result.title,
          description: result.description,
          dueAt: result.dueAt,
          status: result.status,
        );
    await _loadTasks();
  }

  Future<void> _openEditTaskSheet(TaskItem task) async {
    final result = await TaskFormSheet.show(context, initialTask: task);
    if (result == null) return;
    await ref.read(appDatabaseProvider).updateTask(
          task.id,
          title: result.title,
          description: result.description,
          dueAt: result.dueAt,
          status: result.status,
        );
    await _loadTasks();
  }

  Future<void> _changeTaskStatus(TaskItem task, TaskStatus newStatus) async {
    final db = ref.read(appDatabaseProvider);
    final previousStatus = task.status;
    await db.updateTaskStatus(task.id, newStatus);
    await _loadTasks();
    if (!mounted) return;

    final message = newStatus.isArchived
        ? 'Tarefa movida para o Histórico como ${newStatus.labelPt}.'
        : 'Tarefa reaberta em Em Andamento.';

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          persist: false,
          content: Text(message),
          action: SnackBarAction(
            label: 'Desfazer',
            textColor: LoriTokens.accent,
            onPressed: () async {
              await db.updateTaskStatus(task.id, previousStatus);
              await _loadTasks();
            },
          ),
        ),
      );
  }

  Future<void> _deleteTask(TaskItem task) async {
    await ref.read(appDatabaseProvider).deleteTask(task.id);
    await _loadTasks();
  }

  List<TaskItem> get _filteredHistoryTasks {
    return switch (_historyFilter) {
      _HistoryOutcomeFilter.all => _historyTasks,
      _HistoryOutcomeFilter.done =>
        _historyTasks.where((t) => t.status == TaskStatus.done).toList(),
      _HistoryOutcomeFilter.notCompleted => _historyTasks
          .where((t) => t.status == TaskStatus.notCompleted)
          .toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('MINHAS TAREFAS'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: NeonOutlinedButton(
              label: 'Criar',
              icon: Icons.add_rounded,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              onPressed: _openCreateTaskSheet,
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: LoriTokens.accent,
          labelColor: LoriTokens.accent,
          unselectedLabelColor: LoriTokens.textHint,
          dividerColor: LoriTokens.borderSubtle,
          tabs: [
            Tab(text: 'Em Andamento (${_pendingTasks.length})'),
            Tab(text: 'Histórico (${_historyTasks.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          _buildFilterBar(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                TaskGroupedList(
                  tasks: _pendingTasks,
                  sortFilter: _sortFilter,
                  emptyMessage:
                      "Nenhuma tarefa em andamento. Toque em 'Criar' para adicionar uma tarefa à sua lista ou peça para a Lori no chat.",
                  onStatusChanged: _changeTaskStatus,
                  onEdit: _openEditTaskSheet,
                  onDelete: _deleteTask,
                ),
                Column(
                  children: [
                    _buildHistoryOutcomeChips(),
                    Expanded(
                      child: TaskGroupedList(
                        tasks: _filteredHistoryTasks,
                        sortFilter: _sortFilter,
                        emptyMessage: 'Nenhuma tarefa no histórico ainda.',
                        onStatusChanged: _changeTaskStatus,
                        onEdit: _openEditTaskSheet,
                        onDelete: _deleteTask,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        LoriTokens.screenPaddingH,
        10,
        LoriTokens.screenPaddingH,
        6,
      ),
      child: Row(
        children: [
          const Icon(
            Icons.filter_list_rounded,
            size: 16,
            color: LoriTokens.accent,
          ),
          const SizedBox(width: 6),
          Text(
            'Filtrar por:',
            style: LoriTypography.messageTime.copyWith(
              color: LoriTokens.textHint,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: PopupMenuButton<TaskSortFilter>(
              initialValue: _sortFilter,
              color: LoriTokens.surfaceElevated,
              onSelected: (value) => setState(() => _sortFilter = value),
              itemBuilder: (context) => TaskSortFilter.values
                  .map(
                    (f) => PopupMenuItem<TaskSortFilter>(
                      value: f,
                      child: Text(f.labelPt, style: LoriTypography.tileLabel),
                    ),
                  )
                  .toList(),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: LoriTokens.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: LoriTokens.borderAccent),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _sortFilter.labelPt,
                        overflow: TextOverflow.ellipsis,
                        style: LoriTypography.messageTime.copyWith(
                          color: LoriTokens.accent,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 18,
                      color: LoriTokens.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryOutcomeChips() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        LoriTokens.screenPaddingH,
        4,
        LoriTokens.screenPaddingH,
        4,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          children: _HistoryOutcomeFilter.values.map((filter) {
            final selected = _historyFilter == filter;
            return ChoiceChip(
              label: Text(filter.labelPt),
              selected: selected,
              selectedColor: LoriTokens.accent.withValues(alpha: 0.2),
              backgroundColor: LoriTokens.surface,
              side: BorderSide(
                color: selected ? LoriTokens.accent : LoriTokens.borderSubtle,
              ),
              labelStyle: TextStyle(
                fontSize: 12,
                color: selected ? LoriTokens.accent : LoriTokens.textPrimary,
              ),
              onSelected: (_) => setState(() => _historyFilter = filter),
            );
          }).toList(),
        ),
      ),
    );
  }
}
