import 'dart:async';
import 'dart:io';

import 'package:llamadart/llamadart.dart' as llamadart;

import '../core/errors/app_exception.dart';
import '../core/logger/app_logger.dart';
import '../domain/models/chat_models.dart';
import 'llm_engine.dart';
import 'think_tag_filter.dart';

/// Real llama.cpp inference engine backed by `llamadart` native assets
/// (runs inside a worker isolate on Android arm64-v8a / x86_64).
class LlamaEngine implements LlmEngine {
  llamadart.LlamaEngine? _nativeEngine;
  String? _loadedModelPath;
  double? _lastTps;
  bool _stopRequested = false;

  @override
  bool get isLoaded =>
      (_nativeEngine?.isReady ?? false) && _loadedModelPath != null;

  @override
  String? get loadedModelPath => _loadedModelPath;

  @override
  double? get lastTokensPerSecond => _lastTps;

  static int recommendedThreads() {
    final cores = Platform.numberOfProcessors;
    final computed = cores - 2;
    return computed < 2 ? 2 : computed;
  }

  llamadart.LlamaEngine _ensureEngine() {
    return _nativeEngine ??= llamadart.LlamaEngine(llamadart.LlamaBackend());
  }

  @override
  Future<void> load(
    String modelPath, {
    required int contextLength,
    int? threads,
  }) async {
    final file = File(modelPath);
    if (!await file.exists()) {
      throw LoriException(
        code: 'MODEL_FILE_MISSING',
        messagePt:
            'Arquivo do modelo não encontrado em "$modelPath". Baixe o modelo novamente na tela de Modelos.',
      );
    }

    final engine = _ensureEngine();
    if (engine.isReady) {
      if (_loadedModelPath == modelPath) {
        return;
      }
      await engine.unloadModel();
      _loadedModelPath = null;
    }

    final effectiveThreads = threads ?? recommendedThreads();

    try {
      await engine.setModel(
        llamadart.LlamaModel(llamadart.ModelSource.path(modelPath)),
        params: llamadart.ModelParams(
          contextSize: contextLength,
          numberOfThreads: effectiveThreads,
          numberOfThreadsBatch: effectiveThreads,
          gpuLayers: 0,
          device: llamadart.ComputeDevice.cpu,
        ),
      );
      _loadedModelPath = modelPath;
      AppLogger.info(
        'LlamaEngine',
        'Native GGUF loaded ($modelPath, ctx=$contextLength, threads=$effectiveThreads, cpu)',
      );
    } catch (e, st) {
      _loadedModelPath = null;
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

  @override
  Stream<String> generate(List<ChatTurn> turns, GenerationParams params) {
    final engine = _nativeEngine;
    if (engine == null || !engine.isReady || _loadedModelPath == null) {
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
    bool loggedFirstToken = false;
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
    );

    final rawController = StreamController<String>();

    () async {
      try {
        final stream = engine.create(
          llamaMessages,
          params: llamaParams,
          enableThinking: !params.disableThinking,
        );

        await for (final chunk in stream) {
          if (_stopRequested) break;

          final choice = chunk.choices.firstOrNull;
          final delta = choice?.delta.content;
          if (delta != null && delta.isNotEmpty) {
            if (!loggedFirstToken) {
              loggedFirstToken = true;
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
        if (_lastTps == null && sw.elapsedMilliseconds > 0 && chunkCount > 0) {
          _lastTps = chunkCount / (sw.elapsedMilliseconds / 1000.0);
        }
        if (_lastTps != null) {
          AppLogger.info(
            'LlamaEngine',
            'Generation finished: ${_lastTps!.toStringAsFixed(1)} tokens/s',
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

  @override
  Future<void> stop() async {
    _stopRequested = true;
    _nativeEngine?.cancelGeneration();
  }

  @override
  Future<void> unload() async {
    _stopRequested = true;
    _loadedModelPath = null;
    if (_nativeEngine != null) {
      await _nativeEngine!.unloadModel();
    }
  }

  Future<void> dispose() async {
    _stopRequested = true;
    _loadedModelPath = null;
    if (_nativeEngine != null) {
      await _nativeEngine!.dispose();
      _nativeEngine = null;
    }
  }
}
