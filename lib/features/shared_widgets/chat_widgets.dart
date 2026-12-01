import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';

class LoriAvatar extends StatelessWidget {
  final double size;

  const LoriAvatar({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: LoriTokens.bgGlow,
        border: Border.all(color: LoriTokens.borderAccent, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: LoriTokens.accent.withValues(alpha: 0.25),
            blurRadius: 8,
          ),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/images/lori_avatar.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Icon(
            Icons.auto_awesome,
            color: LoriTokens.accent,
            size: size * 0.55,
          ),
        ),
      ),
    );
  }
}

class MessageBubble extends StatelessWidget {
  final String content;
  final String timeLabel;
  final bool isUser;
  final bool isRead;
  final bool isTyping;
  final List<String> quickReplies;
  final ValueChanged<String>? onQuickReplyTap;
  final VoidCallback? onLongPress;

  const MessageBubble({
    super.key,
    required this.content,
    required this.timeLabel,
    required this.isUser,
    this.isRead = true,
    this.isTyping = false,
    this.quickReplies = const [],
    this.onQuickReplyTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.76,
          ),
          child: GestureDetector(
            onLongPress: onLongPress,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 14, 10),
              decoration: BoxDecoration(
                color: LoriTokens.surfaceBubbleUser,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(LoriTokens.radiusBubble),
                  topRight: Radius.circular(LoriTokens.radiusBubble),
                  bottomLeft: Radius.circular(LoriTokens.radiusBubble),
                  bottomRight: Radius.circular(LoriTokens.radiusBubbleTail),
                ),
                border: Border.all(
                  color: LoriTokens.borderSubtle,
                  width: 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      content,
                      style: LoriTypography.messageBody,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(timeLabel, style: LoriTypography.messageTime),
                      const SizedBox(width: 4),
                      Icon(
                        isRead ? Icons.done_all_rounded : Icons.check_rounded,
                        size: 15,
                        color: LoriTokens.accent,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: LoriAvatar(size: 40),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.74,
                ),
                child: GestureDetector(
                  onLongPress: onLongPress,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 14, 10),
                    decoration: BoxDecoration(
                      color: LoriTokens.surfaceBubbleLori,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(LoriTokens.radiusBubbleTail),
                        topRight: Radius.circular(LoriTokens.radiusBubble),
                        bottomLeft: Radius.circular(LoriTokens.radiusBubble),
                        bottomRight: Radius.circular(LoriTokens.radiusBubble),
                      ),
                      border: Border.all(
                        color: LoriTokens.borderSubtle,
                        width: 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: isTyping && content.isEmpty
                              ? const _TypingDotsIndicator()
                              : MarkdownBody(
                                  data: content,
                                  shrinkWrap: true,
                                  fitContent: true,
                                  styleSheet: _loriMarkdownStyleSheet(),
                                ),
                        ),
                        const SizedBox(height: 6),
                        Text(timeLabel, style: LoriTypography.messageTime),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (quickReplies.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 50, top: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              children: quickReplies.map((reply) {
                return QuickReplyChip(
                  label: reply,
                  onTap: () => onQuickReplyTap?.call(reply),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }

  MarkdownStyleSheet _loriMarkdownStyleSheet() {
    const base = LoriTypography.messageBody;
    return MarkdownStyleSheet(
      p: base,
      pPadding: EdgeInsets.zero,
      a: base.copyWith(
        color: LoriTokens.accent,
        decoration: TextDecoration.underline,
      ),
      strong: base.copyWith(fontWeight: FontWeight.w700),
      em: base.copyWith(fontStyle: FontStyle.italic),
      del: base.copyWith(decoration: TextDecoration.lineThrough),
      h1: base.copyWith(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: LoriTokens.accent,
      ),
      h2: base.copyWith(
        fontSize: 17.5,
        fontWeight: FontWeight.w700,
        color: LoriTokens.accent,
      ),
      h3: base.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: LoriTokens.accentSoft,
      ),
      blockquote: base.copyWith(color: LoriTokens.accentSoft),
      blockquotePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      blockquoteDecoration: BoxDecoration(
        color: LoriTokens.surfaceInputInner.withValues(alpha: 0.6),
        border: const Border(
          left: BorderSide(color: LoriTokens.accent, width: 3),
        ),
      ),
      listBullet: base.copyWith(color: LoriTokens.accent),
      code: base.copyWith(
        fontFamily: 'monospace',
        fontSize: 13.5,
        color: LoriTokens.accentSoft,
        backgroundColor: LoriTokens.surfaceInputInner,
      ),
      codeblockPadding: const EdgeInsets.all(10),
      codeblockDecoration: BoxDecoration(
        color: LoriTokens.surfaceInputInner,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LoriTokens.borderSubtle),
      ),
      blockSpacing: 8,
    );
  }
}

class QuickReplyChip extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const QuickReplyChip({
    super.key,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final normalized = label.trim().toLowerCase();
    IconData? icon;
    if (normalized == 'sim' || normalized.startsWith('✓')) {
      icon = Icons.check_rounded;
    } else if (normalized == 'não' ||
        normalized == 'nao' ||
        normalized.startsWith('✕')) {
      icon = Icons.close_rounded;
    }

    final cleanLabel = label
        .replaceFirst(RegExp(r'^[✓✕]\s*'), '')
        .trim();

    return Material(
      color: LoriTokens.surface.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(LoriTokens.radiusChip),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LoriTokens.radiusChip),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(LoriTokens.radiusChip),
            border: Border.all(color: LoriTokens.borderAccent, width: 1.4),
            boxShadow: LoriTokens.subtleGlow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: LoriTokens.accent),
                const SizedBox(width: 6),
              ],
              Text(cleanLabel, style: LoriTypography.chipLabel),
            ],
          ),
        ),
      ),
    );
  }
}

