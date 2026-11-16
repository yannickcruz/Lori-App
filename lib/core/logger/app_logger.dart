import 'package:flutter/foundation.dart';

abstract final class AppLogger {
  static void info(String tag, String message) {
    if (kDebugMode) {
      debugPrint('[$tag] INFO: $message');
    }
  }

  static void warn(String tag, String message) {
    if (kDebugMode) {
      debugPrint('[$tag] WARN: $message');
    }
  }

  static void error(String tag, String message, [Object? error, StackTrace? st]) {
    if (kDebugMode) {
      debugPrint('[$tag] ERROR: $message ${error ?? ''}');
      if (st != null) {
        debugPrint(st.toString());
      }
    }
  }
}
