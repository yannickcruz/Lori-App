import 'dart:async';

import '../data/telemetry/device_telemetry_service.dart';
import '../domain/models/chat_models.dart';
import '../engine/compute_config.dart';
import '../engine/llm_engine.dart';

enum BenchmarkVerdict {
  useVulkan,
  useHybrid,
  useCpu,
  vulkanUnavailable,
}

class BenchmarkRunResult {
  final ComputeBackendMode targetMode;
  final bool succeeded;
  final String? failureReasonPt;
  final String effectiveBackend;
  final int resolvedGpuLayers;
  final double loadMs;
  final double ttftMs;
  final double promptTokensPerSec;
  final double evalTokensPerSec;
  final int promptTokens;
  final int evalTokens;
  final double? peakProcessRamMb;
  final int? minSystemFreeRamMb;
  final double? startTempCelsius;
  final double? endTempCelsius;
  final String? startThermalLabel;
  final String? endThermalLabel;
  final bool thermalThrottled;
  final int iterations;
  final double? evalSpeedDriftPercent;

  const BenchmarkRunResult({
    required this.targetMode,
    required this.succeeded,
    this.failureReasonPt,
    required this.effectiveBackend,
    required this.resolvedGpuLayers,
    this.loadMs = 0,
    this.ttftMs = 0,
    this.promptTokensPerSec = 0,
    this.evalTokensPerSec = 0,
    this.promptTokens = 0,
    this.evalTokens = 0,
    this.peakProcessRamMb,
    this.minSystemFreeRamMb,
    this.startTempCelsius,
    this.endTempCelsius,
    this.startThermalLabel,
    this.endThermalLabel,
    this.thermalThrottled = false,
    this.iterations = 1,
    this.evalSpeedDriftPercent,
  });
}

class BenchmarkComparisonReport {
  final String modelDisplayName;
  final String modelFileName;
  final String quantizationLabel;
  final int contextLength;
  final int testedVulkanGpuLayers;
  final bool stabilityMode;
  final BenchmarkRunResult cpuResult;
  final BenchmarkRunResult vulkanResult;
  final BenchmarkVerdict verdict;
  final ComputeBackendMode recommendedMode;
  final int recommendedGpuLayers;
  final String summaryPt;

  const BenchmarkComparisonReport({
    required this.modelDisplayName,
    required this.modelFileName,
    required this.quantizationLabel,
    required this.contextLength,
    required this.testedVulkanGpuLayers,
    required this.stabilityMode,
    required this.cpuResult,
    required this.vulkanResult,
    required this.verdict,
    required this.recommendedMode,
    required this.recommendedGpuLayers,
    required this.summaryPt,
  });
}

/// Runs deterministic CPU vs. Vulkan comparison benchmarks on the same GGUF
/// model and identical generation parameters (fixed seed and temperature 0).
class BenchmarkService {
  static const String benchmarkPromptPt =
      'Você é um engenheiro de sistemas analisando arquiteturas móveis offline. '
      'Explique de forma clara, técnica e concisa em três tópicos numerados: '
      '1) por que modelos quantizados em 4 bits (como Q4_K_M) reduzem o gargalo '
      'de largura de banda de memória em smartphones; '
      '2) qual a diferença entre a fase de processamento do prompt (prefill) e a '
      'geração token a token (decode); e '
      '3) por que controle térmico e fallback automático são essenciais em GPU móvel.';

  final LlmEngine engine;
  final DeviceTelemetryService telemetryService;

  const BenchmarkService({
    required this.engine,
    required this.telemetryService,
  });

