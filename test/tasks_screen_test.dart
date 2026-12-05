import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lori/core/di/app_providers.dart';
import 'package:lori/core/theme/app_theme.dart';
import 'package:lori/core/theme/app_tokens.dart';
import 'package:lori/data/db/app_database.dart';
import 'package:lori/engine/fake_engine.dart';
import 'package:lori/features/tasks/tasks_screen.dart';
import 'package:lori/features/tasks/widgets/task_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
  });

  Widget buildTestableTasks(AppDatabase db) {
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        llmEngineProvider.overrideWithValue(FakeEngine()),
      ],
      child: MaterialApp(
        theme: LoriTheme.darkTheme,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('pt', 'BR')],
        home: const TasksScreen(),
      ),
    );
  }

  group('Stage 4 TasksScreen To-Do List & History Tests', () {
    testWidgets('Tapping Criar opens TaskFormSheet, validates empty name, and creates a task', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestableTasks(db));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(find.text('MINHAS TAREFAS'), findsOneWidget);
      expect(find.text('Em Andamento (0)'), findsOneWidget);
      expect(find.text('Histórico (0)'), findsOneWidget);

      // Tap "Criar" button -> opens TaskFormSheet
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();

      expect(find.text('NOVA TAREFA'), findsOneWidget);

      // Submitting empty form shows validation error
      await tester.tap(find.text('Salvar tarefa'));
      await tester.pump();
      expect(find.text('Informe o nome da tarefa.'), findsOneWidget);

      // Fill title and optional description
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nome da tarefa *'),
        'Estudar Flutter',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Descrição (opcional)'),
        'Revisar Riverpod e Drift',
      );

      // Pick a due date via DatePicker
      await tester.tap(find.text('Definir data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Salvar tarefa'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(find.text('Em Andamento (1)'), findsOneWidget);
      expect(find.text('Estudar Flutter'), findsOneWidget);
      expect(find.text('Revisar Riverpod e Drift'), findsOneWidget);
      expect(find.textContaining('Prazo:'), findsOneWidget);
      expect(find.textContaining('Criadas hoje'), findsOneWidget);
    });

    testWidgets('Marking tasks as Feito or Não concluído moves them from Em Andamento to Histórico', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      await tester.runAsync(() async {
        await db.addTask('Tarefa A');
        await db.addTask('Tarefa B');
      });

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestableTasks(db));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(find.text('Em Andamento (2)'), findsOneWidget);
      expect(find.text('Histórico (0)'), findsOneWidget);

      // Mark first visible task (Tarefa B) as Feito
      await tester.tap(find.text('Feito').first);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('Em Andamento (1)'), findsOneWidget);
      expect(find.text('Histórico (1)'), findsOneWidget);
      expect(find.text('Tarefa B'), findsNothing);
      expect(find.text('Tarefa A'), findsOneWidget);

      // Mark remaining task (Tarefa A) as Não concluído
      await tester.tap(find.text('Não concluído').first);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('Em Andamento (0)'), findsOneWidget);
      expect(find.text('Histórico (2)'), findsOneWidget);
      expect(find.text('Tarefa A'), findsNothing);

      // Switch to Histórico tab
      await tester.tap(find.text('Histórico (2)'));
      await tester.pumpAndSettle();

      expect(find.text('Tarefa A'), findsOneWidget);
      expect(find.text('Tarefa B'), findsOneWidget);
      expect(find.text('Feito'), findsOneWidget);
      expect(find.text('Não concluído'), findsOneWidget);
    });

    testWidgets('Default filter groups tasks by creation date with headers and vertical gap', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final day1 = DateTime(2026, 11, 20, 10, 0);
      final day2 = DateTime(2026, 11, 22, 15, 30);
      await tester.runAsync(() async {
        await db.addTask('Antiga', createdAt: day1);
        await db.addTask('Recente', createdAt: day2);
      });

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestableTasks(db));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      expect(find.text('Data de criação'), findsOneWidget);
      expect(find.textContaining('22/11/2026'), findsOneWidget);
      expect(find.textContaining('20/11/2026'), findsOneWidget);

      final cardWidgets = find.byType(TaskCard);
      expect(cardWidgets, findsNWidgets(2));

      final recentBottom = tester.getBottomLeft(cardWidgets.at(0)).dy;
      final oldHeaderTop = tester.getTopLeft(find.textContaining('20/11/2026')).dy;
      // Verify visible vertical gap (>= 24px) between the end of group 1 and header of group 2
      expect(oldHeaderTop - recentBottom, greaterThanOrEqualTo(24));
    });

    testWidgets('Task status SnackBar uses cyan Desfazer action and auto-dismisses after 5 seconds', (tester) async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      await tester.runAsync(() async {
        await db.addTask('Comprar café');
      });

      await tester.pumpWidget(buildTestableTasks(db));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      await tester.tap(find.text('Feito'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('Tarefa movida para o Histórico como Feito.'), findsOneWidget);
      final action = tester.widget<SnackBarAction>(find.byType(SnackBarAction));
      expect(action.label, 'Desfazer');
      expect(action.textColor, LoriTokens.accent);

      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snackBar.duration, const Duration(seconds: 5));
      expect(snackBar.persist, isFalse);

      // Still visible after 4s, disappears automatically after 5s total
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Tarefa movida para o Histórico como Feito.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Tarefa movida para o Histórico como Feito.'), findsNothing);
    });
  });
}
