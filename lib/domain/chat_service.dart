import 'dart:async';
import '../actions/action_router.dart';
import '../data/db/app_database.dart';
import '../engine/llm_engine.dart';
import 'models/chat_models.dart';
import 'persona/persona_provider.dart';
import 'prompt_builder.dart';

enum ChatStatus {
  idle,
  loadingModel,
  generating,
  error,
}

class ChatService {
  final AppDatabase db;
  final LlmEngine engine;
  final ActionRouter actionRouter;
  final PromptBuilder promptBuilder;

  ChatStatus _status = ChatStatus.idle;
  bool _isBusy = false;

  ChatService({
    required this.db,
    required this.engine,
    required this.actionRouter,
    PromptBuilder? promptBuilder,
  }) : promptBuilder = promptBuilder ?? const PromptBuilder();

  ChatStatus get status => _status;

  /// Sends a user message or resolves a Quick Reply chip in the conversation.
  /// Returns the updated list of messages in the conversation via callback.
  Future<void> sendMessage({
    required int conversationId,
    required String text,
    bool isQuickReply = false,
    void Function(List<ChatMessageRecord> messages, ChatStatus status)? onUpdate,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isBusy) return;
    _isBusy = true;

    try {
      final history = await db.getMessagesForConversation(conversationId);

      // Find if the last assistant message had a PendingAction / quick replies
      ChatMessageRecord? pendingMsg;
      for (int i = history.length - 1; i >= 0; i--) {
        if (history[i].role == MessageRole.assistant) {
          if (history[i].pendingAction != null ||
              history[i].quickReplies.isNotEmpty) {
            pendingMsg = history[i];
          }
          break;
        }
      }

      // Clear quick replies on the previous message (either resolved or expired)
      if (pendingMsg != null) {
        await db.updateMessage(
          id: pendingMsg.id,
          clearQuickReplies: true,
          clearPendingAction: true,
        );
      }

      // Auto-title conversation on first user message
      if (history.isEmpty) {
        final autoTitle = trimmed.length > 42
            ? '${trimmed.substring(0, 42)}…'
            : trimmed;
        await db.updateConversationTitle(conversationId, autoTitle);
      }

      // Persist user message (strip leading ✓/✕ if tapped from chip)
      final displayUserText = isQuickReply
          ? trimmed.replaceFirst(RegExp(r'^[✓✕]\s*'), '').trim()
          : trimmed;

      final userMsg = await db.insertMessage(
        conversationId: conversationId,
        role: MessageRole.user,
        content: displayUserText,
        status: MessageStatus.sent,
      );

      Future<void> notifyUi() async {
        if (onUpdate != null) {
          final current = await db.getMessagesForConversation(conversationId);
          onUpdate(current, _status);
        }
      }

      await notifyUi();

      // 1. If there was a PendingAction, try resolving it first
      if (pendingMsg?.pendingAction != null) {
        final resolved = await actionRouter.resolvePendingAction(
          pending: pendingMsg!.pendingAction!,
          userReply: trimmed,
        );
        if (resolved.handled && resolved.responseText != null) {
          await db.insertMessage(
            conversationId: conversationId,
            role: MessageRole.assistant,
            content: resolved.responseText!,
            status: MessageStatus.done,
            quickReplies: resolved.quickReplies,
            pendingAction: resolved.pendingAction,
          );
          await db.updateMessage(id: userMsg.id, status: MessageStatus.done);
          _status = ChatStatus.idle;
          await notifyUi();
          return;
        }
      }

      // 2. Try deterministic PT-BR rules via ActionRouter
      final routeResult = await actionRouter.routeUserMessage(trimmed);
      if (routeResult.handled && routeResult.responseText != null) {
        await db.insertMessage(
          conversationId: conversationId,
          role: MessageRole.assistant,
          content: routeResult.responseText!,
          status: MessageStatus.done,
          quickReplies: routeResult.quickReplies,
          pendingAction: routeResult.pendingAction,
        );
        await db.updateMessage(id: userMsg.id, status: MessageStatus.done);
        _status = ChatStatus.idle;
        await notifyUi();
        return;
      }

      // 3. Free conversation via LLM Engine (with PersonaProvider + sliding window)
      _status = ChatStatus.generating;
      final customPersona = await db.getSetting('custom_persona');
      final temp =
          double.tryParse(await db.getSetting('temperature') ?? '') ?? 0.6;
      final maxCtx =
          int.tryParse(await db.getSetting('context_length') ?? '') ?? 4096;
      final maxNew =
          int.tryParse(await db.getSetting('max_new_tokens') ?? '') ?? 512;

      final builder = PromptBuilder(
        personaProvider: PersonaProvider(customAddition: customPersona),
      );
      final turns = builder.buildTurns(
        history: history,
        newUserMessage: displayUserText,
        maxContextTokens: maxCtx,
        reservedGenerationTokens: maxNew,
      );

      final assistantPlaceholder = await db.insertMessage(
        conversationId: conversationId,
        role: MessageRole.assistant,
        content: '',
        status: MessageStatus.sent,
      );
      await notifyUi();

      final buffer = StringBuffer();
      await for (final token in engine.generate(
        turns,
        GenerationParams(
          temperature: temp,
          maxNewTokens: maxNew,
        ),
      )) {
        buffer.write(token);
        await db.updateMessage(
          id: assistantPlaceholder.id,
          content: buffer.toString(),
        );
        await notifyUi();
      }

      final finalOutput = buffer.toString().trim();

      // Check if the LLM emitted a `<tool>{...}</tool>` fallback call
      final fallbackTool = await actionRouter.tryHandleLlmToolCall(finalOutput);
      if (fallbackTool.handled && fallbackTool.responseText != null) {
        await db.updateMessage(
          id: assistantPlaceholder.id,
          content: fallbackTool.responseText!,
          status: MessageStatus.done,
          quickReplies: fallbackTool.quickReplies,
          pendingAction: fallbackTool.pendingAction,
        );
      } else {
        await db.updateMessage(
          id: assistantPlaceholder.id,
          content: finalOutput.isEmpty
              ? 'Oi! Eu sou a Lori. Como posso ajudar você?'
              : finalOutput,
          status: MessageStatus.done,
        );
      }

      await db.updateMessage(id: userMsg.id, status: MessageStatus.done);
      _status = ChatStatus.idle;
      await notifyUi();
    } catch (e) {
      _status = ChatStatus.error;
      rethrow;
    } finally {
      _isBusy = false;
    }
  }

  Future<void> stopGeneration() async {
    await engine.stop();
    _status = ChatStatus.idle;
  }
}
