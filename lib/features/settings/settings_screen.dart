import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../domain/persona/persona_provider.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  double _temperature = 0.6;
  int _contextLength = 4096;
  int _maxNewTokens = 512;
  final TextEditingController _personaCtrl = TextEditingController();
  final TextEditingController _hfTokenCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _personaCtrl.dispose();
    _hfTokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final db = ref.read(appDatabaseProvider);
    final settings = await db.getAllSettings();
    final token = await ref.read(tokenStoreProvider).getHfToken();

    if (!mounted) return;
    setState(() {
      _temperature = double.tryParse(settings['temperature'] ?? '') ?? 0.6;
      _contextLength = int.tryParse(settings['context_length'] ?? '') ?? 4096;
      _maxNewTokens = int.tryParse(settings['max_new_tokens'] ?? '') ?? 512;
      _personaCtrl.text = settings['custom_persona'] ?? '';
      _hfTokenCtrl.text = token ?? '';
    });
  }

  Future<void> _saveSettings() async {
    final db = ref.read(appDatabaseProvider);
    await db.setSetting('temperature', _temperature.toStringAsFixed(2));
    await db.setSetting('context_length', _contextLength.toString());
    await db.setSetting('max_new_tokens', _maxNewTokens.toString());
    await db.setSetting('custom_persona', _personaCtrl.text.trim());
    await ref.read(tokenStoreProvider).saveHfToken(_hfTokenCtrl.text);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Configurações salvas com sucesso!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('CONFIGURAÇÕES'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(LoriTokens.screenPaddingH),
        children: [
          const SectionTitle('PARÂMETROS DE GERAÇÃO'),
          const SizedBox(height: 8),
          LoriCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Temperatura: ${_temperature.toStringAsFixed(2)}',
                  style: LoriTypography.tileLabel,
                ),
                Slider(
                  value: _temperature,
                  min: 0.1,
                  max: 1.2,
                  divisions: 11,
                  activeColor: LoriTokens.accent,
                  onChanged: (v) => setState(() => _temperature = v),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Contexto máximo:', style: LoriTypography.tileLabel),
                    DropdownButton<int>(
                      value: _contextLength,
                      dropdownColor: LoriTokens.surfaceElevated,
                      items: const [
                        DropdownMenuItem(value: 2048, child: Text('2048 tokens')),
                        DropdownMenuItem(value: 4096, child: Text('4096 tokens')),
                        DropdownMenuItem(value: 8192, child: Text('8192 tokens')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _contextLength = v);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionTitle('PERSONA DA LORI'),
          const SizedBox(height: 8),
          LoriCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  PersonaProvider.defaultSystemPrompt,
                  style: LoriTypography.messageTime,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _personaCtrl,
                  maxLines: 2,
                  style: LoriTypography.messageBody,
                  decoration: const InputDecoration(
                    labelText: 'Instruções extras (opcional)',
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(() => _personaCtrl.clear()),
                    child: const Text(
                      'Restaurar padrão da Lori',
                      style: TextStyle(color: LoriTokens.accent),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionTitle('HUGGING FACE (MODELOS GATED)'),
          const SizedBox(height: 8),
          LoriCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _hfTokenCtrl,
                  obscureText: true,
                  style: LoriTypography.messageBody,
                  decoration: const InputDecoration(
                    labelText: 'Token de acesso (hf_...)',
                    helperText:
                        'Armazenado com segurança no Keystore do Android.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          NeonOutlinedButton(
            label: 'Salvar configurações',
            icon: Icons.check_rounded,
            onPressed: _saveSettings,
          ),
          const SizedBox(height: 24),
          const SectionTitle('DADOS E ARMAZENAMENTO'),
          const SizedBox(height: 8),
          LoriCard(
            borderColor: LoriTokens.danger.withValues(alpha: 0.6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Apagar histórico de conversas, tarefas e eventos',
                    style: LoriTypography.ctaSubtitle,
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await ref.read(appDatabaseProvider).clearAllUserData();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Dados locais apagados com sucesso.'),
                      ),
                    );
                  },
                  child: const Text(
                    'Apagar dados',
                    style: TextStyle(color: LoriTokens.danger),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
