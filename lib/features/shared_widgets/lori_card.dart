import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_tokens.dart';

class LoriCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double borderRadius;
  final Color borderColor;
  final double borderWidth;
  final Gradient? gradient;
  final bool enableGlow;

  const LoriCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.borderRadius = LoriTokens.radiusCard,
    this.borderColor = LoriTokens.borderAccent,
    this.borderWidth = 1.3,
    this.gradient,
    this.enableGlow = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return Container(
      decoration: BoxDecoration(
        gradient: gradient ?? LoriTokens.surfaceCardGradient,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: enableGlow ? LoriTokens.cardGlow : LoriTokens.subtleGlow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          splashColor: LoriTokens.accent.withValues(alpha: 0.12),
          highlightColor: LoriTokens.accent.withValues(alpha: 0.06),
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}
