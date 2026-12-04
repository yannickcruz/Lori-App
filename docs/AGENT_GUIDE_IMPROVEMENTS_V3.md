# AGENT_GUIDE — Melhorias V3 (Nova Arquitetura da Aba de Modelos com Busca, Ordenação, Melhor Modelo, Agrupamento por Versão e Modo Avançado 2–8 bits + Abertura do Chat no Final da Conversa)

> **Objetivo:** Especificar, com diagnóstico técnico exato e plano incremental executável, as duas melhorias solicitadas para o aplicativo **Lori**:
> 1. **Reestruturação completa da aba de seleção/download de modelos (`ModelsScreen`):** barra de pesquisa, botão de ordenação (alfabética, quantidade de parâmetros, tamanho em MB), botão/switch de **Modo Avançado**, destaque de **1 único "Melhor modelo"** para o dispositivo atual logo abaixo do header, agrupamento organizado por **família/versão** (`Qwen 3.5`, `Qwen 3`, `Qwen 2.5`, `Llama 3.2`, etc.) e suporte completo no **Modo Avançado** a todas as quantizações reais entre **8 bits e 2 bits**;
> 2. **Abertura do chat diretamente no final da conversa (`ChatScreen`):** eliminar o comportamento atual que abre sempre no topo/início da conversa, fazendo o chat abrir instantaneamente na última mensagem (inclusive ao trocar de conversa no histórico).

---

## 1. Diagnóstico do Estado Atual

### 1.1. Aba de Modelos (`lib/features/models/models_screen.dart`, `assets/catalog.json`, `lib/domain/models/catalog_model.dart`, `lib/data/catalog/device_capability_service.dart`)

1. **Lista plana sem busca, ordenação ou agrupamento (`lib/features/models/models_screen.dart:245-350`):**
   - `ModelsScreen` exibe todos os 6 itens de `assets/catalog.json` numa lista plana fixa na ordem do JSON, sem barra de pesquisa, sem ordenação e sem agrupamento por família/versão (`Qwen 3.5`, `Qwen 3`, `Qwen 2.5`, `Llama 3.2`).
   - O card `PASTA DOS MODELOS` aparece no topo da tela, empurrando os modelos para baixo.
2. **Sem destaque único de "Melhor modelo para o dispositivo":**
   - `DeviceCapabilityService.evaluate` (`lib/data/catalog/device_capability_service.dart:60-93`) apenas preenche `isRecommended` por modelo individual (podendo marcar zero ou vários modelos), sem selecionar deterministicamente **um único melhor modelo** para a RAM e o espaço livre do aparelho atual.
3. **Modelo de dados sem metadados de família, parâmetros e quantizações múltiplas (`assets/catalog.json` e `lib/domain/models/catalog_model.dart`):**
   - `CatalogModel` não possui campos estruturados para `family` (`"Qwen 3.5"`), `variantLabel` (`"0.8B"`), `paramsBillions` (`0.8`), `quantization` (`"Q4_K_M"`), `bits` (`4`) nem lista de `quantizations`.
   - Atualmente apenas `Q4_K_M` existe no catálogo, impossibilitando escolher precisões entre **8 e 2 bits**.
4. **Inventário real verificado no Hugging Face (via API `/api/models/<repo>/tree/main`):**
   Todos os 6 repositórios atuais já oferecem quantizações reais de 8 a 2 bits, porém também contêm arquivos que **devem ser filtrados** para não quebrar o app:
   - `unsloth/Qwen3.5-0.8B-GGUF`: **21** quantizações válidas (8 a 2 bits, de `UD-Q8_K_XL` até `UD-IQ2_XXS`); contém `BF16` e projetores multimodais `mmproj-*.gguf` que **DEVEM ser excluídos** (carregar `mmproj` como LLM causa erro no `llamadart`).
   - `unsloth/Qwen3.5-2B-GGUF`: **21** quantizações válidas (8 a 2 bits); excluir `BF16` e `mmproj-*.gguf`.
   - `unsloth/Qwen3-0.6B-GGUF`: **23** quantizações válidas (8 a 2 bits); excluir `BF16` e 1-bit (`UD-IQ1_M`, `UD-IQ1_S`).
   - `unsloth/Qwen3-1.7B-GGUF`: **23** quantizações válidas (8 a 2 bits); excluir `BF16` e 1-bit (`UD-IQ1_M`, `UD-IQ1_S`).
   - `Qwen/Qwen2.5-1.5B-Instruct-GGUF`: **8** quantizações válidas (`q8_0`, `q6_k`, `q5_k_m`, `q5_0`, `q4_k_m`, `q4_0`, `q3_k_m`, `q2_k`); excluir `fp16`.
   - `bartowski/Llama-3.2-1B-Instruct-GGUF`: **14** quantizações válidas (`Q8_0` até `IQ3_M`); excluir `f16` e variantes repacked legadas (`Q4_0_4_4`, `Q4_0_4_8`, `Q4_0_8_8`).
   - **Total: 110 quantizações reais e verificadas entre 8 e 2 bits**, todas com `size_bytes` e `sha256` (`lfs.oid`) reais.

