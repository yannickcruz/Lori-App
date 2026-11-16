import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';

/// Dev curation script for `assets/catalog.json` (Section 6 Fase 10).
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
      followRedirects: true,
    ),
  );

  for (final item in models) {
    final map = item as Map<String, dynamic>;
    final id = map['id'] as String? ?? '';
    final repo = map['repo'] as String? ?? '';
    final fileName = map['file'] as String? ?? '';
    final minRam = (map['min_ram_mb'] as num? ?? 0).toInt();
    final sizeBytes = (map['size_bytes'] as num? ?? 0).toInt();

    if (id.isEmpty || !seenIds.add(id)) {
      stderr.writeln('ERROR: Duplicate or empty model id "$id".');
      exit(1);
    }
    if (!repo.contains('/') || !fileName.endsWith('.gguf')) {
      stderr.writeln('ERROR: Invalid repo or .gguf file for "$id".');
      exit(1);
    }
    if (minRam <= 0) {
      stderr.writeln('ERROR: min_ram_mb must be > 0 for "$id".');
      exit(1);
    }
    if (isCheckOnly && sizeBytes < 0) {
      stderr.writeln('ERROR: size_bytes cannot be negative for "$id".');
      exit(1);
    }

    if (isUpdate) {
      final url = 'https://huggingface.co/$repo/resolve/main/$fileName';
      try {
        final res = await dio.head<void>(url);
        final lenStr = res.headers.value('x-linked-size') ??
            res.headers.value(Headers.contentLengthHeader);
        final shaStr = res.headers.value('x-linked-etag')?.replaceAll('"', '');
        if (lenStr != null) {
          map['size_bytes'] = int.tryParse(lenStr) ?? sizeBytes;
        }
        if (shaStr != null && shaStr.length == 64) {
          map['sha256'] = shaStr;
        }
        stdout.writeln('Updated metadata for $id: ${map['size_bytes']} bytes');
      } catch (e) {
        stdout.writeln('WARN: Could not fetch online metadata for $id ($e)');
      }
    }
  }

  if (isUpdate) {
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString('${encoder.convert(data)}\n');
  }

  stdout.writeln(
    'Catalog validation passed (${models.length} models, schema v$schemaVersion).',
  );
}
