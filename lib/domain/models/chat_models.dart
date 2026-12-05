import '../../actions/pending_action.dart';

enum MessageRole {
  system,
  user,
  assistant,
}

enum MessageStatus {
  sent,
  done,
  error,
}

class ChatTurn {
  final MessageRole role;
  final String content;

  const ChatTurn({
    required this.role,
    required this.content,
  });
}

class GenerationParams {
  final double temperature;
  final double topP;
  final double repeatPenalty;
  final int maxNewTokens;
  final bool disableThinking;
  final int? seed;

  const GenerationParams({
    this.temperature = 0.6,
    this.topP = 0.9,
    this.repeatPenalty = 1.1,
    this.maxNewTokens = 1024,
    this.disableThinking = true,
    this.seed,
  });
}

class ConversationRecord {
  final int id;
  final String title;
  final String modelId;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ConversationRecord({
    required this.id,
    required this.title,
    required this.modelId,
    required this.createdAt,
    required this.updatedAt,
  });
}

class ChatMessageRecord {
  final int id;
  final int conversationId;
  final MessageRole role;
  final String content;
  final MessageStatus status;
  final List<String> quickReplies;
  final PendingAction? pendingAction;
  final DateTime createdAt;

  const ChatMessageRecord({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    required this.status,
    this.quickReplies = const [],
    this.pendingAction,
    required this.createdAt,
  });

  ChatMessageRecord copyWith({
    String? content,
    MessageStatus? status,
    List<String>? quickReplies,
    PendingAction? pendingAction,
    bool clearQuickReplies = false,
    bool clearPendingAction = false,
  }) {
    return ChatMessageRecord(
      id: id,
      conversationId: conversationId,
      role: role,
      content: content ?? this.content,
      status: status ?? this.status,
      quickReplies: clearQuickReplies ? const [] : (quickReplies ?? this.quickReplies),
      pendingAction: clearPendingAction ? null : (pendingAction ?? this.pendingAction),
      createdAt: createdAt,
    );
  }
}
