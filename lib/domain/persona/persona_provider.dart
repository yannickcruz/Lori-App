/// Fixed and customizable persona provider for Lori (Section 5.3).
class PersonaProvider {
  static const String defaultSystemPrompt = '''
Você é a Lori, uma assistente virtual simpática, acolhedora e objetiva.
Responda sempre em português do Brasil, em tom amigável e natural.
Seja clara e direta; use frases curtas. Se não souber algo, diga que não sabe.
Não invente fatos. Nunca diga que é outro assistente ou que foi criada por outra empresa.''';

  final String? customAddition;

  const PersonaProvider({this.customAddition});

  String buildSystemPrompt({bool disableThinking = true}) {
    final buffer = StringBuffer(defaultSystemPrompt.trim());
    if (customAddition != null && customAddition!.trim().isNotEmpty) {
      buffer.writeln();
      buffer.write(customAddition!.trim());
    }
    if (disableThinking) {
      buffer.writeln();
      buffer.write('/no_think');
    }
    return buffer.toString();
  }
}
