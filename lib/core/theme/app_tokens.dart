import 'package:material_ui/material_ui.dart';

/// Centralized design tokens calibrated from `docs/design/reference.png`.
/// Never hardcode literal colors, radii, or shadows inside feature widgets.
abstract final class LoriTokens {
  // Colors
  static const Color bgDeep = Color(0xFF020D14);
  static const Color bgGlow = Color(0xFF04222D);
  static const Color surface = Color(0xFF0A2530);
  static const Color surfaceElevated = Color(0xFF071D2A);
  static const Color surfaceInputInner = Color(0xFF05151E);
  static const Color surfaceBubbleUser = Color(0xFF0E3140);
  static const Color surfaceBubbleLori = Color(0xFF16323E);

  static const Color accent = Color(0xFF22D3EE);
  static const Color accentSoft = Color(0xFF8FD8E6);
  static const Color borderAccent = Color(0xA822D3EE); // ~66% opacity
  static const Color borderSubtle = Color(0x3822D3EE); // ~22% opacity

  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color offlineDot = Color(0xFF64748B);

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textHint = Color(0xFF7C93A0);

  // Gradients
  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [bgGlow, bgDeep, bgGlow],
    stops: [0.0, 0.55, 1.0],
  );

  static const LinearGradient heroCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF0A3342),
      Color(0xFF07212C),
    ],
  );

  static const LinearGradient surfaceCardGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFF0B2835),
      Color(0xFF071C26),
    ],
  );

  // Radii
  static const double radiusCard = 16.0;
  static const double radiusTile = 13.0;
  static const double radiusChip = 23.0;
  static const double radiusInput = 28.0;
  static const double radiusInputExpanded = 24.0;
  static const double radiusBubble = 18.0;
  static const double radiusBubbleTail = 4.0;
  static const double radiusFooter = 14.0;

  // Spacing
  static const double screenPaddingH = 16.0;
  static const double blockSpacing = 14.0;
  static const double gridSpacing = 10.0;

  // Glow Shadows
  static const List<BoxShadow> cardGlow = [
    BoxShadow(
      color: Color(0x3322D3EE),
      blurRadius: 16,
      spreadRadius: 0,
      offset: Offset(0, 2),
    ),
  ];

  static const List<BoxShadow> subtleGlow = [
    BoxShadow(
      color: Color(0x1F22D3EE),
      blurRadius: 12,
      spreadRadius: 0,
      offset: Offset(0, 1),
    ),
  ];

  static const List<BoxShadow> sendButtonGlow = [
    BoxShadow(
      color: Color(0x4022D3EE),
      blurRadius: 14,
      spreadRadius: 1,
    ),
  ];
}
