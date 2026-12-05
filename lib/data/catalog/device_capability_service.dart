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

  /// Deterministically picks the single best base model for this device's RAM
  /// and available disk space.
  CatalogModel selectBestModel(
    List<CatalogModel> baseModels,
    DeviceSpecs specs,
  ) {
    assert(baseModels.isNotEmpty, 'baseModels cannot be empty');
    final compatible = baseModels
        .where((m) => evaluate(m, specs).isCompatible)
        .toList();

    if (compatible.isEmpty) {
      final sorted = List<CatalogModel>.from(baseModels)
        ..sort((a, b) {
          final ramCmp = a.minRamMb.compareTo(b.minRamMb);
          return ramCmp != 0 ? ramCmp : a.sizeBytes.compareTo(b.sizeBytes);
        });
      return sorted.first;
    }

    CatalogModel? pickByIds(List<String> preferredIds) {
      for (final id in preferredIds) {
        for (final m in compatible) {
          if (m.id == id) return m;
        }
      }
      return null;
    }

    if (specs.totalRamMb >= 7500) {
      final picked = pickByIds([
        'qwen3.5-4b-q4km',
        'qwen3-4b-q4km',
        'gemma-3-4b-it-q4km',
        'qwen3.5-2b-q4km',
        'qwen3-1.7b-q4km',
        'qwen2.5-1.5b-instruct-q4km',
        'llama-3.2-1b-instruct-q4km',
        'qwen3.5-0.8b-q4km',
        'qwen3-0.6b-q4km',
      ]);
      if (picked != null) return picked;
    } else if (specs.totalRamMb >= 5500) {
      final picked = pickByIds([
        'qwen3.5-2b-q4km',
        'qwen3-1.7b-q4km',
        'smollm3-3b-q4km',
        'qwen2.5-1.5b-instruct-q4km',
        'llama-3.2-1b-instruct-q4km',
        'qwen3.5-0.8b-q4km',
        'qwen3-0.6b-q4km',
      ]);
      if (picked != null) return picked;
    } else if (specs.totalRamMb >= 4200) {
      final picked = pickByIds([
        'qwen3-1.7b-q4km',
        'qwen3.5-0.8b-q4km',
        'qwen2.5-1.5b-instruct-q4km',
        'llama-3.2-1b-instruct-q4km',
        'qwen3-0.6b-q4km',
      ]);
      if (picked != null) return picked;
    } else {
      final picked = pickByIds([
        'qwen3.5-0.8b-q4km',
        'qwen3-0.6b-q4km',
        'gemma-3-270m-it-q4km',
        'llama-3.2-1b-instruct-q4km',
        'qwen2.5-1.5b-instruct-q4km',
        'qwen3-1.7b-q4km',
      ]);
      if (picked != null) return picked;
    }

    compatible.sort((a, b) {
      final orderCmp = a.familyOrder.compareTo(b.familyOrder);
      return orderCmp != 0
          ? orderCmp
          : b.paramsBillions.compareTo(a.paramsBillions);
    });
    return compatible.first;
  }
}
