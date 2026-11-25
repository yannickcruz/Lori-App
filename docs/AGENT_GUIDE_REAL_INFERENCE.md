# AGENT_GUIDE — Correção da Inferência Real (Substituir `FakeEngine` por `llama.cpp` Real)

> **Objetivo:** Eliminar as respostas genéricas/fixas da Lori e conectar o aplicativo a uma inferência real de modelos `.gguf` locais no Android (`arm64-v8a` e `x86_64` para emulador), corrigindo também o fluxo de verificação/download/carregamento do modelo e a renderização de Markdown nas bolhas do chat.

---

## 1. Diagnóstico das Causas Raiz (Estado Atual)

O app exibe respostas idênticas (`"Entendi! Como sou a Lori, sua assistente local que roda no seu aparelho, posso ajudar você com isso de forma rápida e privada."`) para qualquer pergunta aberta porque **nenhum LLM real está sendo executado**. Os 4 pontos exatos da falha no código atual são:

1. **Injeção de `FakeEngine` em produção (`lib/core/di/app_providers.dart:53-57`):**
   - `llmEngineProvider` retorna `FakeEngine()` em vez de `LlamaEngine()`.
   - Em `lib/engine/fake_engine.dart:78-101`, qualquer prompt que não case com as regras determinísticas do `ActionRouter` (calculadora, alarme, timer, tarefas) nem com `"quem é você"` / saudações cai no retorno fixo genérico.
2. **`LlamaEngine` sem bindings reais da `llama.cpp` (`lib/engine/llama_engine.dart:200-254`):**
   - Mesmo trocando o provider para `LlamaEngine`, `_isolateEntryPoint` apenas tenta `ffi.DynamicLibrary.open('libllama.so')`, **não** invoca funções C da `llama.cpp` e delega `GenerateCmd` para um `FakeEngine` interno (`fallbackEngine.generate(...)`).
   - Não existe binário nativo (`libllama.so`) nem plugin/pacote FFI nativo (`llama_cpp_dart`, `fllama`, `llama_flutter_android` ou CMake/NDK) empacotado no build Android.
3. **UI simulando modelo "Instalado" sem `.gguf` no disco nem `engine.load(...)`:**
   - `lib/features/home/home_screen.dart:77-80`: força `_modelState = ModelSummaryState.installed` quando `installed == null` no banco.
   - `lib/features/models/models_screen.dart:150-152`: define `isReady = installed?.status == InstalledModelStatus.ready || model.id == _activeModelId`, exibindo `Qwen3 1.7B Q4_K_M` como "Ativo" e ocultando o botão **"Baixar"** mesmo sem o arquivo `.gguf` existir.
   - `lib/features/chat/chat_screen.dart:71`: `final bool _hasModelInstalled = true;` está fixo; o chat nunca verifica se o arquivo `.gguf` existe no disco nem chama `engine.load(...)`.
   - `lib/domain/chat_service.dart:138-174`: chama `engine.generate(...)` sem garantir que o modelo ativo esteja carregado na memória (`engine.isLoaded`).
4. **Markdown não renderizado na bolha da Lori (`lib/features/shared_widgets/chat_widgets.dart:160`):**
   - `MessageBubble` usa `Text(content)` em vez de `MarkdownBody`, exibindo marcações literais como `**4**` e impedindo a formatação de blocos de código (` ```c ... ``` `).

---

## 2. Regras de Execução para o Agente

1. **Não simule respostas de IA em produção.** `FakeEngine` deve ser usado **exclusivamente** em testes automatizados (`test/`) via override do Riverpod.
2. **Sem backend externo.** A inferência deve rodar 100% localmente no Android a partir do arquivo `.gguf` baixado do Hugging Face.
3. **Compatibilidade obrigatória:** Android API 26+, suportando **`arm64-v8a`** (aparelho físico) e **`x86_64`** (emulador Android Studio).
4. **Não quebre os testes existentes.** Mantenha `dart analyze` zerado e `flutter test` verde (usando `FakeEngine` nos testes unitários/widget).
5. **Atualize `docs/DECISIONS.md` e `docs/NATIVE_BUILD.md`** registrando a biblioteca/estratégia escolhida.

---

## 3. Plano de Implementação (Passo a Passo)

### Passo 1 — Integrar runtime real `llama.cpp` no Android

Avalie e escolha **uma** das duas opções abaixo (prefira a Opção A se houver pacote compatível com Dart `3.14` / Flutter `3.50` e AGP `9.3.1`; caso contrário, use a Opção B):

