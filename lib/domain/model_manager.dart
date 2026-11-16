import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/errors/app_exception.dart';
import '../data/catalog/device_capability_service.dart';
import '../data/db/app_database.dart';
import '../data/hf/hf_client.dart';
import '../data/prefs/token_store.dart';
import 'models/catalog_model.dart';

class ModelManager {
  final AppDatabase db;
  final HfClient hfClient;
  final TokenStore tokenStore;
  final DeviceCapabilityService capabilityService;
  final Future<Directory> Function()? modelsDirectoryResolver;

  final Map<String, CancelToken> _cancelTokens = {};

  ModelManager({
    required this.db,
    required this.hfClient,
    required this.tokenStore,
    required this.capabilityService,
    this.modelsDirectoryResolver,
  });

  Future<Directory> _getModelsDir() async {
    if (modelsDirectoryResolver != null) {
      final dir = await modelsDirectoryResolver!();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'models'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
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
    final dir = await _getModelsDir();
    final finalFile = File(p.join(dir.path, fileName));
    final partFile = File(p.join(dir.path, '$fileName.part'));
    if (await finalFile.exists()) await finalFile.delete();
    if (await partFile.exists()) await partFile.delete();
    await db.deleteInstalledModel(modelId);
  }

  Future<void> setActiveModelId(String modelId) async {
    await db.setSetting('active_model_id', modelId);
  }

  Future<String> getActiveModelId() async {
    return (await db.getSetting('active_model_id')) ?? 'qwen3-1.7b-q4km';
  }
}