---

### 1.2. Chat abrindo no início da conversa (`lib/features/chat/chat_screen.dart:104-116, 162-172, 285-294, 519-552`)

1. **`_initConversationFromDb()` (`linhas 104-116`):** carrega `msgs` do SQLite e chama `setState`, mas **nunca posiciona o scroll no final** — a conversa sempre abre na mensagem #1 (topo).
2. **`_showConversationHistorySheet()` (`linhas 285-294`):** ao selecionar uma conversa antiga no histórico, atualiza `_messages` sem ir para o final.
3. **`ListView.separated` em modo normal (`reverse: false`, `linha 519`):**
   - Além de começar no topo (`offset = 0.0` = primeira mensagem), em conversas longas um `ListView.separated` com `reverse: false` calcula `maxScrollExtent` apenas de forma estimada (lazy layout), causando "pulo" visível ou parada no meio da conversa ao tentar usar `jumpTo(maxScrollExtent)`.
   - Chatbots modernos no Flutter usam `ListView.separated(reverse: true, ...)` (onde `offset = 0.0` é sempre a última mensagem, sem flicker, sem pulo e sem subestimativa de altura!).

---

## 2. Regras de Operação para o Agente Executor

1. **Commits incrementais obrigatórios:** faça **um commit atômico por etapa** (Etapas 1 a 5), executando `dart analyze` e `flutter test` antes de cada commit.
2. **Convenções obrigatórias do projeto:**
   - Sempre importar `package:material_ui/material_ui.dart` e `package:cupertino_ui/cupertino_ui.dart` (nunca `package:flutter/material.dart`);
   - Usar exclusivamente tokens centralizados de `LoriTokens` (`lib/core/theme/app_tokens.dart`) e `LoriTypography` (`lib/core/theme/app_typography.dart`);
   - Textos de UI em **português do Brasil (pt-BR)**; identificadores de código e commits em inglês.
3. **Retrocompatibilidade total:**
   - Preservar os **IDs canônicos** das quantizações padrão `Q4_K_M` (`qwen3-1.7b-q4km`, `qwen3-0.6b-q4km`, `qwen3.5-0.8b-q4km`, `qwen3.5-2b-q4km`, `qwen2.5-1.5b-instruct-q4km`, `llama-3.2-1b-instruct-q4km`) para que modelos já instalados em `Lori/models/` e `active_model_id` no SQLite continuem funcionando sem migração destrutiva;
   - Preservar a arquitetura **offline-first** (catálogo pré-populado em `assets/catalog.json` gerado via `tool/build_catalog.dart --update`, sem exigir internet só para abrir o Modo Avançado);
   - Preservar integralmente a fila **FIFO**, notificações de progresso e recuperação pós force-close (`ModelDownloadController`) para **qualquer** quantização baixada (8 a 2 bits).

---

## 3. Plano de Implementação em Etapas

### Etapa 1 — Estender o Modelo de Catálogo (`CatalogModel` / `ModelQuantization`) e Atualizar `tool/build_catalog.dart` + `assets/catalog.json`

**Arquivos envolvidos:**
- `lib/domain/models/catalog_model.dart`
- `lib/data/catalog/catalog_repository.dart`
- `tool/build_catalog.dart`
- `assets/catalog.json`
- `test/catalog_and_engine_test.dart`

