import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../actions/pending_action.dart';
import '../../actions/tools/lori_tools.dart';
import '../../core/di/app_providers.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../data/telemetry/device_telemetry_service.dart';
import '../../domain/chat_service.dart';
import '../../domain/models/catalog_model.dart';
import '../../domain/models/chat_models.dart';
import '../../domain/prompt_builder.dart';
import '../../domain/timer_service.dart';
import '../../engine/compute_config.dart';
import '../shared_widgets/chat_widgets.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';
import 'widgets/chat_stats_bar.dart';

class ChatScreen extends ConsumerStatefulWidget {
  /// Optional initial messages for static/golden preview mode.
  final List<ChatMessageRecord>? initialPreviewMessages;
  final VoidCallback? onBackOverride;

  const ChatScreen({
    super.key,
    this.initialPreviewMessages,
    this.onBackOverride,
  });

  /// Exact conversation from `docs/design/reference.png` (Section 6 Fase 2 & 7.5).
  static List<ChatMessageRecord> buildReferenceSampleMessages() {
    final seedTime = DateTime(2026, 11, 16, 9, 41);
    return [
      ChatMessageRecord(
        id: 1,
        conversationId: 1,
        role: MessageRole.user,
        content: 'Definir um alarme para amanhã às 7 da manhã',
        status: MessageStatus.done,
        createdAt: seedTime,
      ),
      ChatMessageRecord(
        id: 2,
        conversationId: 1,
        role: MessageRole.assistant,
        content:
            'Beleza! Vou configurar um alarme para amanhã, às 07:00.\n\n'
            'Você gostaria de usar o som padrão do sistema?',
        status: MessageStatus.done,
        quickReplies: const ['✓ Sim', '✕ Não'],
        pendingAction: const PendingAction(
          tool: 'set_alarm',
          step: 'confirm_sound',
          args: {'hour': 7, 'minute': 0, 'dayLabel': 'amanhã'},
        ),
        createdAt: seedTime,
      ),
    ];
  }

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  int? _conversationId;
  List<ChatMessageRecord> _messages = const [];
  ChatStatus _chatStatus = ChatStatus.idle;
  bool _hasModelInstalled = false;
  LoriTimerStatus _lastTimerStatus = LoriTimerStatus.idle;
  late final LoriTimerService _timerService;

  @override
  void initState() {
    super.initState();
    _timerService = ref.read(loriTimerServiceProvider);
    _timerService.addListener(_onTimerChanged);
    if (widget.initialPreviewMessages != null) {
      _messages = widget.initialPreviewMessages!;
      _hasModelInstalled = true;
    } else {
      _messages = const [];
      _initConversationFromDb();
    }
    _refreshChatStatsState();
  }

  void _onTimerChanged() {
    if (!mounted) return;
    final status = _timerService.state.status;
    if (status == LoriTimerStatus.finished &&
        _lastTimerStatus != LoriTimerStatus.finished) {
      SystemSound.play(SystemSoundType.alert);
      HapticFeedback.heavyImpact();
    }
    _lastTimerStatus = status;
  }

