import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../domain/model_download_controller.dart';
import '../../domain/models/catalog_model.dart';
import '../../engine/compute_config.dart';
import '../about/author_credits.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/model_summary_card.dart';
import '../shared_widgets/shared_components.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenChat;
  final VoidCallback? onOpenModels;
  final VoidCallback? onOpenAgenda;
  final VoidCallback? onOpenTasks;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenAbout;

  const HomeScreen({
    super.key,
    this.onOpenChat,
    this.onOpenModels,
    this.onOpenAgenda,
    this.onOpenTasks,
    this.onOpenSettings,
    this.onOpenAbout,
  });

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _activeModelName = 'Qwen3 1.7B Q4_K_M';
  String _activeSizeLabel = '1,05 GB';
  int _activeMinRam = 3000;
  int _activeContext = 4096;
  String _activeLicense = 'Apache-2.0';
  String _computeBackendLabel = 'Auto';
  ModelSummaryState _modelState = ModelSummaryState.noneInstalled;
  double _downloadProgress = 0.0;
  int _lastCompletedVersion = 0;
  late final ModelDownloadController _downloadController;

  @override
  void initState() {
    super.initState();
    _downloadController = ref.read(modelDownloadControllerProvider);
    _lastCompletedVersion = _downloadController.state.completedVersion;
    _downloadController.addListener(_onDownloadStateChanged);
    _refreshActiveModelInfo();
  }

  @override
  void dispose() {
    _downloadController.removeListener(_onDownloadStateChanged);
    super.dispose();
  }

  void _onDownloadStateChanged() {
    if (!mounted) return;
    final currentCompleted = _downloadController.state.completedVersion;
    if (currentCompleted != _lastCompletedVersion) {
      _lastCompletedVersion = currentCompleted;
      _refreshActiveModelInfo();
    }
  }

  Future<void> _refreshActiveModelInfo() async {
    try {
      final catalog = await ref.read(catalogRepositoryProvider).loadCatalog();
      try {
        final storageService = ref.read(modelStorageServiceProvider);
        if (await storageService.hasStoragePermission()) {
          final manager = ref.read(modelManagerProvider);
          await manager.migrateLegacyModelsIfNeeded();
          await manager.syncExistingModelsFromDisk(catalog);
        }
      } catch (_) {}

      final db = ref.read(appDatabaseProvider);
      final settings = await db.getAllSettings();
      final activeId = settings['active_model_id'] ?? 'qwen3-1.7b-q4km';
      final model = catalog.findById(activeId) ?? catalog.models.first;
      final installed = await db.getInstalledModel(model.id);
      final fileExists =
          installed != null && File(installed.path).existsSync();
      final engine = ref.read(llmEngineProvider);
      final loadResult = engine.lastLoadResult;
      final computeCfg = InferenceComputeConfig.fromSettings(settings);
      final resolvedComputeLabel = loadResult != null
          ? loadResult.compactBadgeLabel
          : switch (computeCfg.mode) {
              ComputeBackendMode.cpu => 'CPU',
              ComputeBackendMode.vulkan => computeCfg.gpuLayers > 0
                  ? 'Vulkan • ${computeCfg.gpuLayers} cam.'
                  : 'Vulkan',
              ComputeBackendMode.auto => 'Auto',
            };

      if (!mounted) return;
      setState(() {
        _activeModelName = model.displayName;
        _activeSizeLabel = model.formattedSize;
        _activeMinRam = model.minRamMb;
        _activeContext = model.contextLength;
        _activeLicense = model.license;
        _computeBackendLabel = resolvedComputeLabel;
        if (installed != null &&
            installed.status == InstalledModelStatus.ready &&
            fileExists) {
          _downloadProgress = 1.0;
          _modelState = ModelSummaryState.installed;
        } else if (installed != null &&
            (installed.status == InstalledModelStatus.downloading ||
                installed.status == InstalledModelStatus.paused)) {
          _downloadProgress = installed.progress;
          _modelState = ModelSummaryState.downloading;
        } else {
          _downloadProgress = 0.0;
          _modelState = ModelSummaryState.noneInstalled;
        }
      });
    } catch (_) {}
  }

  void _navigateOrCall(VoidCallback? callback, String route) {
    if (callback != null) {
      callback();
    } else {
      context.push(route).then((_) => _refreshActiveModelInfo());
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(llmEngineProvider);

    return LoriScaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxHeight < 700;
          final heroHeight = (constraints.maxWidth * 0.48).clamp(
            148.0,
            isCompact ? 180.0 : 228.0,
          );

          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: LoriTokens.screenPaddingH,
              vertical: 8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Hero Section
                SizedBox(
                  height: heroHeight,
                  child: const _LoriHeroBanner(),
                ),
                const SizedBox(height: 8),

                // 2. CTA Card "Conversar com a Lori"
                LoriCard(
                  onTap: () => _navigateOrCall(widget.onOpenChat, '/chat'),
                  enableGlow: true,
                  gradient: LoriTokens.heroCardGradient,
                  borderRadius: LoriTokens.radiusCard,
                  borderColor: LoriTokens.borderAccent,
                  borderWidth: 1.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: LoriTokens.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: LoriTokens.borderAccent,
                            width: 1.1,
                          ),
                        ),
                        child: const Icon(
                          Icons.sms_rounded,
                          color: LoriTokens.accent,
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Conversar com a Lori',
                              style: LoriTypography.ctaTitle,
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Faça perguntas, peça ajuda ou execute ações no seu Android.',
                              style: LoriTypography.ctaSubtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: LoriTokens.accent,
                        size: 26,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 3. Título "MODELO ATUAL"
                const SectionTitle('MODELO ATUAL'),
                const SizedBox(height: 8),

                // 4. Card do modelo (reflete fila/progresso global ao vivo)
                ListenableBuilder(
                  listenable: _downloadController,
                  builder: (context, _) {
                    final dlState = _downloadController.state;
                    final primary = dlState.primaryDisplayItem;
                    if (primary != null) {
                      final queueCount = dlState.fifoQueue.length;
                      final pct = (primary.progress * 100).toStringAsFixed(0);
                      final (cardState, subtitle, actionLabel) =
                          switch (primary.status) {
                        DownloadUiStatus.downloading => (
                            ModelSummaryState.downloading,
                            queueCount > 0
                                ? 'Baixando ($pct%) • +$queueCount na fila'
                                : 'Baixando ($pct%)…',
                            'Ver fila',
                          ),
                        DownloadUiStatus.verifying => (
                            ModelSummaryState.downloading,
                            'Verificando integridade…',
                            'Ver fila',
                          ),
                        DownloadUiStatus.queued => (
                            ModelSummaryState.downloading,
                            'Na fila (#${primary.queuePosition ?? 1})',
                            'Ver fila',
                          ),
                        DownloadUiStatus.interrupted => (
                            ModelSummaryState.interrupted,
                            'Interrompido em $pct% (app encerrado)',
                            'Retomar',
                          ),
                        DownloadUiStatus.paused => (
                            ModelSummaryState.paused,
                            'Pausado em $pct%',
                            'Retomar',
                          ),
                        DownloadUiStatus.failed => (
                            ModelSummaryState.interrupted,
                            'Falha no download ($pct%)',
                            'Ver fila',
                          ),
                      };
                      return ModelSummaryCard(
                        modelName: primary.displayName,
                        state: cardState,
                        downloadProgress: primary.progress,
                        statusSubtitleOverride: subtitle,
                        actionLabelOverride: actionLabel,
                        sizeLabel: _activeSizeLabel,
                        minRamMb: _activeMinRam,
                        contextLength: _activeContext,
                        license: _activeLicense,
                        measuredTokensPerSec: engine.lastTokensPerSecond,
                        onActionTap: () =>
                            _navigateOrCall(widget.onOpenModels, '/models'),
                      );
                    }

                    return ModelSummaryCard(
                      modelName: _activeModelName,
                      state: _modelState,
                      downloadProgress: _downloadProgress,
                      sizeLabel: _activeSizeLabel,
                      minRamMb: _activeMinRam,
                      contextLength: _activeContext,
                      license: _activeLicense,
                      measuredTokensPerSec: engine.lastTokensPerSecond,
                      computeBackendLabel: _computeBackendLabel,
                      onActionTap: () =>
                          _navigateOrCall(widget.onOpenModels, '/models'),
                    );
                  },
                ),
                const SizedBox(height: 16),

                // 5. Título "FUNCIONALIDADES"
                const SectionTitle('FUNCIONALIDADES'),
                const SizedBox(height: 8),

                // 6. Grade 2×2 de tiles
                Row(
                  children: [
                    Expanded(
                      child: FeatureTile(
                        icon: Icons.calendar_month_outlined,
                        label: 'Agenda e\nAlarmes',
                        onTap: () =>
                            _navigateOrCall(widget.onOpenAgenda, '/agenda'),
                      ),
                    ),
                    const SizedBox(width: LoriTokens.gridSpacing),
                    Expanded(
                      child: FeatureTile(
                        icon: Icons.check_box_rounded,
                        label: 'Minhas Tarefas',
                        onTap: () =>
                            _navigateOrCall(widget.onOpenTasks, '/tasks'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LoriTokens.gridSpacing),
                Row(
                  children: [
                    Expanded(
                      child: FeatureTile(
                        icon: Icons.settings_rounded,
                        label: 'Configurações',
                        onTap: () =>
                            _navigateOrCall(widget.onOpenSettings, '/settings'),
                      ),
                    ),
                    const SizedBox(width: LoriTokens.gridSpacing),
                    Expanded(
                      child: FeatureTile(
                        icon: Icons.info_rounded,
                        label: 'Sobre o Lori',
                        onTap: () =>
                            _navigateOrCall(widget.onOpenAbout, '/about'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 7. Faixa de rodapé
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: LoriTokens.surface.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(LoriTokens.radiusFooter),
                    border: Border.all(
                      color: LoriTokens.borderSubtle,
                      width: 1,
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.bolt_rounded,
                        color: LoriTokens.accent,
                        size: 18,
                      ),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Tudo funciona offline, no seu aparelho.',
                          style: LoriTypography.footerText,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 8. Créditos discretos do autor
                Column(
                  children: [
                    Text(
                      'Desenvolvido por ${LoriAuthorCredits.authorName}',
                      style: LoriTypography.messageTime.copyWith(
                        fontSize: 12,
                        color: LoriTokens.textHint,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 2),
                    InkWell(
                      key: const Key('home_author_github_link'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => LoriAuthorCredits.openGitHub(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.code_rounded,
                              size: 13,
                              color: LoriTokens.accentSoft.withValues(alpha: 0.72),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                LoriAuthorCredits.githubUrl,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: LoriTypography.messageTime.copyWith(
                                  fontSize: 11.5,
                                  color: LoriTokens.accentSoft
                                      .withValues(alpha: 0.78),
                                  decoration: TextDecoration.underline,
                                  decorationColor: LoriTokens.accentSoft
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Responsive hero banner separating the mascot artwork from the wordmark and slogan
/// across arbitrary viewport widths without overlapping.
class _LoriHeroBanner extends StatelessWidget {
  const _LoriHeroBanner();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final maxHeight = constraints.maxHeight;
        final contentMaxWidth = math.min(maxWidth, 560.0);
        final mascotBoxWidth = math.min(
          (contentMaxWidth * 0.42).clamp(108.0, 210.0),
          maxHeight * 0.98,
        );
        final gap = (contentMaxWidth * 0.035).clamp(10.0, 20.0);
        final haloDiameter = math.min(mascotBoxWidth * 0.94, maxHeight * 0.92);
        final wordmarkMaxHeight = (maxHeight * 0.28).clamp(34.0, 62.0);
        final verticalGap = (maxHeight * 0.045).clamp(5.0, 10.0);
        final sloganFontSize = (contentMaxWidth * 0.038).clamp(11.5, 16.0);

        return Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: mascotBoxWidth,
                  height: maxHeight,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      Center(
                        child: SizedBox.square(
                          dimension: haloDiameter,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  LoriTokens.accent.withValues(alpha: 0.22),
                                  LoriTokens.bgGlow.withValues(alpha: 0.05),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.65, 1.0],
                              ),
                              border: Border.all(
                                color: LoriTokens.borderSubtle,
                                width: 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        top: 2,
                        child: Image.asset(
                          'assets/images/lori_hero.png',
                          key: const Key('lori_hero_mascot'),
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomCenter,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: wordmarkMaxHeight),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Image.asset(
                            'assets/images/lori_wordmark.png',
                            key: const Key('lori_hero_wordmark'),
                            fit: BoxFit.contain,
                            alignment: Alignment.centerLeft,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) => const FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Lori',
                                style: TextStyle(
                                  fontFamily: LoriTypography.displayFamily,
                                  fontSize: 48,
                                  fontWeight: FontWeight.w700,
                                  fontStyle: FontStyle.italic,
                                  color: LoriTokens.accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: verticalGap),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'SUA ASSISTENTE LOCAL,\nSEMPRE COM VOCÊ',
                          key: const Key('lori_hero_slogan'),
                          style: LoriTypography.heroSlogan.copyWith(
                            fontSize: sloganFontSize,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