**Ações:**
1. **Modelar família, parâmetros e quantizações (`lib/domain/models/catalog_model.dart`):**
   - Criar classe `ModelQuantization`:
     - `String id` (ex.: `'qwen3-1.7b-q4km'` para a padrão `Q4_K_M`; `'qwen3-1.7b-q8_0'`, `'qwen3-1.7b-ud-iq2_m'`, etc. para demais quantizações);
     - `String label` (ex.: `'Q4_K_M'`, `'Q8_0'`, `'UD-Q6_K_XL'`, `'IQ4_XS'`, `'Q2_K'`);
     - `int bits` (`2..8`, extraído do padrão de quantização: `Q8/UD-Q8`→`8`, `Q6/UD-Q6`→`6`, `Q5/UD-Q5`→`5`, `Q4/IQ4/UD-Q4`→`4`, `Q3/IQ3/UD-Q3/UD-IQ3`→`3`, `Q2/IQ2/UD-Q2/UD-IQ2`→`2`);
     - `String file` (nome exato do `.gguf` no Hugging Face);
     - `int sizeBytes`;
     - `String? sha256`;
     - `int minRamMb`;
     - `bool isDefault` (`true` para a quantização padrão `Q4_K_M`);
     - Helper `String get formattedSize` e `String get precisionBadgePt` (ex.: `'8 bits'`, `'4 bits'`, `'2 bits'`).
   - Enriquecer `CatalogModel` (mantendo todos os campos existentes e retrocompatibilidade com JSONs antigos em testes!):
     - `String family` (ex.: `'Qwen 3.5'`, `'Qwen 3'`, `'Qwen 2.5'`, `'Llama 3.2'`, com fallback derivado de `displayName` se ausente no JSON);
     - `int familyOrder` (ordem padrão das famílias: `Qwen 3.5` = `1`, `Qwen 3` = `2`, `Qwen 2.5` = `3`, `Llama 3.2` = `4`);
     - `String variantLabel` (ex.: `'0.8B'`, `'2B'`, `'0.6B'`, `'1.7B'`, `'1.5B'`, `'1B'`);
     - `double paramsBillions` (ex.: `0.8`, `2.0`, `0.6`, `1.7`, `1.5`, `1.0` — usado na ordenação por parâmetros);
     - `String quantization` (ex.: `'Q4_K_M'`);
     - `int bits` (ex.: `4`);
     - `List<ModelQuantization> quantizations` (lista completa ordenada de `8 bits → 2 bits` por tamanho decrescente; se omitida no JSON, cria lista unitária a partir do próprio `CatalogModel`).
     - Método `CatalogModel withQuantization(ModelQuantization q)`: retorna um `CatalogModel` pronto para download/ativação com `id: q.id`, `displayName: '$baseTitle ${q.label}'`, `file: q.file`, `sizeBytes: q.sizeBytes`, `sha256: q.sha256`, `minRamMb: q.minRamMb`, `quantization: q.label`, `bits: q.bits`.
   - Em `ModelCatalog`:
     - Manter `List<CatalogModel> models` representando os **modelos base** (cada um com sua quantização padrão `Q4_K_M` e sua lista `quantizations`, mantendo `models.first.id == 'qwen3-1.7b-q4km'` e `models.length == 6`);
     - Adicionar `List<CatalogModel> get allDownloadableVariants` (expande todos os `models` × todas as suas `quantizations` como `CatalogModel`s distintos, sem duplicar IDs);
     - Adicionar `CatalogModel? findById(String id)` (procura primeiro em `models`, depois em `allDownloadableVariants`).
