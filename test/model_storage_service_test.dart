import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lori/core/errors/app_exception.dart';
import 'package:lori/data/storage/model_storage_service.dart';
import 'package:path/path.dart' as p;

void main() {
  group('ModelStorageService', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('lori_storage_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('getPublicModelsDirectory creates folder and .nomedia file', () async {
      final targetDir = Directory(p.join(tempRoot.path, 'Lori', 'models'));
      final service = ModelStorageService(
        publicDirResolver: () async => targetDir,
        hasPermissionOverride: () async => true,
      );

      final resolved = await service.getPublicModelsDirectory();
      expect(await resolved.exists(), isTrue);
      expect(await File(p.join(resolved.path, '.nomedia')).exists(), isTrue);
    });

    test('resolveWritableModelsDirectory enforces storage permission', () async {
      final targetDir = Directory(p.join(tempRoot.path, 'Lori', 'models'));

      final deniedService = ModelStorageService(
        publicDirResolver: () async => targetDir,
        hasPermissionOverride: () async => false,
      );
      await expectLater(
        deniedService.resolveWritableModelsDirectory(),
        throwsA(
          isA<LoriException>().having(
            (e) => e.code,
            'code',
            'STORAGE_PERMISSION_DENIED',
          ),
        ),
      );
      expect(await targetDir.exists(), isFalse);

      final grantedService = ModelStorageService(
        publicDirResolver: () async => targetDir,
        hasPermissionOverride: () async => true,
      );
      final writable = await grantedService.resolveWritableModelsDirectory();
      expect(writable.path, targetDir.path);
      expect(await writable.exists(), isTrue);
    });
  });
}
