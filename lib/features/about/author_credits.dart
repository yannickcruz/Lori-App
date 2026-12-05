import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shared author attribution metadata and external link handler used across
/// HomeScreen and AboutScreen.
abstract final class LoriAuthorCredits {
  static const String authorName = 'Yannick Soares Cruz';
  static const String githubUrl = 'https://github.com/yannickcruz';

  /// Opens the author's GitHub profile in the system browser on Android,
  /// falling back to copying the URL to the clipboard on unsupported platforms
  /// or if no browser activity handles the intent.
  static Future<void> openGitHub(BuildContext context) async {
    if (Platform.isAndroid) {
      try {
        const intent = AndroidIntent(
          action: 'android.intent.action.VIEW',
          data: githubUrl,
        );
        await intent.launch();
        return;
      } catch (_) {}
    }

    await Clipboard.setData(const ClipboardData(text: githubUrl));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Link do GitHub copiado!'),
        duration: Duration(seconds: 2),
      ),
    );
  }
}