2. **Estender `tool/build_catalog.dart` para curadoria automática de quantizações 8–2 bits:**
   - No modo `--update`: para cada modelo base em `assets/catalog.json`, consultar `https://huggingface.co/api/models/<repo>/tree/main`, filtrar arquivos `.gguf` aplicando regras estritas:
     - **Excluir:** `mmproj*`, `bf16`, `fp16`, `f16`, `f32`, quantizações `1-bit` (`iq1*`, `q1*`), e formatos repacked legados (`q4_0_4_4`, `q4_0_4_8`, `q4_0_8_8`);
     - **Incluir:** todas as quantizações válidas com `bits` entre **2 e 8** (`Q8`, `Q6`, `Q5`, `Q4`, `IQ4`, `Q3`, `IQ3`, `Q2`, `IQ2`, incluindo prefixo `UD-`);
     - Preservar o `id` e `min_ram_mb` curados da quantização padrão (`Q4_K_M`), gerar IDs determinísticos em slug para as demais (`<base-slug>-<quant-slug>`), preencher `size_bytes`, `sha256` (`lfs.oid`), `bits`, `label`, `is_default`, e estimar `min_ram_mb = max(((sizeMb * 1.45) + 900) arredondado para 100 MB, 1200)`;
     - Ordenar `quantizations` por `bits DESC, size_bytes DESC`.
   - No modo `--check`: validar também que todas as `quantizations` têm `bits` em `2..8`, `id` único globalmente, `file.endsWith('.gguf')`, `size_bytes > 0`, `min_ram_mb > 0`, nenhum `mmproj` ou `16-bit`/`1-bit`, e que exatamente 1 quantização por modelo base está marcada como `is_default: true`.
3. **Executar `dart run tool/build_catalog.dart --update` e `dart run tool/build_catalog.dart --check`** para popular `assets/catalog.json` com todas as ~110 quantizações reais de 8 a 2 bits.
4. **Atualizar consumidores do catálogo para reconhecer qualquer quantização (`ModelManager`, `ModelDownloadController`, `HomeScreen`):**
   - Em `lib/domain/model_manager.dart` (`syncExistingModelsFromDisk`): iterar sobre `catalog.allDownloadableVariants` em vez de apenas `catalog.models`, descobrindo automaticamente qualquer quantização (8 a 2 bits) salva em `Lori/models/`;
   - Em `lib/domain/model_download_controller.dart`: substituir buscas em `catalog.models` por `catalog.findById(id)` para que fila FIFO, pausa/retomada, finalização e reconciliação pós force-close funcionem para qualquer quantização;
   - Em `lib/features/home/home_screen.dart`: usar `catalog.findById(activeId)` ao montar o `ModelSummaryCard` do modelo ativo.

**Commit sugerido:** `feat(catalog): add family, params metadata and 2-bit to 8-bit quantizations catalog`

---

### Etapa 2 — Seleção Determinística do "Melhor Modelo", Busca e Ordenação (`DeviceCapabilityService` + `ModelCatalogOrganizer`)

**Arquivos envolvidos:**
- `lib/data/catalog/device_capability_service.dart`
- `lib/domain/model_catalog_organizer.dart` (novo — lógica pura e 100% testável!)
- `test/model_catalog_organizer_test.dart` (novo)

**Ações:**
1. **Seleção de 1 único "Melhor modelo" em `DeviceCapabilityService` (`lib/data/catalog/device_capability_service.dart`):**
   - Criar método `CatalogModel selectBestModel(List<CatalogModel> baseModels, DeviceSpecs specs)`:
     - Avalia cada modelo base (em sua quantização padrão `Q4_K_M`) contra `specs.totalRamMb` e `specs.freeDiskBytes`;
     - Entre os compatíveis (`evaluate(m, specs).isCompatible == true`), aplica uma regra de pontuação clara e determinística:
       - **Faixa 6 GB+ (`totalRamMb >= 5500`):** prefere geração mais recente + maior capacidade (`Qwen 3.5 2B Q4_K_M`, depois `Qwen 3 1.7B Q4_K_M`);
       - **Faixa 4 GB a 5.5 GB (`3500 <= totalRamMb < 5500`):** prefere equilíbrio entre qualidade e folga de memória (`Qwen 3 1.7B Q4_K_M` se `totalRamMb >= 4200`, ou `Qwen 3.5 0.8B Q4_K_M` se `totalRamMb < 4200` para evitar OOM em celulares de 4 GB reais);
       - **Faixa < 3.5 GB (`totalRamMb < 3500`):** prefere leveza máxima compatível (`Qwen 3.5 0.8B Q4_K_M` se `>= 2000 MB`, senão `Qwen 3 0.6B Q4_K_M`);
     - **Fallback seguro:** se nenhum modelo couber no limite estrito (ex.: disco quase cheio ou aparelho com < 1.8 GB), retorna o modelo de menor `minRamMb` (`Qwen 3 0.6B Q4_K_M`), exibindo o aviso de compatibilidade no card.
