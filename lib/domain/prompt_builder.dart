import 'models/chat_models.dart';
import 'persona/persona_provider.dart';

/// Builds the conversation context with a sliding window while guaranteeing
/// the system prompt is ALWAYS present and never truncated (Section 5.3).
class PromptBuilder {
  final PersonaProvider personaProvider;

  const PromptBuilder({
    this.personaProvider = const PersonaProvider(),
  });

  /// Approximates token count (~4 chars per token for PT-BR) and keeps the
  /// newest messages that fit within `maxContextTokens - reservedGenerationTokens`.
  List<ChatTurn> buildTurns({
    required List<ChatMessageRecord> history,
    required String newUserMessage,
    int maxContextTokens = 4096,
    int reservedGenerationTokens = 1024,
    bool disableThinking = true,
  }) {
    final systemPrompt = personaProvider.buildSystemPrompt(
      disableThinking: disableThinking,
    );
    final systemTurn = ChatTurn(
      role: MessageRole.system,
      content: systemPrompt,
    );
    final latestUserTurn = ChatTurn(
      role: MessageRole.user,
      content: newUserMessage,
    );

    final budgetTokens = (maxContextTokens - reservedGenerationTokens)
        .clamp(256, maxContextTokens);
    int usedTokens =
        estimateTokens(systemTurn.content) + estimateTokens(latestUserTurn.content);

    final selectedHistory = <ChatTurn>[];
    for (int i = history.length - 1; i >= 0; i--) {
      final msg = history[i];
      if (msg.content.trim().isEmpty) continue;
      final msgTokens = estimateTokens(msg.content);
      if (usedTokens + msgTokens > budgetTokens) {
        break;
      }
      usedTokens += msgTokens;
      selectedHistory.add(
        ChatTurn(
          role: msg.role,
          content: msg.content,
        ),
      );
    }

    return [
      systemTurn,
      ...selectedHistory.reversed,
      latestUserTurn,
    ];
  }

  /// Formats turns into ChatML format (standard fallback template for Qwen/SmolLM).
  String formatChatMl(List<ChatTurn> turns) {
    final sb = StringBuffer();
    for (final turn in turns) {
      final roleName = switch (turn.role) {
        MessageRole.system => 'system',
        MessageRole.user => 'user',
        MessageRole.assistant => 'assistant',
      };
      sb.writeln('<|im_start|>$roleName');
      sb.writeln(turn.content.trim());
      sb.writeln('<|im_end|>');
    }
    sb.write('<|im_start|>assistant\n');
    return sb.toString();
  }

  /// Approximates token count (~3.8 chars per token for PT-BR plus turn overhead).
  static int estimateTokens(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;
    return (trimmed.length / 3.8).ceil() + 6;
  }
}
