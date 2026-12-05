/// Backend execution preference for local GGUF inference.
enum ComputeBackendMode {
  auto(
    'auto',
    'Automático',
    'Usa GPU Vulkan se compatível e segura, com fallback automático para CPU.',
  ),
  cpu(
    'cpu',
    'Somente CPU',
    'Executa 100% na CPU. Máxima estabilidade e menor aquecimento.',
  ),
  vulkan(
    'vulkan',
    'GPU Vulkan',
    'Prioriza GPU Vulkan (total ou híbrido) com fallback seguro para CPU se falhar.',
  );

  final String storageKey;
  final String labelPt;
  final String descriptionPt;

  const ComputeBackendMode(
    this.storageKey,
    this.labelPt,
    this.descriptionPt,
  );

  static ComputeBackendMode fromStorage(String? raw) {
    final norm = (raw ?? '').trim().toLowerCase();
    for (final mode in ComputeBackendMode.values) {
      if (mode.storageKey == norm) return mode;
    }
    return ComputeBackendMode.auto;
  }
}

/// Persistent `app_settings` keys for compute acceleration and crash sentinel.
abstract final class ComputeSettingsKeys {
  static const String backendMode = 'compute_backend_mode';
  static const String gpuLayers = 'compute_gpu_layers';
  static const String vulkanLoadSentinel = 'vulkan_load_sentinel';
  static const String vulkanBlockedReason = 'vulkan_blocked_reason';
  static const String showChatStats = 'show_chat_stats';
}

/// Immutable compute configuration passed to [LlmEngine.load].
class InferenceComputeConfig {
  final ComputeBackendMode mode;

  /// Number of layers to offload to GPU:
  /// - `-1`: automatic / all compatible layers (`ModelParams.maxGpuLayers`)
  /// - `0`: zero GPU layers (CPU only)
  /// - `1..99`: exact hybrid CPU + GPU layer split
  final int gpuLayers;

  /// Optional explicit CPU thread override (`null` = `LlamaEngine.recommendedThreads()`).
  final int? threads;

  const InferenceComputeConfig({
    this.mode = ComputeBackendMode.auto,
    this.gpuLayers = -1,
    this.threads,
  });

  /// Stable signature used to detect when an already-loaded model must be
  /// reloaded because compute settings changed.
  String get signature => '${mode.storageKey}:$gpuLayers:${threads ?? 0}';

  bool get isAutomaticGpuLayers => gpuLayers < 0;

  InferenceComputeConfig copyWith({
    ComputeBackendMode? mode,
    int? gpuLayers,
    int? threads,
    bool clearThreads = false,
  }) {
    return InferenceComputeConfig(
      mode: mode ?? this.mode,
      gpuLayers: gpuLayers ?? this.gpuLayers,
      threads: clearThreads ? null : (threads ?? this.threads),
    );
  }

  factory InferenceComputeConfig.fromSettings(Map<String, String> settings) {
    final mode =
        ComputeBackendMode.fromStorage(settings[ComputeSettingsKeys.backendMode]);
    final parsedLayers =
        int.tryParse((settings[ComputeSettingsKeys.gpuLayers] ?? '').trim());
    final layers = parsedLayers == null
        ? -1
        : parsedLayers.clamp(-1, 999);
    return InferenceComputeConfig(mode: mode, gpuLayers: layers);
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is InferenceComputeConfig && other.signature == signature);
  }

  @override
  int get hashCode => signature.hashCode;
}

/// Normalized GPU / compute device snapshot reported by the inference backend.
class GpuDeviceSnapshot {
  final String name;
  final String description;
  final String backendName;
  final bool isSoftwareRenderer;
  final int memoryFreeBytes;
  final int memoryTotalBytes;

  const GpuDeviceSnapshot({
    required this.name,
    required this.description,
    required this.backendName,
    required this.isSoftwareRenderer,
    this.memoryFreeBytes = 0,
    this.memoryTotalBytes = 0,
  });

  static bool isSoftwareName(String name, String description) {
    final combined = '$name $description'.toLowerCase();
    return combined.contains('swiftshader') ||
        combined.contains('llvmpipe') ||
        combined.contains('lavapipe') ||
        combined.contains('software');
  }

  String get displayLabel =>
      description.trim().isNotEmpty ? description.trim() : name.trim();
}

/// Hardware Vulkan availability and enumerated devices.
class ComputeProbeResult {
  final bool vulkanAvailable;
  final List<GpuDeviceSnapshot> devices;
  final String availableBackendsSummary;
  final String? unavailabilityReasonPt;

  const ComputeProbeResult({
    required this.vulkanAvailable,
    this.devices = const [],
    this.availableBackendsSummary = 'CPU',
    this.unavailabilityReasonPt,
  });

  GpuDeviceSnapshot? get primaryHardwareVulkanDevice {
    for (final d in devices) {
      if (d.backendName.toLowerCase().contains('vulkan') &&
          !d.isSoftwareRenderer) {
        return d;
      }
    }
    return null;
  }
}

/// Outcome of loading a model with [InferenceComputeConfig].
class InferenceLoadResult {
  final ComputeBackendMode requestedMode;
  final String effectiveBackend;
  final int resolvedGpuLayers;
  final bool fallbackTriggered;
  final String? fallbackReasonPt;
  final double loadMs;
  final String? gpuDeviceName;

  const InferenceLoadResult({
    required this.requestedMode,
    required this.effectiveBackend,
    required this.resolvedGpuLayers,
    this.fallbackTriggered = false,
    this.fallbackReasonPt,
    this.loadMs = 0,
    this.gpuDeviceName,
  });

  bool get isVulkanActive =>
      effectiveBackend.toLowerCase().contains('vulkan') &&
      resolvedGpuLayers > 0;

  String get compactBadgeLabel {
    if (isVulkanActive) {
      return 'Vulkan • $resolvedGpuLayers cam.';
    }
    if (fallbackTriggered) {
      return 'Auto → CPU';
    }
    if (requestedMode == ComputeBackendMode.auto &&
        effectiveBackend.toUpperCase() == 'CPU') {
      return 'CPU (Auto)';
    }
    return effectiveBackend.isEmpty ? 'CPU' : effectiveBackend;
  }
}

/// Per-generation performance snapshot collected from native llama.cpp counters.
class InferencePerfMetrics {
  final double loadMs;
  final double ttftMs;
  final int promptTokens;
  final double promptEvalMs;
  final int evalTokens;
  final double evalMs;
  final String backendName;
  final int resolvedGpuLayers;

  const InferencePerfMetrics({
    required this.loadMs,
    required this.ttftMs,
    required this.promptTokens,
    required this.promptEvalMs,
    required this.evalTokens,
    required this.evalMs,
    required this.backendName,
    required this.resolvedGpuLayers,
  });

  double get promptTokensPerSec =>
      promptEvalMs > 0 ? (promptTokens / (promptEvalMs / 1000.0)) : 0.0;

  double get evalTokensPerSec =>
      evalMs > 0 ? (evalTokens / (evalMs / 1000.0)) : 0.0;
}
