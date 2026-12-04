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
import '../../domain/model_download_controller.dart';
import '../../domain/models/catalog_model.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class ModelsScreen extends ConsumerStatefulWidget {
  const ModelsScreen({super.key});

  @override
  ConsumerState<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends ConsumerState<ModelsScreen> {
  ModelCatalog? _catalog;
  DeviceSpecs? _specs;
  Map<String, InstalledModelRecord> _installed = {};
  Set<String> _existingModelIds = {};
  String _activeModelId = 'qwen3-1.7b-q4km';
  int _lastCompletedVersion = 0;
  bool _askedNotificationThisSession = false;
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
    });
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
            content: const Text(
              'Permissão de arquivos negada. Ative o acesso nas configurações do app.',
            ),
            action: SnackBarAction(
              label: 'Configurações',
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
      ),
      body: _catalog == null
          ? const Center(
              child: CircularProgressIndicator(color: LoriTokens.accent),
            )
          : ListenableBuilder(
              listenable: _downloadController,
              builder: (context, _) {
                final dlState = _downloadController.state;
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
                    _buildStorageFolderCard(),
                    const SizedBox(height: 12),
                    if (_specs != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Text(
                          'RAM detectada: ${_specs!.totalRamMb} MB • Catálogo v${_catalog!.schemaVersion}',
                          style: LoriTypography.ctaSubtitle,
                        ),
                      ),
                    for (final model in _catalog!.models) ...[
                      _buildModelCard(
                        model: model,
                        compat: _specs != null
                            ? capService.evaluate(model, _specs!)
                            : const ModelCompatibility(
                                isCompatible: true,
                                isRecommended: false,
                              ),
                        dlState: dlState,
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                );
              },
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

  Widget _buildModelCard({
    required CatalogModel model,
    required ModelCompatibility compat,
    required ModelDownloadQueueState dlState,
  }) {
    final installed = _installed[model.id];
    final isReady = installed?.status == InstalledModelStatus.ready &&
        _existingModelIds.contains(model.id);
    final isActive = isReady && model.id == _activeModelId;
    final dlItem = dlState.itemFor(model.id);
    final isEmulatorFriendly = model.id == 'qwen3-0.6b-q4km';
    final anotherDownloadRunning =
        dlState.activeModelId != null && dlState.activeModelId != model.id;

    return LoriCard(
      enableGlow: isActive,
      borderColor: isActive ? LoriTokens.accent : LoriTokens.borderAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.memory_rounded,
                color: LoriTokens.accent,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(model.displayName, style: LoriTypography.modelName),
                    const SizedBox(height: 2),
                    Text(
                      '${model.formattedSize} • RAM mín. ${model.minRamMb} MB • ${model.license}',
                      style: LoriTypography.messageTime.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (isActive)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: LoriTokens.success,
                      size: 16,
                    ),
                    SizedBox(width: 4),
                    Text('Ativo', style: LoriTypography.installedLabel),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(model.descriptionPt, style: LoriTypography.ctaSubtitle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (compat.isRecommended)
                _buildBadge(
                  'Recomendado para seu aparelho',
                  LoriTokens.success,
                ),
              if (isEmulatorFriendly)
                _buildBadge(
                  'Rápido p/ emulador / 4 GB',
                  LoriTokens.accent,
                ),
              if (dlItem?.status == DownloadUiStatus.queued)
                _buildBadge(
                  'Na fila (#${dlItem?.queuePosition ?? 1})',
                  LoriTokens.warning,
                ),
              if (model.gated)
                _buildBadge('Requer Token HF', LoriTokens.warning),
              for (final tag in model.tags)
                _buildBadge(tag, LoriTokens.accentSoft),
            ],
          ),
          if (compat.warningOrReasonPt != null) ...[
            const SizedBox(height: 8),
            Text(
              compat.warningOrReasonPt!,
              style: LoriTypography.messageTime.copyWith(
                color: compat.isCompatible
                    ? LoriTokens.warning
                    : LoriTokens.danger,
                fontSize: 12.5,
              ),
            ),
          ],
          if (!isReady && dlItem != null) ...[
            const SizedBox(height: 10),
            _buildDownloadProgressSection(dlItem),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (installed != null ||
                    (dlItem != null &&
                        dlItem.status != DownloadUiStatus.queued))
                  TextButton.icon(
                    onPressed: () => _deleteModel(model),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: LoriTokens.danger,
                      size: 18,
                    ),
                    label: Text(
                      isReady ? 'Excluir' : 'Cancelar',
                      style: const TextStyle(color: LoriTokens.danger),
                    ),
                  ),
                if (!isActive && isReady)
                  NeonOutlinedButton(
                    label: 'Usar modelo',
                    onPressed:
                        compat.isCompatible ? () => _activateModel(model) : null,
                  )
                else if (!isActive)
                  _buildDownloadActionButton(
                    model: model,
                    compat: compat,
                    dlItem: dlItem,
                    anotherDownloadRunning: anotherDownloadRunning,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadProgressSection(ModelDownloadItemState dlItem) {
    final pct = (dlItem.progress * 100).toStringAsFixed(0);
    switch (dlItem.status) {
      case DownloadUiStatus.downloading:
        final bytesLabel = dlItem.totalBytes > 0
            ? ' • ${_formatBytes(dlItem.downloadedBytes)} / ${_formatBytes(dlItem.totalBytes)}'
            : '';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(
              value: dlItem.progress.clamp(0.0, 1.0),
              backgroundColor: LoriTokens.bgDeep,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(LoriTokens.accent),
            ),
            const SizedBox(height: 4),
            Text(
              'Baixando: $pct%$bytesLabel',
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.accentSoft,
              ),
            ),
          ],
        );
      case DownloadUiStatus.verifying:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LinearProgressIndicator(
              backgroundColor: LoriTokens.bgDeep,
              valueColor: AlwaysStoppedAnimation<Color>(LoriTokens.accent),
            ),
            const SizedBox(height: 4),
            Text(
              'Verificando integridade do arquivo…',
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.accentSoft,
              ),
            ),
          ],
        );
      case DownloadUiStatus.queued:
        return Text(
          'Aguardando na fila (posição #${dlItem.queuePosition ?? 1})…',
          style: LoriTypography.messageTime.copyWith(
            color: LoriTokens.warning,
          ),
        );
      case DownloadUiStatus.paused:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(
              value: dlItem.progress.clamp(0.0, 1.0),
              backgroundColor: LoriTokens.bgDeep,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(LoriTokens.warning),
            ),
            const SizedBox(height: 4),
            Text(
              'Pausado em $pct%',
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.warning,
              ),
            ),
          ],
        );
      case DownloadUiStatus.interrupted:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(
              value: dlItem.progress.clamp(0.0, 1.0),
              backgroundColor: LoriTokens.bgDeep,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(LoriTokens.warning),
            ),
            const SizedBox(height: 4),
            Text(
              'Interrompido em $pct% (app encerrado)',
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.warning,
              ),
            ),
          ],
        );
      case DownloadUiStatus.failed:
        return Text(
          dlItem.errorMessagePt ?? 'Falha ao baixar modelo.',
          style: LoriTypography.messageTime.copyWith(
            color: LoriTokens.danger,
          ),
        );
    }
  }

  Widget _buildDownloadActionButton({
    required CatalogModel model,
    required ModelCompatibility compat,
    required ModelDownloadItemState? dlItem,
    required bool anotherDownloadRunning,
  }) {
    if (!compat.isCompatible) {
      return const NeonOutlinedButton(
        label: 'Baixar',
        icon: Icons.download_rounded,
        onPressed: null,
      );
    }

    if (dlItem != null) {
      switch (dlItem.status) {
        case DownloadUiStatus.downloading:
          return NeonOutlinedButton(
            label: 'Pausar',
            icon: Icons.pause_rounded,
            onPressed: () => _downloadController.pauseDownload(model.id),
          );
        case DownloadUiStatus.verifying:
          return const NeonOutlinedButton(
            label: 'Verificando…',
            icon: Icons.hourglass_top_rounded,
            onPressed: null,
          );
        case DownloadUiStatus.queued:
          return NeonOutlinedButton(
            label: 'Sair da fila',
            icon: Icons.remove_circle_outline_rounded,
            onPressed: () => _downloadController.removeFromQueue(model.id),
          );
        case DownloadUiStatus.paused:
        case DownloadUiStatus.interrupted:
          return NeonOutlinedButton(
            label: anotherDownloadRunning ? 'Enfileirar retomada' : 'Retomar',
            icon: Icons.play_arrow_rounded,
            onPressed: () => _resumeSingleModel(model),
          );
        case DownloadUiStatus.failed:
          return NeonOutlinedButton(
            label: anotherDownloadRunning ? 'Adicionar à fila' : 'Tentar novamente',
            icon: Icons.refresh_rounded,
            onPressed: () => _enqueueModelDownload(model),
          );
      }
    }

    return NeonOutlinedButton(
      label: anotherDownloadRunning ? 'Adicionar à fila' : 'Baixar',
      icon: anotherDownloadRunning
          ? Icons.playlist_add_rounded
          : Icons.download_rounded,
      onPressed: () => _enqueueModelDownload(model),
    );
  }

  Widget _buildBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 1.0) {
      return '${gb.toStringAsFixed(2).replaceAll('.', ',')} GB';
    }
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }
}
