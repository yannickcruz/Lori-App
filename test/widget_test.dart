import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lori/core/di/app_providers.dart';
import 'package:lori/core/theme/app_theme.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/engine/fake_engine.dart';
import 'package:lori/features/chat/chat_screen.dart';
import 'package:lori/features/home/home_screen.dart';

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
    testWidgets('HomeScreen renders all reference elements without overflow on 412x915 and 360x640', (tester) async {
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
        expect(find.text('Qwen3 1.7B Q4_K_M'), findsOneWidget);
        expect(find.text('Instalado'), findsOneWidget);
        expect(find.text('Trocar'), findsOneWidget);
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
  });
}
