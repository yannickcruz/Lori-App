import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_typography.dart';
import '../../../domain/model_catalog_organizer.dart';

/// Top control bar on [ModelsScreen] containing real-time model search,
/// sort criterion/direction selector, and the Advanced Mode (2-8 bit) toggle.
class ModelsHeaderControls extends StatelessWidget {
  final TextEditingController searchController;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ModelSortOption sortOption;
  final ValueChanged<ModelSortOption> onSortChanged;
  final bool ascending;
  final VoidCallback onToggleDirection;
  final bool advancedMode;
  final ValueChanged<bool> onToggleAdvancedMode;

  const ModelsHeaderControls({
    super.key,
    required this.searchController,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.sortOption,
    required this.onSortChanged,
    required this.ascending,
    required this.onToggleDirection,
    required this.advancedMode,
    required this.onToggleAdvancedMode,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        LoriTokens.screenPaddingH,
        8,
        LoriTokens.screenPaddingH,
        10,
      ),
      decoration: const BoxDecoration(
        color: LoriTokens.bgDeep,
        border: Border(
          bottom: BorderSide(color: LoriTokens.borderSubtle),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Search bar
          TextField(
            key: const Key('models_search_field'),
            controller: searchController,
            onChanged: onSearchChanged,
            style: LoriTypography.messageBody.copyWith(fontSize: 14),
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              hintText: 'Pesquisar modelo (ex: Qwen 3.5, 0.8B, Llama)…',
              hintStyle: LoriTypography.inputHint.copyWith(fontSize: 13.5),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: LoriTokens.accent,
                size: 20,
              ),
              suffixIcon: searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Limpar pesquisa',
                      icon: const Icon(
                        Icons.close_rounded,
                        color: LoriTokens.textHint,
                        size: 18,
                      ),
                      onPressed: onClearSearch,
                    )
                  : null,
              filled: true,
              fillColor: LoriTokens.surfaceInputInner,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: LoriTokens.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: LoriTokens.accent,
                  width: 1.3,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // 2. Sort dropdown + direction toggle + Advanced Mode button
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<ModelSortOption>(
                    key: const Key('models_sort_button'),
                    initialValue: sortOption,
                    color: LoriTokens.surfaceElevated,
                    onSelected: onSortChanged,
                    itemBuilder: (context) => ModelSortOption.values
                        .map(
                          (opt) => PopupMenuItem<ModelSortOption>(
                            value: opt,
                            child: Row(
                              children: [
                                Icon(
                                  opt == sortOption
                                      ? Icons.check_rounded
                                      : Icons.sort_rounded,
                                  size: 16,
                                  color: opt == sortOption
                                      ? LoriTokens.accent
                                      : LoriTokens.textHint,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  opt.labelPt,
                                  style: LoriTypography.tileLabel.copyWith(
                                    color: opt == sortOption
                                        ? LoriTokens.accent
                                        : LoriTokens.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: LoriTokens.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: LoriTokens.borderAccent),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.sort_rounded,
                            size: 16,
                            color: LoriTokens.accent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Ordenar: ${sortOption.labelPt}',
                            style: LoriTypography.messageTime.copyWith(
                              color: LoriTokens.accentSoft,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.arrow_drop_down_rounded,
                            size: 18,
                            color: LoriTokens.accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    key: const Key('models_sort_direction_button'),
                    onTap: onToggleDirection,
                    borderRadius: BorderRadius.circular(10),
                    child: Tooltip(
                      message: ascending ? 'Ordem crescente' : 'Ordem decrescente',
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: LoriTokens.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: LoriTokens.borderSubtle),
                        ),
                        child: Icon(
                          ascending
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          size: 16,
                          color: LoriTokens.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              InkWell(
                key: const Key('models_advanced_mode_button'),
                onTap: () => onToggleAdvancedMode(!advancedMode),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: advancedMode
                        ? LoriTokens.accent.withValues(alpha: 0.16)
                        : LoriTokens.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: advancedMode
                          ? LoriTokens.accent
                          : LoriTokens.borderSubtle,
                      width: advancedMode ? 1.2 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: advancedMode
                            ? LoriTokens.accent
                            : LoriTokens.textHint,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Modo Avançado',
                        style: LoriTypography.messageTime.copyWith(
                          color: advancedMode
                              ? LoriTokens.accent
                              : LoriTokens.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (advancedMode) ...[
            const SizedBox(height: 6),
            Text(
              'Modo Avançado ativo — escolha qualquer quantização entre 8 e 2 bits dentro de cada modelo.',
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.accentSoft,
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
