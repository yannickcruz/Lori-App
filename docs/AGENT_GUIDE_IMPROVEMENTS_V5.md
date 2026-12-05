# AGENT_GUIDE — Melhorias V5 (Novos Modelos no Catálogo, Auto-Save Total nas Configurações e Guia do Usuário no README)

> **Objetivo:** Especificar, alinhado à arquitetura atual da **Lori**, a implementação de três frentes de atualização:
> 1. **Expansão do catálogo de modelos (`assets/catalog.json`, `tool/build_catalog.dart`, `CatalogModel` e `DeviceCapabilityService`):** adicionar **10 novos modelos** (com todas as quantizações de 2 a 8 bits via Hugging Face API para o Modo Avançado):
>    - **Qwen 3.5 4B** (`unsloth/Qwen3.5-4B-GGUF`)
>    - **Qwen 3 4B** (`unsloth/Qwen3-4B-GGUF` — link informado aponta para o repo base `unsloth/Qwen3-4B`)
>    - **Gemma 4 E2B** (`unsloth/gemma-4-E2B-it-GGUF`)
>    - **Gemma 3 4B** (`unsloth/gemma-3-4b-it-GGUF`)
>    - **Gemma 3 270M** (`unsloth/gemma-3-270m-it-GGUF` — link informado aponta para o repo base `unsloth/gemma-3-270m`)
>    - **SmolLM3 3B** (`unsloth/SmolLM3-3B-GGUF`)
>    - **Granite 4.1 3B** (`unsloth/granite-4.1-3b-GGUF`)
>    - **Ministral 3 3B Instruct** (`unsloth/Ministral-3-3B-Instruct-2512-GGUF`)
>    - **Ministral 3 3B Reasoning** (`unsloth/Ministral-3-3B-Reasoning-2512-GGUF`)
>    - **S5-Nano** (`maritaca-ai/S5-nano-GGUF`)
> 2. **Remoção do botão `"Salvar configurações"` em `SettingsScreen`:** persistir automaticamente **todas** as alterações assim que o usuário interagir com qualquer controle (sliders, dropdowns, switches, modo de processamento, camadas GPU, persona e token Hugging Face).
> 3. **Guia do Usuário completo no `README.md`:** ensinar de forma clara e organizada como usar todas as funcionalidades do aplicativo e cada opção da tela de Configurações.

---

## 1. Diagnóstico do Estado Atual (Verificado no Código)

