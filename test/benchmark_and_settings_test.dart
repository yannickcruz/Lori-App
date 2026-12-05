import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lori/core/di/app_providers.dart';
import 'package:lori/core/theme/app_theme.dart';
import 'package:lori/data/catalog/catalog_repository.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/data/prefs/token_store.dart';
import 'package:lori/data/telemetry/device_telemetry_service.dart';
import 'package:lori/domain/benchmark_service.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:lori/domain/models/chat_models.dart';
import 'package:lori/engine/compute_config.dart';
import 'package:lori/engine/fake_engine.dart';
import 'package:lori/features/benchmark/benchmark_screen.dart';
import 'package:lori/features/settings/settings_screen.dart';

class _FakeTelemetryService implements DeviceTelemetryService {
  final List<DeviceTelemetrySnapshot> snapshots;
  int _idx = 0;

  _FakeTelemetryService(this.snapshots);

  @override
  Future<DeviceTelemetrySnapshot> getSnapshot() async {
    final snap = snapshots[_idx < snapshots.length ? _idx : snapshots.length - 1];
    _idx++;
    return snap;
  }
}

class _FileAssetBundle extends CachingAssetBundle {
  final String content;
  _FileAssetBundle(this.content);

  @override
  Future<ByteData> load(String key) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async => content;
}

