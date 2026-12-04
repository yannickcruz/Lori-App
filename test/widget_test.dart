import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lori/core/di/app_providers.dart';
import 'package:lori/core/theme/app_theme.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/data/storage/model_storage_service.dart';
import 'package:lori/domain/models/catalog_model.dart';
import 'package:lori/engine/fake_engine.dart';
import 'package:lori/features/chat/chat_screen.dart';
import 'package:lori/features/home/home_screen.dart';
import 'package:lori/features/models/models_screen.dart';
import 'package:lori/features/shared_widgets/chat_widgets.dart';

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
      expect(find.text('PASTA DOS MODELOS'), findsOneWidget);
      expect(find.text(ModelStorageService.displayPathPt), findsOneWidget);
      expect(find.text('Verificar pasta'), findsOneWidget);
    });
  });
}
