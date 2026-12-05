import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import 'lori_card.dart';
import 'shared_components.dart';

enum ModelSummaryState {
  installed,
  noneInstalled,
  downloading,
  paused,
  interrupted,
  loading,
}

class ModelSummaryCard extends StatefulWidget {
  final String modelName;
  final ModelSummaryState state;
  final double downloadProgress;
  final String? statusSubtitleOverride;
  final String? actionLabelOverride;
  final String sizeLabel;
  final int minRamMb;
  final int contextLength;
  final String license;
  final double? measuredTokensPerSec;
  final String? computeBackendLabel;
  final VoidCallback onActionTap;

  const ModelSummaryCard({
    super.key,
    required this.modelName,
    this.state = ModelSummaryState.installed,
    this.downloadProgress = 0.0,
    this.statusSubtitleOverride,
    this.actionLabelOverride,
    this.sizeLabel = '1,05 GB',
    this.minRamMb = 3000,
    this.contextLength = 4096,
    this.license = 'Apache-2.0',
    this.measuredTokensPerSec,
    this.computeBackendLabel,
    required this.onActionTap,
  });

  @override
  State<ModelSummaryCard> createState() => _ModelSummaryCardState();
}

class _ModelSummaryCardState extends State<ModelSummaryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final actionLabel = widget.actionLabelOverride ??
        switch (widget.state) {
          ModelSummaryState.noneInstalled => 'Baixar',
          ModelSummaryState.interrupted || ModelSummaryState.paused => 'Retomar',
          ModelSummaryState.downloading => 'Ver fila',
          _ => 'Trocar',
        };
    final showProgressBar = widget.state == ModelSummaryState.downloading ||
        widget.state == ModelSummaryState.paused ||
        widget.state == ModelSummaryState.interrupted;

    return LoriCard(
      padding: EdgeInsets.zero,
      borderRadius: LoriTokens.radiusCard,
      borderColor: LoriTokens.borderAccent,
      borderWidth: 1.2,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Row(
              children: [
                const Icon(
                  Icons.memory_rounded,
                  color: LoriTokens.accent,
                  size: 36,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.state == ModelSummaryState.noneInstalled
                            ? 'Nenhum modelo instalado'
                            : widget.modelName,
                        style: LoriTypography.modelName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      _buildStatusRow(),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                NeonOutlinedButton(
                  label: actionLabel,
                  onPressed: widget.onActionTap,
                ),
              ],
            ),
          ),
          if (showProgressBar)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: widget.downloadProgress.clamp(0.0, 1.0),
                  backgroundColor: LoriTokens.bgDeep,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    widget.state == ModelSummaryState.interrupted ||
                            widget.state == ModelSummaryState.paused
                        ? LoriTokens.warning
                        : LoriTokens.accent,
                  ),
                  minHeight: 5,
                ),
              ),
            ),
          const Divider(
            height: 1,
            thickness: 1,
            color: LoriTokens.borderSubtle,
          ),
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(LoriTokens.radiusCard),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Ver mais detalhes',
                        style: LoriTypography.ctaSubtitle.copyWith(
                          fontSize: 12.5,
                          color: LoriTokens.accentSoft,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: LoriTokens.accentSoft,
                      ),
                    ],
                  ),
                  if (_expanded) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        _DetailChip('Tamanho', widget.sizeLabel),
                        _DetailChip('RAM mín.', '${widget.minRamMb} MB'),
                        _DetailChip('Contexto', '${widget.contextLength} tok'),
                        _DetailChip('Licença', widget.license),
                        if (widget.computeBackendLabel != null &&
                            widget.computeBackendLabel!.isNotEmpty)
                          _DetailChip('Motor', widget.computeBackendLabel!),
                        if (widget.measuredTokensPerSec != null)
                          _DetailChip(
                            'Velocidade',
                            '${widget.measuredTokensPerSec!.toStringAsFixed(1)} tok/s',
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusRow() {
    switch (widget.state) {
      case ModelSummaryState.installed:
        final backendText = widget.computeBackendLabel;
        return Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  color: LoriTokens.success,
                  size: 15,
                ),
                SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'Instalado',
                    style: LoriTypography.installedLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (backendText != null && backendText.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: LoriTokens.surfaceInputInner,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: LoriTokens.borderSubtle),
                ),
                child: Text(
                  backendText,
                  style: LoriTypography.messageTime.copyWith(
                    fontSize: 11,
                    color: LoriTokens.accentSoft,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        );
      case ModelSummaryState.downloading:
        final pct = (widget.downloadProgress * 100).toStringAsFixed(0);
        return Text(
          widget.statusSubtitleOverride ?? 'Baixando ($pct%)…',
          style: LoriTypography.ctaSubtitle.copyWith(color: LoriTokens.accent),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      case ModelSummaryState.paused:
        final pct = (widget.downloadProgress * 100).toStringAsFixed(0);
        return Text(
          widget.statusSubtitleOverride ?? 'Pausado em $pct%',
          style: LoriTypography.ctaSubtitle.copyWith(color: LoriTokens.warning),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      case ModelSummaryState.interrupted:
        final pct = (widget.downloadProgress * 100).toStringAsFixed(0);
        return Text(
          widget.statusSubtitleOverride ?? 'Interrompido em $pct%',
          style: LoriTypography.ctaSubtitle.copyWith(color: LoriTokens.warning),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      case ModelSummaryState.loading:
        return Text(
          'Carregando…',
          style: LoriTypography.ctaSubtitle.copyWith(color: LoriTokens.warning),
        );
      case ModelSummaryState.noneInstalled:
        return Text(
          'Baixe um modelo para conversar offline',
          style: LoriTypography.ctaSubtitle.copyWith(color: LoriTokens.textHint),
        );
    }
  }
}

class _DetailChip extends StatelessWidget {
  final String label;
  final String value;

  const _DetailChip(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: LoriTypography.messageTime.copyWith(fontSize: 12),
        children: [
          TextSpan(text: '$label: '),
          TextSpan(
            text: value,
            style: const TextStyle(
              color: LoriTokens.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