- **Opção A (Pacote Flutter/FFI pronto do pub.dev):**
  - Verifique no pub.dev pacotes mantidos que empacotam `llama.cpp` para Android (`arm64-v8a` e `x86_64`) com suporte a streaming de tokens e chat template (ex.: `fllama`, `llama_cpp_dart`, `llamadart` ou `llama_sdk`).
  - Adicione via `flutter pub add <pacote>` e valide que `flutter build apk --debug` compila sem conflito com AGP `9.3.1` / `compileSdk = 37`.
- **Opção B (Build nativo CMake + Android NDK já instalado `28.2.13676358`):**
  - Adicione `llama.cpp` (via `CMakeLists.txt` em `android/app/src/main/cpp/` ou `jniLibs/{arm64-v8a,x86_64}/libllama.so`) e configure `externalNativeBuild { cmake { ... } }` em `android/app/build.gradle.kts`.
  - Crie um pequeno wrapper C (`lori_llama_bridge.cpp`) exportando 5 funções simples `extern "C"` para evitar fragilidade de structs FFI em Dart:
    - `lori_load_model(const char* path, int n_ctx, int n_threads)`
    - `lori_generate_start(const char* prompt, float temp, float top_p, float repeat_penalty, int max_tokens)`
    - `lori_generate_next(char* out_buf, int buf_size)` (retorna bytes escritos, `0` em EOS/stop, `< 0` em erro)
    - `lori_stop()`
    - `lori_unload()`
  - Em `lib/engine/llama_engine.dart`, chame essas funções via `dart:ffi` dentro do `Isolate` worker (`_isolateEntryPoint`), transmitindo cada pedaço UTF-8 (lidando corretamente com sequências UTF-8 parciais multi-byte de acentos PT-BR!) pelo `tokenPort` e passando pelo `ThinkTagFilter.bind(...)`.

**Critério de aceite do Passo 1:**
- Remover completamente a dependência de `FakeEngine` de dentro de `lib/engine/llama_engine.dart`.
- Se o arquivo `.gguf` não existir ou a biblioteca nativa não puder ser carregada, lançar `LoriException` clara em português (nunca responder com texto fake).

---

### Passo 2 — Conectar `LlamaEngine` no DI e corrigir estados de modelo instalado

1. **`lib/core/di/app_providers.dart`:**
   - Alterar `llmEngineProvider` para instanciar `LlamaEngine()` em vez de `FakeEngine()`.
   - Garantir que `test/widget_test.dart` e demais testes sobrescrevam `llmEngineProvider` com `FakeEngine()` quando necessário.
2. **`lib/features/home/home_screen.dart`:**
   - Remover o fallback fake da linha 78 (`_modelState = ModelSummaryState.installed`).
   - Verificar **ambos**: registro `InstalledModelStatus.ready` no `AppDatabase` **e** `await File(installed.path).exists()`.
   - Se não houver arquivo válido no disco, exibir `ModelSummaryState.noneInstalled` ("Nenhum modelo instalado" + botão **"Baixar"**).
3. **`lib/features/models/models_screen.dart`:**
   - Corrigir a linha 150:
     ```dart
     final isReady = installed?.status == InstalledModelStatus.ready &&
         File(installed!.path).existsSync();
     final isActive = isReady && model.id == _activeModelId;
     ```
   - Garantir que, quando nenhum modelo foi baixado ainda, o botão **"Baixar"** fique visível e funcional inclusive para o `Qwen3 1.7B Q4_K_M` e o `Qwen3 0.6B Q4_K_M`.
   - Ao concluir o download com sucesso ou ao clicar em **"Usar modelo"**, descarregar o modelo anterior (`engine.unload()`), salvar `active_model_id` e disponibilizar para carregamento imediato.
   - **Nota importante para Emulador:** exibir o `Qwen3 0.6B Q4_K_M` (~486 MB) em destaque como opção rápida para testes em emulador / aparelhos de 4 GB.

---

### Passo 3 — Carregamento real do modelo no `ChatService` e `ChatScreen`

