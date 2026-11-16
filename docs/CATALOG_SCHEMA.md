# Schema do Catálogo de Modelos (`assets/catalog.json`)

O arquivo `assets/catalog.json` define os modelos GGUF curados disponíveis para download offline na Lori.

## Estrutura Raiz

| Campo | Tipo | Obrigatório | Descrição |
|---|---|---|---|
| `schema_version` | `int` | Sim | Versão do contrato do catálogo (`1`). |
| `updated_at` | `string` | Sim | Data ISO (`YYYY-MM-DD`) da última revisão. |
| `models` | `array` | Sim | Lista de objetos de modelo (mínimo 3). |

## Objeto `model`

| Campo | Tipo | Obrigatório | Descrição |
|---|---|---|---|
| `id` | `string` | Sim | Identificador único em kebab-case (`qwen3-1.7b-q4km`). |
| `display_name` | `string` | Sim | Nome exibido na UI (`Qwen3 1.7B Q4_K_M`). |
| `repo` | `string` | Sim | Repositório no Hugging Face (`org/repo`). |
| `file` | `string` | Sim | Nome exato do arquivo `.gguf`. |
| `size_bytes` | `int` | Sim | Tamanho em bytes do arquivo `.gguf` (0 se resolvido via `HEAD`). |
| `sha256` | `string?` | Não | Hash SHA-256 opcional para validação pós-download. |
| `min_ram_mb` | `int` | Sim | RAM mínima recomendada do aparelho em MB (`> 0`). |
| `context_length` | `int` | Sim | Janela de contexto padrão suportada (`4096`). |
| `license` | `string` | Sim | Identificador SPDX da licença (`Apache-2.0`, `Llama-3.2`). |
| `gated` | `bool` | Sim | `true` se exigir Token Bearer do Hugging Face e aceite de licença. |
| `chat_template` | `string` | Sim | Template (`auto`, `chatml`, `llama3`). |
| `thinking` | `string` | Sim | `"disable"` para desativar e filtrar blocos `<think>...</think>`. |
| `description_pt` | `string` | Sim | Resumo em português exibido na `ModelsScreen`. |
| `tags` | `string[]` | Sim | Rótulos (`padrão`, `recomendado`, `leve`, `rápido`). |

## Script de Curadoria e Validação

- Validar localmente / CI:
  ```bash
  dart run tool/build_catalog.dart --check
  ```
- Atualizar `size_bytes` e `sha256` consultando o Hugging Face:
  ```bash
  dart run tool/build_catalog.dart --update
  ```
