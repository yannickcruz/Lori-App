import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/di/app_providers.dart';
import '../../core/errors/app_exception.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../data/catalog/device_capability_service.dart';
import '../../data/storage/model_storage_service.dart';
import '../../domain/model_catalog_organizer.dart';
import '../../domain/model_download_controller.dart';
import '../../domain/models/catalog_model.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';
import 'widgets/model_variant_card.dart';
import 'widgets/models_header_controls.dart';

class ModelsScreen extends ConsumerStatefulWidget {
  const ModelsScreen({super.key});

  @override
  ConsumerState<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends ConsumerState<ModelsScreen> {
  static const String _advancedModeSettingKey = 'models_advanced_mode';

  final TextEditingController _searchController = TextEditingController();

  ModelCatalog? _catalog;
  DeviceSpecs? _specs;
  Map<String, InstalledModelRecord> _installed = {};
  Set<String> _existingModelIds = {};
  String _activeModelId = 'qwen3-1.7b-q4km';
  int _lastCompletedVersion = 0;
  bool _askedNotificationThisSession = false;

  String _searchQuery = '';
  ModelSortOption _sortOption = ModelSortOption.version;
  bool _sortAscending = true;
  bool _advancedMode = false;

  late final ModelDownloadController _downloadController;

  @override
  void initState() {
    super.initState();
    _downloadController = ref.read(modelDownloadControllerProvider);
    _lastCompletedVersion = _downloadController.state.completedVersion;
    _downloadController.addListener(_onDownloadStateChanged);
    _loadData();
  }

  @override
  void dispose() {
    _downloadController.removeListener(_onDownloadStateChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onDownloadStateChanged() {
    if (!mounted) return;
    final completedVer = _downloadController.state.completedVersion;
    if (completedVer != _lastCompletedVersion) {
      _lastCompletedVersion = completedVer;
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final catalog = await ref.read(catalogRepositoryProvider).loadCatalog();
    final specs =
        await ref.read(deviceCapabilityServiceProvider).getDeviceSpecs();
    final storageService = ref.read(modelStorageServiceProvider);
    final modelManager = ref.read(modelManagerProvider);
    try {
      if (await storageService.hasStoragePermission()) {
        await modelManager.migrateLegacyModelsIfNeeded();
        await modelManager.syncExistingModelsFromDisk(catalog);
      }
    } catch (_) {}

    final db = ref.read(appDatabaseProvider);
    final installedList = await db.listInstalledModels();
    final activeId =
        await db.getSetting('active_model_id') ?? 'qwen3-1.7b-q4km';
    final advRaw = await db.getSetting(_advancedModeSettingKey);
    final existingIds = <String>{};
    for (final rec in installedList) {
      if (rec.status == InstalledModelStatus.ready &&
          await File(rec.path).exists()) {
        existingIds.add(rec.id);
      }
    }

    if (!mounted) return;
    setState(() {
      _catalog = catalog;
      _specs = specs;
      _installed = {for (final m in installedList) m.id: m};
      _existingModelIds = existingIds;
      _activeModelId = activeId;
      _advancedMode = advRaw == 'true';
    });
  }

  Future<void> _toggleAdvancedMode(bool enabled) async {
    setState(() => _advancedMode = enabled);
    await ref
        .read(appDatabaseProvider)
        .setSetting(_advancedModeSettingKey, enabled ? 'true' : 'false');
  }

  Future<bool> _ensureStoragePermissionWithDialog() async {
    final storageService = ref.read(modelStorageServiceProvider);
    if (await storageService.hasStoragePermission()) {
      return true;
    }
    if (!mounted) return false;

    final shouldRequest = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: LoriTokens.surfaceElevated,
        title: const SectionTitle('ACESSO À PASTA LORI/MODELS'),
        content: const Text(
          'Para salvar os modelos em uma pasta visível no Gerenciador de Arquivos '
          '(${ModelStorageService.displayPathPt}), a Lori precisa da permissão de '
          'acesso aos arquivos do aparelho.',
          style: LoriTypography.messageBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          NeonOutlinedButton(
            label: 'Permitir',
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    if (shouldRequest != true) return false;

    final result = await storageService.requestStoragePermission();
    if (result == StoragePermissionResult.granted) {
      return true;
    }

    if (!mounted) return false;
    if (result == StoragePermissionResult.permanentlyDenied) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 5),
            persist: false,
            content: const Text(
              'Permissão de arquivos negada. Ative o acesso nas configurações do app.',
            ),
            action: SnackBarAction(
              label: 'Configurações',
              textColor: LoriTokens.accent,
              onPressed: openAppSettings,
            ),
          ),
        );
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Permissão necessária para salvar e ler modelos em ${ModelStorageService.displayPathPt}.',
            ),
          ),
        );
    }
    return false;
  }

  Future<void> _ensureNotificationPermissionBestEffort() async {
    if (_askedNotificationThisSession) return;
    _askedNotificationThisSession = true;

    try {
      final backend = _downloadController.backend;
      if (await backend.hasNotificationPermission()) return;
      if (!mounted) return;

      final shouldRequest = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: LoriTokens.surfaceElevated,
          title: const SectionTitle('NOTIFICAÇÕES DE DOWNLOAD'),
          content: const Text(
            'Permitir notificações mantém a barra de progresso visível na barra '
            'de status enquanto o modelo é baixado em segundo plano.',
            style: LoriTypography.messageBody,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Agora não'),
            ),
            NeonOutlinedButton(
              label: 'Permitir',
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      );
      if (shouldRequest == true) {
        await backend.requestNotificationPermission();
      }
    } catch (_) {}
  }

  Future<void> _rescanModelsFolder() async {
    if (!await _ensureStoragePermissionWithDialog()) return;

    final catalog =
        _catalog ?? await ref.read(catalogRepositoryProvider).loadCatalog();
    final modelManager = ref.read(modelManagerProvider);
    final migrated = await modelManager.migrateLegacyModelsIfNeeded();
    final discovered = await modelManager.syncExistingModelsFromDisk(catalog);
    await _loadData();
    if (!mounted) return;

    final totalFound = migrated + discovered;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            totalFound > 0
                ? '$totalFound modelo(s) encontrado(s) em Lori/models.'
                : 'Nenhum novo modelo encontrado em Lori/models.',
          ),
        ),
      );
  }

  Future<void> _enqueueModelDownload(CatalogModel model) async {
    if (!await _ensureStoragePermissionWithDialog()) return;
    await _ensureNotificationPermissionBestEffort();

    try {
      final outcome = await _downloadController.enqueueModel(model);
      if (!mounted) return;
      if (outcome == EnqueueOutcome.queued) {
        final pos = _downloadController.state.queuePositionFor(model.id) ?? 1;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${model.displayName} adicionado à fila de downloads (#$pos).',
              ),
            ),
          );
      }
    } on LoriException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.messagePt)));
    }
  }

  Future<void> _resumeSingleModel(CatalogModel model) async {
    if (!await _ensureStoragePermissionWithDialog()) return;
    await _ensureNotificationPermissionBestEffort();
    try {
      await _downloadController.resumeModel(model);
    } on LoriException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.messagePt)));
    }
  }

  Future<void> _activateModel(CatalogModel model) async {
    await ref.read(modelManagerProvider).setActiveModelId(model.id);
    await ref.read(llmEngineProvider).unload();
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Modelo ativo alterado para ${model.displayName}.')),
    );
  }

  Future<void> _deleteModel(CatalogModel model) async {
    if (model.id == _activeModelId) {
      await ref.read(llmEngineProvider).unload();
    }
    await _downloadController.cancelDownload(model);
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Modelo ${model.displayName} removido.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final capService = ref.watch(deviceCapabilityServiceProvider);

    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('MODELOS LOCAIS (GGUF)'),
        actions: [
          IconButton(
            tooltip: 'Verificar pasta Lori/models',
            icon: const Icon(
              Icons.folder_open_rounded,
              color: LoriTokens.accent,
            ),
            onPressed: _rescanModelsFolder,
          ),
        ],
      ),
      body: _catalog == null
          ? const Center(
              child: CircularProgressIndicator(color: LoriTokens.accent),
            )
          : Column(
              children: [
                ModelsHeaderControls(
                  searchController: _searchController,
                  searchQuery: _searchQuery,
                  onSearchChanged: (value) =>
                      setState(() => _searchQuery = value),
                  onClearSearch: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                  sortOption: _sortOption,
                  onSortChanged: (opt) => setState(() => _sortOption = opt),
                  ascending: _sortAscending,
                  onToggleDirection: () =>
                      setState(() => _sortAscending = !_sortAscending),
                  advancedMode: _advancedMode,
                  onToggleAdvancedMode: _toggleAdvancedMode,
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: _downloadController,
                    builder: (context, _) {
                      final dlState = _downloadController.state;
                      final groups = ModelCatalogOrganizer.organize(
                        baseModels: _catalog!.models,
                        searchQuery: _searchQuery,
                        sortOption: _sortOption,
                        ascending: _sortAscending,
                        advancedMode: _advancedMode,
                      );
                      final showBestModel =
                          _searchQuery.trim().isEmpty && _specs != null;
                      final bestModel = showBestModel
                          ? capService.selectBestModel(_catalog!.models, _specs!)
                          : null;

                      return ListView(
                        padding: const EdgeInsets.all(LoriTokens.screenPaddingH),
                        children: [
                          if (dlState.interruptedItems.isNotEmpty) ...[
                            _buildInterruptedBanner(dlState),
                            const SizedBox(height: 12),
                          ],
                          if (dlState.fifoQueue.isNotEmpty) ...[
                            _buildQueueSummaryCard(dlState),
                            const SizedBox(height: 12),
                          ],
                          if (bestModel != null) ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Expanded(
                                  child: SectionTitle(
                                    'MELHOR MODELO PARA SEU APARELHO',
                                  ),
                                ),
                                Text(
                                  'RAM: ${_specs!.totalRamMb} MB',
                                  style: LoriTypography.messageTime.copyWith(
                                    color: LoriTokens.accentSoft,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ModelVariantCard(
                              key: Key('best_model_${bestModel.id}'),
                              model: bestModel,
                              specs: _specs,
                              capabilityService: capService,
                              installedById: _installed,
                              existingModelIds: _existingModelIds,
                              activeModelId: _activeModelId,
                              downloadState: dlState,
                              advancedMode: _advancedMode,
                              isBestForDevice: true,
                              searchQuery: _searchQuery,
                              onEnqueue: _enqueueModelDownload,
                              onPause: _downloadController.pauseDownload,
                              onResume: _resumeSingleModel,
                              onRemoveFromQueue:
                                  _downloadController.removeFromQueue,
                              onActivate: _activateModel,
                              onDelete: _deleteModel,
                              formatBytes: _formatBytes,
                            ),
                            const SizedBox(height: 20),
                          ],
                          if (groups.isEmpty)
                            _buildEmptySearchState()
                          else
                            for (final group in groups) ...[
                              _buildFamilyHeader(group),
                              const SizedBox(height: 8),
                              for (final model in group.models) ...[
                                ModelVariantCard(
                                  key: Key('variant_${model.id}'),
                                  model: model,
                                  specs: _specs,
                                  capabilityService: capService,
                                  installedById: _installed,
                                  existingModelIds: _existingModelIds,
                                  activeModelId: _activeModelId,
                                  downloadState: dlState,
                                  advancedMode: _advancedMode,
                                  searchQuery: _searchQuery,
                                  onEnqueue: _enqueueModelDownload,
                                  onPause: _downloadController.pauseDownload,
                                  onResume: _resumeSingleModel,
                                  onRemoveFromQueue:
                                      _downloadController.removeFromQueue,
                                  onActivate: _activateModel,
                                  onDelete: _deleteModel,
                                  formatBytes: _formatBytes,
                                ),
                                const SizedBox(height: 12),
                              ],
                              const SizedBox(height: 8),
                            ],
                          const SizedBox(height: 4),
                          _buildStorageFolderCard(),
                          const SizedBox(height: 16),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildFamilyHeader(ModelFamilyGroup group) {
    final countLabel = group.models.length == 1
        ? '1 versão'
        : '${group.models.length} versões';
    return Row(
      children: [
        SectionTitle(group.familyName.toUpperCase()),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: LoriTokens.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: LoriTokens.borderSubtle),
          ),
          child: Text(
            countLabel,
            style: LoriTypography.messageTime.copyWith(
              color: LoriTokens.accentSoft,
              fontSize: 11,
            ),
          ),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Divider(
            height: 1,
            thickness: 1,
            color: LoriTokens.borderSubtle,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptySearchState() {
    return LoriCard(
      borderColor: LoriTokens.borderSubtle,
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            color: LoriTokens.textHint,
            size: 36,
          ),
          const SizedBox(height: 8),
          Text(
            'Nenhum modelo encontrado para "$_searchQuery".',
            style: LoriTypography.ctaSubtitle,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          NeonOutlinedButton(
            label: 'Limpar pesquisa',
            onPressed: () {
              _searchController.clear();
              setState(() => _searchQuery = '');
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInterruptedBanner(ModelDownloadQueueState dlState) {
    final interrupted = dlState.interruptedItems;
    final first = interrupted.first;
    final firstPct = (first.progress * 100).toStringAsFixed(0);
    final summaryText = interrupted.length == 1
        ? '${first.displayName} foi interrompido em $firstPct% quando o app foi encerrado.'
        : '${interrupted.length} downloads foram interrompidos quando o app foi encerrado.';

    return LoriCard(
      borderColor: LoriTokens.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: LoriTokens.warning,
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: SectionTitle('DOWNLOAD INTERROMPIDO'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(summaryText, style: LoriTypography.ctaSubtitle),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () async {
                  await _downloadController.discardInterruptedDownloads();
                  await _loadData();
                },
                child: const Text(
                  'Descartar',
                  style: TextStyle(color: LoriTokens.danger),
                ),
              ),
              const SizedBox(width: 8),
              NeonOutlinedButton(
                label: 'Retomar',
                icon: Icons.play_arrow_rounded,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                onPressed: () async {
                  if (!await _ensureStoragePermissionWithDialog()) return;
                  await _ensureNotificationPermissionBestEffort();
                  await _downloadController.resumeInterruptedDownloads();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQueueSummaryCard(ModelDownloadQueueState dlState) {
    final active = dlState.activeItem;
    final queued = dlState.queuedItems;

    return LoriCard(
      borderColor: LoriTokens.borderAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.queue_rounded,
                color: LoriTokens.accent,
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: SectionTitle('FILA DE DOWNLOADS (FIFO)'),
              ),
            ],
          ),
          if (active != null) ...[
            const SizedBox(height: 8),
            Text(
              'Em andamento: ${active.displayName} (${(active.progress * 100).toStringAsFixed(0)}%)',
              style: LoriTypography.tileLabel.copyWith(
                color: LoriTokens.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 6),
          for (int i = 0; i < queued.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '#${i + 1} • ${queued[i].displayName}',
                      style: LoriTypography.ctaSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remover da fila',
                    icon: const Icon(
                      Icons.close_rounded,
                      color: LoriTokens.textHint,
                      size: 18,
                    ),
                    onPressed: () =>
                        _downloadController.removeFromQueue(queued[i].modelId),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStorageFolderCard() {
    return LoriCard(
      borderColor: LoriTokens.borderSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.folder_open_rounded,
                color: LoriTokens.accent,
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: SectionTitle('PASTA DOS MODELOS'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            ModelStorageService.displayPathPt,
            style: LoriTypography.tileLabel.copyWith(
              color: LoriTokens.accentSoft,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Os arquivos .gguf ficam acessíveis pelo Gerenciador de Arquivos (fora da pasta Downloads) e podem ser copiados manualmente para lá.',
            style: LoriTypography.messageTime,
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: NeonOutlinedButton(
              label: 'Verificar pasta',
              icon: Icons.refresh_rounded,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              onPressed: _rescanModelsFolder,
            ),
          ),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) => formatModelBytes(bytes);
}
