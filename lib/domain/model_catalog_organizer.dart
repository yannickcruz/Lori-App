import '../actions/task_semantics.dart';
import 'models/catalog_model.dart';

/// Sorting criteria available in the Models screen header.
enum ModelSortOption {
  version('Versão'),
  alphabetical('Alfabética'),
  parameters('Parâmetros'),
  sizeMb('Tamanho (MB)');

  final String labelPt;
  const ModelSortOption(this.labelPt);
}

/// A version/family section (e.g. "Qwen 3.5" -> [0.8B, 2B]) rendered in [ModelsScreen].
class ModelFamilyGroup {
  final String familyName;
  final int familyOrder;
  final List<CatalogModel> models;

  const ModelFamilyGroup({
    required this.familyName,
    required this.familyOrder,
    required this.models,
  });
}

/// Pure catalog search, version grouping and sorting engine.
abstract final class ModelCatalogOrganizer {
  /// Filters [baseModels] by [searchQuery], groups by model family/version,
  /// and applies [sortOption] + [ascending].
  static List<ModelFamilyGroup> organize({
    required List<CatalogModel> baseModels,
    String searchQuery = '',
    ModelSortOption sortOption = ModelSortOption.version,
    bool ascending = true,
    bool advancedMode = false,
  }) {
    final normQuery = normalizePtBr(searchQuery);

    final filtered = normQuery.isEmpty
        ? List<CatalogModel>.from(baseModels)
        : baseModels
            .where(
              (m) => _matchesModel(
                m,
                normQuery,
                advancedMode: advancedMode,
              ),
            )
            .toList();

    final groupedMap = <String, List<CatalogModel>>{};
    for (final m in filtered) {
      groupedMap.putIfAbsent(m.family, () => []).add(m);
    }

    final groups = <ModelFamilyGroup>[];
    for (final entry in groupedMap.entries) {
      final variants = List<CatalogModel>.from(entry.value)
        ..sort((a, b) => _compareModels(a, b, sortOption, ascending));
      final order = variants.first.familyOrder;
      groups.add(
        ModelFamilyGroup(
          familyName: entry.key,
          familyOrder: order,
          models: List.unmodifiable(variants),
        ),
      );
    }

    groups.sort((a, b) => _compareGroups(a, b, sortOption, ascending));
    return groups;
  }

  /// Checks whether [model] has any quantization matching [searchQuery] directly
  /// (useful in Advanced Mode to auto-expand matching quantization drawers).
  static bool searchMatchesQuantization(CatalogModel model, String searchQuery) {
    final normQuery = normalizePtBr(searchQuery);
    if (normQuery.isEmpty) return false;
    return model.quantizations.any(
      (q) =>
          normalizePtBr(q.label).contains(normQuery) ||
          normalizePtBr('${q.bits} bits').contains(normQuery) ||
          normalizePtBr('${q.bits}b').contains(normQuery),
    );
  }

  /// Filters quantizations of a single [model] by optional [bitsFilter] and
  /// [searchQuery] (only narrowing by text when the query targets quantizations).
  static List<ModelQuantization> filterQuantizations(
    CatalogModel model, {
    String searchQuery = '',
    int? bitsFilter,
  }) {
    final normQuery = normalizePtBr(searchQuery);
    final queryTargetsQuant =
        normQuery.isNotEmpty && searchMatchesQuantization(model, searchQuery);

    return model.quantizations.where((q) {
      if (bitsFilter != null && q.bits != bitsFilter) return false;
      if (queryTargetsQuant) {
        final qNorm = normalizePtBr(q.label);
        final bitsNorm = normalizePtBr('${q.bits} bits ${q.bits}b');
        return qNorm.contains(normQuery) || bitsNorm.contains(normQuery);
      }
      return true;
    }).toList();
  }

  static bool _matchesModel(
    CatalogModel model,
    String normQuery, {
    required bool advancedMode,
  }) {
    final baseHaystack = normalizePtBr(
      '${model.displayName} ${model.family} ${model.variantLabel} '
      '${model.descriptionPt} ${model.tags.join(' ')} ${model.license} '
      '${model.quantization}',
    );
    if (baseHaystack.contains(normQuery)) return true;

    // Also tolerate queries without spaces like "qwen3.5" vs "qwen 3.5"
    final compactQuery = normQuery.replaceAll(' ', '');
    final compactHaystack = baseHaystack.replaceAll(' ', '');
    if (compactHaystack.contains(compactQuery)) return true;

    if (advancedMode) {
      return model.quantizations.any((q) {
        final qHaystack =
            normalizePtBr('${q.label} ${q.bits} bits ${q.bits}b ${q.file}');
        return qHaystack.contains(normQuery) ||
            qHaystack.replaceAll(' ', '').contains(compactQuery);
      });
    }
    return false;
  }

  static int _compareModels(
    CatalogModel a,
    CatalogModel b,
    ModelSortOption option,
    bool ascending,
  ) {
    final dir = ascending ? 1 : -1;
    final int cmp;
    switch (option) {
      case ModelSortOption.version:
        cmp = a.paramsBillions.compareTo(b.paramsBillions);
        if (cmp != 0) return cmp * dir;
        return a.sizeBytes.compareTo(b.sizeBytes) * dir;
      case ModelSortOption.alphabetical:
        cmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
        return cmp * dir;
      case ModelSortOption.parameters:
        cmp = a.paramsBillions.compareTo(b.paramsBillions);
        if (cmp != 0) return cmp * dir;
        return a.sizeBytes.compareTo(b.sizeBytes) * dir;
      case ModelSortOption.sizeMb:
        cmp = a.sizeBytes.compareTo(b.sizeBytes);
        if (cmp != 0) return cmp * dir;
        return a.paramsBillions.compareTo(b.paramsBillions) * dir;
    }
  }

  static int _compareGroups(
    ModelFamilyGroup a,
    ModelFamilyGroup b,
    ModelSortOption option,
    bool ascending,
  ) {
    final dir = ascending ? 1 : -1;
    switch (option) {
      case ModelSortOption.version:
        return a.familyOrder.compareTo(b.familyOrder) * dir;
      case ModelSortOption.alphabetical:
        return a.familyName
                .toLowerCase()
                .compareTo(b.familyName.toLowerCase()) *
            dir;
      case ModelSortOption.parameters:
        final repA = ascending
            ? a.models.map((m) => m.paramsBillions).reduce((x, y) => x < y ? x : y)
            : a.models.map((m) => m.paramsBillions).reduce((x, y) => x > y ? x : y);
        final repB = ascending
            ? b.models.map((m) => m.paramsBillions).reduce((x, y) => x < y ? x : y)
            : b.models.map((m) => m.paramsBillions).reduce((x, y) => x > y ? x : y);
        final cmp = repA.compareTo(repB);
        return cmp != 0 ? cmp * dir : a.familyOrder.compareTo(b.familyOrder);
      case ModelSortOption.sizeMb:
        final repA = ascending
            ? a.models.map((m) => m.sizeBytes).reduce((x, y) => x < y ? x : y)
            : a.models.map((m) => m.sizeBytes).reduce((x, y) => x > y ? x : y);
        final repB = ascending
            ? b.models.map((m) => m.sizeBytes).reduce((x, y) => x < y ? x : y)
            : b.models.map((m) => m.sizeBytes).reduce((x, y) => x > y ? x : y);
        final cmp = repA.compareTo(repB);
        return cmp != 0 ? cmp * dir : a.familyOrder.compareTo(b.familyOrder);
    }
  }
}
