import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/catalog/device_capability_service.dart';
import '../../../domain/model_catalog_organizer.dart';
import '../../../domain/model_download_controller.dart';
import '../../../domain/models/catalog_model.dart';
import '../../shared_widgets/lori_card.dart';
import '../../shared_widgets/shared_components.dart';

/// Card representing a model variant (e.g. "Qwen3.5 0.8B") in [ModelsScreen].
///
/// In standard mode, exposes the curated default quantization (`Q4_K_M`) plus
/// quick access to any alternate quantizations already installed on disk.
/// In Advanced Mode, displays an organized expandable drawer of all 2–8 bit
/// quantizations with precision filter chips and per-quant download controls.
class ModelVariantCard extends StatefulWidget {
  final CatalogModel model;
  final DeviceSpecs? specs;
  final DeviceCapabilityService capabilityService;
  final Map<String, InstalledModelRecord> installedById;
  final Set<String> existingModelIds;
  final String activeModelId;
  final ModelDownloadQueueState downloadState;
  final bool advancedMode;
  final bool isBestForDevice;
  final String searchQuery;
  final Future<void> Function(CatalogModel target) onEnqueue;
  final Future<void> Function(String modelId) onPause;
  final Future<void> Function(CatalogModel target) onResume;
  final Future<void> Function(String modelId) onRemoveFromQueue;
  final Future<void> Function(CatalogModel target) onActivate;
  final Future<void> Function(CatalogModel target) onDelete;
  final String Function(int bytes) formatBytes;

  const ModelVariantCard({
    super.key,
    required this.model,
    required this.specs,
    required this.capabilityService,
    required this.installedById,
    required this.existingModelIds,
    required this.activeModelId,
    required this.downloadState,
    required this.advancedMode,
    this.isBestForDevice = false,
    this.searchQuery = '',
    required this.onEnqueue,
    required this.onPause,
    required this.onResume,
    required this.onRemoveFromQueue,
    required this.onActivate,
    required this.onDelete,
    required this.formatBytes,
  });

  @override
  State<ModelVariantCard> createState() => _ModelVariantCardState();
}

class _ModelVariantCardState extends State<ModelVariantCard> {
  bool _quantsExpanded = false;
  int? _selectedBits;

  @override
  void initState() {
    super.initState();
    _quantsExpanded = _shouldAutoExpand();
  }

