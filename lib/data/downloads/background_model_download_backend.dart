import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bd;
import 'package:permission_handler/permission_handler.dart' as ph;

import 'model_download_backend.dart';

/// Native Android/Desktop implementation of [ModelDownloadBackend] backed by
/// `background_downloader` with system progress notifications and foreground mode.
class BackgroundModelDownloadBackend implements ModelDownloadBackend {
  static const String modelsGroup = 'lori_models';

  bd.FileDownloader? _injectedDownloader;
  bd.FileDownloader get _client => _injectedDownloader ??= bd.FileDownloader();

  final StreamController<ModelDownloadEvent> _eventController =
      StreamController<ModelDownloadEvent>.broadcast();
  final Map<String, bd.DownloadTask> _knownTasks = {};

  bool _initialized = false;
  Future<void>? _initFuture;
  String? _configuredTempPath;

  BackgroundModelDownloadBackend({bd.FileDownloader? downloader})
      : _injectedDownloader = downloader;

  @override
  Stream<ModelDownloadEvent> get events => _eventController.stream;

  @override
  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    // Register group callbacks BEFORE calling FileDownloader().start()
    // so missed background events are routed directly to our controller.
    _client.registerCallbacks(
      group: modelsGroup,
      taskStatusCallback: _handleStatusUpdate,
      taskProgressCallback: _handleProgressUpdate,
    );

    _client.configureNotificationForGroup(
      modelsGroup,
      running: const bd.TaskNotification(
        'Baixando {displayName}',
        'Progresso: {progress}',
      ),
      paused: const bd.TaskNotification(
        'Download pausado: {displayName}',
        'Abra a Lori para retomar de {progress}',
      ),
      complete: const bd.TaskNotification(
        'Modelo pronto: {displayName}',
        'Download concluído em Lori/models',
      ),
      error: const bd.TaskNotification(
        'Falha no download: {displayName}',
        'Abra a Lori para retomar de onde parou',
      ),
      progressBar: true,
    );

    try {
      await _client.configure(
        globalConfig: const [
          // Enforce strictly 1 active download at a time in the native layer too.
          (bd.Config.holdingQueue, (1, 1, 1)),
        ],
        androidConfig: const [
          (bd.Config.runInForeground, bd.Config.always),
          (bd.Config.useCacheDir, bd.Config.never),
        ],
      );
    } catch (_) {
      // Best effort: some desktop/test contexts may ignore Android-only configs.
    }

