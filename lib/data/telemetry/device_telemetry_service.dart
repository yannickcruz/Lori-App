import 'dart:io';

import 'package:flutter/services.dart';

/// Runtime telemetry snapshot collected from Android (`MainActivity.kt`) or
/// conservative host fallbacks during desktop tests.
class DeviceTelemetrySnapshot {
  final double? processPssMb;
  final int? systemAvailRamMb;
  final int? systemTotalRamMb;
  final double? batteryTempCelsius;
  final double? cpuTempCelsius;
  final int? thermalStatusCode;
  final String? thermalStatusLabel;
  final bool hasVulkanHardware;
  final String? vulkanVersion;
  final String socModel;
  final String deviceFingerprint;

  const DeviceTelemetrySnapshot({
    this.processPssMb,
    this.systemAvailRamMb,
    this.systemTotalRamMb,
    this.batteryTempCelsius,
    this.cpuTempCelsius,
    this.thermalStatusCode,
    this.thermalStatusLabel,
    this.hasVulkanHardware = false,
    this.vulkanVersion,
    this.socModel = 'Desconhecido',
    this.deviceFingerprint = 'unknown',
  });

  double? get effectiveTempCelsius => cpuTempCelsius ?? batteryTempCelsius;
  bool get hasDedicatedCpuTemp => cpuTempCelsius != null;

  factory DeviceTelemetrySnapshot.fromPlatformMap(Map<Object?, Object?> raw) {
    final pssKb = (raw['processPssKb'] as num?)?.toDouble();
    final availMb = (raw['systemAvailRamMb'] as num?)?.toInt();
    final totalMb = (raw['systemTotalRamMb'] as num?)?.toInt();
    final temp = (raw['batteryTempCelsius'] as num?)?.toDouble();
    final cpuTemp = (raw['cpuTempCelsius'] as num?)?.toDouble();
    final thermalCode = (raw['thermalStatusCode'] as num?)?.toInt();
    final thermalLabel = raw['thermalStatusLabel'] as String?;
    final hasVulkan = raw['hasVulkanHardware'] == true;
    final vulkanVer = raw['vulkanVersion'] as String?;
    final soc = (raw['socModel'] as String?)?.trim();
    final fp = (raw['deviceFingerprint'] as String?)?.trim();

    return DeviceTelemetrySnapshot(
      processPssMb: pssKb != null && pssKb > 0 ? pssKb / 1024.0 : null,
      systemAvailRamMb: availMb,
      systemTotalRamMb: totalMb,
      batteryTempCelsius: temp,
      cpuTempCelsius: cpuTemp,
      thermalStatusCode: thermalCode,
      thermalStatusLabel: thermalLabel,
      hasVulkanHardware: hasVulkan,
      vulkanVersion: vulkanVer,
      socModel: (soc != null && soc.isNotEmpty) ? soc : 'Desconhecido',
      deviceFingerprint: (fp != null && fp.isNotEmpty) ? fp : 'android',
    );
  }

  /// Whether Android already reports moderate or worse thermal pressure.
  bool get isThermallyThrottled =>
      thermalStatusCode != null && thermalStatusCode! >= 2;
}

abstract class DeviceTelemetryService {
  Future<DeviceTelemetrySnapshot> getSnapshot();
}

class AndroidDeviceTelemetryService implements DeviceTelemetryService {
  static const MethodChannel _channel =
      MethodChannel('br.dev.lori.lori/telemetry');

  final bool? isAndroidOverride;

  const AndroidDeviceTelemetryService({this.isAndroidOverride});

  @override
  Future<DeviceTelemetrySnapshot> getSnapshot() async {
    final isAndroid = isAndroidOverride ?? Platform.isAndroid;
    if (isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<Object?, Object?>(
          'getTelemetrySnapshot',
        );
        if (raw != null) {
          return DeviceTelemetrySnapshot.fromPlatformMap(raw);
        }
      } catch (_) {}
    }

    int? totalRamMb;
    int? availRamMb;
    try {
      if (Platform.isLinux || Platform.isAndroid) {
        final memInfo = File('/proc/meminfo');
        if (await memInfo.exists()) {
          final lines = await memInfo.readAsLines();
          for (final line in lines) {
            if (line.startsWith('MemTotal:')) {
              final m = RegExp(r'(\d+)').firstMatch(line);
              if (m != null) {
                totalRamMb = (int.parse(m.group(1)!) / 1024).round();
              }
            } else if (line.startsWith('MemAvailable:')) {
              final m = RegExp(r'(\d+)').firstMatch(line);
              if (m != null) {
                availRamMb = (int.parse(m.group(1)!) / 1024).round();
              }
            }
          }
        }
      }
    } catch (_) {}

    return DeviceTelemetrySnapshot(
      systemTotalRamMb: totalRamMb,
      systemAvailRamMb: availRamMb,
      hasVulkanHardware: false,
      socModel: Platform.operatingSystem,
      deviceFingerprint: '${Platform.operatingSystem}:${Platform.version.split(' ').first}',
    );
  }
}
