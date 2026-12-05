import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../domain/benchmark_service.dart';
import '../../domain/models/catalog_model.dart';
import '../../engine/compute_config.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class BenchmarkScreen extends ConsumerStatefulWidget {
  const BenchmarkScreen({super.key});

  @override
  ConsumerState<BenchmarkScreen> createState() => _BenchmarkScreenState();
}

class _BenchmarkScreenState extends ConsumerState<BenchmarkScreen> {
  List<({CatalogModel model, String path})> _installedModels = [];
  String? _selectedModelId;
  int _contextLength = 4096;
  int _testVulkanLayers = -1;
  bool _stabilityMode = false;

  bool _loadingModels = true;
  bool _running = false;
  bool _cancelled = false;
  String _stageText = '';
  double _progress = 0.0;
  String? _errorText;
  BenchmarkComparisonReport? _report;

  @override
  void initState() {
    super.initState();
    _loadInstalledModels();
  }

  Future<void> _loadInstalledModels() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final catalog = await ref.read(catalogRepositoryProvider).loadCatalog();
      final records = await db.listInstalledModels();
      final settings = await db.getAllSettings();
      final activeId = settings['active_model_id'];
      final ctx = int.tryParse(settings['context_length'] ?? '') ?? 4096;
      final computeCfg = InferenceComputeConfig.fromSettings(settings);

      final ready = <({CatalogModel model, String path})>[];
      for (final rec in records) {
        if (rec.status == InstalledModelStatus.ready &&
            File(rec.path).existsSync()) {
          final model = catalog.findById(rec.id);
          if (model != null) {
            ready.add((model: model, path: rec.path));
          }
        }
      }

      String? selected;
      if (activeId != null && ready.any((r) => r.model.id == activeId)) {
        selected = activeId;
      } else if (ready.isNotEmpty) {
        selected = ready.first.model.id;
      }

