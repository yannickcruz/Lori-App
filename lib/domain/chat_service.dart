import 'dart:async';
import 'dart:io';

import '../actions/action_router.dart';
import '../actions/task_semantics.dart';
import '../core/errors/app_exception.dart';
import '../data/db/app_database.dart';
import '../engine/compute_config.dart';
import '../engine/llm_engine.dart';
import 'models/catalog_model.dart';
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
  bool _stopRequested = false;

  ChatService({
    required this.db,
    required this.engine,
    required this.actionRouter,
    PromptBuilder? promptBuilder,
  }) : promptBuilder = promptBuilder ?? const PromptBuilder();

  ChatStatus get status => _status;

  /// Resolves compute backend settings and guards against native Vulkan driver
  /// crash loops via a persisted load sentinel.
  Future<InferenceComputeConfig> _resolveComputeConfigWithSentinel() async {
    final settings = await db.getAllSettings();
    final sentinel = settings[ComputeSettingsKeys.vulkanLoadSentinel] ?? '';
    if (sentinel.trim().isNotEmpty) {
      await db.setSetting(
        ComputeSettingsKeys.backendMode,
        ComputeBackendMode.cpu.storageKey,
      );
      await db.setSetting(
        ComputeSettingsKeys.vulkanBlockedReason,
        'A tentativa anterior usando GPU Vulkan foi interrompida inesperadamente. O app voltou para CPU por segurança.',
      );
      await db.setSetting(ComputeSettingsKeys.vulkanLoadSentinel, '');
      return const InferenceComputeConfig(
        mode: ComputeBackendMode.cpu,
        gpuLayers: 0,
      );
    }
    return InferenceComputeConfig.fromSettings(settings);
  }

  /// Ensures the active installed GGUF model is loaded in memory.
  /// Returns `null` when ready, or a user-facing error message in Portuguese.
  Future<String?> ensureActiveModelLoaded({
    int? contextLength,
    FutureOr<void> Function(ChatStatus status)? onStatusChange,
  }) async {
    final activeId =
        await db.getSetting('active_model_id') ?? 'qwen3-1.7b-q4km';
    final installed = await db.getInstalledModel(activeId);
    final fileExists =
        installed != null && File(installed.path).existsSync();

    if (installed == null ||
        installed.status != InstalledModelStatus.ready ||
        !fileExists) {
      return 'Nenhum modelo local instalado. Abra o menu ⋮ → "Trocar modelo" (ou volte à tela inicial) para baixar um modelo GGUF antes de conversar.';
    }

    final ctx = contextLength ??
        (int.tryParse(await db.getSetting('context_length') ?? '') ?? 4096);
    final computeConfig = await _resolveComputeConfigWithSentinel();
    final targetSignature = '${computeConfig.signature}:ctx=$ctx';

    if (engine.isLoaded &&
        engine.loadedModelPath == installed.path &&
        engine.loadedConfigSignature == targetSignature) {
      return null;
    }

    _status = ChatStatus.loadingModel;
    await onStatusChange?.call(_status);

    final usesVulkan = computeConfig.mode != ComputeBackendMode.cpu &&
        computeConfig.gpuLayers != 0;
    if (usesVulkan) {
      await db.setSetting(
        ComputeSettingsKeys.vulkanLoadSentinel,
        '$activeId|${computeConfig.signature}|${DateTime.now().toIso8601String()}',
      );
    }

    try {
      await engine.load(
        installed.path,
        contextLength: ctx,
        computeConfig: computeConfig,
      );
      if (usesVulkan) {
        await db.setSetting(ComputeSettingsKeys.vulkanLoadSentinel, '');
      }
      _status = ChatStatus.idle;
      await onStatusChange?.call(_status);
      return null;
    } on LoriException catch (e) {
      if (usesVulkan) {
        await db.setSetting(ComputeSettingsKeys.vulkanLoadSentinel, '');
      }
      _status = ChatStatus.error;
      await onStatusChange?.call(_status);
      return e.messagePt;
    } catch (e) {
      if (usesVulkan) {
        await db.setSetting(ComputeSettingsKeys.vulkanLoadSentinel, '');
      }
      _status = ChatStatus.error;
      await onStatusChange?.call(_status);
      return 'Erro ao carregar o modelo local: $e';
    }
  }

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
    _stopRequested = false;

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

      Future<void> notifyUi([ChatStatus? explicitStatus]) async {
        final statusToReport = explicitStatus ?? _status;
        if (onUpdate != null) {
          final current = await db.getMessagesForConversation(conversationId);
          onUpdate(current, statusToReport);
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

      // 3. Free conversation via real LLM Engine (load active model if needed)
      final customPersona = await db.getSetting('custom_persona');
      final temp =
          double.tryParse(await db.getSetting('temperature') ?? '') ?? 0.6;
      final maxCtx =
          int.tryParse(await db.getSetting('context_length') ?? '') ?? 4096;
      final maxNew =
          int.tryParse(await db.getSetting('max_new_tokens') ?? '') ?? 1024;

      final loadError = await ensureActiveModelLoaded(
        contextLength: maxCtx,
        onStatusChange: (s) async {
          _status = s;
          await notifyUi(s);
        },
      );
      if (loadError != null) {
        await db.insertMessage(
          conversationId: conversationId,
          role: MessageRole.assistant,
          content: loadError,
          status: MessageStatus.error,
        );
        await db.updateMessage(id: userMsg.id, status: MessageStatus.done);
        _status = ChatStatus.error;
        await notifyUi();
        return;
      }

      _status = ChatStatus.generating;

      final recentTasks = await db.listTasks();
      final taskContextBuffer = StringBuffer();
      if (recentTasks.isNotEmpty) {
        taskContextBuffer.writeln(
          'Tarefas cadastradas do usuário (use estes títulos exatos ao emitir tools de tarefa):',
        );
        for (final t in recentTasks.take(15)) {
          taskContextBuffer.writeln('- #${t.id} "${t.title}" [${t.status.labelPt}]');
        }
      }

      final combinedCustomAddition = [
        if (customPersona != null && customPersona.trim().isNotEmpty)
          customPersona.trim(),
        if (taskContextBuffer.isNotEmpty) taskContextBuffer.toString().trim(),
      ].join('\n\n');

      final builder = PromptBuilder(
        personaProvider: PersonaProvider(
          customAddition:
              combinedCustomAddition.isEmpty ? null : combinedCustomAddition,
        ),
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
      try {
        await for (final token in engine.generate(
          turns,
          GenerationParams(
            temperature: temp,
            maxNewTokens: maxNew,
          ),
        )) {
          buffer.write(token);
          final partial = buffer.toString();
          // Do not flash raw <tool>/<tool_call> XML tags while streaming.
          if (!_looksLikeToolMarkup(partial)) {
            await db.updateMessage(
              id: assistantPlaceholder.id,
              content: partial,
            );
            await notifyUi();
          }
        }
      } on LoriException catch (e) {
        await db.updateMessage(
          id: assistantPlaceholder.id,
          content: buffer.isNotEmpty ? buffer.toString() : e.messagePt,
          status: MessageStatus.error,
        );
        await db.updateMessage(id: userMsg.id, status: MessageStatus.done);
        _status = ChatStatus.error;
        await notifyUi();
        return;
      }

      final finalOutput = buffer.toString().trim();

      // Check if the LLM emitted a `<tool>{...}</tool>` / `<tool_call>` fallback
      final fallbackTool =
          await actionRouter.tryHandleLlmToolCall(finalOutput);
      if (fallbackTool.handled && fallbackTool.responseText != null) {
        await db.updateMessage(
          id: assistantPlaceholder.id,
          content: fallbackTool.responseText!,
          status: MessageStatus.done,
          quickReplies: fallbackTool.quickReplies,
          pendingAction: fallbackTool.pendingAction,
        );
      } else if (!_stopRequested &&
          _isTaskDeletionClaimOrIntent(
            userText: displayUserText,
            llmText: finalOutput,
          )) {
        // Anti-hallucination guard: never let the LLM claim a task was deleted
        // in plain text without an actual SQLite delete/disambiguation step.
        final recovered = await actionRouter.recoverTaskDeletionFromContext(
          userText: displayUserText,
          llmText: finalOutput,
        );
        final responseText = recovered?.responseText ??
            'Não consegui identificar qual tarefa excluir. Nenhuma tarefa foi removida.';
        await db.updateMessage(
          id: assistantPlaceholder.id,
          content: responseText,
          status: MessageStatus.done,
          quickReplies: recovered?.quickReplies ?? const [],
          pendingAction: recovered?.pendingAction,
        );
      } else {
        final textToSave = finalOutput.isNotEmpty
            ? finalOutput
            : (_stopRequested
                ? '(Geração interrompida)'
                : 'Não consegui gerar uma resposta para isso. Tente reformular sua pergunta.');
        await db.updateMessage(
          id: assistantPlaceholder.id,
          content: textToSave,
          status: finalOutput.isNotEmpty || _stopRequested
              ? MessageStatus.done
              : MessageStatus.error,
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
    _stopRequested = true;
    await engine.stop();
    _status = ChatStatus.idle;
  }

  static bool _looksLikeToolMarkup(String text) {
    final trimmed = text.trimLeft().toLowerCase();
    return trimmed.startsWith('<tool') ||
        trimmed.contains('<tool>') ||
        trimmed.contains('<tool_call>');
  }

  static bool _isTaskDeletionClaimOrIntent({
    required String userText,
    required String llmText,
  }) {
    final normLlm = normalizePtBr(llmText);
    final llmClaim = RegExp(
      r'\b(exclui|excluido|excluida|apaguei|apagado|apagada|removi|removido|removida|deletei|deletado|deletada)\b.*\btarefas?\b|\btarefas?\b.*\b(excluido|excluida|apagado|apagada|removido|removida|deletado|deletada)\b',
    ).hasMatch(normLlm);
    if (llmClaim) return true;

    final normUser = normalizePtBr(userText);
    return RegExp(
      r'\b(excluir|exclua|exclui|apagar|apague|apaga|deletar|delete|deleta|remover|remova|remove|tirar|tire|tira|descartar|descarte|eliminar|elimine)\b.*\btarefas?\b',
    ).hasMatch(normUser);
  }
}