### 1.1. Catálogo, Famílias e Script de Curadoria
- **`assets/catalog.json`** (schema v2) armazena cada modelo base com `id`, `display_name`, `repo`, `file` (quantização padrão `Q4_K_M`), `size_bytes`, `sha256`, `min_ram_mb`, `context_length`, `license`, `gated`, `chat_template`, `thinking`, `description_pt`, `tags`, `family`, `family_order`, `variant_label`, `params_billions`, `quantization`, `bits` e a lista `quantizations[]` (2 a 8 bits).
- **`tool/build_catalog.dart`** já suporta `dart run tool/build_catalog.dart --update` (consulta `https://huggingface.co/api/models/<repo>/tree/main`, coleta todos os `.gguf` móveis de 2 a 8 bits, extrai `size_bytes` e `lfs.oid` como `sha256`, ignora `mmproj`, `bf16`/`fp16`/`f16`/`f32` e `iq1`/`q1`) e `--check` (valida integridade do schema).
- **Limitações atuais encontradas que precisam ser corrigidas antes de adicionar os 10 modelos:**
  1. `tool/build_catalog.dart` (`_inferMetadata`, linhas 266–302) e `lib/domain/models/catalog_model.dart` (`inferFamily`, `inferFamilyOrder`, `inferParamsBillions`, `inferVariantLabel`, linhas 251–297) hoje reconhecem apenas `Qwen 3.5`, `Qwen 3`, `Qwen 2.5` e `Llama 3.2`.
  2. A regex `RegExp(r'(\d+(?:\.\d+)?)\s*[bB]\b')` **não reconhece**:
     - sufixo em milhões **`M`** (`Gemma 3 270M` → `params_billions: 0.27`, `variant_label: "270M"`);
     - notação **`E2B`** (`Gemma 4 E2B` → `params_billions: 2.0`, `variant_label: "E2B"`);
     - variantes com mesmo número de parâmetros na mesma família (`Ministral 3 3B Instruct` vs `Ministral 3 3B Reasoning` → `variant_label` precisa diferenciar `"3B Instruct"` e `"3B Reasoning"`);
     - modelos sem sufixo numérico no nome (`S5-Nano` → `variant_label: "Nano"`, `params_billions` conforme metadado oficial do modelo no Hugging Face).
  3. `tool/build_catalog.dart` sobrescreve `family`, `family_order`, `variant_label` e `params_billions` ao rodar `--update`. Deve suportar as novas famílias/formatos **e** respeitar campos já definidos explicitamente no JSON quando aplicável.
  4. `_isSupportedMobileQuantFile` em `tool/build_catalog.dart` deve ignorar arquivos GGUF particionados em múltiplos shards (`-00001-of-00002.gguf`), pois o app baixa um único `.gguf` por modelo.
  5. **Repos base vs GGUF:** dois links informados apontam para repositórios não-GGUF (`unsloth/Qwen3-4B` e `unsloth/gemma-3-270m`). No catálogo devem ser usados os repositórios GGUF correspondentes (`unsloth/Qwen3-4B-GGUF` e `unsloth/gemma-3-270m-it-GGUF`, priorizando a versão `-it` para chat; verificar existência exata na API do Hugging Face durante a implementação).
  6. **Compatibilidade de arquitetura / template:** alguns modelos recentes (especialmente `Gemma 4 E2B`, `Granite 4.1 3B`, `Ministral 3 3B` e `S5-Nano`) devem ter `thinking` configurado corretamente (`"disable"` para modelos com tags `<think>` como Qwen3/3.5, SmolLM3 e Ministral Reasoning quando o modo padrão da Lori oculta raciocínio; `"none"` para Gemma/Granite/Ministral Instruct/S5-Nano conforme o template do modelo) e observação clara na `description_pt` caso algum exija mais RAM (ex.: modelos `4B` requerem aparelhos com 8 GB+ de RAM).

### 1.2. Tela de Configurações (`lib/features/settings/settings_screen.dart`)
- Atualmente existem **dois controles** que já salvam imediatamente (`Mostrar estatísticas nas conversas` e o slider `Tamanho máximo da resposta`), mas **todos os outros controles** ainda dependem do botão **`Salvar configurações`** (`NeonOutlinedButton` no final da tela):
  - `Temperatura` (`Slider`, chave `'temperature'`)
  - `Contexto máximo` (`DropdownButton<int>`, chave `'context_length'`)
  - `Modo de processamento` (`_buildModeOptionTile`: `auto` / `cpu` / `vulkan`, chave `ComputeSettingsKeys.backendMode`)
  - `Offload automático de camadas na GPU` (`Switch`) + `Slider` (`0..40`) + `ChoiceChip` presets (`0, 8, 16, 24, 32`) (chave `ComputeSettingsKeys.gpuLayers`)
  - `Tentar reativar Vulkan` (`_reactivateVulkan`)
  - `Instruções extras (opcional)` (`_personaCtrl`, chave `'custom_persona'`) + botão `Restaurar padrão da Lori`
  - `Token de acesso (hf_...)` (`_hfTokenCtrl`, via `TokenStore.saveHfToken`)
- Além disso, o método `_saveSettings()` descarrega o motor (`engine.unload()`) quando `newSig != _initialComputeSig` (`mode`, `gpuLayers` ou `context_length`). Ao remover o botão, esse descarregamento precisa ser acionado automaticamente sempre que `mode`, `gpuLayers` ou `context_length` mudar.
- **Impacto em testes existentes:** `test/benchmark_and_settings_test.dart` (teste `SettingsScreen displays Vulkan probe, mode selector, hybrid layers and persists settings`) atualmente rola até `find.text('Salvar configurações')` e toca nele. Esse teste precisará ser atualizado para validar a persistência automática sem o botão.

