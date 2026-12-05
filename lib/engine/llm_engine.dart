import '../domain/models/chat_models.dart';
import 'compute_config.dart';

abstract class LlmEngine {
  Future<void> load(
    String modelPath, {
    required int contextLength,
    int? threads,
    InferenceComputeConfig? computeConfig,
  });

  Stream<String> generate(List<ChatTurn> turns, GenerationParams params);

  Future<void> stop();

  Future<void> unload();

  bool get isLoaded;

  String? get loadedModelPath;

  double? get lastTokensPerSecond;

  String? get loadedConfigSignature;

  InferenceLoadResult? get lastLoadResult;

  InferencePerfMetrics? get lastPerfMetrics;

  Future<ComputeProbeResult> probeComputeDevices();
}
