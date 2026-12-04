import 'dart:convert';
import 'package:flutter/services.dart';
import '../../core/errors/app_exception.dart';
import '../../domain/models/catalog_model.dart';

class CatalogRepository {
  final AssetBundle _bundle;

  CatalogRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  Future<ModelCatalog> loadCatalog() async {
    final rawJson = await _bundle.loadString('assets/catalog.json');
    return parseAndValidateCatalog(rawJson);
  }

  static ModelCatalog parseAndValidateCatalog(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final catalog = ModelCatalog.fromJson(decoded);

    if (catalog.schemaVersion < 1) {
      throw const LoriException(
        code: 'INVALID_CATALOG_SCHEMA',
        messagePt: 'Versão de schema do catálogo inválida.',
      );
    }

    if (catalog.models.isEmpty) {
      throw const LoriException(
        code: 'EMPTY_CATALOG',
        messagePt: 'O catálogo de modelos está vazio.',
      );
    }

    final seenIds = <String>{};
    for (final model in catalog.models) {
      if (model.id.trim().isEmpty) {
        throw const LoriException(
          code: 'INVALID_MODEL_ID',
          messagePt: 'Modelo sem identificador no catálogo.',
        );
      }
      if (!seenIds.add(model.id)) {
        throw LoriException(
          code: 'DUPLICATE_MODEL_ID',
          messagePt: 'ID de modelo duplicado no catálogo: ${model.id}',
        );
      }
      if (model.minRamMb <= 0) {
        throw LoriException(
          code: 'INVALID_MIN_RAM',
          messagePt: 'RAM mínima inválida para o modelo ${model.id}',
        );
      }
      if (model.repo.trim().isEmpty || !model.file.endsWith('.gguf')) {
        throw LoriException(
          code: 'INVALID_REPO_OR_FILE',
          messagePt: 'Repositório ou arquivo .gguf inválido para ${model.id}',
        );
      }

      if (model.quantizations.isNotEmpty) {
        for (final q in model.quantizations) {
          if (q.id != model.id && !seenIds.add(q.id)) {
            throw LoriException(
              code: 'DUPLICATE_MODEL_ID',
              messagePt: 'ID de quantização duplicado no catálogo: ${q.id}',
            );
          }
          if (q.bits < 2 || q.bits > 8 || !q.file.endsWith('.gguf') || q.minRamMb <= 0) {
            throw LoriException(
              code: 'INVALID_QUANTIZATION',
              messagePt: 'Quantização inválida ${q.id} em ${model.id}',
            );
          }
        }
      }
    }

    return catalog;
  }
}
