import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/telemetry/device_telemetry_service.dart';

/// Compact second header shown right below Lori's main chat header when
/// "Mostrar estatísticas nas conversas" is enabled in Settings.
class ChatStatsBar extends StatelessWidget {
  final double? tokensPerSec;
  final int totalChatTokens;
  final int lastQuestionTokens;
  final DeviceTelemetrySnapshot? telemetry;
  final String modelLabel;

  const ChatStatsBar({
    super.key,
    required this.tokensPerSec,
    required this.totalChatTokens,
    required this.lastQuestionTokens,
    required this.telemetry,
    required this.modelLabel,
  });

  @override
  Widget build(BuildContext context) {
    final tpsText = tokensPerSec != null && tokensPerSec! > 0
        ? '${tokensPerSec!.toStringAsFixed(1)} tok/s'
        : '-- tok/s';

    final tempText = _formatTemperature(telemetry);
    final ramMb = telemetry?.processPssMb;
    final ramText =
        ramMb != null ? 'RAM: ${ramMb.toStringAsFixed(0)} MB' : 'RAM: N/D';

    return Container(
      key: const Key('chat_stats_header'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: LoriTokens.surfaceElevated.withValues(alpha: 0.78),
        border: const Border(
          bottom: BorderSide(color: LoriTokens.borderSubtle, width: 1),
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _statItem(
            icon: Icons.bolt_rounded,
            text: tpsText,
            color: LoriTokens.accent,
          ),
          _statItem(text: 'Chat: $totalChatTokens tok'),
          _statItem(text: 'Perg: $lastQuestionTokens tok'),
          _statItem(text: tempText),
          _statItem(text: ramText),
          _statItem(
            icon: Icons.memory_rounded,
            text: modelLabel,
            color: LoriTokens.accentSoft,
          ),
        ],
      ),
    );
  }

  static String _formatTemperature(DeviceTelemetrySnapshot? tel) {
    if (tel == null) return 'CPU: N/D';
    if (tel.cpuTempCelsius != null) {
      return 'CPU: ${tel.cpuTempCelsius!.toStringAsFixed(1)}°C';
    }
    if (tel.batteryTempCelsius != null) {
      return 'Temp: ${tel.batteryTempCelsius!.toStringAsFixed(1)}°C';
    }
    return 'CPU: N/D';
  }

  Widget _statItem({
    IconData? icon,
    required String text,
    Color color = LoriTokens.textHint,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 2),
        ],
        Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LoriTypography.messageTime.copyWith(
            fontSize: 10.5,
            color: color,
            fontWeight:
                color == LoriTokens.textHint ? FontWeight.w500 : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