2. **Criar serviço puro `ModelCatalogOrganizer` (`lib/domain/model_catalog_organizer.dart`):**
   - Definir enum de ordenação:
     ```dart
     enum ModelSortOption {
       alphabetical('Alfabética'),
       parameters('Parâmetros'),
       sizeMb('Tamanho (MB)');

       final String labelPt;
       const ModelSortOption(this.labelPt);
     }
     ```
   - Definir `class ModelFamilyGroup`:
     - `String familyName` (ex.: `'Qwen 3.5'`, `'Qwen 3'`, `'Qwen 2.5'`, `'Llama 3.2'`);
     - `int familyOrder`;
     - `List<CatalogModel> models` (variantes de parâmetros daquela família, já filtradas e ordenadas).
   - Implementar `List<ModelFamilyGroup> organize({required List<CatalogModel> baseModels, required String searchQuery, required ModelSortOption sortOption, required bool ascending, required bool advancedMode})`:
     - **Busca (case-insensitive e sem acentos via `normalizePtBr`):**
       - Casa contra `displayName`, `family`, `variantLabel`, `descriptionPt`, `tags`, `license` e, quando `advancedMode == true`, também contra os nomes de `quantizations` (ex.: pesquisar `"Q8"`, `"IQ2"`, `"0.8b"`, `"Qwen 3.5"`, `"Llama"` funciona instantaneamente!).
     - **Agrupamento por versão/família:** agrupa os modelos filtrados por `family` (`Qwen 3.5` → `[0.8B, 2B]`, `Qwen 3` → `[0.6B, 1.7B]`, etc.).
     - **Ordenação (tanto dentro de cada grupo quanto entre grupos):**
       - `ModelSortOption.alphabetical`: ordena grupos por `familyName` (A→Z ou Z→A) e variantes dentro do grupo por `displayName`;
       - `ModelSortOption.parameters`: ordena variantes dentro de cada grupo por `paramsBillions` (crescente ou decrescente) e grupos pelo menor (se crescente) ou maior (se decrescente) `paramsBillions` do grupo (desempate por `familyOrder`);
       - `ModelSortOption.sizeMb`: ordena variantes dentro de cada grupo por `sizeBytes` (crescente ou decrescente) e grupos pelo menor/maior `sizeBytes` representativo (desempate por `familyOrder`).
   - Adicionar helper `List<ModelQuantization> filterQuantizations(CatalogModel model, {String searchQuery = '', int? bitsFilter})` para filtrar quantizações de um modelo por faixa de bits (`8, 6, 5, 4, 3, 2`) ou termo de busca no Modo Avançado.
3. **Testes unitários (`test/model_catalog_organizer_test.dart`):**
   - Verificar `selectBestModel` em 2 GB, 3.2 GB, 4 GB, 6 GB e 8 GB de RAM;
   - Verificar busca por nome, família, parâmetros (`"0.8b"`) e quantização (`"Q8_0"` com `advancedMode: true`);
   - Verificar agrupamento por versão (`Qwen 3.5` contendo `0.8B` e `2B`, `Qwen 3` contendo `0.6B` e `1.7B`);
   - Verificar ordenação alfabética, por quantidade de parâmetros (`paramsBillions`) e por tamanho em MB (`sizeBytes`), em ordem crescente e decrescente.

**Commit sugerido:** `feat(models): add best-model selector and family/search/sort catalog organizer`

---

### Etapa 3 — Nova UI Organizada da `ModelsScreen` (Header de Busca/Ordenação/Modo Avançado + Melhor Modelo + Grupos por Versão + Seletor de Quantizações 8–2 bits)

**Arquivos envolvidos:**
- `lib/features/models/models_screen.dart`
- `lib/features/models/widgets/models_header_controls.dart` (novo — mantém `models_screen.dart` limpo e modular!)
- `lib/features/models/widgets/model_variant_card.dart` (novo — card unificado para modo padrão e expansor organizado de quantizações 8–2 bits no Modo Avançado)
- `test/widget_test.dart`

