import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../core/errors/app_exception.dart';
import '../data/catalog/device_capability_service.dart';
import '../data/db/app_database.dart';
import '../data/hf/hf_client.dart';
import '../data/prefs/token_store.dart';
import '../data/storage/model_storage_service.dart';
import 'models/catalog_model.dart';

/// Coordinates GGUF downloads, public folder storage (`Lori/models`),
/// legacy private-folder migration and on-disk model discovery.
class ModelManager {
  final AppDatabase db;
  final HfClient hfClient;
  final TokenStore tokenStore;
  final DeviceCapabilityService capabilityService;
  final ModelStorageService storageService;
  final Future<Directory> Function()? modelsDirectoryResolver;

  final Map<String, CancelToken> _cancelTokens = {};

  ModelManager({
    required this.db,
    required this.hfClient,
    required this.tokenStore,
    required this.capabilityService,
    this.storageService = const ModelStorageService(),
    this.modelsDirectoryResolver,
  });

  Future<Directory> _getModelsDir() async {
    if (modelsDirectoryResolver != null) {
      final dir = await modelsDirectoryResolver!();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    return storageService.resolveWritableModelsDirectory();
  }

  /// Validates disk space and Hugging Face token preconditions before
  /// starting or queuing a model download.
  Future<({String? bearerToken, Directory modelsDir})>
      validateDownloadPreconditions(CatalogModel model) async {
    final specs = await capabilityService.getDeviceSpecs();
    final requiredBytes = (model.sizeBytes * 1.1).round();
    if (model.sizeBytes > 0 && specs.freeDiskBytes < requiredBytes) {
      throw const LoriException(
        code: 'DISK_FULL',
        messagePt:
            'Espaço livre insuficiente no aparelho. Libere espaço (+10% acima do tamanho do modelo) e tente novamente.',
      );
    }

    final token = await tokenStore.getHfToken();
    if (model.gated && (token == null || token.trim().isEmpty)) {
      throw const LoriException(
        code: 'HF_TOKEN_MISSING',
        messagePt:
            'Este modelo exige licença no Hugging Face. Adicione seu token HF em Configurações.',
      );
    }

    final dir = await _getModelsDir();
    return (bearerToken: token, modelsDir: dir);
  }

  /// Resolves final `.gguf`, partial `.gguf.part` and `.tmp` directory paths
  /// for [model] inside `Lori/models`.
  Future<({Directory dir, File finalFile, File partFile, Directory tempDir})>
      resolveDownloadPaths(CatalogModel model) async {
    final dir = await _getModelsDir();
    final finalFile = File(p.join(dir.path, model.file));
    final partFile = File(p.join(dir.path, '${model.file}.part'));
    final tempDir = Directory(p.join(dir.path, '.tmp'));
    return (dir: dir, finalFile: finalFile, partFile: partFile, tempDir: tempDir);
  }

  /// Verifies size + SHA-256 of [partFile], promotes it to [finalFile],
  /// persists [InstalledModelStatus.ready] in SQLite and sets active model if
  /// none is currently usable.
  Future<InstalledModelRecord> finalizeDownloadedPartFile({
    required CatalogModel model,
    required File partFile,
    required File finalFile,
    int? expectedSize,
    String? expectedSha256,
  }) async {
    if (!await partFile.exists()) {
      throw const LoriException(
        code: 'PART_FILE_MISSING',
        messagePt: 'O arquivo baixado não foi encontrado para finalização.',
      );
    }

    final actualSize = await partFile.length();
    final sizeTarget = (expectedSize != null && expectedSize > 0)
        ? expectedSize
        : model.sizeBytes;
    if (sizeTarget > 0 && actualSize != sizeTarget) {
      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: model.id,
          path: finalFile.path,
          sizeBytes: sizeTarget,
          status: InstalledModelStatus.failed,
          downloadedBytes: actualSize,
          downloadedAt: DateTime.now(),
        ),
      );
      throw const LoriException(
        code: 'CORRUPTED_FILE_SIZE',
        messagePt:
            'O tamanho do arquivo baixado não confere com o esperado.',
      );
    }

