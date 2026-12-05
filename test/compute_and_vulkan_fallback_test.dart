import 'package:flutter_test/flutter_test.dart';
import 'package:lori/data/telemetry/device_telemetry_service.dart';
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
    });

    test('AndroidDeviceTelemetryService falls back safely on non-Android hosts', () async {
      const service = AndroidDeviceTelemetryService(isAndroidOverride: false);
      final snap = await service.getSnapshot();
      expect(snap.hasVulkanHardware, isFalse);
      expect(snap.socModel, isNotEmpty);
    });
  });
}