### 1.3. `README.md`
- O `README.md` atual tem apenas 50 linhas focadas em desenvolvedores, ainda lista apenas os 4 modelos iniciais, não documenta Modo Avançado (quantizações 2–8 bits), aceleração Vulkan GPU / Benchmark, barra de estatísticas no chat, slider de tamanho máximo de resposta (`512–8192`), salvamento automático das configurações nem o fluxo de uso diário do app.

---

## 2. Regras de Operação para o Agente Executor

1. **Commits incrementais obrigatórios:** 1 commit atômico por etapa (Etapas 1 a 4), executando `dart analyze`, `dart run tool/build_catalog.dart --check` (quando tocar no catálogo) e `flutter test` antes de cada commit.
2. **Convenções do projeto:**
   - Importar sempre `package:material_ui/material_ui.dart` e `package:cupertino_ui/cupertino_ui.dart` (nunca `package:flutter/material.dart`);
   - Usar exclusivamente tokens de `LoriTokens` e `LoriTypography`;
   - UI e documentação em **pt-BR**; identificadores de código e commits em **inglês**;
   - No PowerShell do Windows, usar `;` em vez de `&&`.

---

## 3. Especificação Técnica por Etapa

### Etapa 1 — Suporte às Novas Famílias e Adição dos 10 Modelos ao Catálogo

**Arquivos alvo:**
- `lib/domain/models/catalog_model.dart`
- `tool/build_catalog.dart`
- `assets/catalog.json`
- `lib/data/catalog/device_capability_service.dart`

#### 1.1. Mapeamento de Famílias e Ordenação (`CatalogModel` e `tool/build_catalog.dart`)

Atualizar `CatalogModel.inferFamily`, `CatalogModel.inferFamilyOrder`, `CatalogModel.inferParamsBillions`, `CatalogModel.inferVariantLabel` e os equivalentes em `tool/build_catalog.dart`:

| Família (`family`) | `family_order` | Modelos incluídos |
|---|---:|---|
| `Qwen 3.5` | `1` | 0.8B, 2B, **4B** |
| `Qwen 3` | `2` | 0.6B, 1.7B, **4B** |
| `Qwen 2.5` | `3` | 1.5B |
| `Gemma 4` | `4` | **E2B** |
| `Gemma 3` | `5` | **270M**, **4B** |
| `Llama 3.2` | `6` | 1B |
| `SmolLM3` | `7` | **3B** |
| `Granite 4.1` | `8` | **3B** |
| `Ministral 3` | `9` | **3B Instruct**, **3B Reasoning** |
| `Sabiá / S5` (ou `S5`) | `10` | **S5-Nano** |

Regras de parsing de parâmetros/variantes:
- Reconhecer `(\d+(?:\.\d+)?)\s*[mM]\b` → `paramsBillions = value / 1000.0` (ex.: `270M` → `0.27`, `variantLabel = "270M"`).
- Reconhecer `\bE(\d+(?:\.\d+)?)[bB]\b` → `paramsBillions = value` (ex.: `E2B` → `2.0`, `variantLabel = "E2B"`).
- Para `Ministral 3 3B Instruct` / `Ministral 3 3B Reasoning`, preservar o sufixo no `variantLabel` (`"3B Instruct"` e `"3B Reasoning"`).
- Em `tool/build_catalog.dart --update`: se `params_billions` ou `variant_label` já estiverem preenchidos de forma válida no JSON (ex.: `S5-Nano`), preservá-los caso a inferência automática retorne `0.0` / vazio; além disso, filtrar arquivos GGUF particionados (`RegExp(r'-\d{5}-of-\d{5}\.gguf$')`) em `_isSupportedMobileQuantFile`.