**Ações:**
1. **Header de controles no topo (`lib/features/models/widgets/models_header_controls.dart`):**
   - **Barra de pesquisa:** `TextField` com hint `'Pesquisar modelo (ex: Qwen 3.5, 0.8B, Llama)…'`, ícone `Icons.search_rounded`, botão limpar `Icons.close_rounded` quando preenchida;
   - **Linha de controles abaixo da busca:**
     - **Botão de Ordenação (`PopupMenuButton<ModelSortOption>`):** exibe o critério atual (`Ordenar: Parâmetros`, `Ordenar: Alfabética`, `Ordenar: Tamanho (MB)`) + botão de direção (`Icons.arrow_upward_rounded` / `Icons.arrow_downward_rounded` com tooltip `'Crescente'` / `'Decrescente'`);
     - **Botão/Switch "Modo Avançado":** pill interativo com ícone `Icons.tune_rounded`, destaque em `LoriTokens.accent` quando ativo, persistido em `app_settings['models_advanced_mode']` (`'true'`/`'false'`).
   - Quando o Modo Avançado estiver ligado, exibir uma faixa compacta informativa:
     > *"Modo Avançado ativo — escolha qualquer quantização de 8 a 2 bits dentro de cada modelo."*
2. **Hierarquia limpa na `ModelsScreen` (`lib/features/models/models_screen.dart`):**
   1. **Header fixo/topo:** `ModelsHeaderControls` (Busca + Ordenação + Modo Avançado);
   2. **Banners operacionais (apenas quando existem):** Download Interrompido e Fila FIFO;
   3. **Destaque único logo abaixo do header:** seção `MELHOR MODELO PARA SEU APARELHO` exibindo **apenas 1 card destacado** (`gradient: LoriTokens.heroCardGradient`, `enableGlow: true`, badge `Melhor para seu aparelho`, resumo de RAM detectada `RAM detectada: XXXX MB`) — oculto apenas enquanto o usuário estiver digitando uma busca ativa para priorizar os resultados filtrados;
   4. **Seções agrupadas por versão/família:**
      - Para cada `ModelFamilyGroup` retornado por `ModelCatalogOrganizer`:
        - Cabeçalho de seção com `SectionTitle(group.familyName.toUpperCase())` + contador (`2 versões`, etc.) e linha sutil separadora;
        - Lista dos `ModelVariantCard` daquela família (ex.: sob **`QWEN 3.5`** aparecem os cards **`Qwen 3.5 • 0.8B`** e **`Qwen 3.5 • 2B`**; sob **`QWEN 3`** aparecem **`Qwen 3 • 0.6B`** e **`Qwen 3 • 1.7B`**).
   5. **Rodapé:** card `PASTA DOS MODELOS` (`Armazenamento interno/Lori/models` + botão `Verificar pasta`) + atalho de rescan no AppBar (`IconButton(icon: Icons.folder_open_rounded)`), mantendo acesso rápido sem poluir o topo da tela!
3. **Card de variante + Modo Avançado super organizado (`lib/features/models/widgets/model_variant_card.dart`):**
   - **No modo padrão (`advancedMode == false`):**
     - Exibe cabeçalho com nome da variante (`Qwen 3.5 0.8B`), badge de parâmetros (`0.8B`) + quantização padrão (`Q4_K_M`), tamanho, RAM mín., descrição PT-BR, tags, barra de progresso (quando baixando/na fila/pausado/interrompido) e botões **Baixar / Adicionar à fila / Pausar / Retomar / Usar modelo / Ativo / Excluir**.
     - Se o usuário tiver uma quantização **não-padrão** já instalada daquela variante (baixada anteriormente no Modo Avançado, ex.: `Q8_0`), exibir um chip discreto `"Instalado: Q8_0 (Ativo)"` com ação rápida para usar/excluir, evitando que modelos instalados "sumam" ao desligar o Modo Avançado!
   - **No Modo Avançado (`advancedMode == true`):**
     - Mantém o card principal limpo e adiciona uma área expansível organizada **"Quantizações (8 a 2 bits) • N opções"** (expansível ao toque, ou já expandida se a busca casar com uma quantização específica ou se houver download ativo numa quantização não-padrão):
       - **Chips rápidos de filtro por precisão em bits:** `Todos`, `8 bits`, `6 bits`, `5 bits`, `4 bits`, `3 bits`, `2 bits` (mostrando apenas os grupos de bits existentes naquele modelo);
       - **Lista compacta de quantizações (ordenada de 8 → 2 bits):** cada linha exibe:
         - Nome da quantização (`Q8_0`, `UD-Q6_K_XL`, `Q5_K_M`, `Q4_K_M`, `IQ4_XS`, `Q3_K_M`, `Q2_K`, `UD-IQ2_M`, etc.) + badge de bits (`8b`, `6b`, `5b`, `4b`, `3b`, `2b`) + badge `Padrão` na `Q4_K_M`;
         - Metadados na segunda linha: `tamanho exato (MB/GB) • RAM mín. XXXX MB` + alerta sutil em `LoriTokens.warning` para `2-bit` (`"Precisão reduzida"`) ou em `LoriTokens.danger` se exceder a RAM/disco do aparelho;
         - Barra de progresso inline se aquela quantização estiver em download / na fila / pausada / interrompida;
         - Botão de ação individual compacto (`Baixar` / `Fila` / `Pausar` / `Retomar` / `Usar` / `Ativo` / `Excluir`).
