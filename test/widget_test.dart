import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lori/core/di/app_providers.dart';
import 'package:lori/core/theme/app_theme.dart';
import 'package:lori/data/catalog/catalog_repository.dart';
import 'package:lori/data/catalog/device_capability_service.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/data/hf/hf_client.dart';
import 'package:lori/data/prefs/token_store.dart';
import 'package:lori/data/storage/model_storage_service.dart';
import 'package:lori/data/telemetry/device_telemetry_service.dart';
import 'package:lori/domain/model_download_controller.dart';
import 'package:lori/domain/model_manager.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:lori/domain/models/chat_models.dart';
import 'package:lori/engine/compute_config.dart';
import 'package:lori/engine/fake_engine.dart';
import 'package:lori/features/about/about_screen.dart';
import 'package:lori/features/about/author_credits.dart';
import 'package:lori/features/chat/chat_screen.dart';
import 'package:lori/features/home/home_screen.dart';
import 'package:lori/features/models/models_screen.dart';
import 'package:lori/features/settings/settings_screen.dart';
import 'package:lori/features/shared_widgets/chat_widgets.dart';

import 'model_download_controller_test.dart' show FakeModelDownloadBackend;

void main() {
  Widget buildTestable(Widget child, AppDatabase db) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        llmEngineProvider.overrideWithValue(FakeEngine()),
      ],
      child: MaterialApp(
        theme: LoriTheme.darkTheme,
        home: child,
      ),
    );
  }

  group('Phase 2 Visual & Layout Verification (HomeScreen & ChatScreen)', () {
    testWidgets('HomeScreen shows Nenhum modelo instalado when no GGUF exists, and Instalado when ready on disk', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      for (final size in [const Size(412, 915), const Size(360, 640)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(buildTestable(const HomeScreen(), db));
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('SUA ASSISTENTE LOCAL,\nSEMPRE COM VOCÊ'), findsOneWidget);
        expect(find.text('Conversar com a Lori'), findsOneWidget);
        expect(
          find.text('Faça perguntas, peça ajuda ou execute ações no seu Android.'),
          findsOneWidget,
        );
        expect(find.text('MODELO ATUAL'), findsOneWidget);
        expect(find.text('Nenhum modelo instalado'), findsOneWidget);
        expect(find.text('Baixar'), findsOneWidget);
        expect(find.text('Ver mais detalhes'), findsOneWidget);
        expect(find.text('FUNCIONALIDADES'), findsOneWidget);
        expect(find.text('Agenda e\nAlarmes'), findsOneWidget);
        expect(find.text('Minhas Tarefas'), findsOneWidget);
        expect(find.text('Configurações'), findsOneWidget);
        expect(find.text('Sobre o Lori'), findsOneWidget);
        expect(
          find.text('Tudo funciona offline, no seu aparelho.'),
          findsOneWidget,
        );
      }

      // Now register an existing local file in DB and verify Instalado state
      late Directory tempDir;
      late File fakeModelFile;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lori_home_test');
        fakeModelFile = File('${tempDir.path}/Qwen3-1.7B-Q4_K_M.gguf');
        await fakeModelFile.writeAsBytes([1, 2, 3, 4]);
      });
      addTearDown(() async {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });
      await tester.runAsync(() async {
        await db.upsertInstalledModel(
          InstalledModelRecord(
            id: 'qwen3-1.7b-q4km',
            path: fakeModelFile.path,
            sizeBytes: 4,
            status: InstalledModelStatus.ready,
            downloadedBytes: 4,
            downloadedAt: DateTime(2026, 11, 25),
          ),
        );
      });

      // Rebuild HomeScreen with a fresh state so initState reloads from DB
      await tester.pumpWidget(
        buildTestable(const HomeScreen(key: ValueKey('installed_home')), db),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(find.text('Qwen3 1.7B Q4_K_M'), findsOneWidget);
      expect(find.text('Instalado'), findsOneWidget);
      expect(find.text('Trocar'), findsOneWidget);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('ChatScreen renders reference conversation, quick replies and bottom shortcuts', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        buildTestable(
          ChatScreen(
            initialPreviewMessages: ChatScreen.buildReferenceSampleMessages(),
          ),
          db,
        ),
      );
      await tester.pump();

      expect(find.text('Lori'), findsOneWidget);
      expect(find.text('Online • Modelo local'), findsOneWidget);
      expect(
        find.text('Definir um alarme para amanhã às 7 da manhã'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Beleza! Vou configurar um alarme para amanhã, às 07:00.'),
        findsOneWidget,
      );
      expect(find.text('Sim'), findsOneWidget);
      expect(find.text('Não'), findsOneWidget);
      expect(find.text('Agenda'), findsOneWidget);
      expect(find.text('Tarefas'), findsOneWidget);
      expect(find.text('Timer'), findsOneWidget);
      expect(find.text('Calculadora'), findsOneWidget);
      expect(find.text('Mais'), findsOneWidget);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('MessageBubble renders Markdown bold without literal asterisks', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      await tester.pumpWidget(
        buildTestable(
          const Scaffold(
            body: MessageBubble(
              content: 'O resultado é **4**.\n\n```c\nprintf("oi");\n```',
              timeLabel: '19:22',
              isUser: false,
            ),
          ),
          db,
        ),
      );
      await tester.pump();

      expect(find.textContaining('**4**'), findsNothing);
      expect(find.textContaining('O resultado é 4.'), findsOneWidget);
      expect(find.textContaining('printf("oi");'), findsOneWidget);
    });

    testWidgets('ChatScreen starts with a clean conversation without 7am alarm seed', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(buildTestable(const ChatScreen(), db));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(
        find.text('Definir um alarme para amanhã às 7 da manhã'),
        findsNothing,
      );
      expect(
        find.textContaining('Beleza! Vou configurar um alarme para amanhã, às 07:00.'),
        findsNothing,
      );
      expect(find.text('Nenhum modelo instalado'), findsOneWidget);

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('ChatInputBar expands vertically up to maxLines and scrolls internally on long text', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        buildTestable(
          Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: ChatInputBar(
                  controller: controller,
                  onSend: () {},
                ),
              ),
            ),
          ),
          db,
        ),
      );
      await tester.pump();

      final singleLineHeight = tester.getSize(find.byType(ChatInputBar)).height;
      expect(singleLineHeight, greaterThanOrEqualTo(54));

      // 3 lines should expand vertically
      await tester.enterText(
        find.byType(TextField),
        'Linha 1\nLinha 2\nLinha 3',
      );
      await tester.pump();
      final threeLinesHeight = tester.getSize(find.byType(ChatInputBar)).height;
      expect(threeLinesHeight, greaterThan(singleLineHeight));

      // 12 lines should cap at a comfortable height and enable internal scroll
      final twelveLines = List.generate(12, (i) => 'Linha ${i + 1}').join('\n');
      await tester.enterText(find.byType(TextField), twelveLines);
      await tester.pump();
      final cappedHeight = tester.getSize(find.byType(ChatInputBar)).height;
      expect(cappedHeight, greaterThan(threeLinesHeight));
      expect(cappedHeight, lessThanOrEqualTo(180));
      expect(find.byType(RawScrollbar), findsOneWidget);

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.scrollController, isNotNull);
      expect(textField.scrollController!.position.maxScrollExtent, greaterThan(0));

      // Clearing controller shrinks back to 1-line height
      controller.clear();
      await tester.pump();
      final resetHeight = tester.getSize(find.byType(ChatInputBar)).height;
      expect(resetHeight, equals(singleLineHeight));
    });

    testWidgets('HomeScreen hero banner avoids overlap across compact, phone and tablet viewports', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const sizes = [
        Size(320, 640),
        Size(360, 640),
        Size(412, 915),
        Size(800, 1280),
      ];

      for (final size in sizes) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          buildTestable(HomeScreen(key: ValueKey('hero_${size.width}')), db),
        );
        await tester.pump(const Duration(milliseconds: 50));

        final mascotRect = tester.getRect(find.byKey(const Key('lori_hero_mascot')));
        final wordmarkRect = tester.getRect(find.byKey(const Key('lori_hero_wordmark')));
        final sloganRect = tester.getRect(find.byKey(const Key('lori_hero_slogan')));

        expect(mascotRect.right, lessThanOrEqualTo(wordmarkRect.left));
        expect(mascotRect.right, lessThanOrEqualTo(sloganRect.left));
        expect(wordmarkRect.height, greaterThan(0));
        expect(wordmarkRect.height, lessThanOrEqualTo(62.1));
        expect((wordmarkRect.left - sloganRect.left).abs(), lessThanOrEqualTo(2.0));
      }
    });

    testWidgets('ModelsScreen displays public Lori/models path and Verificar pasta action', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      late Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lori_models_ui_');
      });
      addTearDown(() async {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() => Future<void>.value());
      rootBundle.evict('assets/catalog.json');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            llmEngineProvider.overrideWithValue(FakeEngine()),
            modelStorageServiceProvider.overrideWithValue(
              ModelStorageService(
                publicDirResolver: () async => tempDir,
                legacyDirResolver: () async => tempDir,
                hasPermissionOverride: () async => true,
              ),
            ),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: const ModelsScreen(),
          ),
        ),
      );
      for (int i = 0;
          i < 40 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const Key('models_search_field')), findsOneWidget);
      expect(find.byKey(const Key('models_sort_button')), findsOneWidget);
      expect(find.byKey(const Key('models_advanced_mode_button')), findsOneWidget);
      expect(find.text('MELHOR MODELO PARA SEU APARELHO'), findsOneWidget);
      expect(find.text('QWEN 3.5'), findsOneWidget);

      final listScrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('PASTA DOS MODELOS'),
        300,
        scrollable: listScrollable,
      );
      await tester.pump();

      expect(find.text('PASTA DOS MODELOS'), findsOneWidget);
      expect(find.text(ModelStorageService.displayPathPt), findsOneWidget);
      expect(find.text('Verificar pasta'), findsOneWidget);
    });

    testWidgets(
      'ModelsScreen persists download bar across rebuilds and renders FIFO queue & interrupted banner',
      (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      late Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lori_models_queue_ui_');
      });
      addTearDown(() async {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final backend = FakeModelDownloadBackend();
      addTearDown(backend.dispose);

      final catalogRepo = CatalogRepository(
        bundle: _FileCatalogBundle(File('assets/catalog.json').readAsStringSync()),
      );
      final storage = ModelStorageService(
        publicDirResolver: () async => tempDir,
        legacyDirResolver: () async => tempDir,
        hasPermissionOverride: () async => true,
      );
      final manager = ModelManager(
        db: db,
        hfClient: HfClient(),
        tokenStore: TokenStore(useMemoryOnly: true),
        capabilityService: const DeviceCapabilityService(
          overrideSpecs: DeviceSpecs(
            totalRamMb: 8192,
            freeDiskBytes: 20 * 1024 * 1024 * 1024,
          ),
        ),
        storageService: storage,
        modelsDirectoryResolver: () async => tempDir,
      );
      final dlController = ModelDownloadController(
        db: db,
        backend: backend,
        modelManager: manager,
        catalogRepository: catalogRepo,
      );
      addTearDown(dlController.dispose);

      late ModelCatalog catalog;
      await tester.runAsync(() async {
        catalog = await catalogRepo.loadCatalog();
        await dlController.initialize();
        await dlController.enqueueModel(catalog.models[0]);
        await dlController.enqueueModel(catalog.models[1]);
        backend.emitProgress(
          catalog.models[0].id,
          0.47,
          catalog.models[0].sizeBytes,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      Widget buildApp(Widget screen) {
        return ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            llmEngineProvider.overrideWithValue(FakeEngine()),
            catalogRepositoryProvider.overrideWithValue(catalogRepo),
            modelStorageServiceProvider.overrideWithValue(storage),
            deviceCapabilityServiceProvider.overrideWithValue(
              const DeviceCapabilityService(
                overrideSpecs: DeviceSpecs(
                  totalRamMb: 8192,
                  freeDiskBytes: 20 * 1024 * 1024 * 1024,
                ),
              ),
            ),
            modelDownloadControllerProvider.overrideWithValue(dlController),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: screen,
          ),
        );
      }

      // 1. ModelsScreen displays active download progress (47%) and FIFO queue (#1)
      await tester.pumpWidget(buildApp(const ModelsScreen(key: ValueKey('m1'))));
      for (int i = 0;
          i < 30 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('FILA DE DOWNLOADS (FIFO)'), findsOneWidget);

      final listScrollable1 = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Na fila (#1)'),
        250,
        scrollable: listScrollable1,
      );
      await tester.pump();
      expect(find.text('Na fila (#1)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(LinearProgressIndicator),
        250,
        scrollable: listScrollable1,
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('47%'), findsWidgets);

      // 2. Navigate away to HomeScreen -> progress bar persists on HomeScreen!
      await tester.pumpWidget(buildApp(const HomeScreen(key: ValueKey('h1'))));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('47%'), findsWidgets);

      // 3. Rebuild a brand-new ModelsScreen -> progress bar is STILL visible!
      await tester.pumpWidget(buildApp(const ModelsScreen(key: ValueKey('m2'))));
      for (int i = 0;
          i < 30 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      final listScrollable2 = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byType(LinearProgressIndicator),
        250,
        scrollable: listScrollable2,
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('47%'), findsWidgets);
    });

    testWidgets(
      'ModelsScreen search, sort and Advanced Mode 2-8 bit quantizations',
      (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      late Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lori_models_v3_');
      });
      addTearDown(() async {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final backend = FakeModelDownloadBackend();
      addTearDown(backend.dispose);

      final catalogRepo = CatalogRepository(
        bundle: _FileCatalogBundle(File('assets/catalog.json').readAsStringSync()),
      );
      final storage = ModelStorageService(
        publicDirResolver: () async => tempDir,
        legacyDirResolver: () async => tempDir,
        hasPermissionOverride: () async => true,
      );
      const capability = DeviceCapabilityService(
        overrideSpecs: DeviceSpecs(
          totalRamMb: 8192,
          freeDiskBytes: 20 * 1024 * 1024 * 1024,
        ),
      );
      final manager = ModelManager(
        db: db,
        hfClient: HfClient(),
        tokenStore: TokenStore(useMemoryOnly: true),
        capabilityService: capability,
        storageService: storage,
        modelsDirectoryResolver: () async => tempDir,
      );
      final dlController = ModelDownloadController(
        db: db,
        backend: backend,
        modelManager: manager,
        catalogRepository: catalogRepo,
      );
      addTearDown(dlController.dispose);

      await tester.runAsync(() async {
        await dlController.initialize();
      });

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
            llmEngineProvider.overrideWithValue(FakeEngine()),
            catalogRepositoryProvider.overrideWithValue(catalogRepo),
            modelStorageServiceProvider.overrideWithValue(storage),
            deviceCapabilityServiceProvider.overrideWithValue(capability),
            modelDownloadControllerProvider.overrideWithValue(dlController),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: const ModelsScreen(),
          ),
        ),
      );

      for (int i = 0;
          i < 30 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      // 1. Search filters visible families
      await tester.enterText(
        find.byKey(const Key('models_search_field')),
        'Qwen 3.5',
      );
      await tester.pump();
      expect(find.text('QWEN 3.5'), findsOneWidget);
      expect(find.text('QWEN 3'), findsNothing);
      expect(find.text('LLAMA 3.2'), findsNothing);

      // Clear search
      await tester.enterText(find.byKey(const Key('models_search_field')), '');
      await tester.pump();

      // 2. Sort menu opens and changes sort mode
      await tester.tap(find.byKey(const Key('models_sort_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parâmetros').last);
      await tester.pumpAndSettle();

      // 3. Toggle Modo Avançado auto-expands the Best Model card and reveals 2-8 bit drawers
      expect(
        find.textContaining('Quantizações (8 a 2 bits)'),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('models_advanced_mode_button')));
      await tester.pump();

      expect(
        find.textContaining('Quantizações (8 a 2 bits)'),
        findsWidgets,
      );
      expect(find.textContaining('Q8_0'), findsWidgets);
      expect(find.text('2 bits'), findsWidgets);
      expect(find.text('8 bits'), findsWidgets);

      // Filter to 2 bits inside the expanded Best Model drawer
      final bit2Finder = find.text('2 bits').first;
      await tester.ensureVisible(bit2Finder);
      await tester.pumpAndSettle();
      await tester.tap(bit2Finder);
      await tester.pump();
      expect(find.textContaining('Q8_0'), findsNothing);
      expect(find.textContaining('Q2_K'), findsWidgets);

      // Collapse drawer on tap
      final expandFinder =
          find.byKey(const Key('expand_quants_qwen3.5-4b-q4km')).first;
      await tester.ensureVisible(expandFinder);
      await tester.pumpAndSettle();
      await tester.tap(expandFinder);
      await tester.pumpAndSettle();
      expect(find.textContaining('Q2_K'), findsNothing);
    });

    testWidgets(
      'ChatScreen opens anchored at the latest message and shows scroll-to-bottom button when scrolled up',
      (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      late Directory tempDir;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lori_chat_reverse_');
        final conv = await db.ensureInitialConversation();
        for (int i = 1; i <= 30; i++) {
          final padded = i.toString().padLeft(2, '0');
          await db.insertMessage(
            conversationId: conv.id,
            role: i.isOdd ? MessageRole.user : MessageRole.assistant,
            content: 'Msg #$padded',
            status: i.isOdd ? MessageStatus.sent : MessageStatus.done,
          );
        }
      });
      addTearDown(() async {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final catalogRepo = CatalogRepository(
        bundle: _FileCatalogBundle(File('assets/catalog.json').readAsStringSync()),
      );
      final storage = ModelStorageService(
        publicDirResolver: () async => tempDir,
        legacyDirResolver: () async => tempDir,
        hasPermissionOverride: () async => true,
      );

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
            llmEngineProvider.overrideWithValue(FakeEngine()),
            catalogRepositoryProvider.overrideWithValue(catalogRepo),
            modelStorageServiceProvider.overrideWithValue(storage),
            deviceCapabilityServiceProvider.overrideWithValue(
              const DeviceCapabilityService(
                overrideSpecs: DeviceSpecs(
                  totalRamMb: 8192,
                  freeDiskBytes: 20 * 1024 * 1024 * 1024,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: const ChatScreen(),
          ),
        ),
      );

      for (int i = 0; i < 20 && find.text('Msg #30').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Opens directly at bottom: latest message visible, oldest off-screen
      expect(find.text('Msg #30'), findsOneWidget);
      expect(find.text('Msg #01'), findsNothing);
      expect(find.byKey(const Key('chat_scroll_to_bottom_button')), findsNothing);

      // Drag down (pull toward older messages in reverse ListView)
      await tester.drag(find.byType(ListView), const Offset(0, 700));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('chat_scroll_to_bottom_button')),
        findsOneWidget,
      );

      // Tap floating button to return to bottom
      await tester.tap(find.byKey(const Key('chat_scroll_to_bottom_button')));
      await tester.pumpAndSettle();
      expect(find.text('Msg #30'), findsOneWidget);
      expect(find.byKey(const Key('chat_scroll_to_bottom_button')), findsNothing);
    });

    testWidgets(
      'HomeScreen shows discreet author credits and AboutScreen shows explicit authorship and GitHub',
      (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. HomeScreen discreet credits below everything
      await tester.pumpWidget(buildTestable(const HomeScreen(), db));
      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const Key('home_author_github_link')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Desenvolvido por ${LoriAuthorCredits.authorName}'),
        findsOneWidget,
      );
      expect(find.text(LoriAuthorCredits.githubUrl), findsOneWidget);

      // 2. AboutScreen explicit credits card
      await tester.pumpWidget(
        MaterialApp(
          theme: LoriTheme.darkTheme,
          home: const AboutScreen(),
        ),
      );
      await tester.pump();

      final aboutGitHubFinder =
          find.byKey(const Key('about_author_github_button'));
      await tester.scrollUntilVisible(
        aboutGitHubFinder,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(aboutGitHubFinder);
      await tester.pumpAndSettle();

      expect(find.text('CRÉDITOS'), findsOneWidget);
      expect(find.textContaining('Autor e criador da Lori'), findsNothing);
      expect(find.text(LoriAuthorCredits.authorName), findsOneWidget);
      expect(find.text('GitHub oficial do autor'), findsOneWidget);
      expect(find.text(LoriAuthorCredits.githubUrl), findsOneWidget);

      await tester.tap(aboutGitHubFinder);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Link do GitHub copiado!'), findsOneWidget);
    });

    testWidgets(
      'ChatScreen hides ChatStatsBar by default and shows compact stats header when show_chat_stats is enabled',
      (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      late Directory tempDir;
      late File modelFile;
      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lori_chat_stats_');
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
        final conv = await db.ensureInitialConversation();
        await db.insertMessage(
          conversationId: conv.id,
          role: MessageRole.user,
          content: 'Qual o resumo do meu dia?',
          status: MessageStatus.done,
        );
        await db.insertMessage(
          conversationId: conv.id,
          role: MessageRole.assistant,
          content: 'Você tem duas tarefas pendentes hoje.',
          status: MessageStatus.done,
        );
      });
      addTearDown(() async {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final catalogRepo = CatalogRepository(
        bundle: _FileCatalogBundle(File('assets/catalog.json').readAsStringSync()),
      );
      final storage = ModelStorageService(
        publicDirResolver: () async => tempDir,
        legacyDirResolver: () async => tempDir,
        hasPermissionOverride: () async => true,
      );

      Widget buildChat(FakeEngine engine) {
        return ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            llmEngineProvider.overrideWithValue(engine),
            catalogRepositoryProvider.overrideWithValue(catalogRepo),
            modelStorageServiceProvider.overrideWithValue(storage),
            deviceTelemetryServiceProvider.overrideWithValue(
              const _FakeStatsTelemetryService(
                DeviceTelemetrySnapshot(
                  processPssMb: 540,
                  cpuTempCelsius: 43.2,
                  batteryTempCelsius: 36.0,
                ),
              ),
            ),
            deviceCapabilityServiceProvider.overrideWithValue(
              const DeviceCapabilityService(
                overrideSpecs: DeviceSpecs(
                  totalRamMb: 8192,
                  freeDiskBytes: 20 * 1024 * 1024 * 1024,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: const ChatScreen(),
          ),
        );
      }

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. Default (show_chat_stats off): stats header stays hidden
      await tester.pumpWidget(
        buildChat(FakeEngine(tokenDelay: Duration.zero)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_stats_header')), findsNothing);

      // 2. Enable show_chat_stats and rebuild ChatScreen
      await tester.runAsync(() async {
        await db.setSetting(ComputeSettingsKeys.showChatStats, 'true');
      });
      final statsEngine = FakeEngine(tokenDelay: Duration.zero);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            llmEngineProvider.overrideWithValue(statsEngine),
            catalogRepositoryProvider.overrideWithValue(catalogRepo),
            modelStorageServiceProvider.overrideWithValue(storage),
            deviceTelemetryServiceProvider.overrideWithValue(
              const _FakeStatsTelemetryService(
                DeviceTelemetrySnapshot(
                  processPssMb: 540,
                  cpuTempCelsius: 43.2,
                  batteryTempCelsius: 36.0,
                ),
              ),
            ),
            deviceCapabilityServiceProvider.overrideWithValue(
              const DeviceCapabilityService(
                overrideSpecs: DeviceSpecs(
                  totalRamMb: 8192,
                  freeDiskBytes: 20 * 1024 * 1024 * 1024,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: LoriTheme.darkTheme,
            home: const ChatScreen(key: ValueKey('chat_with_stats')),
          ),
        ),
      );

      for (int i = 0;
          i < 25 &&
              find.byKey(const Key('chat_stats_header')).evaluate().isEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_stats_header')), findsOneWidget);
      expect(find.textContaining('tok/s'), findsOneWidget);
      expect(find.textContaining('Chat: '), findsOneWidget);
      expect(find.textContaining('Perg: '), findsOneWidget);
      expect(find.textContaining('CPU: 43.2°C'), findsOneWidget);
      expect(find.textContaining('RAM: 540 MB'), findsOneWidget);
      expect(find.textContaining('Qwen3 0.6B Q4_K_M'), findsOneWidget);
    });

    testWidgets(
      'ChatScreen 3-dot menu has Aumentar tamanho da resposta that opens Settings focused on the slider',
      (tester) async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        final router = GoRouter(
          initialLocation: '/chat',
          routes: [
            GoRoute(
              path: '/chat',
              builder: (context, state) => const ChatScreen(),
            ),
            GoRoute(
              path: '/settings',
              builder: (context, state) => SettingsScreen(
                initialSection: state.uri.queryParameters['section'],
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              tokenStoreProvider.overrideWithValue(
                TokenStore(useMemoryOnly: true),
              ),
              llmEngineProvider.overrideWithValue(FakeEngine()),
              deviceTelemetryServiceProvider.overrideWithValue(
                const _FakeStatsTelemetryService(DeviceTelemetrySnapshot()),
              ),
            ],
            child: MaterialApp.router(
              theme: LoriTheme.darkTheme,
              routerConfig: router,
            ),
          ),
        );

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('chat_header_menu_button')));
        await tester.pumpAndSettle();

        final menuItem = find.byKey(const Key('chat_menu_response_length'));
        expect(menuItem, findsOneWidget);
        expect(find.text('Aumentar tamanho da resposta'), findsOneWidget);

        await tester.tap(menuItem);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(SettingsScreen), findsOneWidget);
        final settingsWidget =
            tester.widget<SettingsScreen>(find.byType(SettingsScreen));
        expect(settingsWidget.initialSection, 'response_length');
        expect(
          find.byKey(const Key('settings_max_new_tokens_slider')),
          findsOneWidget,
        );
      },
    );
  });
}

class _FakeStatsTelemetryService implements DeviceTelemetryService {
  final DeviceTelemetrySnapshot snapshot;
  const _FakeStatsTelemetryService(this.snapshot);

  @override
  Future<DeviceTelemetrySnapshot> getSnapshot() async => snapshot;
}

class _FileCatalogBundle extends CachingAssetBundle {
  final String jsonContent;
  _FileCatalogBundle(this.jsonContent);

  @override
  Future<ByteData> load(String key) async {
    final bytes = Uint8List.fromList(utf8.encode(jsonContent));
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      jsonContent;
}
