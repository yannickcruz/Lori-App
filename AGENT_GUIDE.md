# AGENT_GUIDE — App "Lori" (assistente local para Android, 100% Flutter)

> Instruções para um agente de IA (Claude Code, Cursor, etc.) construir o app **do zero ao APK**, reproduzindo o design da imagem de referência.
> Leia **tudo** antes de começar. Execute as fases **em ordem**. Só avance quando os **critérios de aceite** da fase atual passarem.
> **Sem backend.** Tudo roda no aparelho; a única rede usada é o download dos modelos no Hugging Face.

**Pré-requisito:** a imagem de referência deve estar em `docs/design/reference.png` (tela inicial à esquerda, chat à direita). Se não estiver, **pare e peça o arquivo**. A moldura de celular e o relógio "9:41" da imagem são parte do mockup, **não** do app: use a barra de status real do Android (transparente, edge-to-edge).

---

## 0. Regras de operação do agente

1. **Trabalhe em fases.** Ao fim de cada fase: `flutter analyze`, `flutter test`, commit (`feat(fase-N): ...`) e atualização de `docs/PROGRESS.md`.
2. **Não invente versões de pacotes.** Consulte o pub.dev (ou use `flutter pub add`) e fixe a versão resolvida. Se a API real diferir deste guia, siga a documentação do pacote e registre em `docs/DECISIONS.md`.
3. **Refatoração incremental.** Camadas separadas (UI → controllers → domain → data/engine). Nenhuma lógica de negócio em widgets.
4. **Pare e pergunte** apenas se uma decisão mudar a stack ou um requisito for inviável. Caso contrário, decida, documente e continue.
5. **Idioma:** UI, mensagens e system prompt em **português do Brasil**. Código e commits em inglês.
6. **Nunca** commite tokens, keystore ou arquivos `.gguf`.
7. **Cores e medidas deste guia são aproximações** extraídas da imagem. Calibre com conta-gotas na `reference.png` e centralize tudo em tokens (seção 5); nunca espalhe valores literais pelos widgets.

---

## 1. Visão do produto

**Lori** é uma assistente que roda **100% no aparelho** (offline após baixar o modelo). Ela conversa e **executa ações no Android** (alarme, timer, tarefas, agenda, calculadora).

- Modelo padrão exibido no design: **Qwen3 1.7B Q4_K_M**. O catálogo oferece outros modelos leves.
- Persona fixa: simpática, acolhedora e objetiva.
- Sem conta, sem servidor, sem telemetria.

**Fora de escopo (v1):** backend, voz, multimodal, RAG, nuvem, iOS, login, leitura de dados de outros apps.

---

## 2. Decisões de arquitetura (não reabrir sem motivo)

| Item | Decisão |
|---|---|
| Linguagem | Somente **Dart/Flutter**. C/C++ apenas como biblioteca llama.cpp via pacote FFI. |
| Inferência | **llama.cpp via FFI**, GGUF quantizado (Q4_K_M), em **Isolate**. |
| Persona | *System prompt* aplicado pelo chat template do modelo, curto, em PT-BR e **reinjetado em todo turno**. |
| Ações no Android | **Camada de ferramentas (tools)** com **roteador híbrido**: regras determinísticas em PT-BR primeiro; LLM como fallback de extração, sempre validado por schema (seção 7). |
| Texto das confirmações de ação | Gerado por **templates do app**, não pelo LLM (mais rápido e confiável em modelo pequeno). O LLM responde conversa livre. |
| Catálogo | JSON embutido nos assets; curadoria por script Dart em `tool/` (dev only). |
| Intents Android | `android_intent_plus` (alarme, timer, inserir evento). Sem permissões perigosas. |

### 2.1 Stack

| Camada | Tecnologia |
|---|---|
| UI/estado | Flutter stable + `flutter_riverpod` |
| Navegação | `go_router` |
| Inferência | llama.cpp via FFI — avaliar `llama_cpp_dart` e `fllama` (streaming, arm64, manutenção); registrar escolha em DECISIONS.md |
| Download | `dio` (Range) + `background_downloader` |
| Banco local | `drift` + `sqlite3_flutter_libs` |
| Prefs/segredos | `shared_preferences` + `flutter_secure_storage` |
| Ações | `android_intent_plus`, `math_expressions` (calculadora), `intl` (pt_BR) |
| UI extra | `flutter_markdown`, `flutter_svg`, `emoji_picker_flutter` (ou teclado do sistema se pesado) |
| Utilidades | `path_provider`, `crypto`, `device_info_plus`, `freezed` + `json_serializable`, `permission_handler` |
| Testes | `flutter_test`, `mocktail`, `integration_test`, golden tests |

---

## 3. Estrutura do repositório

```
lori/
├── AGENT_GUIDE.md
├── docs/
│   ├── design/reference.png
│   ├── PROGRESS.md  DECISIONS.md  CATALOG_SCHEMA.md  NATIVE_BUILD.md  RELEASE.md
├── tool/build_catalog.dart
├── assets/
│   ├── catalog.json
│   ├── images/ (lori_hero.png, lori_avatar.png, bg_streaks.svg)
│   └── fonts/  (fonte condensada + corpo)
├── lib/
│   ├── main.dart
│   ├── core/            # theme/ (tokens, typography), di, errors, logger
│   ├── data/            # db/, catalog/, hf/, prefs/
│   ├── domain/          # models/, persona/, prompt_builder, chat_service, model_manager
│   ├── actions/         # action_router, pt_br_time_parser, tools/, pending_action
│   ├── engine/          # llm_engine, llama_engine, fake_engine, isolate_worker
│   └── features/
│       ├── home/  chat/  models/  agenda/  tasks/  settings/  about/  onboarding/
│       └── shared_widgets/   # LoriCard, NeonButton, SectionTitle, StatusDot, ...
├── test/  integration_test/
└── android/
```
