import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_typography.dart';
import '../../../domain/models/task_event_models.dart';
import '../../shared_widgets/shared_components.dart';

/// Result returned by [TaskFormSheet] when the user saves a task.
class TaskFormResult {
  final String title;
  final String? description;
  final DateTime? dueAt;
  final TaskStatus status;

  const TaskFormResult({
    required this.title,
    this.description,
    this.dueAt,
    required this.status,
  });
}

/// Modal bottom sheet used to create or edit a To-Do task in "Minhas Tarefas".
class TaskFormSheet extends StatefulWidget {
  final TaskItem? initialTask;

  const TaskFormSheet({super.key, this.initialTask});

  /// Opens [TaskFormSheet] and returns a [TaskFormResult] if saved, or `null` if cancelled.
  static Future<TaskFormResult?> show(
    BuildContext context, {
    TaskItem? initialTask,
  }) {
    return showModalBottomSheet<TaskFormResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: LoriTokens.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TaskFormSheet(initialTask: initialTask),
    );
  }

  @override
  State<TaskFormSheet> createState() => _TaskFormSheetState();
}

class _TaskFormSheetState extends State<TaskFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  DateTime? _dueAt;
  late TaskStatus _status;

  bool get _isEditing => widget.initialTask != null;

  @override
  void initState() {
    super.initState();
    _titleController =
        TextEditingController(text: widget.initialTask?.title ?? '');
    _descriptionController =
        TextEditingController(text: widget.initialTask?.description ?? '');
    _dueAt = widget.initialTask?.dueAt;
    _status = widget.initialTask?.status ?? TaskStatus.inProgress;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final initial = _dueAt ?? now;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    if (pickedDate == null || !mounted) return;

    final existingTime = _dueAt != null
        ? TimeOfDay(hour: _dueAt!.hour, minute: _dueAt!.minute)
        : const TimeOfDay(hour: 23, minute: 59);

    setState(() {
      _dueAt = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        existingTime.hour,
        existingTime.minute,
      );
    });
  }

  Future<void> _pickDueTime() async {
    final base = _dueAt ?? DateTime.now();
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: base.hour, minute: base.minute),
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _dueAt = DateTime(
        base.year,
        base.month,
        base.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final desc = _descriptionController.text.trim();
    Navigator.of(context).pop(
      TaskFormResult(
        title: _titleController.text.trim(),
        description: desc.isEmpty ? null : desc,
        dueAt: _dueAt,
        status: _status,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SectionTitle(_isEditing ? 'EDITAR TAREFA' : 'NOVA TAREFA'),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: LoriTokens.textHint,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _titleController,
                autofocus: !_isEditing,
                style: LoriTypography.messageBody,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Nome da tarefa *',
                  hintText: 'Ex: Estudar Flutter, Pagar conta de luz',
                  hintStyle: LoriTypography.inputHint,
                  filled: true,
                  fillColor: LoriTokens.surfaceInputInner,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        const BorderSide(color: LoriTokens.borderAccent),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Informe o nome da tarefa.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionController,
                style: LoriTypography.messageBody,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Descrição (opcional)',
                  hintText: 'Detalhes ou passos para concluir...',
                  hintStyle: LoriTypography.inputHint,
                  filled: true,
                  fillColor: LoriTokens.surfaceInputInner,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        const BorderSide(color: LoriTokens.borderSubtle),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Prazo de conclusão (opcional)',
                style: LoriTypography.ctaSubtitle.copyWith(
                  color: LoriTokens.accentSoft,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: LoriTokens.surfaceInputInner,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: LoriTokens.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.event_outlined,
                          color: LoriTokens.accent,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _dueAt == null
                                ? 'Sem prazo definido'
                                : DateFormat('dd/MM/yyyy • HH:mm')
                                    .format(_dueAt!),
                            style: _dueAt == null
                                ? LoriTypography.inputHint.copyWith(fontSize: 14)
                                : LoriTypography.tileLabel,
                          ),
                        ),
                        if (_dueAt != null)
                          IconButton(
                            tooltip: 'Limpar prazo',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: LoriTokens.textHint,
                            ),
                            onPressed: () => setState(() => _dueAt = null),
                          ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: _pickDueDate,
                          child: Text(
                            _dueAt == null ? 'Definir data' : 'Alterar data',
                          ),
                        ),
                        if (_dueAt != null)
                          TextButton(
                            onPressed: _pickDueTime,
                            child: const Text('Alterar hora'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Status',
                style: LoriTypography.ctaSubtitle.copyWith(
                  color: LoriTokens.accentSoft,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: TaskStatus.values.map((st) {
                  final selected = _status == st;
                  final color = switch (st) {
                    TaskStatus.inProgress => LoriTokens.accent,
                    TaskStatus.done => LoriTokens.success,
                    TaskStatus.notCompleted => LoriTokens.danger,
                  };
                  return ChoiceChip(
                    label: Text(st.labelPt),
                    selected: selected,
                    selectedColor: color.withValues(alpha: 0.22),
                    backgroundColor: LoriTokens.surface,
                    side: BorderSide(
                      color: selected ? color : LoriTokens.borderSubtle,
                    ),
                    labelStyle: TextStyle(
                      color: selected ? color : LoriTokens.textPrimary,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                    onSelected: (_) => setState(() => _status = st),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancelar'),
                  ),
                  NeonOutlinedButton(
                    label: 'Salvar tarefa',
                    icon: Icons.check_rounded,
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