    final shaTarget = expectedSha256 ?? model.sha256;
    if (shaTarget != null && shaTarget.isNotEmpty) {
      final actualSha = await HfClient.computeFileSha256(partFile);
      if (actualSha.toLowerCase() != shaTarget.toLowerCase()) {
        await partFile.delete();
        throw const LoriException(
          code: 'CORRUPTED_SHA256',
          messagePt:
              'Falha na verificação de integridade (SHA-256). O arquivo corrompido foi removido.',
        );
      }
    }

    if (await finalFile.exists()) {
      await finalFile.delete();
    }
    await partFile.rename(finalFile.path);

    final readyRecord = InstalledModelRecord(
      id: model.id,
      path: finalFile.path,
      sizeBytes: actualSize,
      status: InstalledModelStatus.ready,
      downloadedBytes: actualSize,
      downloadedAt: DateTime.now(),
    );
    await db.upsertInstalledModel(readyRecord);

    final activeId = await db.getSetting('active_model_id');
    final activeRec =
        activeId != null ? await db.getInstalledModel(activeId) : null;
    final hasValidActive = activeRec != null &&
        activeRec.status == InstalledModelStatus.ready &&
        await File(activeRec.path).exists();
    if (!hasValidActive) {
      await setActiveModelId(model.id);
    }

