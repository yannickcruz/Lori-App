import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart' as llamadart;
import 'package:lori/data/telemetry/device_telemetry_service.dart';
import 'package:lori/domain/models/chat_models.dart';
import 'package:lori/engine/compute_config.dart';
import 'package:lori/engine/llama_engine.dart';

void main() {
  group('Etapa 1: ComputeBackendMode & InferenceComputeConfig', () {
    test('ComputeBackendMode.fromStorage handles known and unknown values', () {
      expect(ComputeBackendMode.fromStorage('auto'), ComputeBackendMode.auto);
      expect(ComputeBackendMode.fromStorage('CPU'), ComputeBackendMode.cpu);
      expect(
        ComputeBackendMode.fromStorage('vulkan'),
        ComputeBackendMode.vulkan,
      );
      expect(ComputeBackendMode.fromStorage(null), ComputeBackendMode.auto);
      expect(ComputeBackendMode.fromStorage('unknown'), ComputeBackendMode.auto);
    });

    test('InferenceComputeConfig parses settings map and computes signature', () {
      final def = InferenceComputeConfig.fromSettings(const {});
      expect(def.mode, ComputeBackendMode.auto);
      expect(def.gpuLayers, -1);
      expect(def.isAutomaticGpuLayers, isTrue);
      expect(def.signature, 'auto:-1:0');

      final hybrid = InferenceComputeConfig.fromSettings(const {
        ComputeSettingsKeys.backendMode: 'vulkan',
        ComputeSettingsKeys.gpuLayers: '16',
      });
      expect(hybrid.mode, ComputeBackendMode.vulkan);
      expect(hybrid.gpuLayers, 16);
      expect(hybrid.isAutomaticGpuLayers, isFalse);
      expect(hybrid.signature, 'vulkan:16:0');

      expect(def == hybrid, isFalse);
    });

    test('GpuDeviceSnapshot detects software Vulkan renderers', () {
      expect(
        GpuDeviceSnapshot.isSoftwareName('Vulkan0', 'SwiftShader Device'),
        isTrue,
      );
      expect(
        GpuDeviceSnapshot.isSoftwareName('Vulkan0', 'llvmpipe (LLVM 17.0)'),
        isTrue,
      );
      expect(
        GpuDeviceSnapshot.isSoftwareName('Vulkan0', 'Adreno (TM) 740'),
        isFalse,
      );
      expect(
        GpuDeviceSnapshot.isSoftwareName('Vulkan0', 'Samsung Xclipse 940'),
        isFalse,
      );
    });

    test('InferenceLoadResult compactBadgeLabel and InferencePerfMetrics rates', () {
      const vulkanRes = InferenceLoadResult(
        requestedMode: ComputeBackendMode.vulkan,
        effectiveBackend: 'Vulkan',
        resolvedGpuLayers: 24,
        loadMs: 320,
      );
      expect(vulkanRes.isVulkanActive, isTrue);
      expect(vulkanRes.compactBadgeLabel, 'Vulkan • 24 cam.');

      const fallbackRes = InferenceLoadResult(
        requestedMode: ComputeBackendMode.vulkan,
        effectiveBackend: 'CPU',
        resolvedGpuLayers: 0,
        fallbackTriggered: true,
        fallbackReasonPt: 'Driver Vulkan incompatível.',
      );
      expect(fallbackRes.isVulkanActive, isFalse);
      expect(fallbackRes.compactBadgeLabel, 'Auto → CPU');

      const perf = InferencePerfMetrics(
        loadMs: 410,
        ttftMs: 185,
        promptTokens: 200,
        promptEvalMs: 500,
        evalTokens: 120,
        evalMs: 4000,
        backendName: 'Vulkan',
        resolvedGpuLayers: 24,
      );
      expect(perf.promptTokensPerSec, closeTo(400.0, 0.001));
      expect(perf.evalTokensPerSec, closeTo(30.0, 0.001));
    });
  });

  group('Etapa 2: DeviceTelemetryService', () {
    test('Parses Android platform telemetry map and detects throttling', () {
      final snap = DeviceTelemetrySnapshot.fromPlatformMap({
        'processPssKb': 512 * 1024,
        'systemAvailRamMb': 3200,
        'systemTotalRamMb': 8192,
        'batteryTempCelsius': 37.4,
        'thermalStatusCode': 2,
        'thermalStatusLabel': 'Moderada',
        'hasVulkanHardware': true,
        'vulkanVersion': '1.3.256',
        'socModel': 'SM8550',
        'deviceFingerprint': 'Samsung:SM-S918B:35',
      });

      expect(snap.processPssMb, closeTo(512.0, 0.01));
      expect(snap.systemAvailRamMb, 3200);
      expect(snap.systemTotalRamMb, 8192);
      expect(snap.batteryTempCelsius, closeTo(37.4, 0.01));
      expect(snap.thermalStatusCode, 2);
      expect(snap.thermalStatusLabel, 'Moderada');
      expect(snap.isThermallyThrottled, isTrue);
      expect(snap.hasVulkanHardware, isTrue);
      expect(snap.vulkanVersion, '1.3.256');
      expect(snap.socModel, 'SM8550');
      expect(snap.hasDedicatedCpuTemp, isFalse);
      expect(snap.effectiveTempCelsius, closeTo(37.4, 0.01));

      final withCpuTemp = DeviceTelemetrySnapshot.fromPlatformMap({
        'batteryTempCelsius': 35.0,
        'cpuTempCelsius': 44.2,
      });
      expect(withCpuTemp.hasDedicatedCpuTemp, isTrue);
      expect(withCpuTemp.cpuTempCelsius, closeTo(44.2, 0.01));
      expect(withCpuTemp.effectiveTempCelsius, closeTo(44.2, 0.01));
    });

    test('AndroidDeviceTelemetryService falls back safely on non-Android hosts', () async {
      const service = AndroidDeviceTelemetryService(isAndroidOverride: false);
      final snap = await service.getSnapshot();
      expect(snap.hasVulkanHardware, isFalse);
      expect(snap.socModel, isNotEmpty);
    });
  });

  group('Etapa 3: LlamaEngine Vulkan Probe, Hybrid Offload & CPU Fallback', () {
    late Directory tempDir;
    late File dummyModel;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lori_engine_vulkan_');
      dummyModel = File('${tempDir.path}/qwen3-0.6b.gguf')
        ..writeAsBytesSync([0, 1, 2, 3]);
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('Rejects software Vulkan (SwiftShader) in auto mode and runs on CPU', () async {
      final adapter = _FakeNativeAdapter(
        listedDevices: const [
          GpuDeviceSnapshot(
            name: 'Vulkan0',
            description: 'SwiftShader Device (Subzero)',
            backendName: 'vulkan',
            isSoftwareRenderer: true,
          ),
        ],
      );
      final engine = LlamaEngine(adapter: adapter);

      final probe = await engine.probeComputeDevices();
      expect(probe.vulkanAvailable, isFalse);
      expect(probe.unavailabilityReasonPt, contains('SwiftShader'));

      await engine.load(
        dummyModel.path,
        contextLength: 4096,
        computeConfig: const InferenceComputeConfig(mode: ComputeBackendMode.auto),
      );

      expect(adapter.loadCalls.length, 1);
      expect(adapter.loadCalls.single.device, llamadart.ComputeDevice.cpu);
      expect(adapter.loadCalls.single.gpuLayers, 0);
      expect(engine.lastLoadResult?.effectiveBackend, 'CPU');
      expect(engine.lastLoadResult?.fallbackTriggered, isFalse);
    });

    test('Uses hardware Vulkan and hybrid gpuLayers in auto and vulkan modes', () async {
      final adapter = _FakeNativeAdapter(
        listedDevices: const [
          GpuDeviceSnapshot(
            name: 'Vulkan0',
            description: 'Adreno (TM) 740',
            backendName: 'vulkan',
            isSoftwareRenderer: false,
            memoryTotalBytes: 4000 * 1024 * 1024,
          ),
        ],
        backendNameAfterLoad: 'Vulkan',
        resolvedLayersAfterLoad: 16,
      );
      final engine = LlamaEngine(adapter: adapter);

      await engine.load(
        dummyModel.path,
        contextLength: 4096,
        computeConfig: const InferenceComputeConfig(
          mode: ComputeBackendMode.vulkan,
          gpuLayers: 16,
        ),
      );

      expect(adapter.loadCalls.length, 1);
      expect(adapter.loadCalls.single.device, llamadart.ComputeDevice.gpu);
      expect(
        adapter.loadCalls.single.preferredBackend,
        llamadart.GpuBackend.vulkan,
      );
      expect(adapter.loadCalls.single.gpuLayers, 16);
      expect(engine.lastLoadResult?.isVulkanActive, isTrue);
      expect(engine.lastLoadResult?.resolvedGpuLayers, 16);
      expect(engine.lastLoadResult?.gpuDeviceName, 'Adreno (TM) 740');

      // Reloading with identical config is a no-op
      await engine.load(
        dummyModel.path,
        contextLength: 4096,
        computeConfig: const InferenceComputeConfig(
          mode: ComputeBackendMode.vulkan,
          gpuLayers: 16,
        ),
      );
      expect(adapter.loadCalls.length, 1);

      // Switching to CPU triggers unload + reload
      await engine.load(
        dummyModel.path,
        contextLength: 4096,
        computeConfig: const InferenceComputeConfig(
          mode: ComputeBackendMode.cpu,
        ),
      );
      expect(adapter.unloadCount, 1);
      expect(adapter.loadCalls.length, 2);
      expect(adapter.loadCalls.last.device, llamadart.ComputeDevice.cpu);
      expect(adapter.loadCalls.last.gpuLayers, 0);
    });

    test('Falls back cleanly to CPU when Vulkan load throws unsupported error', () async {
      final adapter = _FakeNativeAdapter(
        listedDevices: const [
          GpuDeviceSnapshot(
            name: 'Vulkan0',
            description: 'Samsung Xclipse 920',
            backendName: 'vulkan',
            isSoftwareRenderer: false,
          ),
        ],
        throwOnGpuLoad: llamadart.LlamaUnsupportedException(
          'Vulkan driver rejected device on Android',
        ),
      );
      final engine = LlamaEngine(adapter: adapter);

      await engine.load(
        dummyModel.path,
        contextLength: 4096,
        computeConfig: const InferenceComputeConfig(
          mode: ComputeBackendMode.vulkan,
          gpuLayers: -1,
        ),
      );

      expect(adapter.loadCalls.length, 2);
      expect(adapter.loadCalls.first.device, llamadart.ComputeDevice.gpu);
      expect(adapter.loadCalls.last.device, llamadart.ComputeDevice.cpu);
      expect(adapter.loadCalls.last.gpuLayers, 0);
      expect(engine.isLoaded, isTrue);
      expect(engine.lastLoadResult?.effectiveBackend, 'CPU');
      expect(engine.lastLoadResult?.fallbackTriggered, isTrue);
      expect(engine.lastLoadResult?.fallbackReasonPt, isNotNull);
    });

    test('Collects TTFT and native prompt/eval throughput metrics on generation', () async {
      final adapter = _FakeNativeAdapter(
        listedDevices: const [
          GpuDeviceSnapshot(
            name: 'Vulkan0',
            description: 'Adreno (TM) 750',
            backendName: 'vulkan',
            isSoftwareRenderer: false,
          ),
        ],
        backendNameAfterLoad: 'Vulkan',
        resolvedLayersAfterLoad: 28,
        perfData: const llamadart.BackendPerfContextData(
          loadMs: 280,
          promptEvalMs: 250,
          evalMs: 1000,
          sampleMs: 12,
          promptEvalTokens: 100,
          evalTokens: 40,
          sampleCount: 40,
          reusedGraphs: 1,
        ),
      );
      final engine = LlamaEngine(adapter: adapter);

      await engine.load(
        dummyModel.path,
        contextLength: 4096,
        computeConfig: const InferenceComputeConfig(
          mode: ComputeBackendMode.vulkan,
          gpuLayers: 28,
        ),
      );

      final out = await engine
          .generate(
            const [ChatTurn(role: MessageRole.user, content: 'Oi')],
            const GenerationParams(seed: 42, temperature: 0.0),
          )
          .join();

      expect(out, 'Olá mundo');
      expect(engine.lastTokensPerSecond, closeTo(40.0, 0.01));
      expect(engine.lastPerfMetrics, isNotNull);
      expect(engine.lastPerfMetrics!.promptTokensPerSec, closeTo(400.0, 0.01));
      expect(engine.lastPerfMetrics!.evalTokensPerSec, closeTo(40.0, 0.01));
      expect(engine.lastPerfMetrics!.resolvedGpuLayers, 28);
      expect(engine.lastPerfMetrics!.backendName, 'Vulkan');
      expect(adapter.lastSeed, 42);
    });
  });
}

