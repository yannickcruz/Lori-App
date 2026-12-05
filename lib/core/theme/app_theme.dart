import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'app_tokens.dart';
import 'app_typography.dart';

abstract final class LoriTheme {
  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: LoriTokens.bgDeep,
      fontFamily: LoriTypography.bodyFamily,
      colorScheme: const ColorScheme.dark(
        primary: LoriTokens.accent,
        secondary: LoriTokens.accentSoft,
        surface: LoriTokens.surface,
        error: LoriTokens.danger,
        onPrimary: LoriTokens.bgDeep,
        onSecondary: LoriTokens.bgDeep,
        onSurface: LoriTokens.textPrimary,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.light,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: LoriTokens.surfaceElevated,
        actionTextColor: LoriTokens.accent,
        disabledActionTextColor: LoriTokens.textHint,
        contentTextStyle: LoriTypography.messageBody.copyWith(fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LoriTokens.radiusTile),
          side: const BorderSide(color: LoriTokens.borderAccent),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static void configureEdgeToEdge() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  }
}
