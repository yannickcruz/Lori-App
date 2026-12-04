import 'package:flutter_test/flutter_test.dart';
import 'package:lori/actions/task_semantics.dart';
import 'package:lori/domain/models/task_event_models.dart';

void main() {
  group('TaskStatusResolver semantic mapping', () {
    test('maps positive completion synonyms to TaskStatus.done', () {
      const doneCases = [
        'done',
        'Feito',
        'feita',
        'concluído',
        'concluida',
        'finalizada',
        'terminei',
        'já fiz',
        'pronta',
        'completa',
        'ok',
      ];
      for (final raw in doneCases) {
        expect(
          TaskStatusResolver.parse(raw),
          TaskStatus.done,
          reason: 'Expected "$raw" to resolve to TaskStatus.done',
        );
      }
    });

    test('maps negative expressions to TaskStatus.notCompleted before positive phrases', () {
      const notCompletedCases = [
        'not_completed',
        'Não concluído',
        'nao concluida',
        'não feita',
        'incompleta',
        'fracassou',
        'fracassada',
        'não consegui fazer',
        'abandonada',
        'cancelada',
      ];
      for (final raw in notCompletedCases) {
        expect(
          TaskStatusResolver.parse(raw),
          TaskStatus.notCompleted,
          reason: 'Expected "$raw" to resolve to TaskStatus.notCompleted',
        );
      }
    });

    test('maps active/reopen expressions to TaskStatus.inProgress', () {
      const inProgressCases = [
        'in_progress',
        'Em Andamento',
        'pendente',
        'reabrir',
        'em progresso',
        'ativa',
        'fazendo',
      ];
      for (final raw in inProgressCases) {
        expect(
          TaskStatusResolver.parse(raw),
          TaskStatus.inProgress,
          reason: 'Expected "$raw" to resolve to TaskStatus.inProgress',
        );
      }
    });
  });

  group('TaskMatcher fuzzy PT-BR lookup', () {
    final now = DateTime(2026, 12, 2, 9, 0);
    final tasks = [
      TaskItem(
        id: 1,
        title: 'Comprar pão',
        status: TaskStatus.done,
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      TaskItem(
        id: 2,
        title: 'Comprar pão',
        status: TaskStatus.inProgress,
        createdAt: now,
      ),
      TaskItem(
        id: 3,
        title: 'Revisar o relatório mensal',
        status: TaskStatus.inProgress,
        createdAt: now,
      ),
      TaskItem(
        id: 4,
        title: 'Estudar Flutter',
        status: TaskStatus.inProgress,
        createdAt: now,
      ),
      TaskItem(
        id: 5,
        title: 'Estudar Dart',
        status: TaskStatus.inProgress,
        createdAt: now,
      ),
    ];

    test('matches accent-insensitively and prioritizes preferredStatus', () {
      final activeBread = TaskMatcher.findMatches(
        tasks,
        'comprar pao',
        preferredStatus: TaskStatus.inProgress,
      );
      expect(activeBread.map((t) => t.id), [2]);

      final archivedBread = TaskMatcher.findMatches(
        tasks,
        'comprar pao',
        preferArchived: true,
      );
      expect(archivedBread.map((t) => t.id), [1]);
    });

    test('matches substrings and returns multiple candidates for disambiguation', () {
      final report = TaskMatcher.findMatches(tasks, 'relatorio');
      expect(report.map((t) => t.id), [3]);

      final study = TaskMatcher.findMatches(tasks, 'estudar');
      expect(study.map((t) => t.id), [4, 5]);
    });

    test('matches explicit numeric ID', () {
      final byId = TaskMatcher.findMatches(tasks, '#3');
      expect(byId.map((t) => t.id), [3]);

      final byInjectedPromptFormat = TaskMatcher.findMatches(
        tasks,
        '#3 "Revisar o relatório mensal" [Em Andamento]',
      );
      expect(byInjectedPromptFormat.map((t) => t.id), [3]);
    });
  });
}
