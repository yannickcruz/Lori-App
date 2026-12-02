import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/errors/app_exception.dart';

/// Outcome of requesting file storage permissions for the public `Lori/models` directory.
enum StoragePermissionResult {
  granted,
  denied,
  permanentlyDenied,
}

/// Resolves, initializes and validates permissions for Lori's dedicated,
/// user-visible GGUF storage folder (`Armazenamento interno/Lori/models`),
/// deliberately separate from Android's `Download/` directory.
class ModelStorageService {
  /// Canonical POSIX path on Android external shared storage.
  static const String publicAndroidModelsPath =
      '/storage/emulated/0/Lori/models';

  /// User-facing folder description in Brazilian Portuguese.
  static const String displayPathPt = 'Armazenamento interno/Lori/models';

  final Future<Directory> Function()? publicDirResolver;
  final Future<Directory> Function()? legacyDirResolver;
  final Future<bool> Function()? hasPermissionOverride;
  final Future<StoragePermissionResult> Function()? requestPermissionOverride;

  const ModelStorageService({
    this.publicDirResolver,
    this.legacyDirResolver,
    this.hasPermissionOverride,
    this.requestPermissionOverride,
  });

  /// Returns `true` if the app currently holds permission to read and write
  /// GGUF files in [displayPathPt].
  Future<bool> hasStoragePermission() async {
    if (hasPermissionOverride != null) {
      return hasPermissionOverride!();
    }
    if (!Platform.isAndroid) return true;

    final sdkInt = await _androidSdkInt();
    if (sdkInt >= 30) {
      return Permission.manageExternalStorage.isGranted;
    }
    return Permission.storage.isGranted;
  }

  /// Requests the appropriate Android storage permission depending on SDK level.
  Future<StoragePermissionResult> requestStoragePermission() async {
    if (requestPermissionOverride != null) {
      return requestPermissionOverride!();
    }
    if (!Platform.isAndroid) return StoragePermissionResult.granted;

    final sdkInt = await _androidSdkInt();
    final PermissionStatus status = sdkInt >= 30
        ? await Permission.manageExternalStorage.request()
        : await Permission.storage.request();

    if (status.isGranted) {
      return StoragePermissionResult.granted;
    }
    if (status.isPermanentlyDenied) {
      return StoragePermissionResult.permanentlyDenied;
    }
    return StoragePermissionResult.denied;
  }

  /// Resolves the dedicated public `Lori/models` directory.
  ///
  /// When [ensureExists] is `true`, creates the folder recursively and places an
  /// empty `.nomedia` file inside it so Android's MediaScanner does not index
  /// multi-gigabyte `.gguf` files while keeping the folder visible in file managers.
  Future<Directory> getPublicModelsDirectory({bool ensureExists = true}) async {
    final Directory dir;
    if (publicDirResolver != null) {
      dir = await publicDirResolver!();
    } else if (Platform.isAndroid) {
      dir = Directory(publicAndroidModelsPath);
    } else {
      final docs = await getApplicationDocumentsDirectory();
      dir = Directory(p.join(docs.path, 'Lori', 'models'));
    }

    if (ensureExists) {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final noMedia = File(p.join(dir.path, '.nomedia'));
      if (!await noMedia.exists()) {
        try {
          await noMedia.writeAsString('');
        } catch (_) {
          // Best effort: failing to write .nomedia should not block model access.
        }
      }
    }
    return dir;
  }

  /// Returns the legacy internal private directory (`app_flutter/models`)
  /// used prior to the public folder migration.
  Future<Directory> getLegacyPrivateModelsDirectory() async {
    if (legacyDirResolver != null) {
      return legacyDirResolver!();
    }
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'models'));
  }

  /// Verifies storage permission and returns the ready-to-write public directory,
  /// throwing a clear [LoriException] if permission is missing.
  Future<Directory> resolveWritableModelsDirectory() async {
    final granted = await hasStoragePermission();
    if (!granted) {
      throw const LoriException(
        code: 'STORAGE_PERMISSION_DENIED',
        messagePt:
            'Permissão de armazenamento necessária para salvar os modelos em "$displayPathPt". Conceda o acesso para continuar.',
      );
    }
    return getPublicModelsDirectory(ensureExists: true);
  }

  Future<int> _androidSdkInt() async {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      return info.version.sdkInt;
    } catch (_) {
      return 30;
    }
  }
}
