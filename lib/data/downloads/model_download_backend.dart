/// Normalized status reported by a [ModelDownloadBackend].
enum BackendDownloadState {
  enqueued,
  running,
  paused,
  complete,
  canceled,
  failed,
  notFound,
  waitingToRetry,
}

/// Parameters required to enqueue or resume a model download.
class ModelDownloadRequest {
  final String modelId;
  final String displayName;
  final String url;
  final String directoryPath;
  final String partFileName;
  final String? tempDirPath;
  final Map<String, String> headers;

  const ModelDownloadRequest({
    required this.modelId,
    required this.displayName,
    required this.url,
    required this.directoryPath,
    required this.partFileName,
    this.tempDirPath,
    this.headers = const {},
  });
}

/// Base class for download status and progress events from [ModelDownloadBackend].
sealed class ModelDownloadEvent {
  final String modelId;

  const ModelDownloadEvent(this.modelId);
}

/// Emitted when the underlying download changes lifecycle state.
class ModelDownloadStatusEvent extends ModelDownloadEvent {
  final BackendDownloadState state;
  final int? statusCode;
  final String? errorMessage;

  const ModelDownloadStatusEvent({
    required String modelId,
    required this.state,
    this.statusCode,
    this.errorMessage,
  }) : super(modelId);
}

/// Emitted periodically as bytes transfer.
class ModelDownloadProgressEvent extends ModelDownloadEvent {
  final double progress;
  final int expectedFileSize;
  final double networkSpeedMBps;
  final Duration timeRemaining;

  const ModelDownloadProgressEvent({
    required String modelId,
    required this.progress,
    this.expectedFileSize = -1,
    this.networkSpeedMBps = -1,
    this.timeRemaining = const Duration(seconds: -1),
  }) : super(modelId);
}

/// Snapshot of a tracked download record stored in the native/backend DB.
class TrackedBackendDownload {
  final String modelId;
  final BackendDownloadState state;
  final double progress;
  final int expectedFileSize;
  final String? errorMessage;
  final bool canResume;

  const TrackedBackendDownload({
    required this.modelId,
    required this.state,
    required this.progress,
    required this.expectedFileSize,
    this.errorMessage,
    this.canResume = false,
  });
}

/// Platform abstraction over native background downloads so domain logic and
/// widget/unit tests remain completely deterministic without WorkManager.
abstract interface class ModelDownloadBackend {
  Stream<ModelDownloadEvent> get events;

  Future<void> initialize();

  Future<bool> hasNotificationPermission();

  Future<bool> requestNotificationPermission();

  Future<bool> enqueue(ModelDownloadRequest request);

  Future<bool> pause(String modelId);

  Future<bool> resume(ModelDownloadRequest request);

  Future<bool> cancel(String modelId);

  Future<void> syncFromBackground();

  Future<Set<String>> getLiveTaskIds();

  Future<List<TrackedBackendDownload>> getTrackedDownloads();

  Future<void> clearTrackedRecord(String modelId);

  Future<void> dispose();
}
