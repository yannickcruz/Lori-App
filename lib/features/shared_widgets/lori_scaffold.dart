import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_tokens.dart';

class LoriScaffold extends StatelessWidget {
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottomNavigationBar;
  final bool safeTop;
  final bool safeBottom;

  const LoriScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomNavigationBar,
    this.safeTop = true,
    this.safeBottom = true,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LoriTokens.bgDeep,
      extendBodyBehindAppBar: true,
      appBar: appBar,
      bottomNavigationBar: bottomNavigationBar,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LoriTokens.backgroundGradient,
            ),
          ),
          const IgnorePointer(
            child: CustomPaint(
              painter: DiagonalStreaksPainter(),
            ),
          ),
          SafeArea(
            top: safeTop,
            bottom: safeBottom,
            child: body,
          ),
        ],
      ),
    );
  }
}

class DiagonalStreaksPainter extends CustomPainter {
  const DiagonalStreaksPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bandPaint = Paint()
      ..color = LoriTokens.accent.withValues(alpha: 0.045)
      ..style = PaintingStyle.fill;

    final linePaint = Paint()
      ..color = LoriTokens.accent.withValues(alpha: 0.07)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    void drawBand(double startY, double thickness, double slope) {
      final path = Path()
        ..moveTo(-40, startY)
        ..lineTo(size.width + 40, startY - slope)
        ..lineTo(size.width + 40, startY - slope + thickness)
        ..lineTo(-40, startY + thickness)
        ..close();
      canvas.drawPath(path, bandPaint);
    }

    final slope = size.width * 0.55;
    drawBand(size.height * 0.22, 64, slope);
    drawBand(size.height * 0.52, 85, slope);
    drawBand(size.height * 0.84, 58, slope);

    canvas.drawLine(
      Offset(-20, size.height * 0.34),
      Offset(size.width + 20, size.height * 0.34 - slope),
      linePaint,
    );
    canvas.drawLine(
      Offset(-20, size.height * 0.68),
      Offset(size.width + 20, size.height * 0.68 - slope),
      linePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
