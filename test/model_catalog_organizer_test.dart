import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lori/data/catalog/catalog_repository.dart';
import 'package:lori/data/catalog/device_capability_service.dart';
import 'package:lori/domain/model_catalog_organizer.dart';

void main() {
  late final catalog = CatalogRepository.parseAndValidateCatalog(
    File('assets/catalog.json').readAsStringSync(),
  );
  const capService = DeviceCapabilityService();

  group('Best model selector & ModelCatalogOrganizer', () {
    test('selectBestModel picks a single appropriate model across RAM tiers', () {
      final lowRam = capService.selectBestModel(
        catalog.models,
        const DeviceSpecs(
          totalRamMb: 2048,
          freeDiskBytes: 10 * 1024 * 1024 * 1024,
        ),
      );
      expect(lowRam.id, 'qwen3.5-0.8b-q4km');

      final ultraTightRam = capService.selectBestModel(
        catalog.models,
        const DeviceSpecs(
          totalRamMb: 1600,
          freeDiskBytes: 10 * 1024 * 1024 * 1024,
        ),
      );
      expect(ultraTightRam.id, 'gemma-3-270m-it-q4km');

      final tightRam = capService.selectBestModel(
        catalog.models,
        const DeviceSpecs(
          totalRamMb: 1850,
          freeDiskBytes: 10 * 1024 * 1024 * 1024,
        ),
      );
      expect(tightRam.id, 'qwen3-0.6b-q4km');

      final midRam = capService.selectBestModel(
        catalog.models,
        const DeviceSpecs(
          totalRamMb: 4400,
          freeDiskBytes: 10 * 1024 * 1024 * 1024,
        ),
      );
      expect(midRam.id, 'qwen3-1.7b-q4km');

      final sixGbRam = capService.selectBestModel(
        catalog.models,
        const DeviceSpecs(
          totalRamMb: 6000,
          freeDiskBytes: 20 * 1024 * 1024 * 1024,
        ),
      );
      expect(sixGbRam.id, 'qwen3.5-2b-q4km');

      final highRam = capService.selectBestModel(
        catalog.models,
        const DeviceSpecs(
          totalRamMb: 8192,
          freeDiskBytes: 20 * 1024 * 1024 * 1024,
        ),
      );
      expect(highRam.id, 'qwen3.5-4b-q4km');
    });

    test('Organizes models by family version in default version order', () {
      final groups = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
      );
      expect(
        groups.map((g) => g.familyName).toList(),
        [
          'Qwen 3.5',
          'Qwen 3',
          'Qwen 2.5',
          'Gemma 4',
          'Gemma 3',
          'Llama 3.2',
          'SmolLM3',
          'Granite 4.1',
          'Ministral 3',
          'S5',
        ],
      );
      expect(
        groups.first.models.map((m) => m.variantLabel).toList(),
        ['0.8B', '2B', '4B'],
      );
      expect(
        groups[1].models.map((m) => m.variantLabel).toList(),
        ['0.6B', '1.7B', '4B'],
      );
      expect(
        groups[4].models.map((m) => m.variantLabel).toList(),
        ['270M', '4B'],
      );
      expect(
        groups[8].models.map((m) => m.variantLabel).toList(),
        ['3B Reasoning', '3B Instruct'],
      );
    });

    test('Searches across model names, variants and advanced quantizations', () {
      final q35 = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
        searchQuery: 'Qwen 3.5',
      );
      expect(q35.length, 1);
      expect(q35.first.models.length, 3);

      final v08 = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
        searchQuery: '0.8b',
      );
      expect(v08.single.models.single.id, 'qwen3.5-0.8b-q4km');

      // Searching Q8_0 requires advancedMode == true
      final stdQ8 = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
        searchQuery: 'Q8_0',
        advancedMode: false,
      );
      expect(stdQ8, isEmpty);

      final advQ8 = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
        searchQuery: 'Q8_0',
        advancedMode: true,
      );
      expect(advQ8, isNotEmpty);

      final q8Only = ModelCatalogOrganizer.filterQuantizations(
        catalog.models.first,
        searchQuery: 'Q8_0',
      );
      expect(q8Only.every((q) => q.label.contains('Q8_0')), isTrue);
    });

    test('Sorts alphabetically, by parameters and by size in MB (asc/desc)', () {
      final alphaAsc = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
        sortOption: ModelSortOption.alphabetical,
        ascending: true,
      );
      expect(alphaAsc.first.familyName, 'Gemma 3');
      expect(alphaAsc.last.familyName, 'SmolLM3');

      final paramsDesc = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
        sortOption: ModelSortOption.parameters,
        ascending: false,
      );
      expect(paramsDesc.first.models.first.paramsBillions, 4.0);

      final sizeAsc = ModelCatalogOrganizer.organize(
        baseModels: catalog.models,
        sortOption: ModelSortOption.sizeMb,
        ascending: true,
      );
      expect(sizeAsc.first.familyName, 'Gemma 3');
      expect(sizeAsc.first.models.first.id, 'gemma-3-270m-it-q4km');
    });
  });
}
