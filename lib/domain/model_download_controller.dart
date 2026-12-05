import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../data/catalog/catalog_repository.dart';
import '../data/db/app_database.dart';
import '../data/downloads/model_download_backend.dart';
import '../data/hf/hf_client.dart';
import 'model_manager.dart';
import 'models/catalog_model.dart';

/// Visual & lifecycle status of a model tracked by [ModelDownloadController].
enum DownloadUiStatus {
  queued,
  downloading,
  paused,
  interrupted,
  verifying,
  failed,
}

/// Result of attempting to add a model to the download queue.
enum EnqueueOutcome {
  started,
  queued,
  alreadyInstalled,
  alreadyActive,
  alreadyQueued,
}

/// Snapshot of one model inside the download queue / active transfer map.
class ModelDownloadItemState {
  final String modelId;
  final String displayName;
  final DownloadUiStatus status;
  final double progress;
  final int downloadedBytes;
  final int totalBytes;
  final double networkSpeedMBps;
  final Duration timeRemaining;
  final int? queuePosition;
  final String? errorMessagePt;
  final int? resolvedExpectedSize;
  final String? resolvedExpectedSha256;

  const ModelDownloadItemState({
    required this.modelId,
    required this.displayName,
    required this.status,
    this.progress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.networkSpeedMBps = -1,
    this.timeRemaining = const Duration(seconds: -1),
    this.queuePosition,
    this.errorMessagePt,
    this.resolvedExpectedSize,
    this.resolvedExpectedSha256,
  });

  ModelDownloadItemState copyWith({
    DownloadUiStatus? status,
    double? progress,
    int? downloadedBytes,
    int? totalBytes,
    double? networkSpeedMBps,
    Duration? timeRemaining,
    int? queuePosition,
    bool clearQueuePosition = false,
    String? errorMessagePt,
    bool clearError = false,
    int? resolvedExpectedSize,
    String? resolvedExpectedSha256,
  }) {
    return ModelDownloadItemState(
      modelId: modelId,
      displayName: displayName,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      networkSpeedMBps: networkSpeedMBps ?? this.networkSpeedMBps,
      timeRemaining: timeRemaining ?? this.timeRemaining,
      queuePosition:
          clearQueuePosition ? null : (queuePosition ?? this.queuePosition),
      errorMessagePt:
          clearError ? null : (errorMessagePt ?? this.errorMessagePt),
      resolvedExpectedSize: resolvedExpectedSize ?? this.resolvedExpectedSize,
      resolvedExpectedSha256:
          resolvedExpectedSha256 ?? this.resolvedExpectedSha256,
    );
  }
}

/// Immutable state exposed by [ModelDownloadController].
class ModelDownloadQueueState {
  final String? activeModelId;
  final List<String> fifoQueue;
  final Map<String, ModelDownloadItemState> items;
  final bool isInitialized;
  final int completedVersion;

  const ModelDownloadQueueState({
    this.activeModelId,
    this.fifoQueue = const [],
    this.items = const {},
    this.isInitialized = false,
    this.completedVersion = 0,
  });

  ModelDownloadItemState? itemFor(String modelId) => items[modelId];

  bool isQueued(String modelId) => fifoQueue.contains(modelId);

  int? queuePositionFor(String modelId) {
    final idx = fifoQueue.indexOf(modelId);
    return idx >= 0 ? idx + 1 : null;
  }

  List<ModelDownloadItemState> get interruptedItems => items.values
      .where((item) => item.status == DownloadUiStatus.interrupted)
      .toList();

  List<ModelDownloadItemState> get queuedItems => [
        for (final id in fifoQueue)
          if (items[id] != null) items[id]!,
      ];

  ModelDownloadItemState? get activeItem =>
      activeModelId != null ? items[activeModelId!] : null;

  /// Primary item to display in compact summaries like [HomeScreen].
  ModelDownloadItemState? get primaryDisplayItem {
    final active = activeItem;
    if (active != null) return active;
    final interrupted = interruptedItems;
    if (interrupted.isNotEmpty) return interrupted.first;
    final queued = queuedItems;
    if (queued.isNotEmpty) return queued.first;
    final paused = items.values
        .where((i) => i.status == DownloadUiStatus.paused)
        .toList();
    if (paused.isNotEmpty) return paused.first;
    return null;
  }
}

/// Global singleton controller coordinating FIFO model downloads, native
/// background progress notifications, lifecycle sync, and app-kill recovery.
class ModelDownloadController extends ChangeNotifier {
  static const String _fifoQueueSettingKey = 'download_fifo_queue';
  static const String _metadataSettingPrefix = 'download_meta_';

