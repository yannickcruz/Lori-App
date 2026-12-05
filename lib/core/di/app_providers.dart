import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../actions/action_router.dart';
import '../../actions/pt_br_time_parser.dart';
import '../../actions/tools/lori_tools.dart';
import '../../data/catalog/catalog_repository.dart';
import '../../data/catalog/device_capability_service.dart';
import '../../data/db/app_database.dart';
import '../../data/downloads/background_model_download_backend.dart';
import '../../data/downloads/model_download_backend.dart';
import '../../data/hf/hf_client.dart';
import '../../data/prefs/token_store.dart';
import '../../data/storage/model_storage_service.dart';
import '../../data/telemetry/device_telemetry_service.dart';
import '../../domain/benchmark_service.dart';
import '../../domain/chat_service.dart';
import '../../domain/model_download_controller.dart';
import '../../domain/model_manager.dart';
import '../../domain/models/catalog_model.dart';
import '../../domain/timer_service.dart';
import '../../engine/llama_engine.dart';
import '../../engine/llm_engine.dart';
import '../clock/app_clock.dart';

final appClockProvider = Provider<AppClock>((ref) {
  return const AppClock();
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final tokenStoreProvider = Provider<TokenStore>((ref) {
  return TokenStore();
});

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  return CatalogRepository();
});

final deviceCapabilityServiceProvider = Provider<DeviceCapabilityService>((ref) {
  return const DeviceCapabilityService();
});

final deviceTelemetryServiceProvider = Provider<DeviceTelemetryService>((ref) {
  return const AndroidDeviceTelemetryService();
});

final hfClientProvider = Provider<HfClient>((ref) {
  return HfClient();
});

final modelStorageServiceProvider = Provider<ModelStorageService>((ref) {
  return const ModelStorageService();
});

final modelManagerProvider = Provider<ModelManager>((ref) {
  return ModelManager(
    db: ref.watch(appDatabaseProvider),
    hfClient: ref.watch(hfClientProvider),
    tokenStore: ref.watch(tokenStoreProvider),
    capabilityService: ref.watch(deviceCapabilityServiceProvider),
    storageService: ref.watch(modelStorageServiceProvider),
  );
});

final modelDownloadBackendProvider = Provider<ModelDownloadBackend>((ref) {
  final backend = BackgroundModelDownloadBackend();
  ref.onDispose(backend.dispose);
  return backend;
});

final modelDownloadControllerProvider = Provider<ModelDownloadController>((ref) {
  final controller = ModelDownloadController(
    db: ref.watch(appDatabaseProvider),
    backend: ref.watch(modelDownloadBackendProvider),
    modelManager: ref.watch(modelManagerProvider),
    catalogRepository: ref.watch(catalogRepositoryProvider),
    hfClient: ref.watch(hfClientProvider),
  );
  ref.onDispose(controller.dispose);
  return controller;
});

final llmEngineProvider = Provider<LlmEngine>((ref) {
  final engine = LlamaEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

final systemIntentLauncherProvider = Provider<SystemIntentLauncher>((ref) {
  return const AndroidSystemIntentLauncher();
});

final loriTimerServiceProvider = Provider<LoriTimerService>((ref) {
  final service = LoriTimerService(clock: ref.watch(appClockProvider));
  ref.onDispose(service.dispose);
  return service;
});

final actionRouterProvider = Provider<ActionRouter>((ref) {
  final clock = ref.watch(appClockProvider);
  return ActionRouter(
    timeParser: PtBrTimeParser(clock: clock),
    intentLauncher: ref.watch(systemIntentLauncherProvider),
    dataStore: ref.watch(appDatabaseProvider),
    timerService: ref.watch(loriTimerServiceProvider),
    clock: clock,
  );
});

final chatServiceProvider = Provider<ChatService>((ref) {
  return ChatService(
    db: ref.watch(appDatabaseProvider),
    engine: ref.watch(llmEngineProvider),
    actionRouter: ref.watch(actionRouterProvider),
  );
});

final benchmarkServiceProvider = Provider<BenchmarkService>((ref) {
  return BenchmarkService(
    engine: ref.watch(llmEngineProvider),
    telemetryService: ref.watch(deviceTelemetryServiceProvider),
  );
});

final catalogFutureProvider = FutureProvider<ModelCatalog>((ref) async {
  return ref.watch(catalogRepositoryProvider).loadCatalog();
});