4. **Atualizar testes de widget (`test/widget_test.dart`):**
   - Verificar que `ModelsScreen` exibe a barra de pesquisa, botão de ordenação, switch **Modo Avançado**, a seção única `MELHOR MODELO PARA SEU APARELHO` e os grupos por versão (`QWEN 3.5`, `QWEN 3`, `QWEN 2.5`, `LLAMA 3.2`);
   - Verificar busca em tempo real (ex.: digitar `"Qwen 3.5"` filtra exibindo apenas `Qwen 3.5 0.8B` e `Qwen 3.5 2B`);
   - Verificar ativação do **Modo Avançado** exibindo a lista de quantizações (de `8 bits` a `2 bits`, ex.: `Q8_0` e `Q2_K`/`UD-IQ2_M`);
   - Garantir que os testes existentes (`ModelsScreen displays public Lori/models path...` e `ModelsScreen persists download bar...`) continuem passando (rolando até `PASTA DOS MODELOS` se estiver no rodapé, ou verificando via `scrollUntilVisible`).

**Commit sugerido:** `feat(ui): redesign ModelsScreen with search, sort, best model, version groups and advanced quantizations`

---

### Etapa 4 — Abrir o Chat Diretamente no Final da Conversa (`ChatScreen`)

**Arquivos envolvidos:**
- `lib/features/chat/chat_screen.dart`
- `test/widget_test.dart`

**Ações:**
1. **Converter a lista de mensagens para `reverse: true` (`lib/features/chat/chat_screen.dart:519-552`):**
   - Em `ListView.separated`:
     - Definir `reverse: true`;
     - Mapear o índice do fim para o começo:
       ```dart
       final realIndex = _messages.length - 1 - index;
       final msg = _messages[realIndex];
       ```
     - Ajustar `isTyping`: continua checando `realIndex == _messages.length - 1` (que agora é `index == 0`).
   - **Resultado imediato:**
     - Ao abrir o chat (`_initConversationFromDb`), o `ScrollController` já começa em `offset == 0.0`, que corresponde à **última mensagem** — zero pulo visual, zero atraso e 100% confiável mesmo com centenas de mensagens!
     - Ao trocar de conversa em `_showConversationHistorySheet`, chamar `_jumpToBottom()` (`_scrollController.jumpTo(0.0)` em `addPostFrameCallback`) para garantir que a conversa selecionada também abra na última mensagem.
2. **Atualizar `_scrollToBottom` e controle inteligente de auto-scroll:**
   - Adicionar flag `_isNearBottom = true` via listener no `_scrollController`:
     - Em `reverse: true`, `_isNearBottom = !_scrollController.hasClients || _scrollController.offset <= 120.0`.
   - Atualizar `_scrollToBottom({bool force = false, bool animated = true})`:
     - Se `!force && !_isNearBottom`, não força o scroll para baixo caso o usuário tenha rolado para cima para ler mensagens antigas durante o streaming;
     - Caso contrário, anima (ou salta com `jumpTo(0.0)` quando `animated == false`) para `0.0` (que é o final real da conversa em `reverse: true`)!
   - Em `_handleSendText`, chamar `_scrollToBottom(force: true)` ao enviar nova mensagem para que a resposta da Lori sempre fique visível.
3. **Botão discreto "Ir para o final" (↓) quando rolado para cima:**
   - Sobrepor um `Positioned(right: 14, bottom: 12)` dentro de um `Stack` envolvendo a lista de mensagens quando `!_isNearBottom && _messages.isNotEmpty`, com botão circular discreto (`LoriTokens.surfaceElevated`, borda `LoriTokens.borderAccent`, ícone `Icons.keyboard_arrow_down_rounded`) que chama `_scrollToBottom(force: true)`.