#### 1.2. Tabela dos 10 Novos Modelos para `assets/catalog.json`

Antes de preencher `file`, `size_bytes`, `sha256` e `quantizations[]`, consultar a API do Hugging Face (`https://huggingface.co/api/models/<repo>/tree/main`) ou rodar `dart run tool/build_catalog.dart --update` para obter **valores 100% reais** (nunca inventar hashes ou tamanhos).

| # | `id` sugerido | `display_name` | `repo` (Hugging Face) | `family` | `variant_label` | `params_billions` | `thinking` | `min_ram_mb` (ref. Q4_K_M) | Notas |
|---|---|---|---|---|---|---:|---|---:|---|
| 1 | `qwen3.5-4b-q4km` | `Qwen3.5 4B Q4_K_M` | `unsloth/Qwen3.5-4B-GGUF` | `Qwen 3.5` | `4B` | `4.0` | `disable` | `5200` | Excelente qualidade geral em PT-BR; ideal para 8 GB+ RAM. |
| 2 | `qwen3-4b-q4km` | `Qwen3 4B Q4_K_M` | `unsloth/Qwen3-4B-GGUF` | `Qwen 3` | `4B` | `4.0` | `disable` | `5000` | Link original era `unsloth/Qwen3-4B`; usar o repo `-GGUF`. |
| 3 | `gemma-4-e2b-it-q4km` | `Gemma 4 E2B Q4_K_M` | `unsloth/gemma-4-E2B-it-GGUF` | `Gemma 4` | `E2B` | `2.0` | `none` | `4600` | Confirmar `min_ram_mb` conforme tamanho real do arquivo `Q4_K_M` (Gemma 4 E2B possui embeddings extras). |
| 4 | `gemma-3-4b-it-q4km` | `Gemma 3 4B Q4_K_M` | `unsloth/gemma-3-4b-it-GGUF` | `Gemma 3` | `4B` | `4.0` | `none` | `5000` | Modelo instrucional Google Gemma 3 4B (texto, sem `mmproj`). |
| 5 | `gemma-3-270m-it-q4km` | `Gemma 3 270M Q4_K_M` | `unsloth/gemma-3-270m-it-GGUF` | `Gemma 3` | `270M` | `0.27` | `none` | `1500` | Ultra-leve (~200–300 MB). Verificar na API se `unsloth/gemma-3-270m-it-GGUF` existe; fallback para `unsloth/gemma-3-270m-GGUF` se só houver esse. |
| 6 | `smollm3-3b-q4km` | `SmolLM3 3B Q4_K_M` | `unsloth/SmolLM3-3B-GGUF` | `SmolLM3` | `3B` | `3.0` | `disable` | `4200` | Modelo 3B da Hugging Face com modo dual thinking/no-thinking. |
| 7 | `granite-4.1-3b-q4km` | `Granite 4.1 3B Q4_K_M` | `unsloth/granite-4.1-3b-GGUF` | `Granite 4.1` | `3B` | `3.0` | `none` | `4200` | IBM Granite 4.1 3B compacto e eficiente para instruções. |
| 8 | `ministral-3-3b-instruct-q4km` | `Ministral 3 3B Instruct Q4_K_M` | `unsloth/Ministral-3-3B-Instruct-2512-GGUF` | `Ministral 3` | `3B Instruct` | `3.0` | `none` | `4400` | Mistral AI 3B focado em resposta direta e instruções. |
| 9 | `ministral-3-3b-reasoning-q4km` | `Ministral 3 3B Reasoning Q4_K_M` | `unsloth/Ministral-3-3B-Reasoning-2512-GGUF` | `Ministral 3` | `3B Reasoning` | `3.0` | `disable` | `4400` | Mistral AI 3B voltado a raciocínio passo a passo. |
| 10 | `s5-nano-q4km` | `S5-Nano Q4_K_M` | `maritaca-ai/S5-nano-GGUF` | `S5` | `Nano` | *(verificar na API/card)* | `none` | *(ajustar pelo tamanho real)* | Modelo da Maritaca AI otimizado para português brasileiro. |

