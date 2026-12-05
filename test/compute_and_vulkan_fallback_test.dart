import 'package:flutter_test/flutter_test.dart';
import 'package:lori/engine/compute_config.dart';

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
}
