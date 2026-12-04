import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';

/// Dev curation script for `assets/catalog.json`.
///
/// Usage:
///   dart run tool/build_catalog.dart --check
///   dart run tool/build_catalog.dart --update
Future<void> main(List<String> args) async {
  final isCheckOnly = args.contains('--check');
  final isUpdate = args.contains('--update');

  final file = File('assets/catalog.json');
  if (!await file.exists()) {
    stderr.writeln('ERROR: assets/catalog.json not found.');
    exit(1);
  }

  final raw = await file.readAsString();
  final Map<String, dynamic> data = jsonDecode(raw) as Map<String, dynamic>;

  final schemaVersion = data['schema_version'] as int?;
  if (schemaVersion == null || schemaVersion < 1) {
    stderr.writeln('ERROR: Invalid schema_version in catalog.json.');
    exit(1);
  }

  final models = data['models'] as List<dynamic>? ?? const [];
  if (models.length < 3) {
    stderr.writeln('ERROR: Catalog must contain at least 3 models.');
    exit(1);
  }

  final seenIds = <String>{};
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      followRedirects: true,
      headers: const {'User-Agent': 'Lori-Catalog-Builder/1.0'},
    ),
  );

  for (final item in models) {
    final map = item as Map<String, dynamic>;
    final id = map['id'] as String? ?? '';
    final displayName = map['display_name'] as String? ?? '';
    final repo = map['repo'] as String? ?? '';
    final defaultFile = map['file'] as String? ?? '';
    final minRam = (map['min_ram_mb'] as num? ?? 0).toInt();
    final sizeBytes = (map['size_bytes'] as num? ?? 0).toInt();

    if (id.isEmpty || !seenIds.add(id)) {
      stderr.writeln('ERROR: Duplicate or empty model id "$id".');
      exit(1);
    }
    if (!repo.contains('/') || !defaultFile.endsWith('.gguf')) {
      stderr.writeln('ERROR: Invalid repo or .gguf file for "$id".');
      exit(1);
    }
    if (minRam <= 0) {
      stderr.writeln('ERROR: min_ram_mb must be > 0 for "$id".');
      exit(1);
    }
    if (isCheckOnly && sizeBytes <= 0) {
      stderr.writeln('ERROR: size_bytes must be > 0 for "$id".');
      exit(1);
    }

    if (isUpdate) {
      final meta = _inferMetadata(displayName, defaultFile);
      map['family'] = meta.family;
      map['family_order'] = meta.familyOrder;
      map['variant_label'] = meta.variantLabel;
      map['params_billions'] = meta.paramsBillions;
      map['quantization'] = meta.defaultQuantLabel;
      map['bits'] = meta.defaultBits;

      final apiUrl = 'https://huggingface.co/api/models/$repo/tree/main';
      try {
        final res = await dio.get<List<dynamic>>(apiUrl);
        final tree = res.data ?? const [];
        final quantList = <Map<String, dynamic>>[];

        for (final node in tree) {
          final entry = node as Map<String, dynamic>;
          if (entry['type'] != 'file') continue;
          final path = entry['path'] as String? ?? '';
          if (!_isSupportedMobileQuantFile(path)) continue;

          final label = _extractQuantLabel(path);
          final bits = _inferBits(label);
          if (bits < 2 || bits > 8) continue;

          final entrySize = (entry['size'] as num? ?? 0).toInt();
          final lfs = entry['lfs'] as Map<String, dynamic>?;
          final oid = lfs?['oid'] as String?;
          final isDefault = path.toLowerCase() == defaultFile.toLowerCase();

          final quantId = isDefault ? id : _buildQuantId(id, label);
          final estMinRam = isDefault
              ? minRam
              : _estimateMinRamMb(entrySize, baseDefaultSize: sizeBytes, baseMinRam: minRam);

          if (isDefault) {
            if (entrySize > 0) map['size_bytes'] = entrySize;
            if (oid != null && oid.length == 64) map['sha256'] = oid;
          }

          quantList.add({
            'id': quantId,
            'label': label,
            'bits': bits,
            'file': path,
            'size_bytes': entrySize,
            if (oid != null && oid.length == 64) 'sha256': oid,
            'min_ram_mb': estMinRam,
            'is_default': isDefault,
          });
        }

        if (quantList.isEmpty) {
          stderr.writeln('ERROR: No valid 2-8 bit GGUF found in $repo.');
          exit(1);
        }

        // Order from highest precision (8-bit) down to lowest (2-bit), then largest first.
        quantList.sort((a, b) {
          final bitCmp = (b['bits'] as int).compareTo(a['bits'] as int);
          if (bitCmp != 0) return bitCmp;
          return (b['size_bytes'] as int).compareTo(a['size_bytes'] as int);
        });

        map['quantizations'] = quantList;
        stdout.writeln(
          'Updated $id (${meta.family} • ${meta.variantLabel}): ${quantList.length} quantizations (2-8 bit).',
        );
      } catch (e) {
        stderr.writeln('ERROR fetching tree for $repo: $e');
        exit(1);
      }
    }

    // Always validate quantizations array (especially in --check)
    final quants = map['quantizations'] as List<dynamic>? ?? const [];
    if (quants.isEmpty) {
      stderr.writeln('ERROR: "$id" has no quantizations entries.');
      exit(1);
    }

    int defaultCount = 0;
    for (final qRaw in quants) {
      final q = qRaw as Map<String, dynamic>;
      final qId = q['id'] as String? ?? '';
      final qFile = q['file'] as String? ?? '';
      final qBits = (q['bits'] as num? ?? 0).toInt();
      final qSize = (q['size_bytes'] as num? ?? 0).toInt();
      final qRam = (q['min_ram_mb'] as num? ?? 0).toInt();
      final isDef = q['is_default'] as bool? ?? false;

      if (qId.isEmpty || (qId != id && !seenIds.add(qId))) {
        stderr.writeln('ERROR: Duplicate or empty quantization id "$qId" in "$id".');
        exit(1);
      }
      if (!_isSupportedMobileQuantFile(qFile)) {
        stderr.writeln('ERROR: Unsupported quantization file "$qFile" in "$id".');
        exit(1);
      }
      if (qBits < 2 || qBits > 8) {
        stderr.writeln('ERROR: Quantization "$qId" bits=$qBits outside 2..8.');
        exit(1);
      }
      if (qSize <= 0 || qRam <= 0) {
        stderr.writeln('ERROR: Invalid size/ram on "$qId".');
        exit(1);
      }
      if (isDef) defaultCount++;
    }
    if (defaultCount != 1) {
      stderr.writeln('ERROR: "$id" must have exactly 1 is_default=true quantization (found $defaultCount).');
      exit(1);
    }
  }

  if (isUpdate) {
    final now = DateTime.now();
    data['updated_at'] =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString('${encoder.convert(data)}\n');
  }

  stdout.writeln(
    'Catalog validation passed (${models.length} base models, ${seenIds.length} total downloadable quantizations, schema v$schemaVersion).',
  );
}

