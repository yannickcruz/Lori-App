import 'package:flutter_test/flutter_test.dart';
import 'package:lori/domain/models/chat_models.dart';
import 'package:lori/domain/persona/persona_provider.dart';
import 'package:lori/domain/prompt_builder.dart';
import 'package:lori/engine/fake_engine.dart';

void main() {
  group('Phase 7 Persona & PromptBuilder Tests', () {
    test('PromptBuilder always keeps system prompt at index 0 even when history overflows budget', () {
      const builder = PromptBuilder();
      final longHistory = List.generate(30, (i) {
        return ChatMessageRecord(
          id: i + 1,
          conversationId: 1,
          role: i.isEven ? MessageRole.user : MessageRole.assistant,
          content: 'Mensagem longa número $i ' * 20,
          status: MessageStatus.done,
          createdAt: DateTime(2026, 11, 16, 10, i),
        );
      });

      final turns = builder.buildTurns(
        history: longHistory,
        newUserMessage: 'Nova pergunta final',
        maxContextTokens: 600,
        reservedGenerationTokens: 200,
      );

      expect(turns.first.role, MessageRole.system);
      expect(turns.first.content, contains('Você é a Lori'));
      expect(turns.last.role, MessageRole.user);
      expect(turns.last.content, 'Nova pergunta final');
      expect(turns.length, lessThan(longHistory.length));
    });

    test('Regression test: "Quem é você?" cites "Lori"', () async {
      final engine = FakeEngine(tokenDelay: Duration.zero);
      const builder = PromptBuilder(personaProvider: PersonaProvider());

      final turns = builder.buildTurns(
        history: const [],
        newUserMessage: 'Quem é você?',
      );

      final response = await engine
          .generate(turns, const GenerationParams())
          .join();

      expect(response, contains('Lori'));
    });
  });
}