> **Atenção na verificação da API Hugging Face:**
> - Conferir o nome exato do arquivo `Q4_K_M` padrão em cada repositório (ex.: alguns repos Unsloth usam `UD-Q4_K_XL` se não houver `Q4_K_M`, ou caixa diferente no nome do arquivo).
> - Conferir licença real (`Apache-2.0`, `Gemma`, `MRL`, etc.) e campo `gated` (`false` para os repos públicos listados; confirmar via API).
> - Executar `dart run tool/build_catalog.dart --update` seguido de `dart run tool/build_catalog.dart --check` e confirmar `0` erros.

#### 1.3. Recomendação de "Melhor Modelo" (`DeviceCapabilityService`)
- Em `lib/data/catalog/device_capability_service.dart`, adicionar uma faixa superior para aparelhos com **8 GB+ de RAM (`specs.totalRamMb >= 7500`)** priorizando `qwen3.5-4b-q4km` → `qwen3-4b-q4km` → `qwen3.5-2b-q4km` (quando houver espaço em disco compatível), mantendo intactas as recomendações atuais para `5.5–7.5 GB` (`qwen3.5-2b-q4km`), `4.2–5.5 GB` (`qwen3-1.7b-q4km` / `qwen3.5-0.8b-q4km`) e `< 4.2 GB` (`qwen3.5-0.8b-q4km` / `qwen3-0.6b-q4km` / `gemma-3-270m-it-q4km`).

---

### Etapa 2 — Auto-Save Imediato e Remoção do Botão `"Salvar configurações"`

**Arquivos alvo:**
- `lib/features/settings/settings_screen.dart`

#### 2.1. Remoção do Botão
- Remover completamente o `NeonOutlinedButton(label: 'Salvar configurações', ...)` (e o espaçamento redundante associado) de `SettingsScreen.build`.
- Opcionalmente, exibir uma legenda discreta no topo ou rodapé da tela (`"Todas as alterações são salvas automaticamente."`, `LoriTypography.messageTime`) para dar segurança visual ao usuário.

#### 2.2. Estratégia de Persistência Imediata por Controle

Criar helpers centralizados e limpos em `_SettingsScreenState`:
1. **`_persistComputeIfChanged()`:**
   - Calcula `newComputeCfg` e `newSig = '${newComputeCfg.signature}:ctx=$_contextLength'`.
   - Salva `context_length`, `ComputeSettingsKeys.backendMode` e `ComputeSettingsKeys.gpuLayers` no `AppDatabase`.
   - Se `newSig != _initialComputeSig`, atualiza `_initialComputeSig = newSig` e descarrega o motor (`await engine.unload()`) se `engine.isLoaded`, para que a próxima mensagem recarregue o modelo já com o novo contexto/backend/camadas GPU.
2. **Controles discretos (salvamento instantâneo em `onChanged` / `onTap`):**
   - `Temperatura` (`Slider`): salvar `'temperature'` com `_temperature.toStringAsFixed(2)` imediatamente no `onChanged` (apenas quando o valor formatado mudar).
   - `Tamanho máximo da resposta` (`Slider`): manter o auto-save imediato já implementado (`'max_new_tokens'`).
   - `Contexto máximo` (`DropdownButton<int>`): salvar `'context_length'` e chamar `_persistComputeIfChanged()`.
   - `Mostrar estatísticas nas conversas` (`Switch`): manter o auto-save imediato já implementado.
   - `Modo de processamento` (`_buildModeOptionTile`): atualizar `_computeMode`, persistir e chamar `_persistComputeIfChanged()`.
   - `Offload automático de camadas na GPU` (`Switch`), `Slider` (`0..40`) e `ChoiceChip` (`0, 8, 16, 24, 32`): atualizar `_gpuLayers`, persistir e chamar `_persistComputeIfChanged()`. Para o `Slider` de camadas GPU, persistir e descarregar o motor no `onChangeEnd` (e persistir o inteiro em `onChanged` quando mudar de unidade, evitando múltiplos `unload()` durante o arraste contínuo — ou fazer o `unload()` apenas em `onChangeEnd` / `ChoiceChip` / `Switch`!).
   - `Tentar reativar Vulkan` (`_reactivateVulkan`): limpar bloqueio/sentinela, atualizar estado e chamar `_persistComputeIfChanged()`.