class _LoadInvocation {
  final llamadart.ComputeDevice device;
  final llamadart.GpuBackend preferredBackend;
  final int gpuLayers;

  const _LoadInvocation({
    required this.device,
    required this.preferredBackend,
    required this.gpuLayers,
  });
}

class _FakeNativeAdapter implements LlamaNativeAdapter {
  final List<GpuDeviceSnapshot> listedDevices;
  final String backendNameAfterLoad;
  final int resolvedLayersAfterLoad;
  final Object? throwOnGpuLoad;
  final llamadart.BackendPerfContextData? perfData;

  bool _ready = false;
  final List<_LoadInvocation> loadCalls = [];
  int unloadCount = 0;
  int? lastSeed;

  _FakeNativeAdapter({
    this.listedDevices = const [],
    this.backendNameAfterLoad = 'CPU',
    this.resolvedLayersAfterLoad = 0,
    this.throwOnGpuLoad,
    this.perfData,
  });

  @override
  bool get isReady => _ready;

  @override
  Future<void> loadModel(
    String modelPath, {
    required int contextSize,
    required int threads,
    required llamadart.ComputeDevice device,
    required llamadart.GpuBackend preferredBackend,
    required int gpuLayers,
  }) async {
    loadCalls.add(
      _LoadInvocation(
        device: device,
        preferredBackend: preferredBackend,
        gpuLayers: gpuLayers,
      ),
    );
    if (device != llamadart.ComputeDevice.cpu && throwOnGpuLoad != null) {
      throw throwOnGpuLoad!;
    }
    _ready = true;
  }

