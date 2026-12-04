import '../domain/models/task_event_models.dart';

/// Normalizes Portuguese (Brazil) text by lowercasing, removing diacritics,
/// stripping punctuation and collapsing whitespace.
String normalizePtBr(String input) {
  final lower = input.toLowerCase();
  const diacriticsMap = <String, String>{
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };

  final sb = StringBuffer();
  for (int i = 0; i < lower.length; i++) {
    final ch = lower[i];
    sb.write(diacriticsMap[ch] ?? ch);
  }

  return sb
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9\s#_-]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Maps natural-language Brazilian Portuguese status phrases and canonical
/// tokens onto Lori's fixed [TaskStatus] enum.
abstract final class TaskStatusResolver {
  static const List<String> _notCompletedPhrases = [
    'not_completed',
    'notcompleted',
    'nao concluido',
    'nao concluida',
    'nao concluidos',
    'nao concluidas',
    'incompleto',
    'incompleta',
    'incompletos',
    'incompletas',
    'nao feito',
    'nao feita',
    'nao feitos',
    'nao feitas',
    'nao consegui',
    'nao fiz',
    'nao deu',
    'nao realizado',
    'nao realizada',
    'fracassado',
    'fracassada',
    'fracassados',
    'fracassadas',
    'fracasso',
    'fracassei',
    'fracassou',
    'falhou',
    'falha',
    'falhei',
    'abandonado',
    'abandonada',
    'desisti',
    'desistir',
    'perdido',
    'perdida',
    'nao entregue',
    'deixei de fazer',
    'sem sucesso',
    'cancelado',
    'cancelada',
  ];

  static const List<String> _inProgressPhrases = [
    'in_progress',
    'inprogress',
    'em andamento',
    'andamento',
    'em progresso',
    'pendente',
    'pendentes',
    'ativa',
    'ativo',
    'ativas',
    'ativos',
    'aberta',
    'aberto',
    'reabrir',
    'reabra',
    'reaberta',
    'reaberto',
    'retomar',
    'retome',
    'fazendo',
    'a fazer',
    'todo',
    'to-do',
    'desmarcar',
    'desmarque',
    'voltar',
    'nao terminei ainda',
  ];

  static const List<String> _donePhrases = [
    'done',
    'feito',
    'feita',
    'feitos',
    'feitas',
    'concluido',
    'concluida',
    'concluidos',
    'concluidas',
    'concluir',
    'conclua',
    'conclui',
    'finalizado',
    'finalizada',
    'finalizados',
    'finalizadas',
    'finalizar',
    'finalize',
    'finalizei',
    'terminado',
    'terminada',
    'terminados',
    'terminadas',
    'terminar',
    'termine',
    'terminei',
    'pronto',
    'pronta',
    'prontos',
    'prontas',
    'completo',
    'completa',
    'completos',
    'completas',
    'completado',
    'completada',
    'completar',
    'complete',
    'completei',
    'realizado',
    'realizada',
    'realizei',
    'cumprido',
    'cumprida',
    'resolvido',
    'resolvida',
    'entregue',
    'ja fiz',
    'fiz',
    'acabei',
    'acabado',
    'acabada',
    'dar baixa',
    'baixar',
    'riscar',
    'ticar',
    'ok',
  ];

  /// Resolves a raw status string (natural PT-BR or canonical key) to a
  /// [TaskStatus], or `null` if no recognized status expression is found.
  ///
  /// Negative expressions (`notCompleted`) are always checked before positive
  /// expressions (`done`) so phrases like "não concluído" never match "concluído".
  static TaskStatus? parse(String raw) {
    final norm = normalizePtBr(raw);
    if (norm.isEmpty) return null;

    if (_matchesAnyPhrase(norm, _notCompletedPhrases)) {
      return TaskStatus.notCompleted;
    }
    if (_matchesAnyPhrase(norm, _inProgressPhrases)) {
      return TaskStatus.inProgress;
    }
    if (_matchesAnyPhrase(norm, _donePhrases)) {
      return TaskStatus.done;
    }
    return null;
  }

  static bool _matchesAnyPhrase(String normalized, List<String> phrases) {
    for (final phrase in phrases) {
      final escaped = RegExp.escape(phrase);
      if (RegExp('(?:^|\\s)$escaped(?=\$|\\s)').hasMatch(normalized)) {
        return true;
      }
    }
    return false;
  }
}

/// Fuzzy PT-BR matcher that locates existing [TaskItem] records from user
/// queries (supporting accents, partial substrings, IDs and stopword removal).
abstract final class TaskMatcher {
  static const Set<String> _stopwords = {
    'a',
    'o',
    'as',
    'os',
    'de',
    'do',
    'da',
    'dos',
    'das',
    'para',
    'pra',
    'com',
    'em',
    'no',
    'na',
    'nos',
    'nas',
    'um',
    'uma',
    'uns',
    'umas',
    'tarefa',
    'tarefas',
    'minha',
    'minhas',
    'meu',
    'meus',
    'essa',
    'esse',
    'esta',
    'este',
    'aquela',
    'aquele',
    'por',
    'favor',
    'pfv',
    'pls',
    'lori',
    'lista',
    'historico',
    'mim',
  };

  /// Finds matching tasks in [tasks] ordered by relevance.
  ///
  /// When [preferredStatus] is supplied and at least one match has that status,
  /// only matches with [preferredStatus] are returned. Similarly, when
  /// [preferArchived] is `true`, archived tasks are prioritized if present.
  static List<TaskItem> findMatches(
    List<TaskItem> tasks,
    String rawQuery, {
    TaskStatus? preferredStatus,
    bool preferArchived = false,
  }) {
    if (tasks.isEmpty) return const [];
    // Strip prompt-injected status brackets like "[Em Andamento]" before matching.
    final strippedQuery = rawQuery
        .replaceAll(RegExp(r'\[[^\]]+\]'), ' ')
        .replaceAll('"', ' ')
        .replaceAll("'", ' ')
        .trim();
    final norm = normalizePtBr(strippedQuery);
    if (norm.isEmpty) return const [];

    // 1. Explicit numeric ID reference ("#2", "tarefa 2", or "#2 Comprar pão")
    final idMatch =
        RegExp(r'^(?:#|tarefa\s+#?)(\d+)(?:\s+.*)?$').firstMatch(norm);
    if (idMatch != null) {
      final id = int.tryParse(idMatch.group(1)!);
      if (id != null) {
        final byId = tasks.where((t) => t.id == id).toList();
        if (byId.isNotEmpty) return byId;
      }
    }

    final cleanQuery = _stripLeadingGenericTaskWords(norm);
    if (cleanQuery.isEmpty) return const [];

    // 2. Exact normalized title match
    final exactMatches = tasks
        .where((t) => normalizePtBr(t.title) == cleanQuery)
        .toList();
    if (exactMatches.isNotEmpty) {
      return _applyStatusPreference(
        exactMatches,
        preferredStatus: preferredStatus,
        preferArchived: preferArchived,
      );
    }

    // 3. Normalized substring match
    final substringMatches = tasks.where((t) {
      final normTitle = normalizePtBr(t.title);
      if (normTitle.contains(cleanQuery)) return true;
      if (normTitle.length >= 3 && cleanQuery.contains(normTitle)) return true;
      return false;
    }).toList();
    if (substringMatches.isNotEmpty) {
      return _applyStatusPreference(
        substringMatches,
        preferredStatus: preferredStatus,
        preferArchived: preferArchived,
      );
    }

    // 4. Significant token overlap match
    final queryTokens = _significantTokens(cleanQuery);
    if (queryTokens.isEmpty) return const [];

    final scored = <({TaskItem task, double score})>[];
    for (final task in tasks) {
      final titleTokens = _significantTokens(normalizePtBr(task.title));
      if (titleTokens.isEmpty) continue;

      int hits = 0;
      for (final qt in queryTokens) {
        final matched = titleTokens.any(
          (tt) => tt == qt || (qt.length >= 4 && tt.contains(qt)),
        );
        if (matched) hits++;
      }

      if (hits == 0) continue;
      final ratio = hits / queryTokens.length;
      if (hits == queryTokens.length || ratio >= 0.6) {
        scored.add((task: task, score: ratio));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    final tokenMatches = scored.map((e) => e.task).toList();
    return _applyStatusPreference(
      tokenMatches,
      preferredStatus: preferredStatus,
      preferArchived: preferArchived,
    );
  }

  static String _stripLeadingGenericTaskWords(String norm) {
    return norm
        .replaceFirst(
          RegExp(r'^(?:a\s+|minha\s+|essa\s+|esta\s+|aquela\s+)?tarefa\s+'),
          '',
        )
        .trim();
  }

  static List<String> _significantTokens(String norm) {
    return norm
        .split(' ')
        .where((t) => t.isNotEmpty && !_stopwords.contains(t))
        .toList();
  }

  static List<TaskItem> _applyStatusPreference(
    List<TaskItem> matches, {
    TaskStatus? preferredStatus,
    bool preferArchived = false,
  }) {
    if (matches.length <= 1) return matches;

    if (preferredStatus != null) {
      final preferred =
          matches.where((t) => t.status == preferredStatus).toList();
      if (preferred.isNotEmpty) return preferred;
    }

    if (preferArchived) {
      final archived = matches.where((t) => t.status.isArchived).toList();
      if (archived.isNotEmpty) return archived;
    }

    return matches;
  }
}
