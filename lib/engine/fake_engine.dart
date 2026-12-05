import 'dart:async';
import '../domain/models/chat_models.dart';
import 'compute_config.dart';
import 'llm_engine.dart';
import 'think_tag_filter.dart';

/// Deterministic offline fake engine used for tests, golden verification,
/// and fallback when native libllama.so is not yet attached on host desktop.
class FakeEngine implements LlmEngine {
  bool _loaded = false;
  String? _loadedModelPath;
  String? _loadedConfigSignature;
  InferenceLoadResult? _lastLoadResult;
  InferencePerfMetrics? _lastPerfMetrics;
  bool _cancelled = false;
  double? _lastTps;
  final Duration tokenDelay;
  final String Function(List<ChatTurn> turns)? customResponder;
  final ComputeProbeResult? fakeProbeResult;
  final bool simulateVulkanFailure;

  FakeEngine({
    this.tokenDelay = const Duration(milliseconds: 12),
    this.customResponder,
    this.fakeProbeResult,
    this.simulateVulkanFailure = false,
  });

  @override
  bool get isLoaded => _loaded;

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

  @override
  Future<ComputeProbeResult> probeComputeDevices() async {
    if (fakeProbeResult != null) return fakeProbeResult!;
    return const ComputeProbeResult(
      vulkanAvailable: false,
      availableBackendsSummary: 'CPU (Fake)',
      unavailabilityReasonPt: 'Ambiente simulado sem GPU Vulkan real.',
    );
  }

  @override
  Future<void> load(
    String modelPath, {
    required int contextLength,
    int? threads,
    InferenceComputeConfig? computeConfig,
  }) async {
    final cfg = computeConfig ?? const InferenceComputeConfig();
    _loaded = true;
    _loadedModelPath = modelPath;
    _loadedConfigSignature = '${cfg.signature}:ctx=$contextLength';

    final probe = await probeComputeDevices();
    final wantsVulkan = cfg.mode == ComputeBackendMode.vulkan ||
        (cfg.mode == ComputeBackendMode.auto && probe.vulkanAvailable);

    if (!wantsVulkan || cfg.gpuLayers == 0) {
      _lastLoadResult = InferenceLoadResult(
        requestedMode: cfg.mode,
        effectiveBackend: 'CPU',
        resolvedGpuLayers: 0,
        loadMs: 45,
      );
      return;
    }

    if (simulateVulkanFailure || !probe.vulkanAvailable) {
      _lastLoadResult = InferenceLoadResult(
        requestedMode: cfg.mode,
        effectiveBackend: 'CPU',
        resolvedGpuLayers: 0,
        fallbackTriggered: true,
        fallbackReasonPt:
            'GPU Vulkan simulada indisponível; alternado para CPU.',
        loadMs: 60,
      );
      return;
    }

    final layers = cfg.gpuLayers < 0 ? 28 : cfg.gpuLayers;
    _lastLoadResult = InferenceLoadResult(
      requestedMode: cfg.mode,
      effectiveBackend: 'Vulkan',
      resolvedGpuLayers: layers,
      loadMs: 35,
      gpuDeviceName: probe.primaryHardwareVulkanDevice?.displayLabel,
    );
  }

  @override
  Stream<String> generate(List<ChatTurn> turns, GenerationParams params) {
    _cancelled = false;
    final rawStream = _rawTokenStream(turns, params);
    return ThinkTagFilter.bind(rawStream);
  }

  Stream<String> _rawTokenStream(
    List<ChatTurn> turns,
    GenerationParams params,
  ) async* {
    if (!_loaded) {
      _loaded = true;
    }

    final sw = Stopwatch()..start();
    double? ttftMs;
    final reply = customResponder != null
        ? customResponder!(turns)
        : _buildContextualPtBrResponse(turns);

    final words = reply.split(' ');
    int emitted = 0;

    for (int i = 0; i < words.length; i++) {
      if (_cancelled) break;
      if (tokenDelay > Duration.zero) {
        await Future<void>.delayed(tokenDelay);
      }
      if (_cancelled) break;
      ttftMs ??= sw.elapsedMilliseconds.toDouble();
      final token = i == 0 ? words[i] : ' ${words[i]}';
      emitted++;
      yield token;
    }

    sw.stop();
    final isVulkan = _lastLoadResult?.isVulkanActive ?? false;
    final evalMs = isVulkan ? 350.0 : 900.0;
    final promptMs = isVulkan ? 220.0 : 650.0;
    final elapsedSec = sw.elapsedMilliseconds / 1000.0;
    if (elapsedSec > 0 && emitted > 0) {
      _lastTps = emitted / elapsedSec;
    } else {
      _lastTps = isVulkan ? 32.0 : 18.5;
    }

    _lastPerfMetrics = InferencePerfMetrics(
      loadMs: _lastLoadResult?.loadMs ?? 45,
      ttftMs: ttftMs ?? (isVulkan ? 120.0 : 320.0),
      promptTokens: 160,
      promptEvalMs: promptMs,
      evalTokens: emitted > 0 ? emitted : 24,
      evalMs: evalMs,
      backendName: _lastLoadResult?.effectiveBackend ?? 'CPU',
      resolvedGpuLayers: _lastLoadResult?.resolvedGpuLayers ?? 0,
    );
  }

  String _buildContextualPtBrResponse(List<ChatTurn> turns) {
    final userTurns = turns.where((t) => t.role == MessageRole.user).toList();
    final lastMsg =
        userTurns.isNotEmpty ? userTurns.last.content.toLowerCase().trim() : '';

    if (lastMsg.contains('quem é você') ||
        lastMsg.contains('quem e voce') ||
        lastMsg.contains('qual seu nome') ||
        lastMsg.contains('qual é o seu nome')) {
      return 'Eu sou a Lori, sua assistente virtual local! Rodo 100% offline direto no seu Android para ajudar com conversas, alarmes, timers, tarefas, agenda e cálculos.';
    }

    if (lastMsg.contains('olá') ||
        lastMsg.contains('ola') ||
        lastMsg.contains('oi') ||
        lastMsg.contains('bom dia') ||
        lastMsg.contains('boa tarde') ||
        lastMsg.contains('boa noite')) {
      return 'Oi! Eu sou a Lori. Como posso ajudar você hoje? Posso criar alarmes, iniciar timers, anotar tarefas ou conversar sobre qualquer assunto!';
    }

    return '<think>Raciocínio interno que deve ser filtrado.</think>'
        'Entendi! Como sou a Lori, sua assistente local que roda no seu aparelho, posso ajudar você com isso de forma rápida e privada.';
  }

  @override
  Future<void> stop() async {
    _cancelled = true;
  }

  @override
  Future<void> unload() async {
    _cancelled = true;
    _loaded = false;
    _loadedModelPath = null;
    _loadedConfigSignature = null;
    _lastLoadResult = null;
  }
}
