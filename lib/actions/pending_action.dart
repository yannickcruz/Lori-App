import 'dart:convert';

class PendingAction {
  final String tool;
  final Map<String, dynamic> args;
  final String step;

  const PendingAction({
    required this.tool,
    required this.args,
    required this.step,
  });

  factory PendingAction.fromJson(Map<String, dynamic> json) {
    return PendingAction(
      tool: json['tool'] as String,
      args: Map<String, dynamic>.from(json['args'] as Map? ?? const {}),
      step: json['step'] as String? ?? 'confirm',
    );
  }

  Map<String, dynamic> toJson() => {
        'tool': tool,
        'args': args,
        'step': step,
      };

  String toJsonString() => jsonEncode(toJson());

  static PendingAction? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return PendingAction.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

class ActionRouteResult {
  final bool handled;
  final String? responseText;
  final List<String> quickReplies;
  final PendingAction? pendingAction;

  const ActionRouteResult({
    required this.handled,
    this.responseText,
    this.quickReplies = const [],
    this.pendingAction,
  });

  static const ActionRouteResult unhandled = ActionRouteResult(handled: false);
}