4. **Teste de widget de regressão (`test/widget_test.dart`):**
   - Criar uma conversa no `AppDatabase.inMemory()` com **30 mensagens** (`Mensagem 1` até `Mensagem 30`), montar `ChatScreen()` em uma tela `412×915` e verificar que:
     - `Mensagem 30` (final da conversa) está **imediatamente visível** na tela ao abrir o chat;
     - `Mensagem 1` (início da conversa) está fora da viewport inicial (acima do scroll), confirmando que o chat abriu no final e não no início!

**Commit sugerido:** `fix(chat): open ChatScreen anchored at latest message with reverse ListView`

---

### Etapa 5 — Verificação Final e Documentação

**Arquivos envolvidos:**
- `docs/DECISIONS.md` (registrar estratégia offline-first do catálogo multi-quantização 2–8 bits e `ListView(reverse: true)` no chat)

**Ações:**
1. Executar `dart run tool/build_catalog.dart --check` → deve passar validando todas as quantizações de 8 a 2 bits.
2. Executar `dart analyze` → **0 issues**.
3. Executar `flutter test` → **todos os testes verdes**.
4. Executar `flutter build apk --debug` (ou `--release`) para garantir build Android sem erros.

**Commit sugerido:** `docs: document multi-quantization catalog and reverse chat scroll decisions`

---

## 4. Critérios de Aceite e Validação

### 4.1. Testes automatizados obrigatórios
- `dart run tool/build_catalog.dart --check` passando com 6 modelos base e todas as quantizações de 8 a 2 bits (sem `mmproj`, `BF16/F16` ou `1-bit`);
- `test/model_catalog_organizer_test.dart`:
  - `selectBestModel` retorna sempre 1 único modelo adequado à RAM do dispositivo (2 GB, 4 GB, 6 GB, 8 GB);
  - Busca funciona por nome, versão/família, parâmetros e quantização;
  - Ordenação funciona corretamente por **Alfabética**, **Quantidade de parâmetros** e **Tamanho em MB** (crescente e decrescente);
  - Agrupamento por versão gera `Qwen 3.5` (`0.8B`, `2B`), `Qwen 3` (`0.6B`, `1.7B`), `Qwen 2.5` (`1.5B`) e `Llama 3.2` (`1B`).
- `test/widget_test.dart`:
  - `ModelsScreen`: barra de busca, ordenação, switch **Modo Avançado**, card único **Melhor modelo para seu aparelho**, grupos por versão e exibição das quantizações de 8 a 2 bits quando Modo Avançado está ativo;
  - `ChatScreen`: conversa com 30 mensagens abre imediatamente exibindo a mensagem #30 (final da conversa), sem mostrar a mensagem #1 no viewport inicial.

### 4.2. Checklist de Validação Manual no Android
- [ ] Abrir **Modelos Locais**: barra de pesquisa, botão de ordenação e botão **Modo Avançado** visíveis no topo.
- [ ] Logo abaixo do header, apenas **1 card destacado** exibindo o **Melhor modelo** para o dispositivo em uso.
- [ ] Abaixo do melhor modelo, grupos organizados por versão (**Qwen 3.5** → `0.8B` e `2B`; **Qwen 3** → `0.6B` e `1.7B`; **Qwen 2.5** → `1.5B`; **Llama 3.2** → `1B`).
- [ ] Testar busca (`"3.5"`, `"0.8b"`, `"Llama"`) e ordenação (**Alfabética**, **Parâmetros**, **Tamanho em MB**, alternando crescente/decrescente).
- [ ] Ativar **Modo Avançado**: expandir um modelo, filtrar entre `8 bits` e `2 bits`, iniciar o download de uma quantização alternativa (ex.: `Q8_0` ou `Q3_K_M`) e confirmar funcionamento com notificação + fila FIFO + ativação no chat.
- [ ] Abrir **Chat** com uma conversa longa (20+ mensagens) e confirmar que abre **direto na última mensagem**, sem mostrar o topo nem piscar; trocar de conversa no **Histórico** e confirmar o mesmo comportamento.
