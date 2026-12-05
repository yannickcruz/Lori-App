import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../data/telemetry/device_telemetry_service.dart';
import '../../domain/persona/persona_provider.dart';
import '../../engine/compute_config.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenBenchmark;
  final String? initialSection;

  const SettingsScreen({
    super.key,
    this.onOpenBenchmark,
    this.initialSection,
  });

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const int _minResponseTokens = 512;
  static const int _maxResponseTokens = 8192;
  static const int _responseTokenStep = 512;
  static const int _responseWarningThreshold = 2560;

  double _temperature = 0.6;
  int _contextLength = 4096;
  int _maxNewTokens = 1024;
  bool _showChatStats = false;
  ComputeBackendMode _computeMode = ComputeBackendMode.auto;
  int _gpuLayers = -1;
  String _initialComputeSig = const InferenceComputeConfig().signature;
  String _vulkanBlockedReason = '';
  ComputeProbeResult? _probeResult;
  DeviceTelemetrySnapshot? _telemetry;
  bool _probingHardware = true;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _responseLengthKey = GlobalKey();
  final TextEditingController _personaCtrl = TextEditingController();
  final TextEditingController _hfTokenCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettings();
    if (widget.initialSection == 'response_length') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToResponseLength();
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _personaCtrl.dispose();
    _hfTokenCtrl.dispose();
    super.dispose();
  }

  int _snapResponseTokens(num value) {
    final clamped = value.clamp(_minResponseTokens, _maxResponseTokens);
    final steps = ((clamped - _minResponseTokens) / _responseTokenStep).round();
    return (_minResponseTokens + steps * _responseTokenStep)
        .clamp(_minResponseTokens, _maxResponseTokens);
  }

  void _scrollToResponseLength() {
    if (!mounted) return;
    final ctx = _responseLengthKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.15,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _loadSettings() async {
    final db = ref.read(appDatabaseProvider);
    final settings = await db.getAllSettings();
    final token = await ref.read(tokenStoreProvider).getHfToken();
    final computeCfg = InferenceComputeConfig.fromSettings(settings);
    final blocked =
        (settings[ComputeSettingsKeys.vulkanBlockedReason] ?? '').trim();

    if (mounted) {
      setState(() {
        _temperature = double.tryParse(settings['temperature'] ?? '') ?? 0.6;
        _contextLength = int.tryParse(settings['context_length'] ?? '') ?? 4096;
        _maxNewTokens = _snapResponseTokens(
          int.tryParse(settings['max_new_tokens'] ?? '') ?? 1024,
        );
        _showChatStats =
            (settings[ComputeSettingsKeys.showChatStats] ?? 'false')
                    .toLowerCase() ==
                'true';
        _computeMode = computeCfg.mode;
        _gpuLayers = computeCfg.gpuLayers;
        _initialComputeSig = '${computeCfg.signature}:ctx=$_contextLength';
        _vulkanBlockedReason = blocked;
        _personaCtrl.text = settings['custom_persona'] ?? '';
        _hfTokenCtrl.text = token ?? '';
      });
    }

    ComputeProbeResult? probe;
    DeviceTelemetrySnapshot? telemetry;
    try {
      probe = await ref.read(llmEngineProvider).probeComputeDevices();
    } catch (_) {}
    try {
      telemetry = await ref.read(deviceTelemetryServiceProvider).getSnapshot();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _probeResult = probe;
      _telemetry = telemetry;
      _probingHardware = false;
    });
  }

  Future<void> _saveSettings({bool showToast = true}) async {
    final db = ref.read(appDatabaseProvider);
    final newComputeCfg = InferenceComputeConfig(
      mode: _computeMode,
      gpuLayers: _computeMode == ComputeBackendMode.cpu ? 0 : _gpuLayers,
    );
    final newSig = '${newComputeCfg.signature}:ctx=$_contextLength';

    await db.setSetting('temperature', _temperature.toStringAsFixed(2));
    await db.setSetting('context_length', _contextLength.toString());
    await db.setSetting('max_new_tokens', _maxNewTokens.toString());
    await db.setSetting(
      ComputeSettingsKeys.showChatStats,
      _showChatStats.toString(),
    );
    await db.setSetting('custom_persona', _personaCtrl.text.trim());
    await db.setSetting(
      ComputeSettingsKeys.backendMode,
      newComputeCfg.mode.storageKey,
    );
    await db.setSetting(
      ComputeSettingsKeys.gpuLayers,
      (_computeMode == ComputeBackendMode.cpu ? _gpuLayers : newComputeCfg.gpuLayers)
          .toString(),
    );
    await ref.read(tokenStoreProvider).saveHfToken(_hfTokenCtrl.text);

    if (newSig != _initialComputeSig) {
      _initialComputeSig = newSig;
      final engine = ref.read(llmEngineProvider);
      if (engine.isLoaded) {
        try {
          await engine.unload();
        } catch (_) {}
      }
    }

    if (!mounted || !showToast) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Configurações salvas com sucesso!')),
    );
  }

  Future<void> _reactivateVulkan() async {
    final db = ref.read(appDatabaseProvider);
    await db.setSetting(ComputeSettingsKeys.vulkanBlockedReason, '');
    await db.setSetting(ComputeSettingsKeys.vulkanLoadSentinel, '');
    if (!mounted) return;
    setState(() {
      _vulkanBlockedReason = '';
      _computeMode = ComputeBackendMode.auto;
      if (_gpuLayers == 0) _gpuLayers = -1;
    });
  }

  Future<void> _openBenchmark() async {
    await _saveSettings(showToast: false);
    if (!mounted) return;
    if (widget.onOpenBenchmark != null) {
      widget.onOpenBenchmark!();
    } else {
      context.push('/benchmark');
    }
  }

  @override
  Widget build(BuildContext context) {
    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('CONFIGURAÇÕES'),
      ),
      body: ListView(
        controller: _scrollController,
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
                Container(
                  key: _responseLengthKey,
                  padding: widget.initialSection == 'response_length'
                      ? const EdgeInsets.all(10)
                      : EdgeInsets.zero,
                  decoration: widget.initialSection == 'response_length'
                      ? BoxDecoration(
                          color: LoriTokens.accent.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: LoriTokens.accent.withValues(alpha: 0.65),
                          ),
                        )
                      : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tamanho máximo da resposta: $_maxNewTokens tokens',
                        style: LoriTypography.tileLabel,
                      ),
                      Slider(
                        key: const Key('settings_max_new_tokens_slider'),
                        value: _maxNewTokens.toDouble(),
                        min: _minResponseTokens.toDouble(),
                        max: _maxResponseTokens.toDouble(),
                        divisions: (_maxResponseTokens - _minResponseTokens) ~/
                            _responseTokenStep,
                        label: '$_maxNewTokens tokens',
                        activeColor: LoriTokens.accent,
                        onChanged: (v) async {
                          final snapped = _snapResponseTokens(v);
                          if (snapped == _maxNewTokens) return;
                          setState(() => _maxNewTokens = snapped);
                          await ref.read(appDatabaseProvider).setSetting(
                                'max_new_tokens',
                                snapped.toString(),
                              );
                        },
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                '512',
                                style: LoriTypography.messageTime,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                'Padrão: 1024',
                                style: LoriTypography.messageTime,
                              ),
                            ),
                            Flexible(
                              child: Text(
                                '8192',
                                style: LoriTypography.messageTime,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_maxNewTokens > _responseWarningThreshold) ...[
                        const SizedBox(height: 6),
                        Row(
                          key: const Key('settings_max_new_tokens_warning'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.warning_amber_rounded,
                                size: 15,
                                color: LoriTokens.warning,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Acima de $_responseWarningThreshold tokens pode deixar a resposta mais lenta, aquecer/consumir mais bateria, encurtar o histórico na memória e aumentar o risco de repetições.',
                                style: LoriTypography.messageTime.copyWith(
                                  color: LoriTokens.warning,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Contexto máximo:',
                        style: LoriTypography.tileLabel,
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
                      value: _contextLength,
                      dropdownColor: LoriTokens.surfaceElevated,
                      items: const [
                        DropdownMenuItem(
                          value: 2048,
                          child: Text('2048 tokens'),
                        ),
                        DropdownMenuItem(
                          value: 4096,
                          child: Text('4096 tokens'),
                        ),
                        DropdownMenuItem(
                          value: 8192,
                          child: Text('8192 tokens'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _contextLength = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Divider(
                  height: 1,
                  thickness: 1,
                  color: LoriTokens.borderSubtle,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mostrar estatísticas nas conversas',
                            style: LoriTypography.tileLabel,
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Exibe tok/s, tokens, temperatura, RAM e modelo abaixo do topo do chat.',
                            style: LoriTypography.messageTime,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      key: const Key('settings_show_chat_stats_switch'),
                      value: _showChatStats,
                      activeThumbColor: LoriTokens.accent,
                      onChanged: (v) async {
                        setState(() => _showChatStats = v);
                        await ref.read(appDatabaseProvider).setSetting(
                              ComputeSettingsKeys.showChatStats,
                              v.toString(),
                            );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionTitle('ACELERAÇÃO DE HARDWARE (CPU / GPU VULKAN)'),
          const SizedBox(height: 8),
          _buildHardwareAccelerationCard(),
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

  Widget _buildHardwareAccelerationCard() {
    final probe = _probeResult;
    final tel = _telemetry;
    final hwGpu = probe?.primaryHardwareVulkanDevice;
    final vulkanSupported = probe?.vulkanAvailable ?? false;

    return LoriCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Hardware Diagnostic Box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: LoriTokens.surfaceInputInner,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: vulkanSupported
                    ? LoriTokens.borderAccent
                    : LoriTokens.borderSubtle,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  vulkanSupported
                      ? Icons.auto_awesome_rounded
                      : Icons.memory_rounded,
                  size: 18,
                  color: vulkanSupported
                      ? LoriTokens.accent
                      : LoriTokens.accentSoft,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _probingHardware
                      ? const Text(
                          'Verificando suporte Vulkan do dispositivo…',
                          style: LoriTypography.ctaSubtitle,
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              vulkanSupported
                                  ? 'GPU Vulkan detectada: ${hwGpu?.displayLabel ?? 'Disponível'}'
                                  : (probe?.unavailabilityReasonPt ??
                                      'Vulkan acelerado indisponível — usando CPU'),
                              style: LoriTypography.ctaSubtitle.copyWith(
                                color: LoriTokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (tel != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                'SoC: ${tel.socModel}'
                                '${tel.vulkanVersion != null ? ' • Vulkan ${tel.vulkanVersion}' : ''}'
                                '${tel.systemTotalRamMb != null ? ' • RAM ${tel.systemTotalRamMb} MB' : ''}',
                                style: LoriTypography.messageTime.copyWith(
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          ),

          // 2. Crash-sentinel recovery notice if triggered
          if (_vulkanBlockedReason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: LoriTokens.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: LoriTokens.warning),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _vulkanBlockedReason,
                    style: LoriTypography.messageTime.copyWith(
                      color: LoriTokens.textPrimary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _reactivateVulkan,
                      child: const Text(
                        'Tentar reativar Vulkan',
                        style: TextStyle(color: LoriTokens.warning),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),
          const Text(
            'Modo de processamento:',
            style: LoriTypography.tileLabel,
          ),
          const SizedBox(height: 8),

          for (final mode in ComputeBackendMode.values) ...[
            _buildModeOptionTile(mode),
            if (mode != ComputeBackendMode.values.last)
              const SizedBox(height: 6),
          ],

          // 3. Hybrid CPU + GPU layer offload control
          if (_computeMode != ComputeBackendMode.cpu) ...[
            const SizedBox(height: 12),
            const Divider(
              height: 1,
              thickness: 1,
              color: LoriTokens.borderSubtle,
            ),
            const SizedBox(height: 10),
            Column(
              key: const Key('gpu_layers_controls'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Offload automático de camadas na GPU',
                        style: LoriTypography.tileLabel,
                      ),
                    ),
                    Switch(
                      key: const Key('gpu_layers_auto_switch'),
                      value: _gpuLayers < 0,
                      activeThumbColor: LoriTokens.accent,
                      onChanged: (isAuto) {
                        setState(() {
                          _gpuLayers = isAuto ? -1 : 16;
                        });
                      },
                    ),
                  ],
                ),
                if (_gpuLayers >= 0) ...[
                  Text(
                    'Execução híbrida CPU + GPU: $_gpuLayers camadas na GPU Vulkan',
                    style: LoriTypography.ctaSubtitle.copyWith(
                      color: LoriTokens.accentSoft,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Slider(
                    value: _gpuLayers.clamp(0, 40).toDouble(),
                    min: 0,
                    max: 40,
                    divisions: 40,
                    activeColor: LoriTokens.accent,
                    onChanged: (v) => setState(() => _gpuLayers = v.round()),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [0, 8, 16, 24, 32])
                        ChoiceChip(
                          label: Text('$preset cam.'),
                          selected: _gpuLayers == preset,
                          selectedColor:
                              LoriTokens.accent.withValues(alpha: 0.22),
                          backgroundColor: LoriTokens.surfaceInputInner,
                          side: BorderSide(
                            color: _gpuLayers == preset
                                ? LoriTokens.accent
                                : LoriTokens.borderSubtle,
                          ),
                          labelStyle: TextStyle(
                            fontSize: 11.5,
                            color: _gpuLayers == preset
                                ? LoriTokens.accent
                                : LoriTokens.textPrimary,
                          ),
                          onSelected: (_) =>
                              setState(() => _gpuLayers = preset),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  'Tokenização, sampling e camadas excedentes continuam na CPU (execução híbrida segura).',
                  style: LoriTypography.messageTime.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          Text(
            'Dica: Vulkan nem sempre supera CPUs ARM recentes em modelos compactos. Use o benchmark abaixo para medir no seu aparelho.',
            style: LoriTypography.messageTime.copyWith(fontSize: 11.5),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: NeonOutlinedButton(
              key: const Key('open_benchmark_button'),
              label: 'Benchmark CPU vs. Vulkan',
              icon: Icons.speed_rounded,
              onPressed: _openBenchmark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeOptionTile(ComputeBackendMode mode) {
    final selected = _computeMode == mode;
    return InkWell(
      key: Key('compute_mode_${mode.storageKey}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _computeMode = mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? LoriTokens.accent.withValues(alpha: 0.12)
              : LoriTokens.surfaceInputInner,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? LoriTokens.accent : LoriTokens.borderSubtle,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 18,
              color: selected ? LoriTokens.accent : LoriTokens.textHint,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mode.labelPt,
                    style: LoriTypography.tileLabel.copyWith(
                      color: selected
                          ? LoriTokens.accent
                          : LoriTokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    mode.descriptionPt,
                    style: LoriTypography.messageTime.copyWith(fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