    await _client.start(
      autoCleanDatabase: true,
      doRescheduleKilledTasks: false,
    );
    _initialized = true;
  }

  @override
  Future<bool> hasNotificationPermission() async {
    if (!Platform.isAndroid) return true;
    final bdStatus =
        await _client.permissions.status(bd.PermissionType.notifications);
    if (bdStatus == bd.PermissionStatus.granted) return true;
    return ph.Permission.notification.isGranted;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    if (!Platform.isAndroid) return true;
    if (await hasNotificationPermission()) return true;

    final status =
        await _client.permissions.request(bd.PermissionType.notifications);
    if (status == bd.PermissionStatus.granted) return true;

    final phStatus = await ph.Permission.notification.request();
    return phStatus.isGranted;
  }

  @override
  Future<bool> enqueue(ModelDownloadRequest request) async {
    await initialize();
    await _ensureTempFilePath(request.tempDirPath);

    final task = _buildTask(request);
    _knownTasks[request.modelId] = task;
    return _client.enqueue(task);
  }

  @override
  Future<bool> pause(String modelId) async {
    await initialize();
    final task = await _resolveTask(modelId);
    if (task == null) return false;
    return _client.pause(task);
  }

  @override
  Future<bool> resume(ModelDownloadRequest request) async {
    await initialize();
    await _ensureTempFilePath(request.tempDirPath);

    // Prefer the previously stored task instance when available, falling back
    // to a freshly constructed DownloadTask with matching taskId.
    final task = await _resolveTask(request.modelId) ?? _buildTask(request);
    _knownTasks[request.modelId] = task;
    return _client.resume(task);
  }

  @override
  Future<bool> cancel(String modelId) async {
    await initialize();
    _knownTasks.remove(modelId);
    final canceled = await _client.cancelTaskWithId(modelId);
    await _client.database.deleteRecordWithId(modelId);
    return canceled;
  }

  @override
  Future<void> syncFromBackground() async {
    await initialize();
    await _client.resumeFromBackground();
  }

  @override
  Future<Set<String>> getLiveTaskIds() async {
    await initialize();
    final ids = await _client.allTaskIds(
      group: modelsGroup,
      includeTasksWaitingToRetry: true,
    );
    return ids.toSet();
  }

  @override
  Future<List<TrackedBackendDownload>> getTrackedDownloads() async {
    await initialize();
    final records = await _client.database.allRecords(group: modelsGroup);
    final result = <TrackedBackendDownload>[];
    for (final rec in records) {
      if (rec.task is bd.DownloadTask) {
        _knownTasks[rec.taskId] = rec.task as bd.DownloadTask;
      }
      final mappedState = _mapStatus(rec.status);
      bool canResume = false;
      if (mappedState == BackendDownloadState.paused) {
        canResume = true;
      }
      result.add(
        TrackedBackendDownload(
          modelId: rec.taskId,
          state: mappedState,
          progress: rec.progress,
          expectedFileSize: rec.expectedFileSize,
          errorMessage: _formatExceptionPt(rec.exception, null),
          canResume: canResume,
        ),
      );
    }
    return result;
  }

  @override
  Future<void> clearTrackedRecord(String modelId) async {
    await initialize();
    _knownTasks.remove(modelId);
    await _client.database.deleteRecordWithId(modelId);
  }

  @override
  Future<void> dispose() async {
    if (_initialized && _injectedDownloader != null) {
      _injectedDownloader!.unregisterCallbacks(group: modelsGroup);
    }
    await _eventController.close();
  }

  Future<void> _ensureTempFilePath(String? tempDirPath) async {
    if (tempDirPath == null ||
        tempDirPath.isEmpty ||
        tempDirPath == _configuredTempPath) {
      return;
    }
    try {
      final dir = Directory(tempDirPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      await _client.configure(
        androidConfig: (bd.Config.tempFilePath, tempDirPath),
      );
      _configuredTempPath = tempDirPath;
    } catch (_) {
      // Ignore if platform rejects custom temp path; downloader falls back cleanly.
    }
  }

  Future<bd.DownloadTask?> _resolveTask(String modelId) async {
    final cached = _knownTasks[modelId];
    if (cached != null) return cached;

    final live = await _client.taskForId(modelId);
    if (live is bd.DownloadTask) {
      _knownTasks[modelId] = live;
      return live;
    }

    final record = await _client.database.recordForId(modelId);
    if (record != null && record.task is bd.DownloadTask) {
      final task = record.task as bd.DownloadTask;
      _knownTasks[modelId] = task;
      return task;
    }
    return null;
  }

  bd.DownloadTask _buildTask(ModelDownloadRequest request) {
    return bd.DownloadTask(
      taskId: request.modelId,
      url: request.url,
      headers: request.headers,
      filename: request.partFileName,
      directory: request.directoryPath,
      baseDirectory: bd.BaseDirectory.root,
      group: modelsGroup,
      updates: bd.Updates.statusAndProgress,
      allowPause: true,
      retries: 2,
      displayName: request.displayName,
    );
  }

  void _handleStatusUpdate(bd.TaskStatusUpdate update) {
    if (update.task is bd.DownloadTask) {
      _knownTasks[update.task.taskId] = update.task as bd.DownloadTask;
    }
    if (_eventController.isClosed) return;
    _eventController.add(
      ModelDownloadStatusEvent(
        modelId: update.task.taskId,
        state: _mapStatus(update.status),
        statusCode: update.responseStatusCode,
        errorMessage: _formatExceptionPt(
          update.exception,
          update.responseStatusCode,
        ),
      ),
    );
  }

  void _handleProgressUpdate(bd.TaskProgressUpdate update) {
    if (_eventController.isClosed) return;
    _eventController.add(
      ModelDownloadProgressEvent(
        modelId: update.task.taskId,
        progress: update.progress,
        expectedFileSize: update.expectedFileSize,
        networkSpeedMBps: update.networkSpeed,
        timeRemaining: update.timeRemaining,
      ),
    );
  }

  static BackendDownloadState _mapStatus(bd.TaskStatus status) {
    return switch (status) {
      bd.TaskStatus.enqueued => BackendDownloadState.enqueued,
      bd.TaskStatus.running => BackendDownloadState.running,
      bd.TaskStatus.paused => BackendDownloadState.paused,
      bd.TaskStatus.complete => BackendDownloadState.complete,
      bd.TaskStatus.canceled => BackendDownloadState.canceled,
      bd.TaskStatus.notFound => BackendDownloadState.notFound,
      bd.TaskStatus.waitingToRetry => BackendDownloadState.waitingToRetry,
      bd.TaskStatus.failed => BackendDownloadState.failed,
    };
  }

  static String? _formatExceptionPt(
    bd.TaskException? exception,
    int? statusCode,
  ) {
    final code = statusCode ??
        (exception is bd.TaskHttpException ? exception.httpResponseCode : null);
    if (code == 401 || code == 403) {
      return 'Acesso negado ($code) no Hugging Face. Configure seu Token HF em Configurações e aceite a licença do modelo.';
    }
    if (code == 404) {
      return 'Arquivo do modelo não encontrado no Hugging Face (404).';
    }
    if (exception == null) return null;
    return switch (exception) {
      bd.TaskConnectionException() =>
        'Falha na conexão ao baixar o modelo. Você pode retomar de onde parou.',
      bd.TaskFileSystemException() =>
        'Erro ao gravar o arquivo na pasta Lori/models: ${exception.description}',
      bd.TaskResumeException() =>
        'Não foi possível retomar o download anterior. Tente baixar novamente.',
      bd.TaskHttpException() =>
        'Erro HTTP ${exception.httpResponseCode} ao baixar o modelo.',
      _ => exception.description.isNotEmpty
          ? exception.description
          : 'Erro ao baixar o modelo.',
    };
  }
}