1. **`lib/domain/chat_service.dart`:**
   - Antes de executar o passo 3 (conversa livre com o LLM em `sendMessage`):
     - Consultar o modelo ativo em `app_settings` (`active_model_id`) e verificar em `installed_models` se existe um registro com `status == ready` e arquivo físico existente (`File(record.path).existsSync()`).
     - Se **não houver modelo baixado**, não gerar resposta falsa: atualizar o status para `error` (ou responder com mensagem orientando baixar um modelo em "Modelos" — sem afetar ferramentas determinísticas como calculadora/alarme/timer/tarefas, que podem continuar funcionando offline mesmo sem modelo!).
     - Se o arquivo existir mas `!engine.isLoaded`:
       - Mudar `_status = ChatStatus.loadingModel` e notificar a UI (`"Carregando modelo…"` no cabeçalho).
       - Chamar `await engine.load(record.path, contextLength: maxCtx)`.
       - Tratar erros de falta de memória (`OOM`) retornando `LoriException` sugerindo um modelo menor (`Qwen3 0.6B Q4_K_M`).
   - Ao clicar em **Parar** (`stopGeneration()`), interromper o loop nativo no Isolate em `< 1 s` e manter o texto parcial já gerado salvo na mensagem.
2. **`lib/features/chat/chat_screen.dart`:**
   - Substituir `final bool _hasModelInstalled = true;` por estado reativo (`bool _hasModelInstalled = false;`) carregado em `_initConversationFromDb()` verificando o banco + arquivo `.gguf` no disco.
   - Atualizar o cabeçalho de status corretamente:
     - Sem modelo baixado → ponto cinza `"Sem modelo"` + banner/CTA discreto para baixar modelo (permitindo ainda testar ações rápidas ou direcionando para `/models`).
     - Carregando modelo → ponto âmbar `"Carregando modelo…"`.
     - Gerando tokens → ponto ciano `"Digitando…"`.
     - Pronto/Carregado → ponto verde `"Online • Modelo local"`.
   - Ao retornar da rota `/models`, recarregar o estado `_hasModelInstalled` e pré-carregar o modelo ativo se necessário.
   - Em modo release/normal, não injetar o seed estático de alarme quando o usuário apagar a conversa; manter o seed apenas se desejado na primeira abertura (ou em modo debug).

---

### Passo 4 — Corrigir renderização de Markdown nas bolhas da Lori

1. **`lib/features/shared_widgets/chat_widgets.dart`:**
   - Substituir `Text(content, style: LoriTypography.messageBody)` dentro da bolha da Lori (`isUser == false`) por `MarkdownBody` (`package:flutter_markdown/flutter_markdown.dart`, ou migrar para `flutter_markdown_plus` caso prefira remover o aviso de pacote descontinuado).
   - Estilizar `MarkdownStyleSheet` usando exclusivamente tokens de `LoriTokens` e `LoriTypography`:
     - Negrito (`**4**` → **4**), itálico, listas com marcadores e blocos de código (`code`, `codeblockDecoration` com fundo `LoriTokens.surfaceInputInner`, borda `LoriTokens.borderSubtle` e fonte monoespaçada) para respostas como *"Escreva um hello world em C"*.
   - Manter `selectable: false` (ou `GestureDetector` funcional para copiar mensagem com long-press).

---

### Passo 5 — Validação e Critérios de Aceite

Execute e confirme **todos** os itens abaixo antes de encerrar:

1. **Análise e testes automatizados:**
   - `dart analyze` → **0 erros e 0 avisos**.
   - `flutter test` → **todos os testes verdes** (adicionar teste unitário verificando comportamento do `ChatService` quando não há modelo instalado e quando o modelo é carregado automaticamente via `engine.load`).
   - `dart run tool/build_catalog.dart --check` → **aprovado**.
2. **Build Android:**
   - `flutter build apk --debug` compila com sucesso incluindo a biblioteca nativa `llama.cpp` para `arm64-v8a` e `x86_64`.
3. **Teste funcional ponta a ponta no emulador / celular:**
   - Abrir o app limpo → Home mostra **"Nenhum modelo instalado"** + botão **"Baixar"**.
   - Ir em **Modelos** → baixar **Qwen3 0.6B Q4_K_M** (ou **Qwen3 1.7B Q4_K_M**) do Hugging Face até `100%` (`Instalado` / `Ativo`).
   - Abrir o **Chat** → cabeçalho exibe `"Carregando modelo…"` e muda para `"Online • Modelo local"`.
   - Enviar **"Quanto é 2+2?"** → resposta imediata do `CalculatorTool` renderizando **4** em negrito (sem `**` literais).
   - Enviar **"Escreva um hello world em C"** → modelo local gera código C real em streaming token a token (sem blocos `<think>...</think>`), formatado em bloco de código.
   - Enviar **"O que você consegue fazer?"** → resposta real em PT-BR respeitando a persona da Lori (diferente da resposta anterior).
   - Testar botão **Parar** durante uma geração longa → interrompe sem travar a UI.
