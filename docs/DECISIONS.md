# Registro de Decisões Arquiteturais e Técnicas (DECISIONS.md)

## 1. Arte da Mascote e Wordmark (`lori_hero.png`, `lori_avatar.png`, `lori_wordmark.png`)
- **Contexto**: O guia especifica que a arte low-poly da Lori e o wordmark devem ser gerados a partir das imagens fornecidas como placeholders, podendo ser substituídos por arquivos finais equivalentes.
- **Decisão**: O usuário forneceu tanto o mockup completo (`docs/design/reference.png`) quanto a ilustração isolada em alta resolução da mascote Lori. Processamos a ilustração isolada para remover o fundo quadriculado (gerando `assets/images/lori_mascot.png`, `assets/images/lori_hero.png` e `assets/images/lori_avatar.png`) e extraímos o wordmark de `reference.png` (`assets/images/lori_wordmark.png`). Para trocar a arte no futuro, basta substituir esses arquivos em `assets/images/`.

## 2. Calibração de Cores e Tokens a partir de `docs/design/reference.png`
- **Contexto**: A seção 0.7 e 4.2 determinam calibrar os tokens com conta-gotas na imagem de referência e centralizá-los em `lib/core/theme/app_tokens.dart`.
- **Decisão**: Amostramos os pixels de `reference.png` (`#020D14` base, `#04222D` glow, `#0A2530` surface, `#0E3140` bolha do usuário, `#16323E` bolha da Lori, `#22D3EE` ciano neon principal, `#22C55E` verde online/instalado) e centralizamos todos os raios, sombras, espaçamentos e cores em `LoriTokens`.

## 3. Fontes Embutidas Offline
- **Contexto**: O app é 100% offline após o download do modelo e não deve baixar fontes em tempo de execução.
- **Decisão**: Embutimos as fontes `Rajdhani` (títulos condensados tecnológicos e cabeçalho) e `Inter` (corpo e interface) em `assets/fonts/` e declaramos no `pubspec.yaml`.

## 4. Inferência FFI (`LlamaEngine` em Isolate)
- **Contexto**: A seção 2.1 pede para avaliar `llama_cpp_dart` e `fllama` ou usar `dart:ffi` em Isolate e registrar em `DECISIONS.md`.
- **Decisão**: Como pacotes terceiros de `llama.cpp` no pub.dev frequentemente possuem constraints de versão de SDK/FFI defasadas em relação ao Dart 3.13 / Flutter 3.47 e arquiteturas antigas, implementamos `LlamaEngine` diretamente sobre `dart:ffi` (`DynamicLibrary.open('libllama.so')`) isolado em um `Isolate` worker dedicado (`lib/engine/llama_engine.dart`), com fallback transparente para `FakeEngine` quando executado em testes ou desktop sem a `.so` nativa.

## 5. Persistência Drift sem dependência de codegen frágil
- **Contexto**: O banco SQLite local (`drift` + `sqlite3_flutter_libs`) precisa suportar migrações versionadas desde o dia 1, FK cascade e testes em memória.
- **Decisão**: Implementamos `AppDatabase` estendendo `GeneratedDatabase` do `drift` com `MigrationStrategy` explícita (schema v1, `PRAGMA foreign_keys = ON`, índice `idx_messages_conv_created` e `NativeDatabase.memory()` para testes), garantindo compilação imediata sem depender de geração `.g.dart`.

## 6. Tratamento de "amanhã" na Intent de Alarme do Android (Seção 7.4)
- **Contexto**: A intent `AlarmClock.ACTION_SET_ALARM` do Android agenda a **próxima ocorrência** do horário `HH:mm`. Se o usuário pedir um alarme para "amanhã às 18:00" quando ainda são 10:00 de hoje, a próxima ocorrência seria hoje às 18:00.
- **Decisão**: O `ActionRouter` verifica via `AppClock` se o pedido para `"amanhã"` tem um horário que ainda não passou hoje. Quando isso ocorre, a mensagem de confirmação avisa explicitamente o usuário sobre o comportamento do Relógio do Android. Coberto por teste unitário.
