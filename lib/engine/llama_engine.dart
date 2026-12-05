import 'dart:async';
import 'dart:io';

import 'package:llamadart/llamadart.dart' as llamadart;

import '../core/errors/app_exception.dart';
import '../core/logger/app_logger.dart';
import '../domain/models/chat_models.dart';
import 'compute_config.dart';
import 'llm_engine.dart';
import 'think_tag_filter.dart';

/// Abstraction over the native `llamadart.LlamaEngine` runtime to enable
/// deterministic unit testing of backend probing, hybrid GPU offload, and
/// CPU fallback logic.
abstract class LlamaNativeAdapter {
  bool get isReady;

  Future<void> loadModel(
    String modelPath, {
    required int contextSize,
    required int threads,
    required llamadart.ComputeDevice device,
    required llamadart.GpuBackend preferredBackend,
    required int gpuLayers,
  });

  Future<void> unloadModel();

  Future<void> dispose();

  Future<List<GpuDeviceSnapshot>> listVulkanDevices();

  Future<String> getAvailableBackends();

  Future<String> getBackendName();

  Future<int?> getResolvedGpuLayers();

  Future<llamadart.BackendPerfContextData?> getPerformanceContext();

  Stream<llamadart.LlamaCompletionChunk> createStream(
    List<llamadart.LlamaChatMessage> messages, {
    required llamadart.GenerationParams params,
    required bool enableThinking,
  });

  void cancelGeneration();
}

class _LlamadartNativeAdapter implements LlamaNativeAdapter {
  llamadart.LlamaEngine? _engine;

  llamadart.LlamaEngine _ensure() {
    return _engine ??= llamadart.LlamaEngine(llamadart.LlamaBackend());
  }

  @override
  bool get isReady => _engine?.isReady ?? false;

  @override
  Future<void> loadModel(
    String modelPath, {
    required int contextSize,
    required int threads,
    required llamadart.ComputeDevice device,
    required llamadart.GpuBackend preferredBackend,
    required int gpuLayers,
  }) async {
    final engine = _ensure();
    await engine.setModel(
      llamadart.LlamaModel(llamadart.ModelSource.path(modelPath)),
      params: llamadart.ModelParams(
        contextSize: contextSize,
        numberOfThreads: threads,
        numberOfThreadsBatch: threads,
        gpuLayers: gpuLayers,
        device: device,
        preferredBackend: preferredBackend,
      ),
    );
  }

  @override
  Future<void> unloadModel() async {
    if (_engine != null) {
      await _engine!.unloadModel();
    }
  }

  @override
  Future<void> dispose() async {
    if (_engine != null) {
      await _engine!.dispose();
      _engine = null;
    }
  }