  Future<void> _initConversationFromDb() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final conv = await db.ensureInitialConversation();
      final msgs = await db.getMessagesForConversation(conv.id);
      if (!mounted) return;
      setState(() {
        _conversationId = conv.id;
        _messages = msgs;
        _isNearBottom = true;
      });
      _scrollToBottom(force: true, animated: false);
      await _refreshModelStateAndPreload();
    } catch (_) {}
  }

  Future<void> _refreshModelStateAndPreload() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final activeId =
          await db.getSetting('active_model_id') ?? 'qwen3-1.7b-q4km';
      final installed = await db.getInstalledModel(activeId);
      final readyOnDisk = installed != null &&
          installed.status == InstalledModelStatus.ready &&
          File(installed.path).existsSync();

      if (!mounted) return;
      setState(() {
        _hasModelInstalled = readyOnDisk;
      });

      if (readyOnDisk) {
        final chatService = ref.read(chatServiceProvider);
        final err = await chatService.ensureActiveModelLoaded(
          onStatusChange: (status) {
            if (!mounted) return;
            setState(() => _chatStatus = status);
          },
        );
        if (!mounted) return;
        final loadResult = ref.read(llmEngineProvider).lastLoadResult;
        final blockedReason =
            await db.getSetting('vulkan_blocked_reason');
        if (!mounted) return;
        final String? bannerMsg = (blockedReason != null &&
                blockedReason.trim().isNotEmpty)
            ? blockedReason.trim()
            : (loadResult?.fallbackTriggered == true
                ? loadResult?.fallbackReasonPt
                : null);

        if (err != null) {
          setState(() {
            _chatStatus = ChatStatus.error;
            _fallbackBannerPt = bannerMsg;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(err)),
          );
        } else {
          setState(() {
            _chatStatus = ChatStatus.idle;
            _fallbackBannerPt = bannerMsg;
          });
        }
      }
      await _refreshChatStatsState();
    } catch (_) {}
  }

  Future<void> _refreshChatStatsState() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final settings = await db.getAllSettings();
      final showStats =
          (settings[ComputeSettingsKeys.showChatStats] ?? 'false')
                  .toLowerCase() ==
              'true';

      String modelDisplay = 'Sem modelo';
      if (_hasModelInstalled) {
        final activeId =
            settings['active_model_id'] ?? 'qwen3-1.7b-q4km';
        String baseName = activeId;
        try {
          final catalog =
              await ref.read(catalogRepositoryProvider).loadCatalog();
          final found = catalog.findById(activeId);
          if (found != null) {
            baseName = found.displayName;
          }
        } catch (_) {}

        final engine = ref.read(llmEngineProvider);
        final backend = engine.lastLoadResult?.effectiveBackend;
        if (engine.isLoaded && backend != null && backend.isNotEmpty) {
          modelDisplay = '$baseName ($backend)';
        } else if (engine.isLoaded) {
          modelDisplay = baseName;
        } else {
          modelDisplay = '$baseName (aguard.)';
        }
      }

      if (!showStats) {
        _statsTimer?.cancel();
        _statsTimer = null;
        if (!mounted) return;
        setState(() {
          _showChatStats = false;
          _activeModelDisplay = modelDisplay;
        });
        return;
      }

      final telemetry =
          await ref.read(deviceTelemetryServiceProvider).getSnapshot();
      if (!mounted) return;
      setState(() {
        _showChatStats = true;
        _telemetrySnapshot = telemetry;
        _activeModelDisplay = modelDisplay;
      });

      _statsTimer ??= Timer.periodic(
        const Duration(seconds: 4),
        (_) => _refreshTelemetryOnly(),
      );
    } catch (_) {}
  }

  Future<void> _refreshTelemetryOnly() async {
    if (!mounted || !_showChatStats) return;
    try {
      final telemetry =
          await ref.read(deviceTelemetryServiceProvider).getSnapshot();
      if (!mounted) return;
      setState(() => _telemetrySnapshot = telemetry);
    } catch (_) {}
  }

  @override
  void dispose() {
    _statsTimer?.cancel();
    _statsTimer = null;
    _timerService.removeListener(_onTimerChanged);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _showChatStats = false;
  DeviceTelemetrySnapshot? _telemetrySnapshot;
  String _activeModelDisplay = 'Sem modelo';
  Timer? _statsTimer;
  String? _fallbackBannerPt;
  bool _fallbackDismissed = false;
  bool _isNearBottom = true;

  void _scrollToBottom({bool force = true, bool animated = true}) {
    if (!force && !_isNearBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      if (animated) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _scrollController.jumpTo(0.0);
      }
      if (!_isNearBottom && mounted) {
        setState(() => _isNearBottom = true);
      }
    });
  }

  Future<void> _handleSendText(String text, {bool isQuickReply = false}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    if (!isQuickReply) {
      _inputController.clear();
    }

    if (_conversationId == null) {
      final db = ref.read(appDatabaseProvider);
      final conv = await db.ensureInitialConversation();
      _conversationId = conv.id;
    }

    final chatService = ref.read(chatServiceProvider);
    await chatService.sendMessage(
      conversationId: _conversationId!,
      text: trimmed,
      isQuickReply: isQuickReply,
      onUpdate: (updatedMessages, status) {
        if (!mounted) return;
        setState(() {
          _messages = updatedMessages;
          _chatStatus = status;
        });
        _scrollToBottom();
      },
    );
    await _refreshChatStatsState();
  }

  Future<void> _startNewConversation() async {
    final db = ref.read(appDatabaseProvider);
    final activeModel =
        await db.getSetting('active_model_id') ?? 'qwen3-1.7b-q4km';
    final conv = await db.createConversation(
      title: 'Nova conversa',
      modelId: activeModel,
    );
    if (!mounted) return;
    setState(() {
      _conversationId = conv.id;
      _messages = const [];
    });
  }

  Future<void> _clearCurrentConversation() async {
    if (_conversationId == null) return;
    final db = ref.read(appDatabaseProvider);
    await db.clearConversationMessages(_conversationId!);
    if (!mounted) return;
    setState(() {
      _messages = const [];
    });
  }

  Future<void> _showConversationHistorySheet() async {
    final db = ref.read(appDatabaseProvider);
    final conversations = await db.listConversations();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: LoriTokens.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('HISTÓRICO DE CONVERSAS'),
                const SizedBox(height: 12),
                if (conversations.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Nenhuma conversa salva.',
                      style: LoriTypography.messageBody,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: conversations.length,
                      separatorBuilder: (_, _) => const Divider(
                        color: LoriTokens.borderSubtle,
                        height: 1,
                      ),
                      itemBuilder: (_, index) {
                        final item = conversations[index];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            item.title,
                            style: LoriTypography.tileLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            DateFormat('dd/MM HH:mm').format(item.updatedAt),
                            style: LoriTypography.messageTime,
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: LoriTokens.accent,
                          ),
                          onTap: () async {
                            Navigator.of(ctx).pop();
                            final msgs =
                                await db.getMessagesForConversation(item.id);
                            if (!mounted) return;
                            setState(() {
                              _conversationId = item.id;
                              _messages = msgs;
                              _isNearBottom = true;
                            });
                            _scrollToBottom(force: true, animated: false);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showTimerBottomSheet() async {
    int selectedMinutes = 5;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: LoriTokens.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionTitle('INICIAR TIMER'),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [1, 3, 5, 10, 15, 30].map((m) {
                        final selected = selectedMinutes == m;
                        return ChoiceChip(
                          label: Text('$m min'),
                          selected: selected,
                          selectedColor: LoriTokens.accent.withValues(alpha: 0.25),
                          backgroundColor: LoriTokens.surface,
                          labelStyle: TextStyle(
                            color: selected
                                ? LoriTokens.accent
                                : LoriTokens.textPrimary,
                          ),
                          onSelected: (_) =>
                              setModalState(() => selectedMinutes = m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    NeonOutlinedButton(
                      label: 'Iniciar timer de $selectedMinutes min',
                      icon: Icons.timer_outlined,
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _handleSendText('timer de $selectedMinutes minutos');
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showCalculatorBottomSheet() async {
    final exprController = TextEditingController();
    String? resultText;
    const calc = CalculatorTool();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: LoriTokens.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('CALCULADORA RÁPIDA'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: exprController,
                    style: LoriTypography.messageBody,
                    decoration: InputDecoration(
                      hintText: 'Ex: 15% de 240 ou (45 * 3) + 10',
                      hintStyle: LoriTypography.inputHint,
                      filled: true,
                      fillColor: LoriTokens.surfaceInputInner,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide:
                            const BorderSide(color: LoriTokens.borderAccent),
                      ),
                    ),
                    onChanged: (val) {
                      setModalState(() {
                        resultText = calc.evaluatePtBr(val);
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  if (resultText != null)
                    Text(
                      '= $resultText',
                      style: LoriTypography.chatHeaderName.copyWith(fontSize: 24),
                    ),
                  const SizedBox(height: 12),
                  NeonOutlinedButton(
                    label: 'Enviar para o chat',
                    icon: Icons.send_rounded,
                    onPressed: () {
                      final expr = exprController.text.trim();
                      Navigator.of(ctx).pop();
                      if (expr.isNotEmpty) {
                        _handleSendText('quanto é $expr');
                      }
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showMoreBottomSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: LoriTokens.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.add_comment_outlined, color: LoriTokens.accent),
                title: const Text('Nova conversa', style: LoriTypography.tileLabel),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startNewConversation();
                },
              ),
              ListTile(
                leading: const Icon(Icons.history_rounded, color: LoriTokens.accent),
                title: const Text('Histórico', style: LoriTypography.tileLabel),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showConversationHistorySheet();
                },
              ),
              ListTile(
                leading: const Icon(Icons.settings_rounded, color: LoriTokens.accent),
                title: const Text('Configurações', style: LoriTypography.tileLabel),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push('/settings').then((_) async {
                    await _refreshModelStateAndPreload();
                    await _refreshChatStatsState();
                  });
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded, color: LoriTokens.accent),
                title: const Text('Sobre o Lori', style: LoriTypography.tileLabel),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push('/about');
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 80;

    return LoriScaffold(
      body: Column(
        children: [
          // 1. Header
          _buildHeader(context),
          const Divider(
            height: 1,
            thickness: 1,
            color: LoriTokens.borderSubtle,
          ),

          // 1b. Compact opt-in telemetry & chat stats header
          if (_showChatStats) _buildStatsHeader(),

          // 2. Discrete banner if no GGUF model is downloaded yet
          if (!_hasModelInstalled) _buildNoModelBanner(),

          // 2b. Live controllable timer banner when a Lori timer is active/paused/finished
          _buildActiveTimerBanner(),

          // 2c. Discrete banner when Vulkan fell back to CPU
          if (_fallbackBannerPt != null && !_fallbackDismissed)
            _buildComputeFallbackBanner(_fallbackBannerPt!),

          // 3. Message list
          Expanded(
            child: _messages.isEmpty
                ? (_hasModelInstalled
                    ? _buildEmptyChatState()
                    : _buildNoModelCta())
                : Stack(
                    children: [
                      NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          if (notification.depth != 0) return false;
                          if (notification is ScrollUpdateNotification ||
                              notification is ScrollEndNotification) {
                            final nearBottom =
                                notification.metrics.pixels <= 120.0;
                            if (nearBottom != _isNearBottom && mounted) {
                              setState(() => _isNearBottom = nearBottom);
                            }
                          }
                          return false;
                        },
                        child: ListView.separated(
                          controller: _scrollController,
                          reverse: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: LoriTokens.screenPaddingH,
                            vertical: 16,
                          ),
                          itemCount: _messages.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 14),
                          itemBuilder: (context, index) {
                            final realIndex = _messages.length - 1 - index;
                            final msg = _messages[realIndex];
                            final timeStr =
                                DateFormat('HH:mm').format(msg.createdAt);
                            return MessageBubble(
                              content: msg.content,
                              timeLabel: timeStr,
                              isUser: msg.role == MessageRole.user,
                              isRead: msg.status == MessageStatus.done,
                              isTyping: _chatStatus == ChatStatus.generating &&
                                  realIndex == _messages.length - 1 &&
                                  msg.role == MessageRole.assistant,
                              quickReplies: msg.quickReplies,
                              onQuickReplyTap: (reply) =>
                                  _handleSendText(reply, isQuickReply: true),
                              onLongPress: () {
                                Clipboard.setData(
                                  ClipboardData(text: msg.content),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Mensagem copiada!'),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                      if (!_isNearBottom)
                        Positioned(
                          right: 16,
                          bottom: 12,
                          child: Material(
                            color: LoriTokens.surfaceInputInner,
                            shape: const CircleBorder(
                              side: BorderSide(color: LoriTokens.borderAccent),
                            ),
                            elevation: 4,
                            child: IconButton(
                              key: const Key('chat_scroll_to_bottom_button'),
                              tooltip: 'Ir para o fim da conversa',
                              icon: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: LoriTokens.accent,
                              ),
                              onPressed: () =>
                                  _scrollToBottom(force: true, animated: true),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),

          // 4. Input Bar + Bottom Shortcuts
          Padding(
            padding: const EdgeInsets.fromLTRB(
              LoriTokens.screenPaddingH,
              6,
              LoriTokens.screenPaddingH,
              10,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ChatInputBar(
                  controller: _inputController,
                  isGenerating: _chatStatus == ChatStatus.generating,
                  enabled: _chatStatus != ChatStatus.loadingModel,
                  onSend: () => _handleSendText(_inputController.text),
                  onStop: () => ref.read(chatServiceProvider).stopGeneration(),
                  onEmojiTap: () {
                    _inputController.text = '${_inputController.text}😊';
                    _inputController.selection = TextSelection.fromPosition(
                      TextPosition(offset: _inputController.text.length),
                    );
                  },
                ),
                if (!keyboardOpen) ...[
                  const SizedBox(height: 10),
                  QuickActionBar(
                    onAgendaTap: () => context.push('/agenda'),
                    onTasksTap: () => context.push('/tasks'),
                    onTimerTap: _showTimerBottomSheet,
                    onCalculatorTap: _showCalculatorBottomSheet,
                    onMoreTap: _showMoreBottomSheet,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsHeader() {
    int totalChatTokens = 0;
    int lastQuestionTokens = 0;
    for (final m in _messages) {
      final tok = PromptBuilder.estimateTokens(m.content);
      totalChatTokens += tok;
      if (m.role == MessageRole.user) {
        lastQuestionTokens = tok;
      }
    }

    final engine = ref.read(llmEngineProvider);
    final tps = engine.lastPerfMetrics?.evalTokensPerSec ??
        engine.lastTokensPerSecond;

    return ChatStatsBar(
      tokensPerSec: tps,
      totalChatTokens: totalChatTokens,
      lastQuestionTokens: lastQuestionTokens,
      telemetry: _telemetrySnapshot,
      modelLabel: _activeModelDisplay,
    );
  }

  Widget _buildComputeFallbackBanner(String message) {
    return Container(
      key: const Key('chat_compute_fallback_banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: LoriTokens.warning.withValues(alpha: 0.12),
        border: const Border(
          bottom: BorderSide(color: LoriTokens.borderSubtle, width: 1),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: LoriTokens.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.textPrimary,
                fontSize: 12,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: LoriTokens.textHint,
            ),
            onPressed: () async {
              setState(() => _fallbackDismissed = true);
              await ref
                  .read(appDatabaseProvider)
                  .setSetting('vulkan_blocked_reason', '');
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final loadResult = ref.read(llmEngineProvider).lastLoadResult;
    final (Color dotColor, String statusText) = switch (_chatStatus) {
      ChatStatus.loadingModel => (LoriTokens.warning, 'Carregando modelo…'),
      ChatStatus.generating => (LoriTokens.accent, 'Digitando…'),
      ChatStatus.error => (LoriTokens.danger, 'Erro na geração'),
      ChatStatus.idle => _hasModelInstalled
          ? (LoriTokens.success, 'Online • Modelo local')
          : (LoriTokens.offlineDot, 'Sem modelo'),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      child: Row(
        children: [
          IconButton(
            onPressed: widget.onBackOverride ??
                () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/');
                  }
                },
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: LoriTokens.accent,
              size: 25,
            ),
            tooltip: 'Voltar',
          ),
          const SizedBox(width: 2),
          const LoriAvatar(size: 50),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Lori', style: LoriTypography.chatHeaderName),
                const SizedBox(height: 2),
                Row(
                  children: [
                    StatusDot(color: dotColor, size: 8),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        statusText,
                        style: LoriTypography.ctaSubtitle.copyWith(
                          color: LoriTokens.textPrimary,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_hasModelInstalled &&
                        _chatStatus != ChatStatus.error &&
                        loadResult != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: const Key('chat_compute_backend_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: LoriTokens.surfaceInputInner,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: loadResult.isVulkanActive
                                ? LoriTokens.borderAccent
                                : LoriTokens.borderSubtle,
                          ),
                        ),
                        child: Text(
                          loadResult.compactBadgeLabel,
                          style: LoriTypography.messageTime.copyWith(
                            fontSize: 10.5,
                            color: loadResult.isVulkanActive
                                ? LoriTokens.accent
                                : LoriTokens.textHint,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            key: const Key('chat_header_menu_button'),
            icon: const Icon(
              Icons.more_vert_rounded,
              color: LoriTokens.textPrimary,
            ),
            color: LoriTokens.surfaceElevated,
            onSelected: (value) {
              switch (value) {
                case 'new':
                  _startNewConversation();
                case 'history':
                  _showConversationHistorySheet();
                case 'models':
                  context
                      .push('/models')
                      .then((_) => _refreshModelStateAndPreload());
                case 'response_length':
                  context
                      .push('/settings?section=response_length')
                      .then((_) => _refreshModelStateAndPreload());
                case 'clear':
                  _clearCurrentConversation();
                case 'settings':
                  context
                      .push('/settings')
                      .then((_) => _refreshModelStateAndPreload());
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'new', child: Text('Nova conversa')),
              PopupMenuItem(value: 'history', child: Text('Histórico')),
              PopupMenuItem(value: 'models', child: Text('Trocar modelo')),
              PopupMenuItem(
                key: Key('chat_menu_response_length'),
                value: 'response_length',
                child: Text('Aumentar tamanho da resposta'),
              ),
              PopupMenuItem(value: 'clear', child: Text('Limpar conversa')),
              PopupMenuItem(value: 'settings', child: Text('Configurações')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTimerBanner() {
    final timerService = ref.watch(loriTimerServiceProvider);
    return ListenableBuilder(
      listenable: timerService,
      builder: (context, _) {
        final state = timerService.state;
        if (state.status == LoriTimerStatus.idle) {
          return const SizedBox.shrink();
        }

        final isFinished = state.status == LoriTimerStatus.finished;
        final isPaused = state.status == LoriTimerStatus.paused;
        final statusLabel = isFinished
            ? 'Tempo esgotado!'
            : (isPaused ? 'Pausado' : 'Em andamento');
        final accentColor =
            isFinished ? LoriTokens.warning : LoriTokens.accent;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: LoriTokens.surface.withValues(alpha: 0.94),
            border: Border(
              bottom: BorderSide(
                color: accentColor.withValues(alpha: 0.45),
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.timer_outlined,
                color: accentColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isFinished
                          ? state.label
                          : '${state.formattedRemaining} • $statusLabel',
                      style: LoriTypography.tileLabel.copyWith(
                        color: LoriTokens.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (isFinished)
                      Text(
                        statusLabel,
                        style: LoriTypography.messageTime.copyWith(
                          color: LoriTokens.warning,
                        ),
                      ),
                  ],
                ),
              ),
              if (!isFinished) ...[
                TextButton(
                  onPressed: () {
                    if (isPaused) {
                      timerService.resume();
                    } else {
                      timerService.pause();
                    }
                  },
                  child: Text(isPaused ? 'Retomar' : 'Pausar'),
                ),
                TextButton(
                  onPressed: timerService.cancel,
                  child: Text(
                    'Encerrar',
                    style: TextStyle(color: LoriTokens.danger),
                  ),
                ),
              ] else
                TextButton(
                  onPressed: timerService.acknowledgeFinished,
                  child: const Text('Dispensar'),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNoModelBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: LoriTokens.surface.withValues(alpha: 0.9),
        border: const Border(
          bottom: BorderSide(color: LoriTokens.borderSubtle),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.download_for_offline_outlined,
            color: LoriTokens.accent,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Sem modelo GGUF instalado. Ações rápidas funcionam; baixe um modelo para conversar.',
              style: LoriTypography.messageTime.copyWith(
                color: LoriTokens.accentSoft,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 8),
          NeonOutlinedButton(
            label: 'Baixar',
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            onPressed: () => context
                .push('/models')
                .then((_) => _refreshModelStateAndPreload()),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyChatState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LoriAvatar(size: 72),
            const SizedBox(height: 16),
            const Text(
              'Olá! Sou a Lori.',
              style: LoriTypography.ctaTitle,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Como posso ajudar hoje?',
              style: LoriTypography.ctaSubtitle.copyWith(
                color: LoriTokens.accentSoft,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoModelCta() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.memory_rounded,
              color: LoriTokens.accent,
              size: 48,
            ),
            const SizedBox(height: 12),
            const Text(
              'Nenhum modelo instalado',
              style: LoriTypography.ctaTitle,
            ),
            const SizedBox(height: 6),
            const Text(
              'Baixe um modelo compacto para conversar offline com a Lori.',
              style: LoriTypography.ctaSubtitle,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            NeonOutlinedButton(
              label: 'Escolher modelo',
              onPressed: () => context
                  .push('/models')
                  .then((_) => _refreshModelStateAndPreload()),
            ),
          ],
        ),
      ),
    );
  }
}