3. **Campos de texto (`_personaCtrl` e `_hfTokenCtrl`):**
   - Usar debounce curto (`Timer(const Duration(milliseconds: 350), ...)`) no `onChanged` para salvar `'custom_persona'` (trim) e `tokenStoreProvider.saveHfToken(_hfTokenCtrl.text)` sem sobrecarregar SQLite/Keystore a cada tecla.
   - Fazer **flush imediato** (cancelando timers pendentes e salvando na hora) em:
     - `onEditingComplete` / `onSubmitted` dos `TextField`s;
     - botão **`Restaurar padrão da Lori`** (limpa `_personaCtrl` e salva `'custom_persona': ''` imediatamente);
     - `_openBenchmark()` antes de navegar para `/benchmark`;
     - `dispose()` / `PopScope` (garantindo que, mesmo se o usuário digitar e pressionar Voltar imediatamente antes dos 350ms, o texto seja gravado com segurança; lembrar de cancelar todos os `Timer`s em `dispose()` para zero timers pendentes em testes!).

---

### Etapa 3 — Guia do Usuário Completo no `README.md`

**Arquivo alvo:**
- `README.md`

Reestruturar o `README.md` mantendo as seções técnicas para desenvolvedores no final, e adicionando um **Guia do Usuário** completo em **pt-BR** cobrindo:

1. **Visão Geral e Requisitos de Aparelho** (atualizado com as faixas de RAM: `4 GB`, `6 GB`, `8 GB+` e os novos modelos do catálogo).
2. **Primeiros Passos:**
   - Instalação do APK (`arm64-v8a`);
   - Escolha e download do primeiro modelo (destaque de "Melhor modelo para o seu aparelho");
   - Pasta pública `Lori/models` (como o app reaproveita arquivos `.gguf` já baixados e o botão **Verificar pasta**).
3. **Usando o Chat:**
   - Conversa 100% offline com streaming;
   - Ações inteligentes em português natural (Alarmes com confirmação/desambiguação, Timers no app, Tarefas, Agenda e Calculadora determinística);
   - Atalhos rápidos abaixo do campo de texto e menu de 3 pontos no topo (Nova conversa, Histórico, Trocar modelo, **Aumentar tamanho da resposta**, Limpar conversa, Configurações);
   - Barra compacta de estatísticas em tempo real (`tok/s`, tokens do chat, tokens da última pergunta, temperatura da CPU, RAM e modelo/backend ativo).
4. **Gerenciando Modelos (Aba Modelos):**
   - Barra de pesquisa e ordenação (A–Z, parâmetros, tamanho em MB);
   - Organização por família/versão (Qwen 3.5, Qwen 3, Gemma 4, Gemma 3, SmolLM3, Granite 4.1, Ministral 3, S5-Nano, etc.);
   - **Modo Avançado** (exibição de todas as quantizações entre 2 e 8 bits e explicação simples da troca entre tamanho/velocidade vs qualidade);
   - Fila de downloads em segundo plano e validação de integridade `SHA-256`.
5. **Tarefas e Agenda:**
   - Criação, edição, filtros por data/status, movimentação entre **Em Andamento** e **Histórico**, e desfazer rápido (5s);
   - Consulta de eventos locais e exportação para o calendário do Android.
