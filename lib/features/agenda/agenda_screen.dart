import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../domain/models/task_event_models.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class AgendaScreen extends ConsumerStatefulWidget {
  const AgendaScreen({super.key});

  @override
  ConsumerState<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends ConsumerState<AgendaScreen> {
  List<AgendaEvent> _events = const [];

  @override
  void initState() {
    super.initState();
    _loadEvents();
  }

  Future<void> _loadEvents() async {
    final list = await ref.read(appDatabaseProvider).listEvents();
    if (!mounted) return;
    setState(() => _events = list);
  }

  Future<void> _showNewEventDialog() async {
    final titleCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    DateTime chosenDate = DateTime.now().add(const Duration(hours: 1));

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: LoriTokens.surfaceElevated,
              title: const SectionTitle('NOVO COMPROMISSO'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      style: LoriTypography.messageBody,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Título do compromisso',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: LoriTokens.surfaceInputInner,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: LoriTokens.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            size: 18,
                            color: LoriTokens.accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              DateFormat('dd/MM/yyyy • HH:mm').format(chosenDate),
                              style: LoriTypography.tileLabel,
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: chosenDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2035),
                              );
                              if (picked == null) return;
                              setDialogState(() {
                                chosenDate = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  chosenDate.hour,
                                  chosenDate.minute,
                                );
                              });
                            },
                            child: const Text('Data'),
                          ),
                          TextButton(
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: ctx,
                                initialTime: TimeOfDay.fromDateTime(chosenDate),
                              );
                              if (picked == null) return;
                              setDialogState(() {
                                chosenDate = DateTime(
                                  chosenDate.year,
                                  chosenDate.month,
                                  chosenDate.day,
                                  picked.hour,
                                  picked.minute,
                                );
                              });
                            },
                            child: const Text('Hora'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      style: LoriTypography.messageBody,
                      decoration: const InputDecoration(
                        labelText: 'Observações (opcional)',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar'),
                ),
                NeonOutlinedButton(
                  label: 'Salvar',
                  onPressed: () async {
                    final title = titleCtrl.text.trim();
                    if (title.isEmpty) return;
                    await ref.read(appDatabaseProvider).addEvent(
                          title,
                          chosenDate,
                          notes: notesCtrl.text.trim().isEmpty
                              ? null
                              : notesCtrl.text.trim(),
                        );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await _loadEvents();
                  },
                ),
              ],
            );
          },
        );
      },
    );
    titleCtrl.dispose();
    notesCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final launcher = ref.watch(systemIntentLauncherProvider);

    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('AGENDA E ALARMES'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(LoriTokens.screenPaddingH),
        children: [
          const SectionTitle('ATALHOS DO RELÓGIO ANDROID'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FeatureTile(
                  icon: Icons.alarm_add_rounded,
                  label: 'Novo alarme',
                  onTap: () async {
                    await launcher.setAlarm(
                      hour: 7,
                      minute: 0,
                      skipUi: false,
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Abrindo o Relógio do Android…'),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FeatureTile(
                  icon: Icons.timer_outlined,
                  label: 'Novo timer',
                  onTap: () async {
                    await launcher.setTimer(seconds: 300, skipUi: false);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Timer de 5 minutos enviado ao Relógio.'),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FeatureTile(
                  icon: Icons.access_alarms_rounded,
                  label: 'Ver alarmes',
                  onTap: () async {
                    final opened = await launcher.showAlarms();
                    if (!context.mounted || opened) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Não foi possível abrir os alarmes.'),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FeatureTile(
                  icon: Icons.hourglass_bottom_rounded,
                  label: 'Ver timers',
                  onTap: () async {
                    final opened = await launcher.showTimers();
                    if (!context.mounted || opened) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Não foi possível abrir os timers.'),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SectionTitle('SEUS COMPROMISSOS'),
              NeonOutlinedButton(
                label: 'Adicionar',
                icon: Icons.add_rounded,
                onPressed: _showNewEventDialog,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_events.isEmpty)
            const LoriCard(
              child: Text(
                'Nenhum compromisso agendado. Você pode criar por aqui ou pedir para a Lori no chat!',
                style: LoriTypography.ctaSubtitle,
              ),
            )
          else
            for (final ev in _events) ...[
              LoriCard(
                child: Row(
                  children: [
                    const Icon(
                      Icons.event_available_rounded,
                      color: LoriTokens.accent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(ev.title, style: LoriTypography.modelName),
                          const SizedBox(height: 4),
                          Text(
                            DateFormat('dd/MM/yyyy • HH:mm').format(ev.startsAt),
                            style: LoriTypography.ctaSubtitle,
                          ),
                          if (ev.notes != null) ...[
                            const SizedBox(height: 4),
                            Text(ev.notes!, style: LoriTypography.messageTime),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Adicionar à agenda do Android',
                      icon: const Icon(
                        Icons.open_in_new_rounded,
                        color: LoriTokens.accent,
                      ),
                      onPressed: () => launcher.insertCalendarEvent(
                        title: ev.title,
                        start: ev.startsAt,
                        end: ev.endsAt,
                        notes: ev.notes,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Excluir',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: LoriTokens.danger,
                      ),
                      onPressed: () async {
                        await ref.read(appDatabaseProvider).deleteEvent(ev.id);
                        await _loadEvents();
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}
