/// Formats a byte count into human-readable MB or GB in Brazilian Portuguese.
String formatModelBytes(int sizeBytes) {
  if (sizeBytes <= 0) return 'Desconhecido';
  final gb = sizeBytes / (1024 * 1024 * 1024);
  if (gb >= 1.0) {
    return '${gb.toStringAsFixed(2).replaceAll('.', ',')} GB';
  }
  final mb = sizeBytes / (1024 * 1024);
  return '${mb.toStringAsFixed(0)} MB';
}

/// A specific GGUF quantization variant (between 8-bit and 2-bit) for a base [CatalogModel].
class ModelQuantization {
  final String id;
  final String label;
  final int bits;
  final String file;
  final int sizeBytes;
  final String? sha256;
  final int minRamMb;
  final bool isDefault;

  const ModelQuantization({
    required this.id,
    required this.label,
    required this.bits,
    required this.file,
    required this.sizeBytes,
    this.sha256,
    required this.minRamMb,
    this.isDefault = false,
  });

  factory ModelQuantization.fromJson(Map<String, dynamic> json) {
    final label = (json['label'] as String? ?? 'Q4_K_M').trim();
    return ModelQuantization(
      id: json['id'] as String,
      label: label,
      bits: (json['bits'] as num?)?.toInt() ?? CatalogModel.inferBitsFromQuant(label),
      file: json['file'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      sha256: json['sha256'] as String?,
      minRamMb: (json['min_ram_mb'] as num).toInt(),
      isDefault: json['is_default'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'bits': bits,
        'file': file,
        'size_bytes': sizeBytes,
        'sha256': ?sha256,
        'min_ram_mb': minRamMb,
        'is_default': isDefault,
      };

  String get formattedSize => formatModelBytes(sizeBytes);

  String get precisionBadgePt => '$bits bits';
}

class CatalogModel {
  final String id;
  final String displayName;
  final String repo;
  final String file;
  final int sizeBytes;
  final String? sha256;
  final int minRamMb;
  final int contextLength;
  final String license;
  final bool gated;
  final String chatTemplate;
  final String thinking;
  final String descriptionPt;
  final List<String> tags;
  final String family;
  final int familyOrder;
  final String variantLabel;
  final double paramsBillions;
  final String quantization;
  final int bits;
  final List<ModelQuantization> quantizations;

  const CatalogModel({
    required this.id,
    required this.displayName,
    required this.repo,
    required this.file,
    required this.sizeBytes,
    this.sha256,
    required this.minRamMb,
    required this.contextLength,
    required this.license,
    required this.gated,
    required this.chatTemplate,
    required this.thinking,
    required this.descriptionPt,
    required this.tags,
    String? family,
    int? familyOrder,
    String? variantLabel,
    double? paramsBillions,
    String? quantization,
    int? bits,
    List<ModelQuantization>? quantizations,
  })  : family = family ?? 'Outros',
        familyOrder = familyOrder ?? 99,
        variantLabel = variantLabel ?? '',
        paramsBillions = paramsBillions ?? 0.0,
        quantization = quantization ?? 'Q4_K_M',
        bits = bits ?? 4,
        quantizations = quantizations ?? const [];

  factory CatalogModel.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final displayName = json['display_name'] as String;
    final file = json['file'] as String;
    final sizeBytes = (json['size_bytes'] as num).toInt();
    final sha256 = json['sha256'] as String?;
    final minRamMb = (json['min_ram_mb'] as num).toInt();

    final family = (json['family'] as String?)?.trim().isNotEmpty == true
        ? (json['family'] as String).trim()
        : inferFamily(displayName);
    final familyOrder =
        (json['family_order'] as num?)?.toInt() ?? inferFamilyOrder(family);
    final paramsBillions = (json['params_billions'] as num?)?.toDouble() ??
        inferParamsBillions(displayName);
    final variantLabel =
        (json['variant_label'] as String?)?.trim().isNotEmpty == true
            ? (json['variant_label'] as String).trim()
            : inferVariantLabel(displayName, paramsBillions);
    final quantization =
        (json['quantization'] as String?)?.trim().isNotEmpty == true
            ? (json['quantization'] as String).trim()
            : inferQuantizationLabel(file);
    final bits =
        (json['bits'] as num?)?.toInt() ?? inferBitsFromQuant(quantization);

    final rawQuants = json['quantizations'] as List<dynamic>?;
    final parsedQuants = (rawQuants != null && rawQuants.isNotEmpty)
        ? rawQuants
            .map((e) => ModelQuantization.fromJson(e as Map<String, dynamic>))
            .toList()
        : [
            ModelQuantization(
              id: id,
              label: quantization,
              bits: bits,
              file: file,
              sizeBytes: sizeBytes,
              sha256: sha256,
              minRamMb: minRamMb,
              isDefault: true,
            ),
          ];

    return CatalogModel(
      id: id,
      displayName: displayName,
      repo: json['repo'] as String,
      file: file,
      sizeBytes: sizeBytes,
      sha256: sha256,
      minRamMb: minRamMb,
      contextLength: (json['context_length'] as num).toInt(),
      license: json['license'] as String,
      gated: json['gated'] as bool? ?? false,
      chatTemplate: json['chat_template'] as String? ?? 'auto',
      thinking: json['thinking'] as String? ?? 'none',
      descriptionPt: json['description_pt'] as String,
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      family: family,
      familyOrder: familyOrder,
      variantLabel: variantLabel,
      paramsBillions: paramsBillions,
      quantization: quantization,
      bits: bits,
      quantizations: parsedQuants,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'display_name': displayName,
        'repo': repo,
        'file': file,
        'size_bytes': sizeBytes,
        'sha256': ?sha256,
        'min_ram_mb': minRamMb,
        'context_length': contextLength,
        'license': license,
        'gated': gated,
        'chat_template': chatTemplate,
        'thinking': thinking,
        'description_pt': descriptionPt,
        'tags': tags,
        'family': family,
        'family_order': familyOrder,
        'variant_label': variantLabel,
        'params_billions': paramsBillions,
        'quantization': quantization,
        'bits': bits,
        if (quantizations.isNotEmpty)
          'quantizations': quantizations.map((q) => q.toJson()).toList(),
      };

  /// Display title without the trailing quantization suffix (e.g. "Qwen3.5 0.8B").
  String get baseTitle {
    final escaped = RegExp.escape(quantization);
    final stripped =
        displayName.replaceFirst(RegExp('\\s+$escaped\$', caseSensitive: false), '').trim();
    return stripped.isNotEmpty ? stripped : displayName;
  }

  /// Returns a downloadable [CatalogModel] configured for the given [q].
  CatalogModel withQuantization(ModelQuantization q) {
    if (q.id == id && q.file == file) return this;
    return CatalogModel(
      id: q.id,
      displayName: '$baseTitle ${q.label}',
      repo: repo,
      file: q.file,
      sizeBytes: q.sizeBytes,
      sha256: q.sha256,
      minRamMb: q.minRamMb,
      contextLength: contextLength,
      license: license,
      gated: gated,
      chatTemplate: chatTemplate,
      thinking: thinking,
      descriptionPt: descriptionPt,
      tags: tags,
      family: family,
      familyOrder: familyOrder,
      variantLabel: variantLabel,
      paramsBillions: paramsBillions,
      quantization: q.label,
      bits: q.bits,
      quantizations: quantizations,
    );
  }

  String get formattedSize => formatModelBytes(sizeBytes);

  static String inferFamily(String displayName) {
    final lower = displayName.toLowerCase();
    if (lower.contains('qwen3.5') || lower.contains('qwen 3.5')) {
      return 'Qwen 3.5';
    }
    if (lower.contains('qwen3') || lower.contains('qwen 3')) {
      return 'Qwen 3';
    }
    if (lower.contains('qwen2.5') || lower.contains('qwen 2.5')) {
      return 'Qwen 2.5';
    }
    if (lower.contains('gemma 4') || lower.contains('gemma-4')) {
      return 'Gemma 4';
    }
    if (lower.contains('gemma 3') || lower.contains('gemma-3')) {
      return 'Gemma 3';
    }
    if (lower.contains('llama 3.2') || lower.contains('llama-3.2')) {
      return 'Llama 3.2';
    }
    if (lower.contains('smollm3') || lower.contains('smollm 3')) {
      return 'SmolLM3';
    }
    if (lower.contains('granite 4.1') || lower.contains('granite-4.1')) {
      return 'Granite 4.1';
    }
    if (lower.contains('ministral 3') || lower.contains('ministral-3')) {
      return 'Ministral 3';
    }
    if (lower.contains('s5-nano') || lower.contains('s5 nano')) {
      return 'S5';
    }
    return displayName.split(' ').first;
  }

  static int inferFamilyOrder(String family) {
    return switch (family) {
      'Qwen 3.5' => 1,
      'Qwen 3' => 2,
      'Qwen 2.5' => 3,
      'Gemma 4' => 4,
      'Gemma 3' => 5,
      'Llama 3.2' => 6,
      'SmolLM3' => 7,
      'Granite 4.1' => 8,
      'Ministral 3' => 9,
      'S5' => 10,
      _ => 50,
    };
  }

  static double inferParamsBillions(String displayName) {
    final effMatch =
        RegExp(r'\bE(\d+(?:\.\d+)?)\s*[bB]\b', caseSensitive: false)
            .firstMatch(displayName);
    if (effMatch != null) {
      return double.tryParse(effMatch.group(1)!) ?? 0.0;
    }
    final bMatch = RegExp(r'(\d+(?:\.\d+)?)\s*[bB]\b').firstMatch(displayName);
    if (bMatch != null) {
      return double.tryParse(bMatch.group(1)!) ?? 0.0;
    }
    final mMatch = RegExp(r'(\d+(?:\.\d+)?)\s*[mM]\b').firstMatch(displayName);
    if (mMatch != null) {
      final millions = double.tryParse(mMatch.group(1)!);
      if (millions != null) return millions / 1000.0;
    }
    if (displayName.toLowerCase().contains('s5-nano')) {
      return 4.0;
    }
    return 0.0;
  }

  static String inferVariantLabel(String displayName, double params) {
    final lower = displayName.toLowerCase();
    if (lower.contains('ministral')) {
      if (lower.contains('reasoning')) return '3B Reasoning';
      if (lower.contains('instruct')) return '3B Instruct';
    }
    if (lower.contains('s5-nano') || lower.contains('s5 nano')) {
      return 'Nano';
    }
    final effMatch =
        RegExp(r'\bE(\d+(?:\.\d+)?)\s*[bB]\b', caseSensitive: false)
            .firstMatch(displayName);
    if (effMatch != null) {
      return 'E${effMatch.group(1)!}B';
    }
    final bMatch = RegExp(r'(\d+(?:\.\d+)?)\s*[bB]\b').firstMatch(displayName);
    if (bMatch != null) {
      return '${bMatch.group(1)!}B';
    }
    final mMatch = RegExp(r'(\d+(?:\.\d+)?)\s*[mM]\b').firstMatch(displayName);
    if (mMatch != null) {
      return '${mMatch.group(1)!}M';
    }
    if (params > 0) {
      return params == params.roundToDouble()
          ? '${params.toInt()}B'
          : '${params}B';
    }
    return '';
  }

  static String inferQuantizationLabel(String fileName) {
    final stem = fileName.replaceFirst(RegExp(r'\.gguf$', caseSensitive: false), '');
    final m = RegExp(
      r'(?:^|-)((?:UD-)?(?:IQ\d+_[A-Z0-9_]+|Q\d+_[A-Z0-9_]+))$',
      caseSensitive: false,
    ).firstMatch(stem);
    if (m != null) {
      return m.group(1)!.toUpperCase();
    }
    return 'Q4_K_M';
  }

  static int inferBitsFromQuant(String label) {
    final m = RegExp(r'Q(\d+)', caseSensitive: false).firstMatch(label);
    if (m != null) {
      return int.tryParse(m.group(1)!) ?? 4;
    }
    return 4;
  }
}

class ModelCatalog {
  final int schemaVersion;
  final String updatedAt;
  final List<CatalogModel> models;

  const ModelCatalog({
    required this.schemaVersion,
    required this.updatedAt,
    required this.models,
  });

  factory ModelCatalog.fromJson(Map<String, dynamic> json) {
    return ModelCatalog(
      schemaVersion: (json['schema_version'] as num).toInt(),
      updatedAt: json['updated_at'] as String,
      models: (json['models'] as List<dynamic>)
          .map((e) => CatalogModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Expands all base models across all their configured quantizations (2-8 bits),
  /// deduplicated by variant ID.
  List<CatalogModel> get allDownloadableVariants {
    final seen = <String>{};
    final result = <CatalogModel>[];
    for (final model in models) {
      if (model.quantizations.isEmpty) {
        if (seen.add(model.id)) result.add(model);
        continue;
      }
      bool includedBase = false;
      for (final q in model.quantizations) {
        final variant = model.withQuantization(q);
        if (variant.id == model.id) includedBase = true;
        if (seen.add(variant.id)) {
          result.add(variant);
        }
      }
      if (!includedBase && seen.add(model.id)) {
        result.add(model);
      }
    }
    return result;
  }

  /// Resolves either a default base model or an advanced quantization variant by [id].
  CatalogModel? findById(String id) {
    for (final m in models) {
      if (m.id == id) return m;
    }
    for (final m in models) {
      for (final q in m.quantizations) {
        if (q.id == id) return m.withQuantization(q);
      }
    }
    return null;
  }
}

enum InstalledModelStatus {
  queued,
  downloading,
  paused,
  ready,
  failed,
}

class InstalledModelRecord {
  final String id;
  final String path;
  final int sizeBytes;
  final InstalledModelStatus status;
  final int downloadedBytes;
  final DateTime downloadedAt;

  const InstalledModelRecord({
    required this.id,
    required this.path,
    required this.sizeBytes,
    required this.status,
    required this.downloadedBytes,
    required this.downloadedAt,
  });

  double get progress =>
      sizeBytes > 0 ? (downloadedBytes / sizeBytes).clamp(0.0, 1.0) : 0.0;
}
