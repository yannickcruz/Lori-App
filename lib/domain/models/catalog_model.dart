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
  });

  factory CatalogModel.fromJson(Map<String, dynamic> json) {
    return CatalogModel(
      id: json['id'] as String,
      displayName: json['display_name'] as String,
      repo: json['repo'] as String,
      file: json['file'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
      sha256: json['sha256'] as String?,
      minRamMb: (json['min_ram_mb'] as num).toInt(),
      contextLength: (json['context_length'] as num).toInt(),
      license: json['license'] as String,
      gated: json['gated'] as bool? ?? false,
      chatTemplate: json['chat_template'] as String? ?? 'auto',
      thinking: json['thinking'] as String? ?? 'none',
      descriptionPt: json['description_pt'] as String,
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'display_name': displayName,
        'repo': repo,
        'file': file,
        'size_bytes': sizeBytes,
        'sha256': sha256,
        'min_ram_mb': minRamMb,
        'context_length': contextLength,
        'license': license,
        'gated': gated,
        'chat_template': chatTemplate,
        'thinking': thinking,
        'description_pt': descriptionPt,
        'tags': tags,
      };

  String get formattedSize {
    if (sizeBytes <= 0) return 'Desconhecido';
    final gb = sizeBytes / (1024 * 1024 * 1024);
    if (gb >= 1.0) {
      return '${gb.toStringAsFixed(2).replaceAll('.', ',')} GB';
    }
    final mb = sizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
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
