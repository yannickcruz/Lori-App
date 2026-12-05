import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/di/app_providers.dart';
import 'core/theme/app_theme.dart';
import 'features/about/about_screen.dart';
import 'features/agenda/agenda_screen.dart';
import 'features/benchmark/benchmark_screen.dart';
import 'features/chat/chat_screen.dart';
import 'features/home/home_screen.dart';
import 'features/models/models_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/tasks/tasks_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  LoriTheme.configureEdgeToEdge();
  runApp(
    const ProviderScope(
      child: LoriApp(),
    ),
  );
}

final GoRouter _appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const HomeScreen(),
    ),
    GoRoute(
      path: '/chat',
      builder: (context, state) => const ChatScreen(),
    ),
    GoRoute(
      path: '/models',
      builder: (context, state) => const ModelsScreen(),
    ),
    GoRoute(
      path: '/agenda',
      builder: (context, state) => const AgendaScreen(),
    ),
    GoRoute(
      path: '/tasks',
      builder: (context, state) => const TasksScreen(),
    ),
    GoRoute(
      path: '/settings',
      builder: (context, state) => SettingsScreen(
        initialSection: state.uri.queryParameters['section'],
      ),
    ),
    GoRoute(
      path: '/benchmark',
      builder: (context, state) => const BenchmarkScreen(),
    ),
    GoRoute(
      path: '/about',
      builder: (context, state) => const AboutScreen(),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => const OnboardingScreen(),
    ),
  ],
);

class LoriApp extends ConsumerStatefulWidget {
  const LoriApp({super.key});

  @override
  ConsumerState<LoriApp> createState() => _LoriAppState();
}

class _LoriAppState extends ConsumerState<LoriApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() async {
      try {
        await ref.read(modelDownloadControllerProvider).initialize();
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Future.microtask(() async {
        try {
          await ref.read(modelDownloadControllerProvider).syncWithBackend();
        } catch (_) {}
      });
    }
  }

  @override
  void didHaveMemoryPressure() {
    // Phase 11 requirement: release model from RAM on memory pressure
    ref.read(llmEngineProvider).unload();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Lori',
      debugShowCheckedModeBanner: false,
      theme: LoriTheme.darkTheme,
      routerConfig: _appRouter,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('pt', 'BR'),
      ],
    );
  }
}