  @override
  Future<void> unloadModel() async {
    unloadCount++;
    _ready = false;
  }

  @override
  Future<void> dispose() async {
    _ready = false;
  }

  @override
  Future<List<GpuDeviceSnapshot>> listVulkanDevices() async => listedDevices;

  @override
  Future<String> getAvailableBackends() async =>
      listedDevices.isNotEmpty ? 'CPU, Vulkan' : 'CPU';

  @override
  Future<String> getBackendName() async =>
      loadCalls.last.device == llamadart.ComputeDevice.cpu
          ? 'CPU'
          : backendNameAfterLoad;

  @override
  Future<int?> getResolvedGpuLayers() async =>
      loadCalls.last.device == llamadart.ComputeDevice.cpu
          ? 0
          : resolvedLayersAfterLoad;

  @override
  Future<llamadart.BackendPerfContextData?> getPerformanceContext() async =>
      perfData;

  @override
  Stream<llamadart.LlamaCompletionChunk> createStream(
    List<llamadart.LlamaChatMessage> messages, {
    required llamadart.GenerationParams params,
    required bool enableThinking,
  }) async* {
    lastSeed = params.seed;
    yield llamadart.LlamaCompletionChunk(
      id: '1',
      object: 'chat.completion.chunk',
      created: 0,
      model: 'fake',
      choices: [
        llamadart.LlamaCompletionChunkChoice(
          index: 0,
          delta: llamadart.LlamaCompletionChunkDelta(content: 'Olá '),
        ),
      ],
    );
    yield llamadart.LlamaCompletionChunk(
      id: '2',
      object: 'chat.completion.chunk',
      created: 0,
      model: 'fake',
      choices: [
        llamadart.LlamaCompletionChunkChoice(
          index: 0,
          delta: llamadart.LlamaCompletionChunkDelta(content: 'mundo'),
          finishReason: 'stop',
        ),
      ],
    );
  }

  @override
  void cancelGeneration() {}
}