bool _isSupportedMobileQuantFile(String fileName) {
  final lower = fileName.toLowerCase();
  if (!lower.endsWith('.gguf')) return false;
  if (lower.startsWith('mmproj') || lower.contains('mmproj')) return false;
  if (lower.contains('-bf16') ||
      lower.contains('-fp16') ||
      lower.contains('-f16') ||
      lower.contains('-f32')) {
    return false;
  }
  if (lower.contains('iq1') || lower.contains('-q1')) return false;
  // Legacy CPU-repacked variants (ARM NEON offline repack)
  if (RegExp(r'q4_0_\d+_\d+').hasMatch(lower)) return false;
  // Duplicate unsloth legacy Q2_K_L alias identical in SHA to Q2_K
  if (lower.contains('q2_k_l')) return false;
  return true;
}

String _extractQuantLabel(String fileName) {
  final stem = fileName.replaceFirst(RegExp(r'\.gguf$', caseSensitive: false), '');
  final m = RegExp(
    r'(?:^|-)((?:UD-)?(?:IQ\d+_[A-Z0-9_]+|Q\d+_[A-Z0-9_]+))$',
    caseSensitive: false,
  ).firstMatch(stem);
  if (m != null) {
    return m.group(1)!.toUpperCase();
  }
  return stem.split('-').last.toUpperCase();
}

int _inferBits(String quantLabel) {
  final m = RegExp(r'Q(\d+)', caseSensitive: false).firstMatch(quantLabel);
  if (m != null) {
    return int.tryParse(m.group(1)!) ?? 4;
  }
  return 4;
}

String _buildQuantId(String baseId, String quantLabel) {
  final stem = baseId.replaceFirst(RegExp(r'-q4km$'), '');
  final slug = quantLabel.toLowerCase().replaceAll('_', '');
  return '$stem-$slug';
}

int _estimateMinRamMb(
  int sizeBytes, {
  required int baseDefaultSize,
  required int baseMinRam,
}) {
  final sizeMb = sizeBytes / (1024 * 1024);
  final rawEstimate = (sizeMb * 1.45) + 900;
  final rounded = ((rawEstimate / 100).ceil() * 100);
  if (baseDefaultSize > 0 && sizeBytes == baseDefaultSize) {
    return baseMinRam;
  }
  return math.max(rounded, 1200);
}

({
  String family,
  int familyOrder,
  String variantLabel,
  double paramsBillions,
  String defaultQuantLabel,
  int defaultBits,
}) _inferMetadata(String displayName, String fileName) {
  final lower = displayName.toLowerCase();
  late final String family;
  late final int familyOrder;
  if (lower.contains('qwen3.5')) {
    family = 'Qwen 3.5';
    familyOrder = 1;
  } else if (lower.contains('qwen3')) {
    family = 'Qwen 3';
    familyOrder = 2;
  } else if (lower.contains('qwen2.5')) {
    family = 'Qwen 2.5';
    familyOrder = 3;
  } else if (lower.contains('llama 3.2')) {
    family = 'Llama 3.2';
    familyOrder = 4;
  } else {
    family = displayName.split(' ').first;
    familyOrder = 50;
  }

  final paramMatch = RegExp(r'(\d+(?:\.\d+)?)\s*[bB]\b').firstMatch(displayName);
  final variantLabel = paramMatch != null ? '${paramMatch.group(1)!}B' : '';
  final paramsBillions =
      paramMatch != null ? (double.tryParse(paramMatch.group(1)!) ?? 0.0) : 0.0;
  final qLabel = _extractQuantLabel(fileName);
  final qBits = _inferBits(qLabel);

  return (
    family: family,
    familyOrder: familyOrder,
    variantLabel: variantLabel,
    paramsBillions: paramsBillions,
    defaultQuantLabel: qLabel,
    defaultBits: qBits,
  );
}