      if (!mounted) return;
      setState(() {
        _installedModels = ready;
        _selectedModelId = selected;
        _contextLength = ctx;
        _testVulkanLayers = computeCfg.gpuLayers == 0 ? -1 : computeCfg.gpuLayers;
        _loadingModels = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _errorText = 'Erro ao listar modelos instalados: $e';
      });
    }
  }

  Future<void> _startBenchmark() async {
    final entry = _installedModels
        .where((e) => e.model.id == _selectedModelId)
        .firstOrNull;
    if (entry == null || _running) return;

    setState(() {
      _running = true;
      _cancelled = false;
      _stageText = 'Preparando benchmark…';
      _progress = 0.02;
      _errorText = null;
      _report = null;
    });

    try {
      final service = ref.read(benchmarkServiceProvider);
      final report = await service.runComparison(
        modelPath: entry.path,
        modelDisplayName: entry.model.displayName,
        modelFileName: entry.model.file,
        quantizationLabel: entry.model.quantization,
        contextLength: _contextLength,
        vulkanGpuLayers: _testVulkanLayers,
        stabilityMode: _stabilityMode,
        isCancelled: () => _cancelled,
        onProgress: (stage, progress) {
          if (!mounted) return;
          setState(() {
            _stageText = stage;
            _progress = progress;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _running = false;
        _report = report;
      });
    } on StateError catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _stageText = e.message == 'BENCHMARK_CANCELLED'
            ? 'Benchmark cancelado.'
            : 'Interrompido.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _errorText = 'Falha ao executar benchmark: $e';
      });
    }
  }

  Future<void> _applyRecommendation(BenchmarkComparisonReport report) async {
    final db = ref.read(appDatabaseProvider);
    await db.setSetting(
      ComputeSettingsKeys.backendMode,
      report.recommendedMode.storageKey,
    );
    await db.setSetting(
      ComputeSettingsKeys.gpuLayers,
      report.recommendedGpuLayers.toString(),
    );
    await db.setSetting(ComputeSettingsKeys.vulkanBlockedReason, '');

    final engine = ref.read(llmEngineProvider);
    if (engine.isLoaded) {
      try {
        await engine.unload();
      } catch (_) {}
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Configuração aplicada: ${report.recommendedMode.labelPt}'
          '${report.recommendedMode == ComputeBackendMode.vulkan && report.recommendedGpuLayers > 0 ? ' (${report.recommendedGpuLayers} cam.)' : ''}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('BENCHMARK CPU VS. VULKAN'),
      ),
      body: _loadingModels
          ? const Center(
              child: CircularProgressIndicator(color: LoriTokens.accent),
            )
          : ListView(
              padding: const EdgeInsets.all(LoriTokens.screenPaddingH),
              children: [
                if (_installedModels.isEmpty)
                  LoriCard(
                    child: Text(
                      'Nenhum modelo GGUF instalado no aparelho. Baixe um modelo na aba Modelos antes de executar o benchmark.',
                      style: LoriTypography.ctaSubtitle,
                    ),
                  )
                else ...[
                  _buildSetupCard(),
                  const SizedBox(height: 14),
                  if (_running) _buildProgressCard(),
                  if (_errorText != null) ...[
                    LoriCard(
                      borderColor: LoriTokens.danger,
                      child: Text(
                        _errorText!,
                        style: LoriTypography.ctaSubtitle.copyWith(
                          color: LoriTokens.danger,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (_report != null) _buildReportSection(_report!),
                ],
              ],
            ),
    );
  }

  Widget _buildSetupCard() {
    final selected = _installedModels
        .where((e) => e.model.id == _selectedModelId)
        .firstOrNull;

    return LoriCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('CONFIGURAÇÃO DO TESTE'),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: const Key('benchmark_model_dropdown'),
            initialValue: _selectedModelId,
            dropdownColor: LoriTokens.surfaceElevated,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Modelo GGUF instalado',
            ),
            items: [
              for (final entry in _installedModels)
                DropdownMenuItem(
                  value: entry.model.id,
                  child: Text(
                    '${entry.model.displayName} (${entry.model.quantization})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _running
                ? null
                : (id) => setState(() => _selectedModelId = id),
          ),
          if (selected != null) ...[
            const SizedBox(height: 8),
            Text(
              'Contexto: $_contextLength tok • Seed fixa: 42 • Temp: 0.0 • '
              'Quantização: ${selected.model.quantization}',
              style: LoriTypography.messageTime.copyWith(fontSize: 11.5),
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Camadas GPU no teste Vulkan:',
            style: LoriTypography.tileLabel,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final opt in const [
                (-1, 'Todas (Auto)'),
                (8, '8 cam.'),
                (16, '16 cam.'),
                (24, '24 cam.'),
                (32, '32 cam.'),
              ])
                ChoiceChip(
                  label: Text(opt.$2),
                  selected: _testVulkanLayers == opt.$1,
                  selectedColor: LoriTokens.accent.withValues(alpha: 0.22),
                  backgroundColor: LoriTokens.surfaceInputInner,
                  side: BorderSide(
                    color: _testVulkanLayers == opt.$1
                        ? LoriTokens.accent
                        : LoriTokens.borderSubtle,
                  ),
                  labelStyle: TextStyle(
                    fontSize: 11.5,
                    color: _testVulkanLayers == opt.$1
                        ? LoriTokens.accent
                        : LoriTokens.textPrimary,
                  ),
                  onSelected: _running
                      ? null
                      : (_) => setState(() => _testVulkanLayers = opt.$1),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Teste prolongado de estabilidade',
                      style: LoriTypography.tileLabel,
                    ),
                    Text(
                      '3 rodadas seguidas por backend para medir temperatura e throttling.',
                      style: LoriTypography.messageTime,
                    ),
                  ],
                ),
              ),
              Switch(
                key: const Key('benchmark_stability_switch'),
                value: _stabilityMode,
                activeThumbColor: LoriTokens.accent,
                onChanged: _running
                    ? null
                    : (v) => setState(() => _stabilityMode = v),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: _running
                ? NeonOutlinedButton(
                    key: const Key('cancel_benchmark_button'),
                    label: 'Cancelar benchmark',
                    icon: Icons.stop_rounded,
                    onPressed: () {
                      setState(() => _cancelled = true);
                      ref.read(llmEngineProvider).stop();
                    },
                  )
                : NeonOutlinedButton(
                    key: const Key('start_benchmark_button'),
                    label: 'Iniciar Benchmark',
                    icon: Icons.play_arrow_rounded,
                    onPressed: _startBenchmark,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressCard() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LoriCard(
        borderColor: LoriTokens.borderAccent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_stageText, style: LoriTypography.tileLabel),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _progress.clamp(0.0, 1.0),
                backgroundColor: LoriTokens.bgDeep,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(LoriTokens.accent),
                minHeight: 6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReportSection(BenchmarkComparisonReport report) {
    final cpu = report.cpuResult;
    final vk = report.vulkanResult;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LoriCard(
          borderColor: LoriTokens.borderAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('RESULTADO E RECOMENDAÇÃO'),
              const SizedBox(height: 8),
              Text(
                report.summaryPt,
                style: LoriTypography.messageBody,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: NeonOutlinedButton(
                  key: const Key('apply_benchmark_recommendation_button'),
                  label: 'Aplicar ${report.recommendedMode.labelPt}',
                  icon: Icons.check_circle_outline_rounded,
                  onPressed: () => _applyRecommendation(report),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LoriCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('COMPARATIVO DETALHADO'),
              const SizedBox(height: 10),
              _buildMetricRow(
                label: 'Backend ativo',
                cpuVal: 'CPU (0 cam.)',
                vkVal: vk.succeeded
                    ? '${vk.effectiveBackend} (${vk.resolvedGpuLayers} cam.)'
                    : 'Indisponível',
              ),
              _buildMetricRow(
                label: 'Geração (t/s)',
                cpuVal: '${cpu.evalTokensPerSec.toStringAsFixed(1)} t/s',
                vkVal: vk.succeeded
                    ? '${vk.evalTokensPerSec.toStringAsFixed(1)} t/s'
                    : '—',
                highlightVk: vk.succeeded &&
                    vk.evalTokensPerSec > cpu.evalTokensPerSec * 1.05,
              ),
              _buildMetricRow(
                label: 'Prompt (t/s)',
                cpuVal: cpu.promptTokensPerSec > 0
                    ? '${cpu.promptTokensPerSec.toStringAsFixed(1)} t/s'
                    : '—',
                vkVal: vk.succeeded && vk.promptTokensPerSec > 0
                    ? '${vk.promptTokensPerSec.toStringAsFixed(1)} t/s'
                    : '—',
                highlightVk: vk.succeeded &&
                    vk.promptTokensPerSec > cpu.promptTokensPerSec * 1.05,
              ),
              _buildMetricRow(
                label: 'TTFT (1º token)',
                cpuVal: '${cpu.ttftMs.toStringAsFixed(0)} ms',
                vkVal: vk.succeeded
                    ? '${vk.ttftMs.toStringAsFixed(0)} ms'
                    : '—',
                highlightVk: vk.succeeded && vk.ttftMs < cpu.ttftMs * 0.95,
              ),
              _buildMetricRow(
                label: 'Carregamento',
                cpuVal: '${cpu.loadMs.toStringAsFixed(0)} ms',
                vkVal: vk.succeeded
                    ? '${vk.loadMs.toStringAsFixed(0)} ms'
                    : '—',
              ),
              _buildMetricRow(
                label: 'RAM PSS pico',
                cpuVal: cpu.peakProcessRamMb != null
                    ? '${cpu.peakProcessRamMb!.toStringAsFixed(0)} MB'
                    : 'N/D',
                vkVal: vk.succeeded && vk.peakProcessRamMb != null
                    ? '${vk.peakProcessRamMb!.toStringAsFixed(0)} MB'
                    : 'N/D',
              ),
              _buildMetricRow(
                label: 'Temperatura / Térmico',
                cpuVal: _formatThermal(cpu),
                vkVal: vk.succeeded ? _formatThermal(vk) : '—',
              ),
              if (report.stabilityMode)
                _buildMetricRow(
                  label: 'Estabilidade (deriva)',
                  cpuVal: _formatDrift(cpu.evalSpeedDriftPercent),
                  vkVal: vk.succeeded
                      ? _formatDrift(vk.evalSpeedDriftPercent)
                      : '—',
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _formatThermal(BenchmarkRunResult r) {
    final temp = r.endTempCelsius != null
        ? '${r.endTempCelsius!.toStringAsFixed(1)}°C'
        : 'N/D';
    final status = r.endThermalLabel ?? '';
    return status.isNotEmpty ? '$temp ($status)' : temp;
  }

  String _formatDrift(double? drift) {
    if (drift == null) return 'N/D';
    final sign = drift >= 0 ? '+' : '';
    return '$sign${drift.toStringAsFixed(1)}%';
  }

  Widget _buildMetricRow({
    required String label,
    required String cpuVal,
    required String vkVal,
    bool highlightVk = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: LoriTypography.messageTime.copyWith(
                fontSize: 12,
                color: LoriTokens.textPrimary,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              cpuVal,
              textAlign: TextAlign.right,
              style: LoriTypography.messageTime.copyWith(fontSize: 12),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              vkVal,
              textAlign: TextAlign.right,
              style: LoriTypography.messageTime.copyWith(
                fontSize: 12,
                color: highlightVk ? LoriTokens.accent : LoriTokens.textPrimary,
                fontWeight: highlightVk ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
