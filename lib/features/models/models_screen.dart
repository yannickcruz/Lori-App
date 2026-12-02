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
  final Map<String, double> _downloadProgress = {};

  @override
  void initState() {
    super.initState();
    _loadData();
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

  Future<void> _downloadModel(CatalogModel model) async {
    if (!await _ensureStoragePermissionWithDialog()) return;

    setState(() => _downloadProgress[model.id] = 0.01);
    DateTime lastUiUpdate = DateTime.fromMillisecondsSinceEpoch(0);
    double lastPct = 0.0;
    try {
      await ref.read(modelManagerProvider).downloadModel(
        model,
        onProgress: (downloaded, total) {
          if (!mounted) return;
          final pct = total > 0 ? (downloaded / total).clamp(0.0, 1.0) : 0.5;
          final now = DateTime.now();
          if ((pct - lastPct).abs() >= 0.01 ||
              now.difference(lastUiUpdate).inMilliseconds >= 250 ||
              pct >= 1.0) {
            lastPct = pct;
            lastUiUpdate = now;
            setState(() {
              _downloadProgress[model.id] = pct;
            });
          }
        },
      );
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Modelo ${model.displayName} pronto para uso!')),
      );
    } on LoriException catch (e) {
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.messagePt)),
      );
    } finally {
      if (mounted) {
        setState(() => _downloadProgress.remove(model.id));
      }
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
    await ref
        .read(modelManagerProvider)
        .cancelAndDeleteModel(model.id, model.file);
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
          : ListView(
              padding: const EdgeInsets.all(LoriTokens.screenPaddingH),
              children: [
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
                  ),
                  const SizedBox(height: 12),
                ],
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
  }) {
    final installed = _installed[model.id];
    final isReady = installed?.status == InstalledModelStatus.ready &&
        _existingModelIds.contains(model.id);
    final isActive = isReady && model.id == _activeModelId;
    final progress = _downloadProgress[model.id];
    final isEmulatorFriendly = model.id == 'qwen3-0.6b-q4km';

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
          if (progress != null) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: progress,
              backgroundColor: LoriTokens.bgDeep,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(LoriTokens.accent),
            ),
            const SizedBox(height: 4),
            Text(
              'Baixando: ${(progress * 100).toStringAsFixed(0)}%',
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.accentSoft,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (installed != null)
                TextButton.icon(
                  onPressed: () => _deleteModel(model),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: LoriTokens.danger,
                    size: 18,
                  ),
                  label: const Text(
                    'Excluir',
                    style: TextStyle(color: LoriTokens.danger),
                  ),
                ),
              const SizedBox(width: 8),
              if (!isActive && isReady)
                NeonOutlinedButton(
                  label: 'Usar modelo',
                  onPressed:
                      compat.isCompatible ? () => _activateModel(model) : null,
                )
              else if (!isActive)
                NeonOutlinedButton(
                  label: progress != null ? 'Pausar' : 'Baixar',
                  icon: progress != null
                      ? Icons.pause_rounded
                      : Icons.download_rounded,
                  onPressed: !compat.isCompatible
                      ? null
                      : () {
                          if (progress != null) {
                            ref
                                .read(modelManagerProvider)
                                .pauseDownload(model.id);
                          } else {
                            _downloadModel(model);
                          }
                        },
                ),
            ],
          ),
        ],
      ),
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
}