  @override
  void didUpdateWidget(covariant ModelVariantCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.advancedMode && widget.advancedMode) {
      _quantsExpanded = _shouldAutoExpand();
    } else if (oldWidget.searchQuery != widget.searchQuery &&
        widget.advancedMode &&
        ModelCatalogOrganizer.searchMatchesQuantization(
          widget.model,
          widget.searchQuery,
        )) {
      _quantsExpanded = true;
    }
  }

  bool _shouldAutoExpand() {
    if (!widget.advancedMode) return false;
    if (widget.isBestForDevice) return true;
    if (ModelCatalogOrganizer.searchMatchesQuantization(
      widget.model,
      widget.searchQuery,
    )) {
      return true;
    }
    for (final q in widget.model.quantizations) {
      if (q.id == widget.model.id) continue;
      if (widget.downloadState.itemFor(q.id) != null ||
          widget.existingModelIds.contains(q.id)) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final compat = widget.specs != null
        ? widget.capabilityService.evaluate(model, widget.specs!)
        : const ModelCompatibility(isCompatible: true, isRecommended: false);
    final installed = widget.installedById[model.id];
    final isReady = installed?.status == InstalledModelStatus.ready &&
        widget.existingModelIds.contains(model.id);
    final isActive = isReady && model.id == widget.activeModelId;
    final dlItem = widget.downloadState.itemFor(model.id);
    final isEmulatorFriendly = model.id == 'qwen3-0.6b-q4km';
    final anotherDownloadRunning = widget.downloadState.activeModelId != null &&
        widget.downloadState.activeModelId != model.id;

    final alternateInstalledQuants = [
      for (final q in model.quantizations)
        if (q.id != model.id && widget.existingModelIds.contains(q.id)) q,
    ];
    final anyQuantActive =
        isActive || alternateInstalledQuants.any((q) => q.id == widget.activeModelId);

    return LoriCard(
      enableGlow: widget.isBestForDevice || anyQuantActive,
      gradient: widget.isBestForDevice ? LoriTokens.heroCardGradient : null,
      borderColor: widget.isBestForDevice || anyQuantActive
          ? LoriTokens.accent
          : LoriTokens.borderAccent,
      borderWidth: widget.isBestForDevice ? 1.5 : 1.0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                widget.isBestForDevice
                    ? Icons.auto_awesome_rounded
                    : Icons.memory_rounded,
                color: LoriTokens.accent,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      model.baseTitle,
                      style: LoriTypography.modelName,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${model.quantization} (${model.bits} bits) • ${model.formattedSize} • RAM mín. ${model.minRamMb} MB • ${model.license}',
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
              if (widget.isBestForDevice)
                _buildBadge('Melhor para seu aparelho', LoriTokens.accent),
              if (model.variantLabel.isNotEmpty)
                _buildBadge(model.variantLabel, LoriTokens.accentSoft),
              if (!widget.isBestForDevice && compat.isRecommended)
                _buildBadge('Recomendado', LoriTokens.success),
              if (isEmulatorFriendly)
                _buildBadge('Rápido p/ emulador / 4 GB', LoriTokens.accent),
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

          // Alternate installed quantizations discovered in standard mode
          if (!widget.advancedMode && alternateInstalledQuants.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final q in alternateInstalledQuants) ...[
              _buildInstalledAlternateBanner(model.withQuantization(q), q),
              const SizedBox(height: 6),
            ],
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
                    onPressed: () => widget.onDelete(model),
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
                        compat.isCompatible ? () => widget.onActivate(model) : null,
                  )
                else if (!isActive)
                  _buildDownloadActionButton(
                    target: model,
                    compat: compat,
                    dlItem: dlItem,
                    anotherDownloadRunning: anotherDownloadRunning,
                  ),
              ],
            ),
          ),

          if (widget.advancedMode && model.quantizations.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Divider(
              height: 1,
              thickness: 1,
              color: LoriTokens.borderSubtle,
            ),
            _buildAdvancedQuantizationsSection(model),
          ],
        ],
      ),
    );
  }

  Widget _buildInstalledAlternateBanner(
    CatalogModel variant,
    ModelQuantization q,
  ) {
    final isVarActive = variant.id == widget.activeModelId;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: LoriTokens.bgDeep.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isVarActive ? LoriTokens.success : LoriTokens.borderSubtle,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isVarActive
                ? Icons.check_circle_rounded
                : Icons.storage_rounded,
            size: 16,
            color: isVarActive ? LoriTokens.success : LoriTokens.accentSoft,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Instalado: ${q.label} (${q.bits} bits • ${q.formattedSize})',
              style: LoriTypography.messageTime.copyWith(
                color: isVarActive ? LoriTokens.success : LoriTokens.textPrimary,
                fontSize: 12,
              ),
            ),
          ),
          if (!isVarActive)
            TextButton(
              onPressed: () => widget.onActivate(variant),
              child: const Text('Usar'),
            ),
          IconButton(
            tooltip: 'Excluir ${q.label}',
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: LoriTokens.danger,
            ),
            onPressed: () => widget.onDelete(variant),
          ),
        ],
      ),
    );
  }

  Widget _buildAdvancedQuantizationsSection(CatalogModel baseModel) {
    final availableBits = baseModel.quantizations
        .map((q) => q.bits)
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));

    final filteredQuants = ModelCatalogOrganizer.filterQuantizations(
      baseModel,
      searchQuery: widget.searchQuery,
      bitsFilter: _selectedBits,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: Key('expand_quants_${baseModel.id}'),
          onTap: () => setState(() => _quantsExpanded = !_quantsExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.tune_rounded,
                  size: 16,
                  color: LoriTokens.accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Quantizações (8 a 2 bits) • ${baseModel.quantizations.length} opções',
                    style: LoriTypography.ctaSubtitle.copyWith(
                      color: LoriTokens.accentSoft,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
                Icon(
                  _quantsExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: LoriTokens.accent,
                ),
              ],
            ),
          ),
        ),
        if (_quantsExpanded) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildBitFilterChip(label: 'Todos', bits: null),
                for (final b in availableBits) ...[
                  const SizedBox(width: 6),
                  _buildBitFilterChip(label: '$b bits', bits: b),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final q in filteredQuants) ...[
            _buildQuantizationRow(baseModel, q),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Widget _buildBitFilterChip({required String label, required int? bits}) {
    final selected = _selectedBits == bits;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: LoriTokens.accent.withValues(alpha: 0.22),
      backgroundColor: LoriTokens.surfaceInputInner,
      side: BorderSide(
        color: selected ? LoriTokens.accent : LoriTokens.borderSubtle,
      ),
      labelStyle: TextStyle(
        fontSize: 11.5,
        color: selected ? LoriTokens.accent : LoriTokens.textPrimary,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
      onSelected: (_) => setState(() => _selectedBits = bits),
    );
  }

  Widget _buildQuantizationRow(CatalogModel baseModel, ModelQuantization q) {
    final variant = baseModel.withQuantization(q);
    final compat = widget.specs != null
        ? widget.capabilityService.evaluate(variant, widget.specs!)
        : const ModelCompatibility(isCompatible: true, isRecommended: false);
    final installed = widget.installedById[variant.id];
    final isReady = installed?.status == InstalledModelStatus.ready &&
        widget.existingModelIds.contains(variant.id);
    final isActive = isReady && variant.id == widget.activeModelId;
    final dlItem = widget.downloadState.itemFor(variant.id);
    final anotherRunning = widget.downloadState.activeModelId != null &&
        widget.downloadState.activeModelId != variant.id;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: LoriTokens.surfaceInputInner,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isActive
              ? LoriTokens.success
              : (q.isDefault
                  ? LoriTokens.borderAccent
                  : LoriTokens.borderSubtle),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          q.label,
                          style: LoriTypography.tileLabel.copyWith(
                            fontWeight: FontWeight.w600,
                            color: LoriTokens.textPrimary,
                          ),
                        ),
                        _buildBadge('${q.bits}b', LoriTokens.accentSoft),
                        if (q.isDefault)
                          _buildBadge('Padrão', LoriTokens.accent),
                        if (isActive)
                          _buildBadge('Ativo', LoriTokens.success),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${q.formattedSize} • RAM mín. ${q.minRamMb} MB',
                      style: LoriTypography.messageTime.copyWith(fontSize: 11.5),
                    ),
                    if (q.bits == 2)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'Precisão 2 bits reduzida (ideal só se faltar RAM/espaço).',
                          style: LoriTypography.messageTime.copyWith(
                            color: LoriTokens.warning,
                            fontSize: 11,
                          ),
                        ),
                      )
                    else if (!compat.isCompatible &&
                        compat.warningOrReasonPt != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          compat.warningOrReasonPt!,
                          style: LoriTypography.messageTime.copyWith(
                            color: LoriTokens.danger,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _buildCompactQuantAction(
                variant: variant,
                compat: compat,
                installed: installed,
                isReady: isReady,
                isActive: isActive,
                dlItem: dlItem,
                anotherRunning: anotherRunning,
              ),
            ],
          ),
          if (!isReady && dlItem != null) ...[
            const SizedBox(height: 8),
            _buildDownloadProgressSection(dlItem),
          ],
        ],
      ),
    );
  }

  Widget _buildCompactQuantAction({
    required CatalogModel variant,
    required ModelCompatibility compat,
    required InstalledModelRecord? installed,
    required bool isReady,
    required bool isActive,
    required ModelDownloadItemState? dlItem,
    required bool anotherRunning,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (installed != null ||
            (dlItem != null && dlItem.status != DownloadUiStatus.queued))
          IconButton(
            tooltip: isReady ? 'Excluir' : 'Cancelar',
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: LoriTokens.danger,
            ),
            onPressed: () => widget.onDelete(variant),
          ),
        if (isActive)
          const Text('Em uso', style: LoriTypography.installedLabel)
        else if (isReady)
          NeonOutlinedButton(
            label: 'Usar',
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            onPressed:
                compat.isCompatible ? () => widget.onActivate(variant) : null,
          )
        else
          _buildDownloadActionButton(
            target: variant,
            compat: compat,
            dlItem: dlItem,
            anotherDownloadRunning: anotherRunning,
            compact: true,
          ),
      ],
    );
  }

  Widget _buildDownloadProgressSection(ModelDownloadItemState dlItem) {
    final pct = (dlItem.progress * 100).toStringAsFixed(0);
    switch (dlItem.status) {
      case DownloadUiStatus.downloading:
        final bytesLabel = dlItem.totalBytes > 0
            ? ' • ${widget.formatBytes(dlItem.downloadedBytes)} / ${widget.formatBytes(dlItem.totalBytes)}'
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
    required CatalogModel target,
    required ModelCompatibility compat,
    required ModelDownloadItemState? dlItem,
    required bool anotherDownloadRunning,
    bool compact = false,
  }) {
    final padding = compact
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 14, vertical: 9);

    if (!compat.isCompatible) {
      return NeonOutlinedButton(
        label: 'Baixar',
        icon: Icons.download_rounded,
        padding: padding,
        onPressed: null,
      );
    }

    if (dlItem != null) {
      switch (dlItem.status) {
        case DownloadUiStatus.downloading:
          return NeonOutlinedButton(
            label: 'Pausar',
            icon: Icons.pause_rounded,
            padding: padding,
            onPressed: () => widget.onPause(target.id),
          );
        case DownloadUiStatus.verifying:
          return NeonOutlinedButton(
            label: 'Verificando…',
            icon: Icons.hourglass_top_rounded,
            padding: padding,
            onPressed: null,
          );
        case DownloadUiStatus.queued:
          return NeonOutlinedButton(
            label: compact ? 'Sair' : 'Sair da fila',
            icon: Icons.remove_circle_outline_rounded,
            padding: padding,
            onPressed: () => widget.onRemoveFromQueue(target.id),
          );
        case DownloadUiStatus.paused:
        case DownloadUiStatus.interrupted:
          return NeonOutlinedButton(
            label: anotherDownloadRunning
                ? (compact ? 'Fila' : 'Enfileirar retomada')
                : 'Retomar',
            icon: Icons.play_arrow_rounded,
            padding: padding,
            onPressed: () => widget.onResume(target),
          );
        case DownloadUiStatus.failed:
          return NeonOutlinedButton(
            label: anotherDownloadRunning
                ? (compact ? 'Fila' : 'Adicionar à fila')
                : (compact ? 'Tentar' : 'Tentar novamente'),
            icon: Icons.refresh_rounded,
            padding: padding,
            onPressed: () => widget.onEnqueue(target),
          );
      }
    }

    return NeonOutlinedButton(
      label: anotherDownloadRunning
          ? (compact ? 'Fila' : 'Adicionar à fila')
          : 'Baixar',
      icon: anotherDownloadRunning
          ? Icons.playlist_add_rounded
          : Icons.download_rounded,
      padding: padding,
      onPressed: () => widget.onEnqueue(target),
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