    return readyRecord;
  }

  Future<InstalledModelRecord> downloadModel(
    CatalogModel model, {
    void Function(int downloaded, int total)? onProgress,
  }) async {
    final specs = await capabilityService.getDeviceSpecs();
    final requiredBytes = (model.sizeBytes * 1.1).round();
    if (model.sizeBytes > 0 && specs.freeDiskBytes < requiredBytes) {
      throw const LoriException(
        code: 'DISK_FULL',
        messagePt:
            'Espaço livre insuficiente no aparelho. Libere espaço (+10% acima do tamanho do modelo) e tente novamente.',
      );
    }

    final token = await tokenStore.getHfToken();
    if (model.gated && (token == null || token.trim().isEmpty)) {
      throw const LoriException(
        code: 'HF_TOKEN_MISSING',
        messagePt:
            'Este modelo exige licença no Hugging Face. Adicione seu token HF em Configurações.',
      );
    }

    final dir = await _getModelsDir();
    final finalFile = File(p.join(dir.path, model.file));
    final partFile = File(p.join(dir.path, '${model.file}.part'));

    int expectedSize = model.sizeBytes;
    String? expectedSha = model.sha256;

    try {
      final meta = await hfClient.fetchMetadata(
        repo: model.repo,
        file: model.file,
        bearerToken: token,
      );
      if (meta.contentLength > 0) expectedSize = meta.contentLength;
      expectedSha ??= meta.sha256;
    } catch (_) {
      // Fallback to catalog size if HEAD fails or is mocked
    }

    final existingBytes = await partFile.exists() ? await partFile.length() : 0;
    await db.upsertInstalledModel(
      InstalledModelRecord(
        id: model.id,
        path: finalFile.path,
        sizeBytes: expectedSize,
        status: InstalledModelStatus.downloading,
        downloadedBytes: existingBytes,
        downloadedAt: DateTime.now(),
      ),
    );

    final cancelToken = CancelToken();
    _cancelTokens[model.id] = cancelToken;

    try {
      await hfClient.downloadResumable(
        repo: model.repo,
        file: model.file,
        partFile: partFile,
        bearerToken: token,
        cancelToken: cancelToken,
        onProgress: (downloaded, total) {
          final totalToUse = total > 0 ? total : expectedSize;
          onProgress?.call(downloaded, totalToUse);
        },
      );

      final actualSize = await partFile.length();
      if (expectedSize > 0 && actualSize != expectedSize) {
        await db.upsertInstalledModel(
          InstalledModelRecord(
            id: model.id,
            path: finalFile.path,
            sizeBytes: expectedSize,
            status: InstalledModelStatus.failed,
            downloadedBytes: actualSize,
            downloadedAt: DateTime.now(),
          ),
        );
        throw const LoriException(
          code: 'CORRUPTED_FILE_SIZE',
          messagePt:
              'O tamanho do arquivo baixado não confere com o esperado.',
        );
      }

      if (expectedSha != null && expectedSha.isNotEmpty) {
        final actualSha = await HfClient.computeFileSha256(partFile);
        if (actualSha.toLowerCase() != expectedSha.toLowerCase()) {
          await partFile.delete();
          throw const LoriException(
            code: 'CORRUPTED_SHA256',
            messagePt:
                'Falha na verificação de integridade (SHA-256). O arquivo corrompido foi removido.',
          );
        }
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalFile.path);

      final readyRecord = InstalledModelRecord(
        id: model.id,
        path: finalFile.path,
        sizeBytes: actualSize,
        status: InstalledModelStatus.ready,
        downloadedBytes: actualSize,
        downloadedAt: DateTime.now(),
      );
      await db.upsertInstalledModel(readyRecord);
      await setActiveModelId(model.id);
      return readyRecord;
    } on LoriException catch (e) {
      if (e.code == 'DOWNLOAD_PAUSED') {
        final currentLen =
            await partFile.exists() ? await partFile.length() : 0;
        final paused = InstalledModelRecord(
          id: model.id,
          path: finalFile.path,
          sizeBytes: expectedSize,
          status: InstalledModelStatus.paused,
          downloadedBytes: currentLen,
          downloadedAt: DateTime.now(),
        );
        await db.upsertInstalledModel(paused);
        return paused;
      }
      rethrow;
    } finally {
      _cancelTokens.remove(model.id);
    }
  }

  Future<void> pauseDownload(String modelId) async {
    _cancelTokens[modelId]?.cancel('User paused download');
  }

  Future<void> cancelAndDeleteModel(String modelId, String fileName) async {
    _cancelTokens[modelId]?.cancel('User cancelled download');

    final existing = await db.getInstalledModel(modelId);
    if (existing != null) {
      final recordedFile = File(existing.path);
      final recordedPart = File('${existing.path}.part');
      if (await recordedFile.exists()) await recordedFile.delete();
      if (await recordedPart.exists()) await recordedPart.delete();
    }

    if (modelsDirectoryResolver != null ||
        await storageService.hasStoragePermission()) {
      final dir = await _getModelsDir();
      final finalFile = File(p.join(dir.path, fileName));
      final partFile = File(p.join(dir.path, '$fileName.part'));
      if (await finalFile.exists()) await finalFile.delete();
      if (await partFile.exists()) await partFile.delete();
    }

    await db.deleteInstalledModel(modelId);
  }

  /// Moves any `.gguf` models previously stored in the private `app_flutter/models`
  /// folder into the public `Lori/models` directory and updates their database paths.
  ///
  /// Uses a copy-then-delete fallback when `rename()` fails across Android storage
  /// partitions (`EXDEV`). Returns the count of migrated model files.
  Future<int> migrateLegacyModelsIfNeeded() async {
    if (!await storageService.hasStoragePermission()) return 0;

    final legacyDir = await storageService.getLegacyPrivateModelsDirectory();
    if (!await legacyDir.exists()) return 0;

    final legacyFiles = await legacyDir
        .list()
        .where(
          (entity) =>
              entity is File && entity.path.toLowerCase().endsWith('.gguf'),
        )
        .cast<File>()
        .toList();
    if (legacyFiles.isEmpty) return 0;

    final publicDir =
        await storageService.getPublicModelsDirectory(ensureExists: true);
    final installedList = await db.listInstalledModels();
    int migratedCount = 0;

    for (final sourceFile in legacyFiles) {
      final fileName = p.basename(sourceFile.path);
      final targetFile = File(p.join(publicDir.path, fileName));
      final sourceSize = await sourceFile.length();
      if (sourceSize <= 0) continue;

      if (!await targetFile.exists() ||
          await targetFile.length() != sourceSize) {
        await _moveFileSafely(sourceFile, targetFile, sourceSize);
      } else {
        await sourceFile.delete();
      }

      for (final rec in installedList) {
        if (rec.path == sourceFile.path || p.basename(rec.path) == fileName) {
          await db.upsertInstalledModel(
            InstalledModelRecord(
              id: rec.id,
              path: targetFile.path,
              sizeBytes: sourceSize,
              status: InstalledModelStatus.ready,
              downloadedBytes: sourceSize,
              downloadedAt: rec.downloadedAt,
            ),
          );
        }
      }
      migratedCount++;
    }

    return migratedCount;
  }

  /// Scans `Lori/models` for existing catalog `.gguf` files (e.g. copied manually
  /// or preserved across app reinstall) and registers them in the database.
  ///
  /// Returns the number of newly registered or reconnected models.
  Future<int> syncExistingModelsFromDisk(ModelCatalog catalog) async {
    if (!await storageService.hasStoragePermission()) return 0;

    final publicDir =
        await storageService.getPublicModelsDirectory(ensureExists: true);
    final activeId = await db.getSetting('active_model_id');

    int discoveredCount = 0;
    String? firstDiscoveredId;

    // Single directory scan avoids 100+ sequential stat() calls on Android storage.
    final diskGgufByName = <String, File>{};
    await for (final entity in publicDir.list()) {
      if (entity is File && entity.path.toLowerCase().endsWith('.gguf')) {
        diskGgufByName[p.basename(entity.path).toLowerCase()] = entity;
      }
    }

    for (final model in catalog.allDownloadableVariants) {
      final file = diskGgufByName[model.file.toLowerCase()];
      if (file == null) continue;

      final actualSize = await file.length();
      if (actualSize <= 0) continue;
      if (model.sizeBytes > 0 && actualSize != model.sizeBytes) continue;

      final existing = await db.getInstalledModel(model.id);
      if (existing == null ||
          existing.path != file.path ||
          existing.status != InstalledModelStatus.ready ||
          existing.sizeBytes != actualSize) {
        await db.upsertInstalledModel(
          InstalledModelRecord(
            id: model.id,
            path: file.path,
            sizeBytes: actualSize,
            status: InstalledModelStatus.ready,
            downloadedBytes: actualSize,
            downloadedAt: DateTime.now(),
          ),
        );
        discoveredCount++;
        firstDiscoveredId ??= model.id;
      }
    }

    if (firstDiscoveredId != null) {
      final currentActive =
          activeId != null ? await db.getInstalledModel(activeId) : null;
      final activeValid = currentActive != null &&
          currentActive.status == InstalledModelStatus.ready &&
          File(currentActive.path).existsSync();
      if (!activeValid) {
        await setActiveModelId(firstDiscoveredId);
      }
    }

    return discoveredCount;
  }

  Future<void> _moveFileSafely(
    File source,
    File target,
    int expectedSize,
  ) async {
    try {
      if (await target.exists()) {
        await target.delete();
      }
      await source.rename(target.path);
      return;
    } on FileSystemException {
      // Cross-partition move on Android requires stream copy -> verify -> rename.
    }

    final partTarget = File('${target.path}.part');
    if (await partTarget.exists()) {
      await partTarget.delete();
    }
    await source.copy(partTarget.path);
    final copiedLen = await partTarget.length();
    if (copiedLen != expectedSize) {
      await partTarget.delete();
      throw const LoriException(
        code: 'MIGRATION_SIZE_MISMATCH',
        messagePt:
            'Erro ao migrar o modelo para a pasta Lori/models: tamanho divergente.',
      );
    }
    if (await target.exists()) {
      await target.delete();
    }
    await partTarget.rename(target.path);
    if (await source.exists()) {
      await source.delete();
    }
  }

  Future<void> setActiveModelId(String modelId) async {
    await db.setSetting('active_model_id', modelId);
  }

  Future<String> getActiveModelId() async {
    return (await db.getSetting('active_model_id')) ?? 'qwen3-1.7b-q4km';
  }
}
