import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lori/core/errors/app_exception.dart';
import 'package:lori/data/catalog/device_capability_service.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/data/hf/hf_client.dart';
import 'package:lori/data/prefs/token_store.dart';
import 'package:lori/data/storage/model_storage_service.dart';
import 'package:lori/domain/model_manager.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:path/path.dart' as p;

void main() {
  group('ModelStorageService', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('lori_storage_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('getPublicModelsDirectory creates folder and .nomedia file', () async {
      final targetDir = Directory(p.join(tempRoot.path, 'Lori', 'models'));
      final service = ModelStorageService(
        publicDirResolver: () async => targetDir,
        hasPermissionOverride: () async => true,
      );

      final resolved = await service.getPublicModelsDirectory();
      expect(await resolved.exists(), isTrue);
      expect(await File(p.join(resolved.path, '.nomedia')).exists(), isTrue);
    });

    test('resolveWritableModelsDirectory enforces storage permission', () async {
      final targetDir = Directory(p.join(tempRoot.path, 'Lori', 'models'));

      final deniedService = ModelStorageService(
        publicDirResolver: () async => targetDir,
        hasPermissionOverride: () async => false,
      );
      await expectLater(
        deniedService.resolveWritableModelsDirectory(),
        throwsA(
          isA<LoriException>().having(
            (e) => e.code,
            'code',
            'STORAGE_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await targetDir.exists(), isFalse);

      final grantedService = ModelStorageService(
        publicDirResolver: () async => targetDir,
        hasPermissionOverride: () async => true,
      );
      final writable = await grantedService.resolveWritableModelsDirectory();
      expect(writable.path, targetDir.path);
      expect(await writable.exists(), isTrue);
    });

    test('ModelManager migrates legacy private GGUF files to public Lori/models and updates DB', () async {
      final legacyDir = Directory(p.join(tempRoot.path, 'legacy', 'models'));
      final publicDir = Directory(p.join(tempRoot.path, 'Lori', 'models'));
      await legacyDir.create(recursive: true);

      final legacyFile = File(p.join(legacyDir.path, 'Qwen3-0.6B-Q4_K_M.gguf'));
      await legacyFile.writeAsBytes([10, 20, 30, 40, 50]);

      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: 'qwen3-0.6b-q4km',
          path: legacyFile.path,
          sizeBytes: 5,
          status: InstalledModelStatus.ready,
          downloadedBytes: 5,
          downloadedAt: DateTime(2026, 12, 1),
        ),
      );

      final manager = ModelManager(
        db: db,
        hfClient: HfClient(),
        tokenStore: TokenStore(),
        capabilityService: const DeviceCapabilityService(),
        storageService: ModelStorageService(
          publicDirResolver: () async => publicDir,
          legacyDirResolver: () async => legacyDir,
          hasPermissionOverride: () async => true,
        ),
      );

      final migrated = await manager.migrateLegacyModelsIfNeeded();
      expect(migrated, 1);

      final migratedFile = File(p.join(publicDir.path, 'Qwen3-0.6B-Q4_K_M.gguf'));
      expect(await migratedFile.exists(), isTrue);
      expect(await legacyFile.exists(), isFalse);

      final updatedRecord = await db.getInstalledModel('qwen3-0.6b-q4km');
      expect(updatedRecord, isNotNull);
      expect(updatedRecord!.path, migratedFile.path);
      expect(updatedRecord.status, InstalledModelStatus.ready);
    });

    test('ModelManager syncExistingModelsFromDisk discovers and activates GGUF placed in Lori/models', () async {
      final publicDir = Directory(p.join(tempRoot.path, 'Lori', 'models'));
      await publicDir.create(recursive: true);

      final diskFile = File(p.join(publicDir.path, 'Qwen3-0.6B-Q4_K_M.gguf'));
      await diskFile.writeAsBytes([1, 2, 3, 4, 5, 6]);

      final catalog = ModelCatalog(
        schemaVersion: 1,
        updatedAt: '2026-12-02T00:00:00Z',
        models: const [
          CatalogModel(
            id: 'qwen3-0.6b-q4km',
            displayName: 'Qwen3 0.6B Q4_K_M',
            repo: 'unsloth/Qwen3-0.6B-GGUF',
            file: 'Qwen3-0.6B-Q4_K_M.gguf',
            sizeBytes: 6,
            minRamMb: 1500,
            contextLength: 4096,
            license: 'Apache-2.0',
            gated: false,
            chatTemplate: 'chatml',
            thinking: 'none',
            descriptionPt: 'Modelo compacto para testes.',
            tags: ['rapido'],
          ),
        ],
      );

      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final manager = ModelManager(
        db: db,
        hfClient: HfClient(),
        tokenStore: TokenStore(),
        capabilityService: const DeviceCapabilityService(),
        storageService: ModelStorageService(
          publicDirResolver: () async => publicDir,
          hasPermissionOverride: () async => true,
        ),
      );

      final discovered = await manager.syncExistingModelsFromDisk(catalog);
      expect(discovered, 1);

      final rec = await db.getInstalledModel('qwen3-0.6b-q4km');
      expect(rec, isNotNull);
      expect(rec!.path, diskFile.path);
      expect(rec.status, InstalledModelStatus.ready);
      expect(await manager.getActiveModelId(), 'qwen3-0.6b-q4km');
    });
  });
}