6. **Guia Completo de Configurações** (destacando que **todas as configurações são salvas automaticamente**):
   - **Temperatura (`0.1` a `1.2`)**: o que muda entre respostas mais precisas/determinísticas e mais criativas;
   - **Tamanho máximo da resposta (`512` a `8192` tokens, padrão `1024`)**: incrementos de `512` e explicação do aviso acima de `2560` tokens;
   - **Contexto máximo (`2048` / `4096` / `8192` tokens)**: impacto na memória da conversa e no uso de RAM;
   - **Mostrar estatísticas nas conversas**: como ativar/desativar o cabeçalho técnico no chat;
   - **Aceleração de Hardware (CPU / GPU Vulkan / Automático)**: explicação de cada modo, **Offload híbrido de camadas na GPU** (`0–40`), recuperação automática (fallback para CPU em caso de instabilidade Vulkan) e como usar o **Benchmark CPU vs GPU Vulkan** para descobrir a melhor configuração do aparelho;
   - **Persona da Lori**: como personalizar instruções extras ou restaurar o padrão;
   - **Token do Hugging Face (`hf_...`)**: quando é necessário (modelos *gated*) e onde é armazenado (Android Keystore);
   - **Dados e Armazenamento**: apagar histórico/tarefas/eventos.
7. **Dicas Práticas e Solução de Problemas** (respostas cortadas, lentidão/aquecimento, modelo não cabe na RAM, reativação do Vulkan).

---

### Etapa 4 — Testes Automatizados, Validação Final e Build Release

**Arquivos alvo:**
- `test/catalog_and_models_test.dart` (ou teste de catálogo existente — verificar nome exato em `test/`)
- `test/benchmark_and_settings_test.dart`

#### 4.1. Testes a adicionar/atualizar
1. **Catálogo (`assets/catalog.json` + `CatalogModel` + `DeviceCapabilityService`):**
   - Validar que os 10 novos modelos estão presentes, com `sizeBytes > 0`, `sha256` preenchido, `minRamMb > 0`, `quantizations` contendo ao menos 1 default (`isDefault == true`) e quantizações válidas entre 2 e 8 bits;
   - Validar parsing de `270M` (`0.27B`), `E2B` (`2.0B`), `Ministral 3 3B Instruct`/`Reasoning`, `SmolLM3`, `Granite 4.1`, `S5-Nano` e agrupamento correto por família em `ModelCatalogOrganizer`;
   - Validar seleção do melhor modelo em dispositivos `8 GB+` RAM.
2. **Configurações (`test/benchmark_and_settings_test.dart`):**
   - Confirmar que o botão `'Salvar configurações'` **não existe mais** na árvore de widgets (`findsNothing`);
   - Validar auto-save imediato (sem clicar em nenhum botão de salvar) para: `Temperatura`, `Contexto máximo`, `Modo de processamento` (`vulkan`/`cpu`), `Offload de camadas GPU` (`16`), `Mostrar estatísticas`, `Tamanho máximo da resposta`, `Persona` (após debounce / `Restaurar padrão da Lori`) e `Token HF`, além do `engine.unload()` quando a assinatura de compute/contexto mudar.

#### 4.2. Comandos de Verificação Final
```powershell
dart run tool/build_catalog.dart --check
dart analyze
flutter test
flutter build apk --release
Copy-Item build\app\outputs\flutter-apk\app-release.apk lori-release.apk -Force
```

---

## 4. Critérios de Aceitação

- [ ] Os **10 novos modelos** aparecem organizados por família na aba **Modelos**, com `Q4_K_M` (ou quantização padrão do repo) no modo padrão e todas as quantizações de 2 a 8 bits no **Modo Avançado**, validados por `tool/build_catalog.dart --check`.
- [ ] O botão **`Salvar configurações`** foi removido da tela de Configurações e **todas** as alterações (incluindo campos de texto, sliders, dropdown, switches e modo CPU/GPU) persistem automaticamente e permanecem aplicadas ao sair e voltar da tela.
- [ ] O `README.md` contém um **Guia do Usuário** completo e claro em pt-BR cobrindo uso do app e todas as configurações.
- [ ] `dart analyze` retorna `No issues found!`, toda a suíte `flutter test` passa e o APK release (`lori-release.apk`) compila sem erros.
