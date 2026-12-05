import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lori/data/catalog/catalog_repository.dart';
import 'package:lori/data/catalog/device_capability_service.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/data/downloads/model_download_backend.dart';
import 'package:lori/data/hf/hf_client.dart';
import 'package:lori/data/prefs/token_store.dart';
import 'package:lori/data/storage/model_storage_service.dart';
import 'package:lori/domain/model_download_controller.dart';
import 'package:lori/domain/model_manager.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:path/path.dart' as p;

class _TestCatalogAssetBundle extends CachingAssetBundle {
  final String catalogJson;
  _TestCatalogAssetBundle(this.catalogJson);

  @override
  Future<ByteData> load(String key) async {
    final bytes = Uint8List.fromList(utf8.encode(catalogJson));
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      catalogJson;
}

class FakeModelDownloadBackend implements ModelDownloadBackend {
  final StreamController<ModelDownloadEvent> _controller =
      StreamController<ModelDownloadEvent>.broadcast();

  final List<ModelDownloadRequest> enqueuedRequests = [];
  final List<ModelDownloadRequest> resumedRequests = [];
  final List<String> canceledIds = [];
  final List<String> clearedIds = [];
  final List<String> pausedIds = [];

  final Map<String, ModelDownloadRequest> _requestsById = {};
  final Set<String> liveTaskIds = {};
  final List<TrackedBackendDownload> trackedDownloads = [];
  bool resumeResult = true;
  bool notificationGranted = true;
  int syncCalls = 0;

  @override
  Stream<ModelDownloadEvent> get events => _controller.stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasNotificationPermission() async => notificationGranted;

  @override
  Future<bool> requestNotificationPermission() async => notificationGranted;

  @override
  Future<bool> enqueue(ModelDownloadRequest request) async {
    enqueuedRequests.add(request);
    _requestsById[request.modelId] = request;
    liveTaskIds.add(request.modelId);
    _emit(
      ModelDownloadStatusEvent(
        modelId: request.modelId,
        state: BackendDownloadState.running,
      ),
    );
    return true;
  }

  @override
  Future<bool> pause(String modelId) async {
    pausedIds.add(modelId);
    liveTaskIds.remove(modelId);
    _emit(
      ModelDownloadStatusEvent(
        modelId: modelId,
        state: BackendDownloadState.paused,
      ),
    );
    return true;
  }

  @override
  Future<bool> resume(ModelDownloadRequest request) async {
    resumedRequests.add(request);
    if (!resumeResult) return false;
    _requestsById[request.modelId] = request;
    liveTaskIds.add(request.modelId);
    _emit(
      ModelDownloadStatusEvent(
        modelId: request.modelId,
        state: BackendDownloadState.running,
      ),
    );
    return true;
  }

  @override
  Future<bool> cancel(String modelId) async {
    canceledIds.add(modelId);
    liveTaskIds.remove(modelId);
    _requestsById.remove(modelId);
    trackedDownloads.removeWhere((t) => t.modelId == modelId);
    return true;
  }

  @override
  Future<void> syncFromBackground() async {
    syncCalls++;
  }

  @override
  Future<Set<String>> getLiveTaskIds() async => Set.of(liveTaskIds);

  @override
  Future<List<TrackedBackendDownload>> getTrackedDownloads() async =>
      List.of(trackedDownloads);

  @override
  Future<void> clearTrackedRecord(String modelId) async {
    clearedIds.add(modelId);
    trackedDownloads.removeWhere((t) => t.modelId == modelId);
  }

  void emitProgress(String modelId, double progress, int totalBytes) {
    _emit(
      ModelDownloadProgressEvent(
        modelId: modelId,
        progress: progress,
        expectedFileSize: totalBytes,
        networkSpeedMBps: 4.5,
        timeRemaining: const Duration(seconds: 12),
      ),
    );
  }

