import '../domain/models/chat_models.dart';

abstract class LlmEngine {
  Future<void> load(
    String modelPath, {
    required int contextLength,
    int? threads,
  });

  Stream<String> generate(List<ChatTurn> turns, GenerationParams params);

  Future<void> stop();

  Future<void> unload();

  bool get isLoaded;

  String? get loadedModelPath;

  double? get lastTokensPerSecond;
}
