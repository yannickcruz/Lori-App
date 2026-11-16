# Lori — Sua Assistente Local, Sempre com Você

**Lori** é uma assistente virtual para Android 100% Flutter que roda **inteiramente no aparelho** (offline após baixar o modelo GGUF), sem conta, sem servidor e sem telemetria.

![Design de Referência](docs/design/reference.png)

## Funcionalidades Principais

- **Conversa 100% Local (GGUF / llama.cpp via FFI em Isolate)**:
  - Modelo padrão: **Qwen3 1.7B Q4_K_M** (`Apache-2.0`), com filtro de blocos `<think>…</think>` em streaming e suporte a modelos mais leves (**Qwen3 0.6B**, **Qwen2.5 1.5B Instruct**, **Llama 3.2 1B Instruct**).
- **Ações no Android (Roteador Híbrido PT-BR)**:
  - **Alarmes** (`AlarmClock.ACTION_SET_ALARM`) com fluxo de confirmação de som padrão (`✓ Sim` / `✕ Não`) e desambiguação de período (`Manhã` / `Noite`).
  - **Timers** (`AlarmClock.ACTION_SET_TIMER`) por comando de voz/texto ou atalho rápido.
  - **Tarefas** e **Agenda** persistidas localmente em SQLite (`Drift`) com exportação opcional para o Calendário do Android.
  - **Calculadora determinística** (`math_expressions`), incluindo porcentagens (`15% de 240`).
- **Privacidade Total**:
  - A única conexão de rede é o download dos modelos diretamente do Hugging Face (com suporte a retomada via `HTTP Range`, verificação de espaço livre e `SHA-256`).

## Requisitos Recomendados

- **Sistema**: Android 8.0+ (API 26), arquitetura `arm64-v8a`.
- **Memória RAM**:
  - **4 GB de RAM**: recomendado **Qwen3 0.6B Q4_K_M** (~486 MB).
  - **6 GB+ de RAM**: recomendado **Qwen3 1.7B Q4_K_M** (~1,05 GB).

## Como Executar e Testar

```bash
# Instalar dependências
flutter pub get

# Validar o catálogo de modelos
dart run tool/build_catalog.dart --check

# Executar análise estática e suíte de testes
flutter analyze
flutter test

# Gerar APK Release (arm64-v8a)
flutter build apk --release --target-platform android-arm64
```

## Documentação Adicional

- [Guia do Agente](AGENT_GUIDE.md)
- [Progresso das Fases](docs/PROGRESS.md)
- [Decisões Arquiteturais](docs/DECISIONS.md)
- [Schema do Catálogo](docs/CATALOG_SCHEMA.md)
- [Build Nativo (llama.cpp)](docs/NATIVE_BUILD.md)
- [Release e Assinatura](docs/RELEASE.md)