  Future<void> completeDownload(String modelId, int sizeBytes) async {
    final req = _requestsById[modelId];
    if (req != null) {
      final partFile = File(p.join(req.directoryPath, req.partFileName));
      await partFile.parent.create(recursive: true);
      await partFile.writeAsBytes(List.filled(sizeBytes, 42));
    }
    liveTaskIds.remove(modelId);
    _emit(
      ModelDownloadStatusEvent(
        modelId: modelId,
        state: BackendDownloadState.complete,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  void _emit(ModelDownloadEvent event) {
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

void main() {
  const modelA = CatalogModel(
    id: 'model-a',
    displayName: 'Modelo A',
    repo: 'unsloth/Model-A-GGUF',
    file: 'Model-A.gguf',
    sizeBytes: 128,
    minRamMb: 1500,
    contextLength: 4096,
    license: 'Apache-2.0',
    gated: false,
    chatTemplate: 'chatml',
    thinking: 'none',
    descriptionPt: 'Modelo de teste A',
    tags: ['compacto'],
  );
  const modelB = CatalogModel(
    id: 'model-b',
    displayName: 'Modelo B',
    repo: 'unsloth/Model-B-GGUF',
    file: 'Model-B.gguf',
    sizeBytes: 256,
    minRamMb: 1500,
    contextLength: 4096,
    license: 'Apache-2.0',
    gated: false,
    chatTemplate: 'chatml',
    thinking: 'none',
    descriptionPt: 'Modelo de teste B',
    tags: ['compacto'],
  );
  const modelC = CatalogModel(
    id: 'model-c',
    displayName: 'Modelo C',
    repo: 'unsloth/Model-C-GGUF',
    file: 'Model-C.gguf',
    sizeBytes: 512,
    minRamMb: 1500,
    contextLength: 4096,
    license: 'Apache-2.0',
    gated: false,
    chatTemplate: 'chatml',
    thinking: 'none',
    descriptionPt: 'Modelo de teste C',
    tags: ['compacto'],
  );

  final catalogJson = jsonEncode({
    'schema_version': 1,
    'updated_at': '2026-12-03',
    'models': [modelA.toJson(), modelB.toJson(), modelC.toJson()],
  });

  late Directory tempDir;
  late AppDatabase db;
  late FakeModelDownloadBackend backend;
  late ModelManager manager;
  late CatalogRepository catalogRepo;
  late ModelDownloadController controller;

  ModelDownloadController createController() {
    return ModelDownloadController(
      db: db,
      backend: backend,
      modelManager: manager,
      catalogRepository: catalogRepo,
    );
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lori_dl_ctrl_');
    db = AppDatabase.inMemory();
    backend = FakeModelDownloadBackend();
    catalogRepo = CatalogRepository(bundle: _TestCatalogAssetBundle(catalogJson));
    final storageService = ModelStorageService(
      publicDirResolver: () async => tempDir,
      legacyDirResolver: () async => tempDir,
      hasPermissionOverride: () async => true,
    );
    manager = ModelManager(
      db: db,
      hfClient: HfClient(),
      tokenStore: TokenStore(useMemoryOnly: true),
      capabilityService: const DeviceCapabilityService(
        overrideSpecs: DeviceSpecs(
          totalRamMb: 8192,
          freeDiskBytes: 20 * 1024 * 1024 * 1024,
        ),
      ),
      storageService: storageService,
      modelsDirectoryResolver: () async => tempDir,
    );
    controller = createController();
  });

  tearDown(() async {
    controller.dispose();
    await backend.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('Enforces strict FIFO queue without parallel downloads', () async {
    await controller.initialize();

    expect(await controller.enqueueModel(modelA), EnqueueOutcome.started);
    expect(await controller.enqueueModel(modelB), EnqueueOutcome.queued);
    expect(await controller.enqueueModel(modelC), EnqueueOutcome.queued);

    expect(backend.enqueuedRequests.map((r) => r.modelId), ['model-a']);
    expect(controller.state.activeModelId, 'model-a');
    expect(controller.state.fifoQueue, ['model-b', 'model-c']);
    expect(controller.state.itemFor('model-b')?.status, DownloadUiStatus.queued);
    expect(controller.state.itemFor('model-b')?.queuePosition, 1);
    expect(controller.state.itemFor('model-c')?.queuePosition, 2);

    // Completing A starts B automatically
    await backend.completeDownload('model-a', modelA.sizeBytes);
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(
      File(p.join(tempDir.path, modelA.file)).existsSync(),
      isTrue,
    );
    expect(backend.enqueuedRequests.map((r) => r.modelId), ['model-a', 'model-b']);
    expect(controller.state.activeModelId, 'model-b');
    expect(controller.state.fifoQueue, ['model-c']);
    expect(controller.state.itemFor('model-c')?.queuePosition, 1);

    // Completing B starts C automatically
    await backend.completeDownload('model-b', modelB.sizeBytes);
    await Future<void>.delayed(const Duration(milliseconds: 80));

    expect(
      backend.enqueuedRequests.map((r) => r.modelId),
      ['model-a', 'model-b', 'model-c'],
    );
    expect(controller.state.activeModelId, 'model-c');
    expect(controller.state.fifoQueue, isEmpty);
  });

  test('Removing queued item renumbers FIFO queue without interrupting active download', () async {
    await controller.initialize();
    await controller.enqueueModel(modelA);
    await controller.enqueueModel(modelB);
    await controller.enqueueModel(modelC);

    await controller.removeFromQueue('model-b');
    expect(controller.state.activeModelId, 'model-a');
    expect(controller.state.fifoQueue, ['model-c']);
    expect(controller.state.itemFor('model-c')?.queuePosition, 1);

    await backend.completeDownload('model-a', modelA.sizeBytes);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.state.activeModelId, 'model-c');
    expect(
      backend.enqueuedRequests.map((r) => r.modelId),
      ['model-a', 'model-c'],
    );
  });

  test('syncWithBackend preserves progress and finalizes download completed while screen locked', () async {
    await controller.initialize();
    await controller.enqueueModel(modelA);
    backend.emitProgress('model-a', 0.45, modelA.sizeBytes);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(controller.state.itemFor('model-a')?.progress, closeTo(0.45, 0.001));

    // Simulate OS completing the file while app was backgrounded/locked
    final partFile = File(p.join(tempDir.path, '${modelA.file}.part'));
    await partFile.writeAsBytes(List.filled(modelA.sizeBytes, 9));
    backend.liveTaskIds.remove('model-a');
    backend.trackedDownloads.add(
      TrackedBackendDownload(
        modelId: 'model-a',
        state: BackendDownloadState.complete,
        progress: 1.0,
        expectedFileSize: modelA.sizeBytes,
      ),
    );

    await controller.syncWithBackend();

    expect(backend.syncCalls, greaterThanOrEqualTo(1));
    expect(controller.state.activeModelId, isNull);
    expect(controller.state.itemFor('model-a'), isNull);
    final installed = await db.getInstalledModel('model-a');
    expect(installed?.status, InstalledModelStatus.ready);
    expect(File(p.join(tempDir.path, modelA.file)).existsSync(), isTrue);
  });

  test('reconcileOnAppStart recovers live background downloads and marks killed downloads as interrupted', () async {
    // 1. Seed a dead download from a killed app session (42% in DB + queued model-b)
    await db.upsertInstalledModel(
      InstalledModelRecord(
        id: 'model-a',
        path: p.join(tempDir.path, modelA.file),
        sizeBytes: modelA.sizeBytes,
        status: InstalledModelStatus.downloading,
        downloadedBytes: 54,
        downloadedAt: DateTime(2026, 12, 3),
      ),
    );
    await db.setSetting('download_fifo_queue', jsonEncode(['model-b']));
    backend.trackedDownloads.add(
      TrackedBackendDownload(
        modelId: 'model-a',
        state: BackendDownloadState.running,
        progress: 0.42,
        expectedFileSize: modelA.sizeBytes,
      ),
    );
    // liveTaskIds does NOT contain 'model-a' -> app was force-closed!

    await controller.initialize();

    expect(backend.canceledIds, contains('model-a'));
    expect(controller.state.activeModelId, isNull);
    final itemA = controller.state.itemFor('model-a');
    final itemB = controller.state.itemFor('model-b');
    expect(itemA?.status, DownloadUiStatus.interrupted);
    expect(itemA?.progress, closeTo(0.42, 0.02));
    expect(itemB?.status, DownloadUiStatus.interrupted);
    expect(backend.enqueuedRequests, isEmpty);

    // User chooses to resume interrupted downloads
    await controller.resumeInterruptedDownloads();
    expect(controller.state.activeModelId, 'model-a');
    expect(controller.state.fifoQueue, ['model-b']);

    // 2. Now simulate cold boot while a download IS still alive in OS service
    controller.dispose();
    backend.liveTaskIds.add('model-a');
    backend.trackedDownloads
      ..clear()
      ..add(
        TrackedBackendDownload(
          modelId: 'model-a',
          state: BackendDownloadState.running,
          progress: 0.67,
          expectedFileSize: modelA.sizeBytes,
        ),
      );

    controller = createController();
    await controller.initialize();
    expect(controller.state.activeModelId, 'model-a');
    expect(
      controller.state.itemFor('model-a')?.status,
      DownloadUiStatus.downloading,
    );
    expect(
      controller.state.itemFor('model-a')?.progress,
      closeTo(0.67, 0.02),
    );
  });
}