/// Expandable chat composer bar that grows vertically up to [maxLines]
/// and reveals an internal scrollbar once the text exceeds the comfortable cap.
class ChatInputBar extends StatefulWidget {
  final TextEditingController controller;
  final bool isGenerating;
  final bool enabled;
  final int maxLines;
  final VoidCallback onSend;
  final VoidCallback? onStop;
  final VoidCallback? onEmojiTap;

  const ChatInputBar({
    super.key,
    required this.controller,
    this.isGenerating = false,
    this.enabled = true,
    this.maxLines = 5,
    required this.onSend,
    this.onStop,
    this.onEmojiTap,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final ScrollController _inputScrollController = ScrollController();

  @override
  void dispose() {
    _inputScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.fromLTRB(6, 4, 5, 4),
      decoration: BoxDecoration(
        color: LoriTokens.surfaceInputInner,
        borderRadius: BorderRadius.circular(LoriTokens.radiusInputExpanded),
        border: Border.all(color: LoriTokens.borderAccent, width: 1.2),
        boxShadow: LoriTokens.subtleGlow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            onPressed: widget.onEmojiTap,
            icon: const Icon(
              Icons.sentiment_satisfied_alt_outlined,
              color: LoriTokens.accentSoft,
              size: 24,
            ),
            tooltip: 'Emoji',
          ),
          Expanded(
            child: RawScrollbar(
              controller: _inputScrollController,
              thumbVisibility: true,
              thickness: 3.5,
              radius: const Radius.circular(8),
              thumbColor: LoriTokens.accent.withValues(alpha: 0.55),
              padding: const EdgeInsets.only(right: 2, top: 6, bottom: 6),
              child: TextField(
                controller: widget.controller,
                scrollController: _inputScrollController,
                enabled: widget.enabled,
                minLines: 1,
                maxLines: widget.maxLines,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                textCapitalization: TextCapitalization.sentences,
                style: LoriTypography.messageBody.copyWith(fontSize: 15),
                cursorColor: LoriTokens.accent,
                decoration: const InputDecoration(
                  hintText: 'Digite sua mensagem...',
                  hintStyle: LoriTypography.inputHint,
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.fromLTRB(0, 10, 8, 10),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: widget.isGenerating
                ? widget.onStop
                : (widget.enabled ? widget.onSend : null),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: LoriTokens.accent,
                shape: BoxShape.circle,
                boxShadow: LoriTokens.sendButtonGlow,
              ),
              child: Icon(
                widget.isGenerating ? Icons.stop_rounded : Icons.send_rounded,
                color: LoriTokens.bgDeep,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class QuickActionBar extends StatelessWidget {
  final VoidCallback onAgendaTap;
  final VoidCallback onTasksTap;
  final VoidCallback onTimerTap;
  final VoidCallback onCalculatorTap;
  final VoidCallback onMoreTap;

  const QuickActionBar({
    super.key,
    required this.onAgendaTap,
    required this.onTasksTap,
    required this.onTimerTap,
    required this.onCalculatorTap,
    required this.onMoreTap,
  });

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.calendar_month_outlined, 'Agenda', onAgendaTap),
      (Icons.check_box_rounded, 'Tarefas', onTasksTap),
      (Icons.timer_outlined, 'Timer', onTimerTap),
      (Icons.calculate_outlined, 'Calculadora', onCalculatorTap),
      (Icons.more_horiz_rounded, 'Mais', onMoreTap),
    ];

    return Row(
      children: [
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _QuickShortcutTile(
              icon: items[i].$1,
              label: items[i].$2,
              onTap: items[i].$3,
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickShortcutTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickShortcutTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(LoriTokens.radiusTile);
    return Material(
      color: LoriTokens.surface.withValues(alpha: 0.72),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: LoriTokens.borderSubtle, width: 1.1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: LoriTokens.accent, size: 23),
              const SizedBox(height: 5),
              Text(
                label,
                style: LoriTypography.shortcutLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingDotsIndicator extends StatelessWidget {
  const _TypingDotsIndicator();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        return Container(
          width: 7,
          height: 7,
          margin: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 4),
          decoration: BoxDecoration(
            color: LoriTokens.accent.withValues(alpha: 0.5 + (i * 0.2)),
            shape: BoxShape.circle,
          ),
        );
      }),
    );
  }
}