  @override
  Future<List<GpuDeviceSnapshot>> listVulkanDevices() async {
    final engine = _ensure();
    final rawDevices = await engine.listGpuDevices(
      probeBackends: const [llamadart.GpuBackend.vulkan],
    );
    return rawDevices
        .map(
          (d) => GpuDeviceSnapshot(
            name: d.name,
            description: d.description,
            backendName: d.backend.name,
            isSoftwareRenderer:
                GpuDeviceSnapshot.isSoftwareName(d.name, d.description),
            memoryFreeBytes: d.memoryFreeBytes,
            memoryTotalBytes: d.memoryTotalBytes,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<String> getAvailableBackends() => _ensure().getAvailableBackends();

  @override
  Future<String> getBackendName() => _ensure().getBackendName();

  @override
  Future<int?> getResolvedGpuLayers() => _ensure().getResolvedGpuLayers();

  @override
  Future<llamadart.BackendPerfContextData?> getPerformanceContext() =>
      _ensure().getPerformanceContext();

  @override
  Stream<llamadart.LlamaCompletionChunk> createStream(
    List<llamadart.LlamaChatMessage> messages, {
    required llamadart.GenerationParams params,
    required bool enableThinking,
  }) {
    return _ensure().create(
      messages,
      params: params,
      enableThinking: enableThinking,
    );
  }

  @override
  void cancelGeneration() {
    _engine?.cancelGeneration();
  }
}

/// Real llama.cpp inference engine backed by `llamadart` native assets
/// (runs inside a worker isolate on Android arm64-v8a / x86_64 with CPU and
/// optional Vulkan GPU offload).
class LlamaEngine implements LlmEngine {
  final LlamaNativeAdapter _adapter;
  String? _loadedModelPath;
  String? _loadedConfigSignature;
  InferenceLoadResult? _lastLoadResult;
  InferencePerfMetrics? _lastPerfMetrics;
  double? _lastTps;
  bool _stopRequested = false;

  LlamaEngine({LlamaNativeAdapter? adapter})
      : _adapter = adapter ?? _LlamadartNativeAdapter();

  @override
  bool get isLoaded => _adapter.isReady && _loadedModelPath != null;

  @override
  String? get loadedModelPath => _loadedModelPath;

  @override
  double? get lastTokensPerSecond => _lastTps;

  @override
  String? get loadedConfigSignature => _loadedConfigSignature;

  @override
  InferenceLoadResult? get lastLoadResult => _lastLoadResult;

  @override
  InferencePerfMetrics? get lastPerfMetrics => _lastPerfMetrics;

  static int recommendedThreads() {
    final cores = Platform.numberOfProcessors;
    final computed = cores - 2;
    return computed < 2 ? 2 : computed;
  }

  @override
  Future<ComputeProbeResult> probeComputeDevices() async {
    try {
      final devices = await _adapter.listVulkanDevices();
      String summary = 'CPU';
      try {
        summary = await _adapter.getAvailableBackends();
      } catch (_) {}

      final hardwareVulkan = devices
          .where(
            (d) =>
                d.backendName.toLowerCase().contains('vulkan') &&
                !d.isSoftwareRenderer,
          )
          .toList();

      if (hardwareVulkan.isNotEmpty) {
        return ComputeProbeResult(
          vulkanAvailable: true,
          devices: devices,
          availableBackendsSummary: summary,
        );
      }

      final hasOnlySoftware = devices.any(
        (d) =>
            d.backendName.toLowerCase().contains('vulkan') &&
            d.isSoftwareRenderer,
      );
      return ComputeProbeResult(
        vulkanAvailable: false,
        devices: devices,
        availableBackendsSummary: summary,
        unavailabilityReasonPt: hasOnlySoftware
            ? 'Apenas renderizador Vulkan por software detectado (SwiftShader/Lavapipe); usando CPU.'
            : 'Nenhuma GPU Vulkan compatível detectada neste aparelho.',
      );
    } catch (e) {
      AppLogger.warn(
        'LlamaEngine',
        'Vulkan device probing unavailable; falling back to CPU probe ($e)',
      );
      return const ComputeProbeResult(
        vulkanAvailable: false,
        availableBackendsSummary: 'CPU',
        unavailabilityReasonPt:
            'Driver Vulkan indisponível neste dispositivo — operando em CPU.',
      );
    }
  }

  @override
  Future<void> load(
    String modelPath, {
    required int contextLength,
    int? threads,
    InferenceComputeConfig? computeConfig,
  }) async {
    final file = File(modelPath);
    if (!await file.exists()) {
      throw LoriException(
        code: 'MODEL_FILE_MISSING',
        messagePt:
            'Arquivo do modelo não encontrado em "$modelPath". Baixe o modelo novamente na tela de Modelos.',
      );
    }

    final effectiveConfig = computeConfig ?? const InferenceComputeConfig();
    final targetSignature = '${effectiveConfig.signature}:ctx=$contextLength';

    if (_adapter.isReady &&
        _loadedModelPath == modelPath &&
        _loadedConfigSignature == targetSignature) {
      return;
    }

    if (_adapter.isReady) {
      await _adapter.unloadModel();
      _loadedModelPath = null;
      _loadedConfigSignature = null;
    }

    final effectiveThreads =
        threads ?? effectiveConfig.threads ?? recommendedThreads();
    final loadSw = Stopwatch()..start();

    // CPU explicit mode or 0 GPU layers: strict CPU execution.
    if (effectiveConfig.mode == ComputeBackendMode.cpu ||
        effectiveConfig.gpuLayers == 0) {
      await _loadStrictCpu(
        modelPath: modelPath,
        contextLength: contextLength,
        threads: effectiveThreads,
        requestedMode: effectiveConfig.mode,
        targetSignature: targetSignature,
        loadSw: loadSw,
        fallbackTriggered: false,
      );
      return;
    }

    final requestedLayers = effectiveConfig.gpuLayers < 0
        ? llamadart.ModelParams.maxGpuLayers
        : effectiveConfig.gpuLayers;

    if (effectiveConfig.mode == ComputeBackendMode.auto) {
      final probe = await probeComputeDevices();
      if (!probe.vulkanAvailable) {
        await _loadStrictCpu(
          modelPath: modelPath,
          contextLength: contextLength,
          threads: effectiveThreads,
          requestedMode: ComputeBackendMode.auto,
          targetSignature: targetSignature,
          loadSw: loadSw,
          fallbackTriggered: false,
        );
        return;
      }

      await _tryVulkanWithCpuFallback(
        modelPath: modelPath,
        contextLength: contextLength,
        threads: effectiveThreads,
        requestedMode: ComputeBackendMode.auto,
        device: llamadart.ComputeDevice.auto,
        requestedLayers: requestedLayers,
        gpuDeviceName: probe.primaryHardwareVulkanDevice?.displayLabel,
        targetSignature: targetSignature,
        loadSw: loadSw,
      );
      return;
    }

    // Explicit Vulkan mode: require GPU first, falling back cleanly to CPU on error.
    final probe = await probeComputeDevices();
    await _tryVulkanWithCpuFallback(
      modelPath: modelPath,
      contextLength: contextLength,
      threads: effectiveThreads,
      requestedMode: ComputeBackendMode.vulkan,
      device: llamadart.ComputeDevice.gpu,
      requestedLayers: requestedLayers,
      gpuDeviceName: probe.primaryHardwareVulkanDevice?.displayLabel,
      targetSignature: targetSignature,
      loadSw: loadSw,
    );
  }

  Future<void> _tryVulkanWithCpuFallback({
    required String modelPath,
    required int contextLength,
    required int threads,
    required ComputeBackendMode requestedMode,
    required llamadart.ComputeDevice device,
    required int requestedLayers,
    required String? gpuDeviceName,
    required String targetSignature,
    required Stopwatch loadSw,
  }) async {
    try {
      await _adapter.loadModel(
        modelPath,
        contextSize: contextLength,
        threads: threads,
        device: device,
        preferredBackend: llamadart.GpuBackend.vulkan,
        gpuLayers: requestedLayers,
      );

      final resolvedBackend = await _safeGetBackendName();
      final resolvedLayers =
          await _safeGetResolvedGpuLayers() ?? requestedLayers;
      final effectiveIsVulkan =
          resolvedBackend.toLowerCase().contains('vulkan') &&
              resolvedLayers > 0;

      loadSw.stop();
      _loadedModelPath = modelPath;
      _loadedConfigSignature = targetSignature;
      _lastLoadResult = InferenceLoadResult(
        requestedMode: requestedMode,
        effectiveBackend: effectiveIsVulkan ? 'Vulkan' : resolvedBackend,
        resolvedGpuLayers: effectiveIsVulkan ? resolvedLayers : 0,
        fallbackTriggered: !effectiveIsVulkan,
        fallbackReasonPt: effectiveIsVulkan
            ? null
            : 'Vulkan não pôde alocar camadas para este modelo; operando em CPU.',
        loadMs: loadSw.elapsedMilliseconds.toDouble(),
        gpuDeviceName: effectiveIsVulkan ? gpuDeviceName : null,
      );
      AppLogger.info(
        'LlamaEngine',
        'Native GGUF loaded ($modelPath, ctx=$contextLength, threads=$threads, '
            'backend=${_lastLoadResult!.effectiveBackend}, '
            'gpuLayers=${_lastLoadResult!.resolvedGpuLayers})',
      );
    } catch (e) {
      AppLogger.warn(
        'LlamaEngine',
        'Vulkan load failed ($e); cleaning up and falling back to CPU',
      );
      try {
        await _adapter.unloadModel();
      } catch (_) {}

      await _loadStrictCpu(
        modelPath: modelPath,
        contextLength: contextLength,
        threads: threads,
        requestedMode: requestedMode,
        targetSignature: targetSignature,
        loadSw: loadSw,
        fallbackTriggered: true,
        fallbackReasonPt: _friendlyVulkanFallbackReason(e),
      );
    }
  }

  Future<void> _loadStrictCpu({
    required String modelPath,
    required int contextLength,
    required int threads,
    required ComputeBackendMode requestedMode,
    required String targetSignature,
    required Stopwatch loadSw,
    required bool fallbackTriggered,
    String? fallbackReasonPt,
  }) async {
    try {
      await _adapter.loadModel(
        modelPath,
        contextSize: contextLength,
        threads: threads,
        device: llamadart.ComputeDevice.cpu,
        preferredBackend: llamadart.GpuBackend.cpu,
        gpuLayers: 0,
      );
      loadSw.stop();
      _loadedModelPath = modelPath;
      _loadedConfigSignature = targetSignature;
      _lastLoadResult = InferenceLoadResult(
        requestedMode: requestedMode,
        effectiveBackend: 'CPU',
        resolvedGpuLayers: 0,
        fallbackTriggered: fallbackTriggered,
        fallbackReasonPt: fallbackReasonPt,
        loadMs: loadSw.elapsedMilliseconds.toDouble(),
      );
      AppLogger.info(
        'LlamaEngine',
        'Native GGUF loaded ($modelPath, ctx=$contextLength, threads=$threads, cpu'
            '${fallbackTriggered ? ', fallback=true' : ''})',
      );
    } catch (e, st) {
      _loadedModelPath = null;
      _loadedConfigSignature = null;
      _lastLoadResult = null;
      AppLogger.error('LlamaEngine', 'Failed to load model $modelPath', e, st);
      final msg = e.toString().toLowerCase();
      if (msg.contains('memory') ||
          msg.contains('alloc') ||
          msg.contains('oom') ||
          msg.contains('out of')) {
        throw LoriException(
          code: 'INSUFFICIENT_MEMORY',
          messagePt:
              'Memória RAM insuficiente para carregar este modelo. Tente baixar um modelo menor, como o Qwen3 0.6B Q4_K_M.',
          cause: e,
        );
      }
      throw LoriException(
        code: 'MODEL_LOAD_FAILED',
        messagePt:
            'Não foi possível carregar o modelo local. Verifique o arquivo ou tente outro modelo.',
        cause: e,
      );
    }
  }

  Future<String> _safeGetBackendName() async {
    try {
      final name = await _adapter.getBackendName();
      return name.trim().isEmpty ? 'CPU' : name.trim();
    } catch (_) {
      return 'CPU';
    }
  }

  Future<int?> _safeGetResolvedGpuLayers() async {
    try {
      return await _adapter.getResolvedGpuLayers();
    } catch (_) {
      return null;
    }
  }

  String _friendlyVulkanFallbackReason(Object error) {
    final lower = error.toString().toLowerCase();
    if (lower.contains('memory') || lower.contains('alloc') || lower.contains('oom')) {
      return 'Memória insuficiente na GPU Vulkan; alternado automaticamente para CPU.';
    }
    if (lower.contains('unsupported') || lower.contains('adreno')) {
      return 'GPU ou driver Vulkan incompatível neste aparelho; operando em CPU.';
    }
    return 'Falha ao inicializar GPU Vulkan; alternado automaticamente para CPU.';
  }

  @override
  Stream<String> generate(List<ChatTurn> turns, GenerationParams params) {
    if (!_adapter.isReady || _loadedModelPath == null) {
      return Stream<String>.error(
        const LoriException(
          code: 'MODEL_NOT_LOADED',
          messagePt:
              'Nenhum modelo carregado na memória. Baixe ou selecione um modelo primeiro.',
        ),
      );
    }

    _stopRequested = false;
    final sw = Stopwatch()..start();
    double? ttftMs;
    int chunkCount = 0;

    final llamaMessages = turns.map((turn) {
      final role = switch (turn.role) {
        MessageRole.system => llamadart.LlamaChatRole.system,
        MessageRole.user => llamadart.LlamaChatRole.user,
        MessageRole.assistant => llamadart.LlamaChatRole.assistant,
      };
      return llamadart.LlamaChatMessage.fromText(
        role: role,
        text: turn.content,
      );
    }).toList();

    final llamaParams = llamadart.GenerationParams(
      maxTokens: params.maxNewTokens,
      temp: params.temperature,
      topP: params.topP,
      penalty: params.repeatPenalty,
      seed: params.seed,
    );

    final rawController = StreamController<String>();

    () async {
      try {
        final stream = _adapter.createStream(
          llamaMessages,
          params: llamaParams,
          enableThinking: !params.disableThinking,
        );

        await for (final chunk in stream) {
          if (_stopRequested) break;

          final choice = chunk.choices.firstOrNull;
          final delta = choice?.delta.content;
          if (delta != null && delta.isNotEmpty) {
            if (ttftMs == null) {
              ttftMs = sw.elapsedMilliseconds.toDouble();
              AppLogger.info(
                'LlamaEngine',
                'Time to first token: ${sw.elapsedMilliseconds} ms',
              );
            }
            chunkCount++;
            if (!rawController.isClosed) {
              rawController.add(delta);
            }
          }

          final usage = chunk.usage;
          if (usage != null &&
              usage.duration != null &&
              usage.duration!.inMilliseconds > 0 &&
              usage.completionTokens > 0) {
            _lastTps =
                usage.completionTokens / (usage.duration!.inMilliseconds / 1000.0);
          }
        }

        sw.stop();
        final perf = await _safeGetPerfContext();
        final loadResult = _lastLoadResult;
        final evalTokens = perf != null && perf.evalTokens > 0
            ? perf.evalTokens
            : chunkCount;
        final evalMs = perf != null && perf.evalMs > 0
            ? perf.evalMs
            : sw.elapsedMilliseconds.toDouble();

        if (perf != null && perf.evalTokens > 0 && perf.evalMs > 0) {
          _lastTps = perf.evalTokens / (perf.evalMs / 1000.0);
        } else if (_lastTps == null &&
            sw.elapsedMilliseconds > 0 &&
            chunkCount > 0) {
          _lastTps = chunkCount / (sw.elapsedMilliseconds / 1000.0);
        }

        _lastPerfMetrics = InferencePerfMetrics(
          loadMs: (perf != null && perf.loadMs > 0)
              ? perf.loadMs
              : (loadResult?.loadMs ?? 0),
          ttftMs: ttftMs ?? sw.elapsedMilliseconds.toDouble(),
          promptTokens: perf?.promptEvalTokens ?? 0,
          promptEvalMs: perf?.promptEvalMs ?? 0,
          evalTokens: evalTokens,
          evalMs: evalMs,
          backendName: loadResult?.effectiveBackend ?? 'CPU',
          resolvedGpuLayers: loadResult?.resolvedGpuLayers ?? 0,
        );

        if (_lastTps != null) {
          AppLogger.info(
            'LlamaEngine',
            'Generation finished: ${_lastTps!.toStringAsFixed(1)} tokens/s '
                '(${loadResult?.effectiveBackend ?? 'CPU'})',
          );
        }
      } catch (e, st) {
        if (!_stopRequested) {
          AppLogger.error('LlamaEngine', 'Generation error', e, st);
          if (!rawController.isClosed) {
            rawController.addError(
              LoriException(
                code: 'GENERATION_FAILED',
                messagePt: 'Erro ao gerar resposta com o modelo local.',
                cause: e,
              ),
            );
          }
        }
      } finally {
        if (!rawController.isClosed) {
          await rawController.close();
        }
      }
    }();

    return ThinkTagFilter.bind(rawController.stream);
  }

  Future<llamadart.BackendPerfContextData?> _safeGetPerfContext() async {
    try {
      return await _adapter.getPerformanceContext();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> stop() async {
    _stopRequested = true;
    _adapter.cancelGeneration();
  }

  @override
  Future<void> unload() async {
    _stopRequested = true;
    _loadedModelPath = null;
    _loadedConfigSignature = null;
    _lastLoadResult = null;
    await _adapter.unloadModel();
  }

  Future<void> dispose() async {
    _stopRequested = true;
    _loadedModelPath = null;
    _loadedConfigSignature = null;
    _lastLoadResult = null;
    await _adapter.dispose();
  }
}
