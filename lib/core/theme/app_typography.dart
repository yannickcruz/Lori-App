import 'package:material_ui/material_ui.dart';
import 'app_tokens.dart';

/// Typography styles using embedded offline fonts (`Rajdhani` and `Inter`).
abstract final class LoriTypography {
  static const String displayFamily = 'Rajdhani';
  static const String bodyFamily = 'Inter';

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: displayFamily,
    fontWeight: FontWeight.w600,
    fontSize: 18,
    letterSpacing: 1.1,
    color: LoriTokens.accent,
    height: 1.2,
  );

  static const TextStyle chatHeaderName = TextStyle(
    fontFamily: displayFamily,
    fontWeight: FontWeight.w700,
    fontSize: 26,
    letterSpacing: 0.4,
    color: LoriTokens.accent,
    height: 1.05,
  );

  static const TextStyle heroSlogan = TextStyle(
    fontFamily: displayFamily,
    fontWeight: FontWeight.w600,
    fontSize: 15,
    letterSpacing: 0.9,
    color: LoriTokens.accentSoft,
    height: 1.25,
  );

  static const TextStyle ctaTitle = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w600,
    fontSize: 19,
    color: LoriTokens.textPrimary,
    height: 1.2,
  );

  static const TextStyle ctaSubtitle = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w400,
    fontSize: 13.5,
    color: LoriTokens.accentSoft,
    height: 1.35,
  );

  static const TextStyle modelName = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w600,
    fontSize: 17,
    color: LoriTokens.textPrimary,
    height: 1.25,
  );

  static const TextStyle installedLabel = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w500,
    fontSize: 13.5,
    color: LoriTokens.success,
    height: 1.2,
  );

  static const TextStyle tileLabel = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w500,
    fontSize: 14,
    color: LoriTokens.textPrimary,
    height: 1.25,
  );

  static const TextStyle messageBody = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w400,
    fontSize: 15.5,
    color: LoriTokens.textPrimary,
    height: 1.38,
  );

  static const TextStyle messageTime = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w400,
    fontSize: 11.5,
    color: LoriTokens.textHint,
    height: 1.1,
  );

  static const TextStyle chipLabel = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w500,
    fontSize: 14.5,
    color: LoriTokens.accent,
    height: 1.1,
  );

  static const TextStyle shortcutLabel = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w400,
    fontSize: 11.5,
    color: LoriTokens.textPrimary,
    height: 1.15,
  );

  static const TextStyle inputHint = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w400,
    fontSize: 15.5,
    color: LoriTokens.textHint,
  );

  static const TextStyle footerText = TextStyle(
    fontFamily: bodyFamily,
    fontWeight: FontWeight.w400,
    fontSize: 12.5,
    color: LoriTokens.accentSoft,
  );
}