  Future<BenchmarkComparisonReport> runComparison({
    required String modelPath,
    required String modelDisplayName,
    required String modelFileName,
    required String quantizationLabel,
    required int contextLength,
    int vulkanGpuLayers = -1,
    bool stabilityMode = false,
    void Function(String stagePt, double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final iterations = stabilityMode ? 3 : 1;

    final cpuResult = await _runSingleBackend(
      targetMode: ComputeBackendMode.cpu,
      gpuLayers: 0,
      modelPath: modelPath,
      contextLength: contextLength,
      iterations: iterations,
      baseProgress: 0.0,
      progressSpan: 0.5,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );

    if (isCancelled?.call() == true) {
      throw StateError('BENCHMARK_CANCELLED');
    }

    final vulkanResult = await _runSingleBackend(
      targetMode: ComputeBackendMode.vulkan,
      gpuLayers: vulkanGpuLayers,
      modelPath: modelPath,
      contextLength: contextLength,
      iterations: iterations,
      baseProgress: 0.5,
      progressSpan: 0.5,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );

    if (isCancelled?.call() == true) {
      throw StateError('BENCHMARK_CANCELLED');
    }

    onProgress?.call('Calculando comparativo…', 1.0);

    final (verdict, recMode, recLayers, summaryPt) = evaluateComparison(
      cpu: cpuResult,
      vulkan: vulkanResult,
      testedVulkanGpuLayers: vulkanGpuLayers,
    );

    return BenchmarkComparisonReport(
      modelDisplayName: modelDisplayName,
      modelFileName: modelFileName,
      quantizationLabel: quantizationLabel,
      contextLength: contextLength,
      testedVulkanGpuLayers: vulkanGpuLayers,
      stabilityMode: stabilityMode,
      cpuResult: cpuResult,
      vulkanResult: vulkanResult,
      verdict: verdict,
      recommendedMode: recMode,
      recommendedGpuLayers: recLayers,
      summaryPt: summaryPt,
    );
  }

  Future<BenchmarkRunResult> _runSingleBackend({
    required ComputeBackendMode targetMode,
    required int gpuLayers,
    required String modelPath,
    required int contextLength,
    required int iterations,
    required double baseProgress,
    required double progressSpan,
    void Function(String stagePt, double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final label = targetMode == ComputeBackendMode.cpu ? 'CPU' : 'GPU Vulkan';
    onProgress?.call('Carregando modelo em $label…', baseProgress + 0.04);

    try {
      await engine.unload();
    } catch (_) {}

    final startTelemetry = await telemetryService.getSnapshot();
    double? peakPssMb = startTelemetry.processPssMb;
    int? minAvailRamMb = startTelemetry.systemAvailRamMb;
    double? endTemp = startTelemetry.batteryTempCelsius;
    String? endThermalLabel = startTelemetry.thermalStatusLabel;
    bool throttled = startTelemetry.isThermallyThrottled;

    try {
      await engine.load(
        modelPath,
        contextLength: contextLength,
        computeConfig: InferenceComputeConfig(
          mode: targetMode,
          gpuLayers: gpuLayers,
        ),
      );
    } catch (e) {
      return BenchmarkRunResult(
        targetMode: targetMode,
        succeeded: false,
        failureReasonPt: e.toString(),
        effectiveBackend: label,
        resolvedGpuLayers: 0,
        startTempCelsius: startTelemetry.batteryTempCelsius,
        startThermalLabel: startTelemetry.thermalStatusLabel,
      );
    }

    final loadResult = engine.lastLoadResult;
    if (targetMode == ComputeBackendMode.vulkan &&
        (loadResult?.fallbackTriggered == true ||
            !(loadResult?.isVulkanActive ?? false))) {
      try {
        await engine.unload();
      } catch (_) {}
      return BenchmarkRunResult(
        targetMode: targetMode,
        succeeded: false,
        failureReasonPt: loadResult?.fallbackReasonPt ??
            'GPU Vulkan não ativada neste aparelho; carga reverteu para CPU.',
        effectiveBackend: loadResult?.effectiveBackend ?? 'CPU',
        resolvedGpuLayers: 0,
        loadMs: loadResult?.loadMs ?? 0,
        startTempCelsius: startTelemetry.batteryTempCelsius,
        startThermalLabel: startTelemetry.thermalStatusLabel,
      );
    }

    final evalSpeeds = <double>[];
    final promptSpeeds = <double>[];
    final ttfts = <double>[];
    int lastPromptTokens = 0;
    int lastEvalTokens = 0;

    try {
      for (int i = 0; i < iterations; i++) {
        if (isCancelled?.call() == true) {
          await engine.stop();
          throw StateError('BENCHMARK_CANCELLED');
        }

        final iterProgress = baseProgress +
            progressSpan * (0.2 + (0.75 * i / iterations));
        final iterSuffix = iterations > 1 ? ' (${i + 1}/$iterations)' : '';
        onProgress?.call('Gerando em $label$iterSuffix…', iterProgress);

        final sw = Stopwatch()..start();
        double? fallbackTtft;
        int fallbackChunks = 0;

        await for (final _ in engine.generate(
          const [
            ChatTurn(
              role: MessageRole.system,
              content: 'Responda em português do Brasil de forma objetiva.',
            ),
            ChatTurn(role: MessageRole.user, content: benchmarkPromptPt),
          ],
          const GenerationParams(
            temperature: 0.0,
            topP: 1.0,
            repeatPenalty: 1.0,
            maxNewTokens: 128,
            disableThinking: true,
            seed: 42,
          ),
        )) {
          fallbackTtft ??= sw.elapsedMilliseconds.toDouble();
          fallbackChunks++;
          if (isCancelled?.call() == true) {
            await engine.stop();
            break;
          }
        }
        sw.stop();

        if (isCancelled?.call() == true) {
          throw StateError('BENCHMARK_CANCELLED');
        }

        final metrics = engine.lastPerfMetrics;
        final evalTps = (metrics != null && metrics.evalTokensPerSec > 0)
            ? metrics.evalTokensPerSec
            : (engine.lastTokensPerSecond ??
                (sw.elapsedMilliseconds > 0
                    ? fallbackChunks / (sw.elapsedMilliseconds / 1000.0)
                    : 0.0));
        final promptTps = metrics?.promptTokensPerSec ?? 0.0;
        final ttft = (metrics != null && metrics.ttftMs > 0)
            ? metrics.ttftMs
            : (fallbackTtft ?? sw.elapsedMilliseconds.toDouble());

        evalSpeeds.add(evalTps);
        if (promptTps > 0) promptSpeeds.add(promptTps);
        ttfts.add(ttft);
        lastPromptTokens = metrics?.promptTokens ?? 0;
        lastEvalTokens = metrics?.evalTokens ?? fallbackChunks;

        final tel = await telemetryService.getSnapshot();
        if (tel.processPssMb != null &&
            (peakPssMb == null || tel.processPssMb! > peakPssMb)) {
          peakPssMb = tel.processPssMb;
        }
        if (tel.systemAvailRamMb != null &&
            (minAvailRamMb == null || tel.systemAvailRamMb! < minAvailRamMb)) {
          minAvailRamMb = tel.systemAvailRamMb;
        }
        endTemp = tel.batteryTempCelsius ?? endTemp;
        endThermalLabel = tel.thermalStatusLabel ?? endThermalLabel;
        if (tel.isThermallyThrottled) throttled = true;
      }
    } finally {
      try {
        await engine.unload();
      } catch (_) {}
    }

    double avg(List<double> values) => values.isEmpty
        ? 0.0
        : values.reduce((a, b) => a + b) / values.length;

    double? driftPct;
    if (evalSpeeds.length >= 2 && evalSpeeds.first > 0) {
      driftPct = ((evalSpeeds.last - evalSpeeds.first) / evalSpeeds.first) * 100;
    }

    return BenchmarkRunResult(
      targetMode: targetMode,
      succeeded: true,
      effectiveBackend:
          loadResult?.effectiveBackend ?? (gpuLayers == 0 ? 'CPU' : 'Vulkan'),
      resolvedGpuLayers: loadResult?.resolvedGpuLayers ?? 0,
      loadMs: loadResult?.loadMs ?? 0,
      ttftMs: avg(ttfts),
      promptTokensPerSec: avg(promptSpeeds),
      evalTokensPerSec: avg(evalSpeeds),
      promptTokens: lastPromptTokens,
      evalTokens: lastEvalTokens,
      peakProcessRamMb: peakPssMb,
      minSystemFreeRamMb: minAvailRamMb,
      startTempCelsius: startTelemetry.batteryTempCelsius,
      endTempCelsius: endTemp,
      startThermalLabel: startTelemetry.thermalStatusLabel,
      endThermalLabel: endThermalLabel,
      thermalThrottled: throttled,
      iterations: iterations,
      evalSpeedDriftPercent: driftPct,
    );
  }

  /// Evaluates CPU vs. Vulkan measurements objectively without assuming GPU is
  /// always faster.
  static (
    BenchmarkVerdict,
    ComputeBackendMode,
    int,
    String,
  ) evaluateComparison({
    required BenchmarkRunResult cpu,
    required BenchmarkRunResult vulkan,
    required int testedVulkanGpuLayers,
  }) {
    if (!vulkan.succeeded) {
      return (
        BenchmarkVerdict.vulkanUnavailable,
        ComputeBackendMode.cpu,
        0,
        'Vulkan não pôde ser executado neste dispositivo (${vulkan.failureReasonPt ?? 'indisponível'}). Somente CPU é o modo recomendado.',
      );
    }

    final cpuEval = cpu.evalTokensPerSec;
    final vkEval = vulkan.evalTokensPerSec;
    final evalGainPct =
        cpuEval > 0 ? ((vkEval - cpuEval) / cpuEval) * 100.0 : 0.0;

    final cpuPrompt = cpu.promptTokensPerSec;
    final vkPrompt = vulkan.promptTokensPerSec;
    final promptGainPct =
        cpuPrompt > 0 ? ((vkPrompt - cpuPrompt) / cpuPrompt) * 100.0 : 0.0;

    final hasThermalDrop = vulkan.thermalThrottled ||
        (vulkan.evalSpeedDriftPercent != null &&
            vulkan.evalSpeedDriftPercent! < -20.0);

    if (hasThermalDrop && evalGainPct < 25.0) {
      return (
        BenchmarkVerdict.useCpu,
        ComputeBackendMode.cpu,
        0,
        'GPU Vulkan apresentou aquecimento ou queda térmica (${vulkan.evalSpeedDriftPercent?.toStringAsFixed(0) ?? 'throttling'}%). Somente CPU oferece maior estabilidade térmica neste aparelho.',
      );
    }

    if (evalGainPct >= 10.0 || (evalGainPct >= 3.0 && promptGainPct >= 20.0)) {
      final isHybrid =
          testedVulkanGpuLayers > 0 && testedVulkanGpuLayers < 999;
      return (
        isHybrid ? BenchmarkVerdict.useHybrid : BenchmarkVerdict.useVulkan,
        ComputeBackendMode.vulkan,
        testedVulkanGpuLayers,
        'GPU Vulkan (${isHybrid ? '$testedVulkanGpuLayers camadas híbridas' : 'todas as camadas'}) superou a CPU em ${evalGainPct.toStringAsFixed(1)}% na geração (${vkEval.toStringAsFixed(1)} vs ${cpuEval.toStringAsFixed(1)} t/s).',
      );
    }

    return (
      BenchmarkVerdict.useCpu,
      ComputeBackendMode.cpu,
      0,
      'CPU foi ${evalGainPct <= 0 ? 'mais rápida ou equivalente' : 'quase idêntica'} na geração (${cpuEval.toStringAsFixed(1)} t/s vs ${vkEval.toStringAsFixed(1)} t/s em Vulkan). Somente CPU é recomendado para este modelo.',
    );
  }
}
