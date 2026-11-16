import 'dart:io';
import '../../domain/models/catalog_model.dart';

class DeviceSpecs {
  final int totalRamMb;
  final int freeDiskBytes;

  const DeviceSpecs({
    required this.totalRamMb,
    required this.freeDiskBytes,
  });
}

class ModelCompatibility {
  final bool isCompatible;
  final bool isRecommended;
  final String? warningOrReasonPt;

  const ModelCompatibility({
    required this.isCompatible,
    required this.isRecommended,
    this.warningOrReasonPt,
  });
}

/// Evaluates device RAM and free storage against catalog requirements (Section 6 Fase 4 & Section 8).
class DeviceCapabilityService {
  final DeviceSpecs? overrideSpecs;

  const DeviceCapabilityService({this.overrideSpecs});

  Future<DeviceSpecs> getDeviceSpecs() async {
    if (overrideSpecs != null) return overrideSpecs!;

    int ramMb = 6144; // Default fallback on desktop/unknown
    try {
      if (Platform.isLinux || Platform.isAndroid) {
        final memInfo = File('/proc/meminfo');
        if (await memInfo.exists()) {
          final lines = await memInfo.readAsLines();
          for (final line in lines) {
            if (line.startsWith('MemTotal:')) {
              final kbMatch = RegExp(r'(\d+)').firstMatch(line);
              if (kbMatch != null) {
                ramMb = (int.parse(kbMatch.group(1)!) / 1024).round();
              }
              break;
            }
          }
        }
      }
    } catch (_) {}

    return DeviceSpecs(
      totalRamMb: ramMb,
      freeDiskBytes: 8 * 1024 * 1024 * 1024, // 8 GB default fallback
    );
  }

  ModelCompatibility evaluate(CatalogModel model, DeviceSpecs specs) {
    final requiredDiskBytes = (model.sizeBytes * 1.1).round();
    if (model.sizeBytes > 0 && specs.freeDiskBytes < requiredDiskBytes) {
      return const ModelCompatibility(
        isCompatible: false,
        isRecommended: false,
        warningOrReasonPt: 'Espaço em disco insuficiente (requer +10% livre).',
      );
    }

    if (specs.totalRamMb < model.minRamMb) {
      return ModelCompatibility(
        isCompatible: false,
        isRecommended: false,
        warningOrReasonPt:
            'Requer pelo menos ${model.minRamMb} MB de RAM (seu aparelho tem ${specs.totalRamMb} MB).',
      );
    }

    final isTightOn4Gb =
        specs.totalRamMb <= 4200 && model.minRamMb >= 2800;

    final isRecommended = (specs.totalRamMb <= 4200 &&
            model.id.contains('0.6b')) ||
        (specs.totalRamMb > 4200 && model.tags.contains('recomendado'));

    return ModelCompatibility(
      isCompatible: true,
      isRecommended: isRecommended,
      warningOrReasonPt: isTightOn4Gb
          ? 'Pode ficar apertado em aparelhos de 4 GB. Se notar lentidão, prefira o Qwen3 0.6B.'
          : null,
    );
  }
}