void main() {
  group('Etapa 6: BenchmarkService & Acceleration UI Tests', () {
    test('BenchmarkService evaluates CPU vs Vulkan objectively without assuming GPU wins', () {
      const cpuFast = BenchmarkRunResult(
        targetMode: ComputeBackendMode.cpu,
        succeeded: true,
        effectiveBackend: 'CPU',
        resolvedGpuLayers: 0,
        evalTokensPerSec: 26.0,
        promptTokensPerSec: 110.0,
      );
      const vkSlower = BenchmarkRunResult(
        targetMode: ComputeBackendMode.vulkan,
        succeeded: true,
        effectiveBackend: 'Vulkan',
        resolvedGpuLayers: 24,
        evalTokensPerSec: 19.5,
        promptTokensPerSec: 160.0,
      );

      final (verdictSlow, recModeSlow, recLayersSlow, _) =
          BenchmarkService.evaluateComparison(
        cpu: cpuFast,
        vulkan: vkSlower,
        testedVulkanGpuLayers: 24,
      );
      expect(verdictSlow, BenchmarkVerdict.useCpu);
      expect(recModeSlow, ComputeBackendMode.cpu);
      expect(recLayersSlow, 0);

      const vkFaster = BenchmarkRunResult(
        targetMode: ComputeBackendMode.vulkan,
        succeeded: true,
        effectiveBackend: 'Vulkan',
        resolvedGpuLayers: 16,
        evalTokensPerSec: 34.0,
        promptTokensPerSec: 280.0,
      );
      final (verdictFast, recModeFast, recLayersFast, _) =
          BenchmarkService.evaluateComparison(
        cpu: cpuFast,
        vulkan: vkFaster,
        testedVulkanGpuLayers: 16,
      );
      expect(verdictFast, BenchmarkVerdict.useHybrid);
      expect(recModeFast, ComputeBackendMode.vulkan);
      expect(recLayersFast, 16);

      const vkUnavailable = BenchmarkRunResult(
        targetMode: ComputeBackendMode.vulkan,
        succeeded: false,
        failureReasonPt: 'Driver Vulkan indisponível',
        effectiveBackend: 'CPU',
        resolvedGpuLayers: 0,
      );
      final (verdictUnavail, recModeUnavail, _, _) =
          BenchmarkService.evaluateComparison(
        cpu: cpuFast,
        vulkan: vkUnavailable,
        testedVulkanGpuLayers: -1,
      );
      expect(verdictUnavail, BenchmarkVerdict.vulkanUnavailable);
      expect(recModeUnavail, ComputeBackendMode.cpu);
    });

    test('BenchmarkService runs full CPU vs Vulkan stability comparison via FakeEngine', () async {
      final tempDir = await Directory.systemTemp.createTemp('lori_bench_svc_');
      addTearDown(() async {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final modelFile = File('${tempDir.path}/qwen3-0.6b.gguf')
        ..writeAsBytesSync([1, 2, 3]);

      final engine = FakeEngine(
        tokenDelay: Duration.zero,
        fakeProbeResult: const ComputeProbeResult(
          vulkanAvailable: true,
          devices: [
            GpuDeviceSnapshot(
              name: 'Vulkan0',
              description: 'Adreno (TM) 740',
              backendName: 'vulkan',
              isSoftwareRenderer: false,
            ),
          ],
        ),
      );
      final telemetry = _FakeTelemetryService(const [
        DeviceTelemetrySnapshot(
          processPssMb: 480,
          systemAvailRamMb: 4100,
          systemTotalRamMb: 8192,
          batteryTempCelsius: 34.0,
          thermalStatusCode: 0,
          thermalStatusLabel: 'Normal',
          hasVulkanHardware: true,
          vulkanVersion: '1.3.256',
          socModel: 'SM8550',
        ),
        DeviceTelemetrySnapshot(
          processPssMb: 620,
          systemAvailRamMb: 3800,
          systemTotalRamMb: 8192,
          batteryTempCelsius: 36.5,
          thermalStatusCode: 1,
          thermalStatusLabel: 'Leve',
          hasVulkanHardware: true,
          vulkanVersion: '1.3.256',
          socModel: 'SM8550',
        ),
      ]);

      final service = BenchmarkService(
        engine: engine,
        telemetryService: telemetry,
      );

      final report = await service.runComparison(
        modelPath: modelFile.path,
        modelDisplayName: 'Qwen3 0.6B Q4_K_M',
        modelFileName: 'Qwen3-0.6B-Q4_K_M.gguf',
        quantizationLabel: 'Q4_K_M',
        contextLength: 4096,
        vulkanGpuLayers: 16,
        stabilityMode: true,
      );

      expect(report.cpuResult.succeeded, isTrue);
      expect(report.vulkanResult.succeeded, isTrue);
      expect(report.cpuResult.iterations, 3);
      expect(report.vulkanResult.iterations, 3);
      expect(report.vulkanResult.resolvedGpuLayers, 16);
      expect(report.vulkanResult.evalTokensPerSec, greaterThan(report.cpuResult.evalTokensPerSec));
      expect(report.verdict, BenchmarkVerdict.useHybrid);
      expect(report.recommendedMode, ComputeBackendMode.vulkan);
      expect(report.recommendedGpuLayers, 16);
    });

    testWidgets('SettingsScreen displays Vulkan probe, mode selector, hybrid layers and persists settings', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      await db.setSetting(
        ComputeSettingsKeys.vulkanBlockedReason,
        'Recuperado de falha anterior em Vulkan.',
      );

      final fakeEngine = FakeEngine(
        tokenDelay: Duration.zero,
        fakeProbeResult: const ComputeProbeResult(
          vulkanAvailable: true,
          devices: [
            GpuDeviceSnapshot(
              name: 'Vulkan0',
              description: 'Adreno (TM) 740',
              backendName: 'vulkan',
              isSoftwareRenderer: false,
            ),
          ],
        ),
      );
      final fakeTelemetry = _FakeTelemetryService(const [
        DeviceTelemetrySnapshot(
          systemTotalRamMb: 8192,
          hasVulkanHardware: true,
          vulkanVersion: '1.3.256',
          socModel: 'SM8550',
        ),
      ]);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            tokenStoreProvider.overrideWithValue(TokenStore(useMemoryOnly: true)),
            llmEngineProvider.overrideWithValue(fakeEngine),
            deviceTelemetryServiceProvider.overrideWithValue(fakeTelemetry),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: const SettingsScreen(),
          ),
        ),
      );

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();

      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('compute_mode_vulkan')),
        250,
        scrollable: listScrollable,
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Adreno (TM) 740'), findsOneWidget);
      expect(find.textContaining('SM8550'), findsOneWidget);
      expect(find.textContaining('Recuperado de falha anterior em Vulkan.'), findsOneWidget);

      // Select GPU Vulkan mode & disable auto gpuLayers to pick hybrid 16 layers
      await tester.tap(find.byKey(const Key('compute_mode_vulkan')));
      await tester.pump();
      expect(find.byKey(const Key('gpu_layers_controls')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('gpu_layers_auto_switch')),
        200,
        scrollable: listScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gpu_layers_auto_switch')));
      await tester.pumpAndSettle();

      expect(find.textContaining('16 camadas na GPU Vulkan'), findsOneWidget);

      // Switching to CPU hides gpu_layers_controls, then back to Vulkan
      final cpuModeFinder = find.byKey(const Key('compute_mode_cpu'));
      await tester.ensureVisible(cpuModeFinder);
      await tester.pumpAndSettle();
      await tester.tap(cpuModeFinder);
      await tester.pump();
      expect(find.byKey(const Key('gpu_layers_controls')), findsNothing);

      final vkModeFinder = find.byKey(const Key('compute_mode_vulkan'));
      await tester.ensureVisible(vkModeFinder);
      await tester.pumpAndSettle();
      await tester.tap(vkModeFinder);
      await tester.pump();

      final showStatsFinder =
          find.byKey(const Key('settings_show_chat_stats_switch'));
      await tester.scrollUntilVisible(
        showStatsFinder,
        -250,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(showStatsFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(showStatsFinder).value, isFalse);
      await tester.tap(showStatsFinder);
      await tester.pump();
      expect(tester.widget<Switch>(showStatsFinder).value, isTrue);

      // Save button is gone: changes auto-persist immediately.
      expect(find.text('Salvar configurações'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Todas as alterações são salvas automaticamente.'),
        250,
        scrollable: listScrollable,
      );
      expect(
        find.text('Todas as alterações são salvas automaticamente.'),
        findsOneWidget,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();

      expect(
        await db.getSetting(ComputeSettingsKeys.backendMode),
        'vulkan',
      );
      expect(
        await db.getSetting(ComputeSettingsKeys.gpuLayers),
        '16',
      );
      expect(
        await db.getSetting(ComputeSettingsKeys.showChatStats),
        'true',
      );
    });

    testWidgets('BenchmarkScreen runs comparison and applies recommended configuration', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      late Directory tempDir;
      late File modelFile;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lori_bench_ui_');
        modelFile = File('${tempDir.path}/Qwen3-0.6B-Q4_K_M.gguf')
          ..writeAsBytesSync([1, 2, 3]);
        await db.upsertInstalledModel(
          InstalledModelRecord(
            id: 'qwen3-0.6b-q4km',
            path: modelFile.path,
            sizeBytes: 3,
            status: InstalledModelStatus.ready,
            downloadedBytes: 3,
            downloadedAt: DateTime.now(),
          ),
        );
        await db.setSetting('active_model_id', 'qwen3-0.6b-q4km');
      });
      addTearDown(() async {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final catalogRepo = CatalogRepository(
        bundle: _FileAssetBundle(File('assets/catalog.json').readAsStringSync()),
      );
      final fakeEngine = FakeEngine(
        tokenDelay: Duration.zero,
        fakeProbeResult: const ComputeProbeResult(
          vulkanAvailable: true,
          devices: [
            GpuDeviceSnapshot(
              name: 'Vulkan0',
              description: 'Adreno (TM) 740',
              backendName: 'vulkan',
              isSoftwareRenderer: false,
            ),
          ],
        ),
      );
      final fakeTelemetry = _FakeTelemetryService(const [
        DeviceTelemetrySnapshot(
          processPssMb: 420,
          systemAvailRamMb: 4200,
          systemTotalRamMb: 8192,
          batteryTempCelsius: 33.5,
          thermalStatusCode: 0,
          thermalStatusLabel: 'Normal',
          hasVulkanHardware: true,
          vulkanVersion: '1.3.256',
          socModel: 'SM8550',
        ),
      ]);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            catalogRepositoryProvider.overrideWithValue(catalogRepo),
            llmEngineProvider.overrideWithValue(fakeEngine),
            deviceTelemetryServiceProvider.overrideWithValue(fakeTelemetry),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: const BenchmarkScreen(),
          ),
        ),
      );

      for (int i = 0;
          i < 20 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byKey(const Key('start_benchmark_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('start_benchmark_button')));
      for (int i = 0;
          i < 30 &&
              find
                  .byKey(const Key('apply_benchmark_recommendation_button'))
                  .evaluate()
                  .isEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('RESULTADO E RECOMENDAÇÃO'), findsOneWidget);
      expect(find.text('COMPARATIVO DETALHADO'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('apply_benchmark_recommendation_button')),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();

      expect(
        await db.getSetting(ComputeSettingsKeys.backendMode),
        'vulkan',
      );
    });

    testWidgets(
      'SettingsScreen persists show_chat_stats immediately without tapping Salvar configurações',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final fakeEngine = FakeEngine(tokenDelay: Duration.zero);
        final fakeTelemetry = _FakeTelemetryService(const [
          DeviceTelemetrySnapshot(
            systemTotalRamMb: 8192,
            hasVulkanHardware: false,
          ),
        ]);

        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        Widget buildSettings() => ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                tokenStoreProvider.overrideWithValue(
                  TokenStore(useMemoryOnly: true),
                ),
                llmEngineProvider.overrideWithValue(fakeEngine),
                deviceTelemetryServiceProvider.overrideWithValue(fakeTelemetry),
              ],
              child: MaterialApp(
                theme: LoriTheme.darkTheme,
                home: const SettingsScreen(),
              ),
            );

        await tester.pumpWidget(buildSettings());
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        final showStatsFinder =
            find.byKey(const Key('settings_show_chat_stats_switch'));
        await tester.ensureVisible(showStatsFinder);
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(showStatsFinder).value, isFalse);

        await tester.tap(showStatsFinder);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(tester.widget<Switch>(showStatsFinder).value, isTrue);
        expect(
          await db.getSetting(ComputeSettingsKeys.showChatStats),
          'true',
        );

        // Unmount and mount a fresh SettingsScreen (simulating navigating back
        // without clicking "Salvar configurações" and returning later).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(buildSettings());
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(tester.widget<Switch>(showStatsFinder).value, isTrue);
      },
    );

    testWidgets(
      'SettingsScreen max_new_tokens slider defaults to 1024, warns from 4096, and persists immediately',
      (tester) async {
        expect(const GenerationParams().maxNewTokens, 1024);

        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final fakeEngine = FakeEngine(tokenDelay: Duration.zero);
        final fakeTelemetry = _FakeTelemetryService(const [
          DeviceTelemetrySnapshot(
            systemTotalRamMb: 8192,
            hasVulkanHardware: false,
          ),
        ]);

        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        Widget buildSettings({String? section}) => ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                tokenStoreProvider.overrideWithValue(
                  TokenStore(useMemoryOnly: true),
                ),
                llmEngineProvider.overrideWithValue(fakeEngine),
                deviceTelemetryServiceProvider.overrideWithValue(fakeTelemetry),
              ],
              child: MaterialApp(
                theme: LoriTheme.darkTheme,
                home: SettingsScreen(initialSection: section),
              ),
            );

        await tester.pumpWidget(buildSettings());
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        final sliderFinder =
            find.byKey(const Key('settings_max_new_tokens_slider'));
        expect(sliderFinder, findsOneWidget);
        final initialSlider = tester.widget<Slider>(sliderFinder);
        expect(initialSlider.value, 1024.0);
        expect(initialSlider.min, 512.0);
        expect(initialSlider.max, 8192.0);
        expect(initialSlider.divisions, 15);
        expect(find.text('Tamanho máximo da resposta: 1024 tokens'), findsOneWidget);
        expect(
          find.byKey(const Key('settings_max_new_tokens_warning')),
          findsNothing,
        );

        // Below 4096 (e.g. 3584), warning must still be hidden.
        tester.widget<Slider>(sliderFinder).onChanged!(3584);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tamanho máximo da resposta: 3584 tokens'), findsOneWidget);
        expect(
          find.byKey(const Key('settings_max_new_tokens_warning')),
          findsNothing,
        );
        expect(await db.getSetting('max_new_tokens'), '3584');

        // At or above 4096 tokens, warning appears and persists immediately.
        tester.widget<Slider>(sliderFinder).onChanged!(4096);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tamanho máximo da resposta: 4096 tokens'), findsOneWidget);
        expect(
          find.byKey(const Key('settings_max_new_tokens_warning')),
          findsOneWidget,
        );
        expect(await db.getSetting('max_new_tokens'), '4096');

        // Rebuild without tapping "Salvar configurações" -> persisted value stays.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(buildSettings(section: 'response_length'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Slider>(sliderFinder).value, 4096.0);
        expect(
          find.byKey(const Key('settings_max_new_tokens_warning')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'SettingsScreen auto-persists temperature, context, persona, HF token and unloads loaded engine on compute/context change',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);
        final tokenStore = TokenStore(useMemoryOnly: true);
        final fakeEngine = FakeEngine(tokenDelay: Duration.zero);
        await fakeEngine.load('dummy.gguf', contextLength: 4096);
        expect(fakeEngine.isLoaded, isTrue);

        final fakeTelemetry = _FakeTelemetryService(const [
          DeviceTelemetrySnapshot(
            systemTotalRamMb: 8192,
            hasVulkanHardware: false,
          ),
        ]);

        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              tokenStoreProvider.overrideWithValue(tokenStore),
              llmEngineProvider.overrideWithValue(fakeEngine),
              deviceTelemetryServiceProvider.overrideWithValue(fakeTelemetry),
            ],
            child: MaterialApp(
              theme: LoriTheme.darkTheme,
              home: const SettingsScreen(),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Salvar configurações'), findsNothing);

        // 1. Temperature slider auto-persists immediately.
        final tempSlider = find.byKey(const Key('settings_temperature_slider'));
        tester.widget<Slider>(tempSlider).onChanged!(0.9);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(await db.getSetting('temperature'), '0.90');

        // 2. Context dropdown auto-persists & unloads loaded model cleanly.
        await tester.tap(find.byKey(const Key('settings_context_length_dropdown')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('8192 tokens').last);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(await db.getSetting('context_length'), '8192');
        expect(fakeEngine.isLoaded, isFalse);

        // 3. Persona text auto-persists after debounce & "Restaurar padrão da Lori" clears immediately.
        final listScrollable = find.byType(Scrollable).first;
        final personaFinder = find.byKey(const Key('settings_persona_field'));
        await tester.scrollUntilVisible(
          personaFinder,
          250,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.enterText(personaFinder, 'Seja bem direta.');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(await db.getSetting('custom_persona'), 'Seja bem direta.');

        await tester.ensureVisible(find.text('Restaurar padrão da Lori'));
        await tester.tap(find.text('Restaurar padrão da Lori'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(await db.getSetting('custom_persona'), '');

        // 4. HF token text auto-persists after debounce.
        final hfFinder = find.byKey(const Key('settings_hf_token_field'));
        await tester.scrollUntilVisible(
          hfFinder,
          250,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.enterText(hfFinder, 'hf_autosave_token');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(await tokenStore.getHfToken(), 'hf_autosave_token');
      },
    );
  });
}
