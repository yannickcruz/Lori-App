import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lori/data/catalog/catalog_repository.dart';
import 'package:lori/data/catalog/device_capability_service.dart';
import 'package:lori/engine/think_tag_filter.dart';

void main() {
  group('Phase 4 Catalog & Device Capability Tests', () {
    test('assets/catalog.json is valid and has >= 3 unique models with min_ram_mb > 0', () async {
      final raw = await File('assets/catalog.json').readAsString();
      final catalog = CatalogRepository.parseAndValidateCatalog(raw);

      expect(catalog.schemaVersion, 1);
      expect(catalog.models.length, greaterThanOrEqualTo(5));
      expect(catalog.models.first.id, 'qwen3-1.7b-q4km');
      expect(catalog.models.first.displayName, 'Qwen3 1.7B Q4_K_M');
      expect(
        catalog.models.any((m) => m.id == 'qwen3.5-0.8b-q4km'),
        isTrue,
      );
      expect(
        catalog.models.any((m) => m.id == 'qwen3.5-2b-q4km'),
        isTrue,
      );
      expect(
        catalog.models.any((m) => m.id.contains('4b')),
        isFalse,
      );

      final ids = catalog.models.map((m) => m.id).toSet();
      expect(ids.length, catalog.models.length);
      for (final m in catalog.models) {
        expect(m.minRamMb, greaterThan(0));
        expect(m.file.endsWith('.gguf'), isTrue);
        expect(m.family, isNotEmpty);
        expect(m.paramsBillions, greaterThan(0));
        expect(m.quantizations, isNotEmpty);
        expect(
          m.quantizations.any((q) => q.bits == 8),
          isTrue,
          reason: '${m.id} should include an 8-bit quantization',
        );
        expect(
          m.quantizations.any((q) => q.bits <= 3),
          isTrue,
          reason: '${m.id} should include low-bit (2-3 bit) quantizations',
        );
        for (final q in m.quantizations) {
          expect(q.bits, inInclusiveRange(2, 8));
          expect(q.file.toLowerCase().contains('mmproj'), isFalse);
        }
      }
      expect(catalog.allDownloadableVariants.length, greaterThanOrEqualTo(100));
      expect(catalog.findById('qwen3.5-0.8b-q80'), isNotNull);
    });

    test('DeviceCapabilityService disables models above device RAM and warns on 4 GB', () async {
      final raw = await File('assets/catalog.json').readAsString();
      final catalog = CatalogRepository.parseAndValidateCatalog(raw);
      const service = DeviceCapabilityService();

      final qwen17 = catalog.models.firstWhere((m) => m.id == 'qwen3-1.7b-q4km');
      final lowRamSpecs = const DeviceSpecs(
        totalRamMb: 2048,
        freeDiskBytes: 10 * 1024 * 1024 * 1024,
      );
      final resLow = service.evaluate(qwen17, lowRamSpecs);
      expect(resLow.isCompatible, isFalse);
      expect(resLow.warningOrReasonPt, contains('RAM'));

      final fourGbSpecs = const DeviceSpecs(
        totalRamMb: 4000,
        freeDiskBytes: 10 * 1024 * 1024 * 1024,
      );
      final res4Gb = service.evaluate(qwen17, fourGbSpecs);
      expect(res4Gb.isCompatible, isTrue);
      expect(res4Gb.warningOrReasonPt, contains('4 GB'));
    });
  });

  group('Phase 6 ThinkTagFilter Streaming Tests', () {
    test('Removes <think>...</think> even when split across multiple token chunks', () async {
      final source = Stream<String>.fromIterable([
        '<thi',
        'nk>\nDeixe-me pensar sobre o pedido do usuário...',
        ' Ainda pensando...</th',
        'ink>\n\nOlá! Eu sou a ',
        'Lori, sua assistente local.',
      ]);

      final filtered = await ThinkTagFilter.bind(source).join();
      expect(filtered, 'Olá! Eu sou a Lori, sua assistente local.');
      expect(filtered.contains('think'), isFalse);
    });
  });
}