  final AppDatabase db;
  final ModelDownloadBackend backend;
  final ModelManager modelManager;
  final CatalogRepository catalogRepository;
  final HfClient? hfClient;

  ModelDownloadQueueState _state = const ModelDownloadQueueState();
  ModelDownloadQueueState get state => _state;

  StreamSubscription<ModelDownloadEvent>? _eventsSub;
  Future<void>? _initFuture;
  bool _isPumpingQueue = false;
  bool _disposed = false;
  final Map<String, DateTime> _lastDbPersistAt = {};
  final Map<String, double> _lastDbPersistProgress = {};
  final Set<String> _finalizingIds = {};

  ModelDownloadController({
    required this.db,
    required this.backend,
    required this.modelManager,
    required this.catalogRepository,
    this.hfClient,
  });

  Future<void> initialize() {
    if (_state.isInitialized) return Future.value();
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    _eventsSub ??= backend.events.listen(_onBackendEvent);
    await reconcileOnAppStart();
  }

  @override
  void dispose() {
    _disposed = true;
    _eventsSub?.cancel();
    _eventsSub = null;
    super.dispose();
  }

  /// Reconciles native background records, SQLite state, and persisted FIFO
  /// queue when the app boots (including after force-close / swipe-kill).
  Future<void> reconcileOnAppStart() async {
    await backend.initialize();
    await backend.syncFromBackground();

    final catalog = await catalogRepository.loadCatalog();
    final catalogById = {
      for (final m in catalog.allDownloadableVariants) m.id: m,
    };

    try {
      if (await modelManager.storageService.hasStoragePermission()) {
        await modelManager.migrateLegacyModelsIfNeeded();
        await modelManager.syncExistingModelsFromDisk(catalog);
      }
    } catch (_) {}

    final liveIds = await backend.getLiveTaskIds();
    final tracked = await backend.getTrackedDownloads();
    final dbModels = await db.listInstalledModels();
    final dbById = {for (final r in dbModels) r.id: r};
    final persistedQueue = await _readPersistedQueue();

    String? nextActiveId;
    final nextItems = <String, ModelDownloadItemState>{};
    final nextQueue = <String>[];

    // 1. Inspect native tracked records
    for (final rec in tracked) {
      final model = catalogById[rec.modelId];
      if (model == null) continue;

      final dbRec = dbById[rec.modelId];
      if (dbRec != null &&
          dbRec.status == InstalledModelStatus.ready &&
          File(dbRec.path).existsSync()) {
        await backend.clearTrackedRecord(rec.modelId);
        continue;
      }

      if (rec.state == BackendDownloadState.complete) {
        await _finalizeCompletedDownload(
          model,
          fallbackTotalBytes: rec.expectedFileSize,
        );
        continue;
      }

      final dbProgress = dbRec?.progress ?? 0.0;
      final effectiveProgress = rec.progress >= 0
          ? (rec.progress > dbProgress ? rec.progress : dbProgress)
          : dbProgress;
      final totalBytes =
          rec.expectedFileSize > 0 ? rec.expectedFileSize : model.sizeBytes;
      final downloadedBytes = (effectiveProgress * totalBytes).round();

      if (liveIds.contains(rec.modelId)) {
        // Still running/enqueued natively: reattach live progress bar.
        nextActiveId ??= rec.modelId;
        nextItems[rec.modelId] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.downloading,
          progress: effectiveProgress.clamp(0.0, 1.0),
          downloadedBytes: downloadedBytes,
          totalBytes: totalBytes,
        );
      } else if (rec.state == BackendDownloadState.paused) {
        nextItems[rec.modelId] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.paused,
          progress: effectiveProgress.clamp(0.0, 1.0),
          downloadedBytes: downloadedBytes,
          totalBytes: totalBytes,
        );
      } else if (rec.state == BackendDownloadState.running ||
          rec.state == BackendDownloadState.enqueued ||
          rec.state == BackendDownloadState.waitingToRetry) {
        // App was force-closed / killed while active. Clear orphan native
        // state/notification and mark as interrupted so user can resume cleanly.
        await backend.cancel(rec.modelId);
        final finalPath = dbRec?.path ?? await _expectedFinalPath(model);
        await db.upsertInstalledModel(
          InstalledModelRecord(
            id: model.id,
            path: finalPath,
            sizeBytes: totalBytes,
            status: InstalledModelStatus.paused,
            downloadedBytes: downloadedBytes,
            downloadedAt: DateTime.now(),
          ),
        );
        nextItems[rec.modelId] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.interrupted,
          progress: effectiveProgress.clamp(0.0, 1.0),
          downloadedBytes: downloadedBytes,
          totalBytes: totalBytes,
        );
      } else if (rec.state == BackendDownloadState.failed ||
          rec.state == BackendDownloadState.notFound) {
        nextItems[rec.modelId] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.failed,
          progress: effectiveProgress.clamp(0.0, 1.0),
          downloadedBytes: downloadedBytes,
          totalBytes: totalBytes,
          errorMessagePt: rec.errorMessage,
        );
      }
    }

    // 2. Inspect SQLite records for downloads not represented above (e.g. abrupt kill)
    for (final dbRec in dbModels) {
      final model = catalogById[dbRec.id];
      if (model == null) continue;
      if (nextItems.containsKey(model.id)) continue;
      if (dbRec.status == InstalledModelStatus.ready &&
          File(dbRec.path).existsSync()) {
        continue;
      }

      if (dbRec.status == InstalledModelStatus.downloading) {
        final partFile = File('${dbRec.path}.part');
        final diskBytes = partFile.existsSync() ? partFile.lengthSync() : 0;
        final bestBytes =
            diskBytes > dbRec.downloadedBytes ? diskBytes : dbRec.downloadedBytes;
        final totalBytes =
            dbRec.sizeBytes > 0 ? dbRec.sizeBytes : model.sizeBytes;
        final pct = totalBytes > 0
            ? (bestBytes / totalBytes).clamp(0.0, 1.0)
            : 0.0;

        await backend.cancel(model.id);
        await db.upsertInstalledModel(
          InstalledModelRecord(
            id: model.id,
            path: dbRec.path,
            sizeBytes: totalBytes,
            status: InstalledModelStatus.paused,
            downloadedBytes: bestBytes,
            downloadedAt: DateTime.now(),
          ),
        );
        nextItems[model.id] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.interrupted,
          progress: pct,
          downloadedBytes: bestBytes,
          totalBytes: totalBytes,
        );
      } else if (dbRec.status == InstalledModelStatus.paused) {
        final partFile = File('${dbRec.path}.part');
        final diskBytes = partFile.existsSync() ? partFile.lengthSync() : 0;
        final bestBytes =
            diskBytes > dbRec.downloadedBytes ? diskBytes : dbRec.downloadedBytes;
        final totalBytes =
            dbRec.sizeBytes > 0 ? dbRec.sizeBytes : model.sizeBytes;
        final pct = totalBytes > 0
            ? (bestBytes / totalBytes).clamp(0.0, 1.0)
            : 0.0;
        if (bestBytes > 0 || diskBytes > 0) {
          nextItems[model.id] = ModelDownloadItemState(
            modelId: model.id,
            displayName: model.displayName,
            status: DownloadUiStatus.paused,
            progress: pct,
            downloadedBytes: bestBytes,
            totalBytes: totalBytes,
          );
        }
      }
    }

    // 3. Reconcile persisted FIFO queue
    for (final queuedId in persistedQueue) {
      if (queuedId == nextActiveId) continue;
      final model = catalogById[queuedId];
      if (model == null) continue;
      final dbRec = dbById[queuedId];
      if (dbRec != null &&
          dbRec.status == InstalledModelStatus.ready &&
          File(dbRec.path).existsSync()) {
        continue;
      }

      if (nextActiveId != null) {
        // Active download survived in background -> keep FIFO queue running!
        nextQueue.add(queuedId);
        final pos = nextQueue.length;
        final existing = nextItems[queuedId];
        nextItems[queuedId] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.queued,
          progress: existing?.progress ?? 0.0,
          downloadedBytes: existing?.downloadedBytes ?? 0,
          totalBytes: model.sizeBytes,
          queuePosition: pos,
        );
      } else {
        // App was killed while items were queued -> hold as interrupted for user confirmation.
        final existing = nextItems[queuedId];
        nextItems[queuedId] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.interrupted,
          progress: existing?.progress ?? 0.0,
          downloadedBytes: existing?.downloadedBytes ?? 0,
          totalBytes: model.sizeBytes,
        );
      }
    }

    await _savePersistedQueue(nextQueue);
    _state = ModelDownloadQueueState(
      activeModelId: nextActiveId,
      fifoQueue: List.unmodifiable(nextQueue),
      items: Map.unmodifiable(nextItems),
      isInitialized: true,
      completedVersion: _state.completedVersion,
    );
    notifyListeners();
  }

  /// Syncs foreground UI with background downloader events on app resume / screen unlock.
  Future<void> syncWithBackend() async {
    if (!_state.isInitialized) {
      await initialize();
      return;
    }

    await backend.syncFromBackground();
    final liveIds = await backend.getLiveTaskIds();
    final tracked = await backend.getTrackedDownloads();
    final catalog = await catalogRepository.loadCatalog();
    final catalogById = {
      for (final m in catalog.allDownloadableVariants) m.id: m,
    };

    final updatedItems = Map<String, ModelDownloadItemState>.from(_state.items);
    String? activeId = _state.activeModelId;
    bool changed = false;

    for (final rec in tracked) {
      final model = catalogById[rec.modelId];
      if (model == null) continue;

      if (rec.state == BackendDownloadState.complete) {
        await _finalizeCompletedDownload(
          model,
          fallbackTotalBytes: rec.expectedFileSize,
        );
        return;
      }

      if (liveIds.contains(rec.modelId)) {
        final prev = updatedItems[rec.modelId];
        final total = rec.expectedFileSize > 0
            ? rec.expectedFileSize
            : (prev?.totalBytes ?? model.sizeBytes);
        final nextProgress = rec.progress >= 0
            ? rec.progress.clamp(0.0, 1.0)
            : (prev?.progress ?? 0.0);
        updatedItems[rec.modelId] = ModelDownloadItemState(
          modelId: model.id,
          displayName: model.displayName,
          status: DownloadUiStatus.downloading,
          progress: nextProgress,
          downloadedBytes: (nextProgress * total).round(),
          totalBytes: total,
        );
        activeId = rec.modelId;
        changed = true;
      }
    }

    if (changed) {
      _state = ModelDownloadQueueState(
        activeModelId: activeId,
        fifoQueue: _state.fifoQueue,
        items: Map.unmodifiable(updatedItems),
        isInitialized: _state.isInitialized,
        completedVersion: _state.completedVersion,
      );
      notifyListeners();
    }
  }

  /// Requests downloading [model]. Runs immediately if idle, or appends strictly
  /// to the end of the FIFO queue if another download is already active.
  Future<EnqueueOutcome> enqueueModel(CatalogModel model) async {
    await initialize();

    final dbRec = await db.getInstalledModel(model.id);
    if (dbRec != null &&
        dbRec.status == InstalledModelStatus.ready &&
        await File(dbRec.path).exists()) {
      return EnqueueOutcome.alreadyInstalled;
    }

    if (_state.activeModelId == model.id) {
      return EnqueueOutcome.alreadyActive;
    }

    final existingPos = _state.queuePositionFor(model.id);
    if (existingPos != null) {
      return EnqueueOutcome.alreadyQueued;
    }

    // Validate preconditions upfront so invalid/oversized requests fail immediately.
    await modelManager.validateDownloadPreconditions(model);

    if (_state.activeModelId != null) {
      final nextQueue = List<String>.from(_state.fifoQueue)..add(model.id);
      await _savePersistedQueue(nextQueue);

      final prevItem = _state.items[model.id];
      final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
      nextItems[model.id] = ModelDownloadItemState(
        modelId: model.id,
        displayName: model.displayName,
        status: DownloadUiStatus.queued,
        progress: prevItem?.progress ?? (dbRec?.progress ?? 0.0),
        downloadedBytes:
            prevItem?.downloadedBytes ?? (dbRec?.downloadedBytes ?? 0),
        totalBytes: model.sizeBytes,
        queuePosition: nextQueue.length,
      );
      _updateState(fifoQueue: nextQueue, items: nextItems);
      return EnqueueOutcome.queued;
    }

    await _startOrResumeInternal(model);
    return EnqueueOutcome.started;
  }

  /// Pauses the active download (preserving partial progress).
  Future<void> pauseDownload(String modelId) async {
    await initialize();
    await backend.pause(modelId);
  }

  /// Resumes a paused, interrupted, or failed download (respecting the
  /// single-active-download FIFO rule if another download is already running).
  Future<void> resumeModel(CatalogModel model) async {
    await initialize();

    if (_state.activeModelId != null && _state.activeModelId != model.id) {
      await enqueueModel(model);
      return;
    }

    await modelManager.validateDownloadPreconditions(model);
    await _startOrResumeInternal(model);
  }

  /// Resumes interrupted downloads left after a full app kill in FIFO order.
  Future<void> resumeInterruptedDownloads() async {
    await initialize();
    final interrupted = _state.interruptedItems;
    if (interrupted.isEmpty) return;

    final catalog = await catalogRepository.loadCatalog();
    final catalogById = {
      for (final m in catalog.allDownloadableVariants) m.id: m,
    };

    CatalogModel? firstModel;
    final remainingQueue = <String>[..._state.fifoQueue];
    final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);

    for (final item in interrupted) {
      final model = catalogById[item.modelId];
      if (model == null) continue;
      if (firstModel == null && _state.activeModelId == null) {
        firstModel = model;
      } else if (!remainingQueue.contains(model.id) &&
          model.id != _state.activeModelId) {
        remainingQueue.add(model.id);
      }
    }

    for (int i = 0; i < remainingQueue.length; i++) {
      final id = remainingQueue[i];
      final existing = nextItems[id];
      final model = catalogById[id];
      if (model != null) {
        nextItems[id] = (existing ??
                ModelDownloadItemState(
                  modelId: model.id,
                  displayName: model.displayName,
                  status: DownloadUiStatus.queued,
                  totalBytes: model.sizeBytes,
                ))
            .copyWith(
          status: DownloadUiStatus.queued,
          queuePosition: i + 1,
          clearError: true,
        );
      }
    }

    await _savePersistedQueue(remainingQueue);
    _updateState(fifoQueue: remainingQueue, items: nextItems);

    if (firstModel != null) {
      await modelManager.validateDownloadPreconditions(firstModel);
      await _startOrResumeInternal(firstModel);
    }
  }

  /// Clears all interrupted entries and deletes their partial files/queue.
  Future<void> discardInterruptedDownloads() async {
    await initialize();
    final interrupted = _state.interruptedItems;
    if (interrupted.isEmpty) return;

    final catalog = await catalogRepository.loadCatalog();
    final catalogById = {
      for (final m in catalog.allDownloadableVariants) m.id: m,
    };
    final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);

    for (final item in interrupted) {
      await backend.cancel(item.modelId);
      final model = catalogById[item.modelId];
      if (model != null) {
        await modelManager.cancelAndDeleteModel(model.id, model.file);
      } else {
        await db.deleteInstalledModel(item.modelId);
      }
      nextItems.remove(item.modelId);
    }

    _updateState(items: nextItems);
  }

  /// Removes a waiting model from the FIFO queue without stopping the active download.
  Future<void> removeFromQueue(String modelId) async {
    await initialize();
    if (!_state.fifoQueue.contains(modelId)) return;

    final nextQueue = List<String>.from(_state.fifoQueue)..remove(modelId);
    final nextItems = Map<String, ModelDownloadItemState>.from(_state.items)
      ..remove(modelId);

    for (int i = 0; i < nextQueue.length; i++) {
      final id = nextQueue[i];
      final existing = nextItems[id];
      if (existing != null) {
        nextItems[id] = existing.copyWith(queuePosition: i + 1);
      }
    }

    await _savePersistedQueue(nextQueue);
    _updateState(fifoQueue: nextQueue, items: nextItems);
  }

  /// Cancels an active/paused/queued/interrupted download and removes partial data.
  Future<void> cancelDownload(CatalogModel model) async {
    await initialize();

    if (_state.fifoQueue.contains(model.id)) {
      await removeFromQueue(model.id);
      return;
    }

    final wasActive = _state.activeModelId == model.id;
    await backend.cancel(model.id);
    await modelManager.cancelAndDeleteModel(model.id, model.file);

    final nextItems = Map<String, ModelDownloadItemState>.from(_state.items)
      ..remove(model.id);

    _updateState(
      activeModelId: wasActive ? null : _state.activeModelId,
      clearActive: wasActive,
      items: nextItems,
    );

    if (wasActive) {
      await _pumpNextInQueue();
    }
  }

  Future<void> _startOrResumeInternal(CatalogModel model) async {
    final token = await modelManager.tokenStore.getHfToken();
    final paths = await modelManager.resolveDownloadPaths(model);

    int expectedSize = model.sizeBytes;
    String? expectedSha = model.sha256;
    if (hfClient != null) {
      try {
        final meta = await hfClient!.fetchMetadata(
          repo: model.repo,
          file: model.file,
          bearerToken: token,
        );
        if (meta.contentLength > 0) expectedSize = meta.contentLength;
        expectedSha ??= meta.sha256;
      } catch (_) {}
    }

    if (_disposed) return;

    await db.setSetting(
      '$_metadataSettingPrefix${model.id}',
      jsonEncode({
        'expectedSize': expectedSize,
        'expectedSha': ?expectedSha,
      }),
    );

    if (_disposed) return;

    final existingItem = _state.items[model.id];
    final dbRec = await db.getInstalledModel(model.id);
    if (_disposed) return;
    final prevProgress = existingItem?.progress ?? (dbRec?.progress ?? 0.0);
    final prevBytes =
        existingItem?.downloadedBytes ?? (dbRec?.downloadedBytes ?? 0);

    await db.upsertInstalledModel(
      InstalledModelRecord(
        id: model.id,
        path: paths.finalFile.path,
        sizeBytes: expectedSize,
        status: InstalledModelStatus.downloading,
        downloadedBytes: prevBytes,
        downloadedAt: DateTime.now(),
      ),
    );

    final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
    nextItems[model.id] = ModelDownloadItemState(
      modelId: model.id,
      displayName: model.displayName,
      status: DownloadUiStatus.downloading,
      progress: prevProgress.clamp(0.0, 1.0),
      downloadedBytes: prevBytes,
      totalBytes: expectedSize,
      resolvedExpectedSize: expectedSize,
      resolvedExpectedSha256: expectedSha,
    );
    _updateState(activeModelId: model.id, items: nextItems);

    final request = ModelDownloadRequest(
      modelId: model.id,
      displayName: model.displayName,
      url: HfClient.resolveUrl(model.repo, model.file),
      directoryPath: paths.dir.path,
      partFileName: '${model.file}.part',
      tempDirPath: paths.tempDir.path,
      headers: {
        if (token != null && token.trim().isNotEmpty)
          'Authorization': 'Bearer ${token.trim()}',
      },
    );

    bool started = false;
    final tracked = await backend.getTrackedDownloads();
    final hasPausedBackendRecord = tracked.any(
      (r) =>
          r.modelId == model.id &&
          r.state == BackendDownloadState.paused &&
          r.canResume,
    );

    if (hasPausedBackendRecord ||
        existingItem?.status == DownloadUiStatus.paused ||
        existingItem?.status == DownloadUiStatus.interrupted) {
      started = await backend.resume(request);
    }
    if (!started) {
      started = await backend.enqueue(request);
    }

    if (!started) {
      await db.upsertInstalledModel(
        InstalledModelRecord(
          id: model.id,
          path: paths.finalFile.path,
          sizeBytes: expectedSize,
          status: InstalledModelStatus.failed,
          downloadedBytes: prevBytes,
          downloadedAt: DateTime.now(),
        ),
      );
      final failedItems = Map<String, ModelDownloadItemState>.from(_state.items);
      failedItems[model.id] = nextItems[model.id]!.copyWith(
        status: DownloadUiStatus.failed,
        errorMessagePt: 'Não foi possível iniciar o download de ${model.displayName}.',
      );
      _updateState(clearActive: true, items: failedItems);
      await _pumpNextInQueue();
    }
  }

  Future<void> _onBackendEvent(ModelDownloadEvent event) async {
    if (_disposed) return;
    switch (event) {
      case ModelDownloadProgressEvent():
        await _handleProgressEvent(event);
      case ModelDownloadStatusEvent():
        await _handleStatusEvent(event);
    }
  }

  Future<void> _handleProgressEvent(ModelDownloadProgressEvent event) async {
    if (event.progress < 0) return;

    final current = _state.items[event.modelId];
    if (current == null) return;

    final clamped = event.progress.clamp(0.0, 1.0);
    final totalBytes =
        event.expectedFileSize > 0 ? event.expectedFileSize : current.totalBytes;
    final downloadedBytes =
        totalBytes > 0 ? (totalBytes * clamped).round() : current.downloadedBytes;

    final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
    nextItems[event.modelId] = current.copyWith(
      status: DownloadUiStatus.downloading,
      progress: clamped,
      downloadedBytes: downloadedBytes,
      totalBytes: totalBytes,
      networkSpeedMBps: event.networkSpeedMBps,
      timeRemaining: event.timeRemaining,
      clearError: true,
    );
    _updateState(activeModelId: event.modelId, items: nextItems);

    final now = DateTime.now();
    final lastTime = _lastDbPersistAt[event.modelId];
    final lastPct = _lastDbPersistProgress[event.modelId] ?? 0.0;
    if (lastTime == null ||
        now.difference(lastTime).inSeconds >= 3 ||
        (clamped - lastPct).abs() >= 0.02 ||
        clamped >= 1.0) {
      _lastDbPersistAt[event.modelId] = now;
      _lastDbPersistProgress[event.modelId] = clamped;
      final existing = await db.getInstalledModel(event.modelId);
      if (existing != null && existing.status != InstalledModelStatus.ready) {
        await db.upsertInstalledModel(
          InstalledModelRecord(
            id: existing.id,
            path: existing.path,
            sizeBytes: totalBytes > 0 ? totalBytes : existing.sizeBytes,
            status: InstalledModelStatus.downloading,
            downloadedBytes: downloadedBytes,
            downloadedAt: existing.downloadedAt,
          ),
        );
      }
    }
  }

  Future<void> _handleStatusEvent(ModelDownloadStatusEvent event) async {
    final catalog = await catalogRepository.loadCatalog();
    final model = catalog.findById(event.modelId);
    final existing = _state.items[event.modelId];

    switch (event.state) {
      case BackendDownloadState.enqueued:
      case BackendDownloadState.running:
      case BackendDownloadState.waitingToRetry:
        if (model == null) return;
        final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
        nextItems[model.id] = (existing ??
                ModelDownloadItemState(
                  modelId: model.id,
                  displayName: model.displayName,
                  status: DownloadUiStatus.downloading,
                  totalBytes: model.sizeBytes,
                ))
            .copyWith(
          status: DownloadUiStatus.downloading,
          clearQueuePosition: true,
          clearError: true,
        );
        _updateState(activeModelId: model.id, items: nextItems);

      case BackendDownloadState.paused:
        if (existing == null) return;
        final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
        nextItems[event.modelId] = existing.copyWith(
          status: DownloadUiStatus.paused,
          clearError: true,
        );
        final dbRec = await db.getInstalledModel(event.modelId);
        if (dbRec != null) {
          await db.upsertInstalledModel(
            InstalledModelRecord(
              id: dbRec.id,
              path: dbRec.path,
              sizeBytes: dbRec.sizeBytes,
              status: InstalledModelStatus.paused,
              downloadedBytes: existing.downloadedBytes,
              downloadedAt: DateTime.now(),
            ),
          );
        }
        final wasActive = _state.activeModelId == event.modelId;
        _updateState(
          clearActive: wasActive,
          items: nextItems,
        );
        if (wasActive && _state.fifoQueue.isNotEmpty) {
          await _pumpNextInQueue();
        }

      case BackendDownloadState.canceled:
        final nextItems = Map<String, ModelDownloadItemState>.from(_state.items)
          ..remove(event.modelId);
        final wasActive = _state.activeModelId == event.modelId;
        if (model != null) {
          await modelManager.cancelAndDeleteModel(model.id, model.file);
        }
        _updateState(
          clearActive: wasActive,
          items: nextItems,
        );
        if (wasActive) {
          await _pumpNextInQueue();
        }

      case BackendDownloadState.failed:
      case BackendDownloadState.notFound:
        final msg = event.errorMessage ??
            (event.state == BackendDownloadState.notFound
                ? 'Arquivo do modelo não encontrado no Hugging Face.'
                : 'Falha ao baixar o modelo. Você pode tentar novamente.');
        final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
        if (existing != null) {
          nextItems[event.modelId] = existing.copyWith(
            status: DownloadUiStatus.failed,
            errorMessagePt: msg,
          );
        } else if (model != null) {
          nextItems[event.modelId] = ModelDownloadItemState(
            modelId: model.id,
            displayName: model.displayName,
            status: DownloadUiStatus.failed,
            totalBytes: model.sizeBytes,
            errorMessagePt: msg,
          );
        }
        final dbRec = await db.getInstalledModel(event.modelId);
        if (dbRec != null && dbRec.status != InstalledModelStatus.ready) {
          await db.upsertInstalledModel(
            InstalledModelRecord(
              id: dbRec.id,
              path: dbRec.path,
              sizeBytes: dbRec.sizeBytes,
              status: (existing?.downloadedBytes ?? 0) > 0
                  ? InstalledModelStatus.paused
                  : InstalledModelStatus.failed,
              downloadedBytes: existing?.downloadedBytes ?? dbRec.downloadedBytes,
              downloadedAt: DateTime.now(),
            ),
          );
        }
        final wasActive = _state.activeModelId == event.modelId;
        _updateState(clearActive: wasActive, items: nextItems);
        if (wasActive) {
          await _pumpNextInQueue();
        }

      case BackendDownloadState.complete:
        if (model == null) return;
        await _finalizeCompletedDownload(model);
    }
  }

  Future<void> _finalizeCompletedDownload(
    CatalogModel model, {
    int? fallbackTotalBytes,
  }) async {
    if (_finalizingIds.contains(model.id)) return;
    _finalizingIds.add(model.id);

    try {
      final currentItem = _state.items[model.id];
      final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
      if (currentItem != null) {
        nextItems[model.id] = currentItem.copyWith(
          status: DownloadUiStatus.verifying,
          progress: 1.0,
        );
        _updateState(items: nextItems);
      }

      final paths = await modelManager.resolveDownloadPaths(model);
      final metaJson = await db.getSetting('$_metadataSettingPrefix${model.id}');
      int? expectedSize = currentItem?.resolvedExpectedSize ?? fallbackTotalBytes;
      String? expectedSha = currentItem?.resolvedExpectedSha256;
      if (metaJson != null && metaJson.isNotEmpty) {
        try {
          final parsed = jsonDecode(metaJson) as Map<String, dynamic>;
          expectedSize ??= (parsed['expectedSize'] as num?)?.toInt();
          expectedSha ??= parsed['expectedSha'] as String?;
        } catch (_) {}
      }

      await modelManager.finalizeDownloadedPartFile(
        model: model,
        partFile: paths.partFile,
        finalFile: paths.finalFile,
        expectedSize: expectedSize,
        expectedSha256: expectedSha,
      );

      await backend.clearTrackedRecord(model.id);
      _lastDbPersistAt.remove(model.id);
      _lastDbPersistProgress.remove(model.id);

      final cleanedItems = Map<String, ModelDownloadItemState>.from(_state.items)
        ..remove(model.id);
      final wasActive = _state.activeModelId == model.id;
      _state = ModelDownloadQueueState(
        activeModelId: wasActive ? null : _state.activeModelId,
        fifoQueue: _state.fifoQueue,
        items: Map.unmodifiable(cleanedItems),
        isInitialized: _state.isInitialized,
        completedVersion: _state.completedVersion + 1,
      );
      notifyListeners();
    } on LoriException catch (e) {
      final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
      final existing = nextItems[model.id];
      nextItems[model.id] = (existing ??
              ModelDownloadItemState(
                modelId: model.id,
                displayName: model.displayName,
                status: DownloadUiStatus.failed,
                totalBytes: model.sizeBytes,
              ))
          .copyWith(
        status: DownloadUiStatus.failed,
        errorMessagePt: e.messagePt,
      );
      _updateState(
        clearActive: _state.activeModelId == model.id,
        items: nextItems,
      );
    } finally {
      _finalizingIds.remove(model.id);
      await _pumpNextInQueue();
    }
  }

  Future<void> _pumpNextInQueue() async {
    if (_isPumpingQueue) return;
    _isPumpingQueue = true;
    try {
      while (!_disposed &&
          _state.activeModelId == null &&
          _state.fifoQueue.isNotEmpty) {
        final nextQueue = List<String>.from(_state.fifoQueue);
        final nextId = nextQueue.removeAt(0);
        if (_disposed) return;
        await _savePersistedQueue(nextQueue);
        if (_disposed) return;

        final nextItems = Map<String, ModelDownloadItemState>.from(_state.items);
        for (int i = 0; i < nextQueue.length; i++) {
          final qid = nextQueue[i];
          final qItem = nextItems[qid];
          if (qItem != null) {
            nextItems[qid] = qItem.copyWith(queuePosition: i + 1);
          }
        }
        _updateState(fifoQueue: nextQueue, items: nextItems);

        final catalog = await catalogRepository.loadCatalog();
        if (_disposed) return;
        final nextModel = catalog.findById(nextId);
        if (nextModel == null) {
          nextItems.remove(nextId);
          _updateState(items: nextItems);
          continue;
        }

        try {
          await modelManager.validateDownloadPreconditions(nextModel);
          if (_disposed) return;
          await _startOrResumeInternal(nextModel);
          break;
        } on LoriException catch (e) {
          final failedItems =
              Map<String, ModelDownloadItemState>.from(_state.items);
          failedItems[nextId] = ModelDownloadItemState(
            modelId: nextModel.id,
            displayName: nextModel.displayName,
            status: DownloadUiStatus.failed,
            totalBytes: nextModel.sizeBytes,
            errorMessagePt: e.messagePt,
          );
          _updateState(clearActive: true, items: failedItems);
        }
      }
    } finally {
      _isPumpingQueue = false;
    }
  }

  void _updateState({
    String? activeModelId,
    bool clearActive = false,
    List<String>? fifoQueue,
    Map<String, ModelDownloadItemState>? items,
  }) {
    if (_disposed) return;
    _state = ModelDownloadQueueState(
      activeModelId:
          clearActive ? null : (activeModelId ?? _state.activeModelId),
      fifoQueue: List.unmodifiable(fifoQueue ?? _state.fifoQueue),
      items: Map.unmodifiable(items ?? _state.items),
      isInitialized: _state.isInitialized,
      completedVersion: _state.completedVersion,
    );
    notifyListeners();
  }

  Future<List<String>> _readPersistedQueue() async {
    final raw = await db.getSetting(_fifoQueueSettingKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _savePersistedQueue(List<String> queue) async {
    await db.setSetting(_fifoQueueSettingKey, jsonEncode(queue));
  }

  Future<String> _expectedFinalPath(CatalogModel model) async {
    final paths = await modelManager.resolveDownloadPaths(model);
    return paths.finalFile.path;
  }
}
