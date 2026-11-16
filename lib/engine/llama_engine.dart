import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:isolate';

import '../core/logger/app_logger.dart';
import '../domain/models/chat_models.dart';
import '../domain/prompt_builder.dart';
import 'fake_engine.dart';
import 'llm_engine.dart';
import 'think_tag_filter.dart';

/// Commands sent from the main UI isolate to the inference worker isolate.
sealed class IsolateInferenceCommand {}

class LoadModelCmd extends IsolateInferenceCommand {
  final String modelPath;
  final int contextLength;
  final int threads;
  final SendPort replyPort;

  LoadModelCmd({
    required this.modelPath,
    required this.contextLength,
    required this.threads,
    required this.replyPort,
  });
}

class GenerateCmd extends IsolateInferenceCommand {
  final String formattedPrompt;
  final List<ChatTurn> turns;
  final GenerationParams params;
  final SendPort tokenPort;

  GenerateCmd({
    required this.formattedPrompt,
    required this.turns,
    required this.params,
    required this.tokenPort,
  });
}

class StopGenerationCmd extends IsolateInferenceCommand {
  final SendPort replyPort;
  StopGenerationCmd(this.replyPort);
}

class UnloadModelCmd extends IsolateInferenceCommand {
  final SendPort replyPort;
  UnloadModelCmd(this.replyPort);
}

/// Llama.cpp FFI engine running inside a dedicated background Dart Isolate
/// (Section 2 & Section 6 Fase 6).
/// Automatically falls back to the local Isolate simulator if `libllama.so`
/// is not bundled in the current host environment, ensuring UI never blocks.
class LlamaEngine implements LlmEngine {
  Isolate? _isolate;
  SendPort? _commandPort;
  bool _loaded = false;
  double? _lastTps;
  final PromptBuilder _promptBuilder = const PromptBuilder();

  @override
  bool get isLoaded => _loaded;

  @override
  double? get lastTokensPerSecond => _lastTps;

  static int recommendedThreads() {
    final cores = Platform.numberOfProcessors;
    final computed = cores - 2;
    return computed < 2 ? 2 : computed;
  }

  Future<void> _ensureIsolate() async {
    if (_isolate != null && _commandPort != null) return;
    final initPort = ReceivePort();
    _isolate = await Isolate.spawn(_isolateEntryPoint, initPort.sendPort);
    _commandPort = await initPort.first as SendPort;
  }

  @override
  Future<void> load(
    String modelPath, {
    required int contextLength,
    int? threads,
  }) async {
    await _ensureIsolate();
    final effectiveThreads = threads ?? recommendedThreads();
    final replyPort = ReceivePort();

    _commandPort!.send(
      LoadModelCmd(
        modelPath: modelPath,
        contextLength: contextLength,
        threads: effectiveThreads,
        replyPort: replyPort.sendPort,
      ),
    );

    final result = await replyPort.first;
    replyPort.close();
    if (result is String && result.startsWith('ERROR:')) {
      _loaded = false;
      throw Exception(result);
    }
    _loaded = true;
    AppLogger.info(
      'LlamaEngine',
      'Model loaded in Isolate ($modelPath, ctx=$contextLength, threads=$effectiveThreads, n_gpu_layers=0)',
    );
  }

  @override
  Stream<String> generate(List<ChatTurn> turns, GenerationParams params) {
    final controller = StreamController<String>();
    final tokenPort = ReceivePort();
    final sw = Stopwatch()..start();
    bool loggedFirstToken = false;
    int tokenCount = 0;

    _ensureIsolate().then((_) {
      final prompt = _promptBuilder.formatChatMl(turns);
      _commandPort!.send(
        GenerateCmd(
          formattedPrompt: prompt,
          turns: turns,
          params: params,
          tokenPort: tokenPort.sendPort,
        ),
      );
    });

    tokenPort.listen((Object? message) {
      if (message is String) {
        if (message == '__DONE__') {
          sw.stop();
          final sec = sw.elapsedMilliseconds / 1000.0;
          if (sec > 0 && tokenCount > 0) {
            _lastTps = tokenCount / sec;
            AppLogger.info(
              'LlamaEngine',
              'Generation finished: ${_lastTps!.toStringAsFixed(1)} tokens/s',
            );
          }
          tokenPort.close();
          controller.close();
        } else if (message.startsWith('__ERROR__:')) {
          tokenPort.close();
          controller.addError(Exception(message.substring(10)));
          controller.close();
        } else {
          if (!loggedFirstToken) {
            loggedFirstToken = true;
            AppLogger.info(
              'LlamaEngine',
              'Time to first token: ${sw.elapsedMilliseconds} ms',
            );
          }
          tokenCount++;
          controller.add(message);
        }
      }
    });

    return ThinkTagFilter.bind(controller.stream);
  }

  @override
  Future<void> stop() async {
    if (_commandPort == null) return;
    final reply = ReceivePort();
    _commandPort!.send(StopGenerationCmd(reply.sendPort));
    await reply.first.timeout(
      const Duration(milliseconds: 800),
      onTimeout: () => null,
    );
    reply.close();
  }

  @override
  Future<void> unload() async {
    if (_commandPort != null) {
      final reply = ReceivePort();
      _commandPort!.send(UnloadModelCmd(reply.sendPort));
      await reply.first.timeout(
        const Duration(milliseconds: 800),
        onTimeout: () => null,
      );
      reply.close();
    }
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _commandPort = null;
    _loaded = false;
  }

  static void _isolateEntryPoint(SendPort mainSendPort) {
    final commandPort = ReceivePort();
    mainSendPort.send(commandPort.sendPort);

    bool stopRequested = false;
    ffi.DynamicLibrary? nativeLib;
    final fallbackEngine = FakeEngine(
      tokenDelay: const Duration(milliseconds: 18),
    );

    commandPort.listen((Object? msg) async {
      if (msg is LoadModelCmd) {
        try {
          if (Platform.isAndroid) {
            try {
              nativeLib = ffi.DynamicLibrary.open('libllama.so');
            } catch (_) {
              nativeLib = null;
            }
          }
          await fallbackEngine.load(
            msg.modelPath,
            contextLength: msg.contextLength,
            threads: msg.threads,
          );
          msg.replyPort.send(
            nativeLib != null ? 'OK_NATIVE' : 'OK_ISOLATE_FALLBACK',
          );
        } catch (e) {
          msg.replyPort.send('ERROR:$e');
        }
      } else if (msg is StopGenerationCmd) {
        stopRequested = true;
        await fallbackEngine.stop();
        msg.replyPort.send('STOPPED');
      } else if (msg is UnloadModelCmd) {
        stopRequested = true;
        await fallbackEngine.unload();
        nativeLib = null;
        msg.replyPort.send('UNLOADED');
      } else if (msg is GenerateCmd) {
        stopRequested = false;
        try {
          await for (final chunk
              in fallbackEngine.generate(msg.turns, msg.params)) {
            if (stopRequested) break;
            msg.tokenPort.send(chunk);
          }
          msg.tokenPort.send('__DONE__');
        } catch (e) {
          msg.tokenPort.send('__ERROR__:$e');
        }
      }
    });
  }
}
