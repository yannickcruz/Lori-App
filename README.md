# Lori — Sua Assistente Local, Sempre com Você

**Lori** é uma assistente virtual para Android em Flutter que roda **inteiramente no celular** (100% offline após baixar um modelo GGUF), sem conta, sem servidores externos e sem telemetria.

![Design de Referência](docs/design/reference.png)

---

## Guia do Usuário

### 1. Requisitos do Aparelho e Modelos Suportados

- **Sistema:** Android 8.0+ (API 26) com arquitetura `arm64-v8a`.
- **Espaço em disco:** varia conforme o modelo escolhido (de ~241 MB no **Gemma 3 270M Q4_K_M** até ~2,9 GB nos modelos 4B).
- **Memória RAM recomendada:**
  - **Aparelhos básicos (~2–4 GB de RAM):** **Gemma 3 270M**, **Qwen 3 0.6B** ou **Qwen 3.5 0.8B**.
  - **Aparelhos intermediários (~4–6 GB de RAM):** **Qwen 3 1.7B**, **Qwen 2.5 1.5B**, **Llama 3.2 1B** ou **SmolLM3 3B / Granite 4.1 3B** (em quantizações mais leves).
  - **Aparelhos com 6 GB de RAM:** **Qwen 3.5 2B**, **Ministral 3 3B** (`Instruct` ou `Reasoning`), **SmolLM3 3B**, **Granite 4.1 3B**.
  - **Aparelhos com 8 GB+ de RAM:** **Qwen 3.5 4B**, **Qwen 3 4B**, **Gemma 4 E2B**, **Gemma 3 4B**, **S5-Nano** (Maritaca AI, especializado em português brasileiro).

---

### 2. Primeiros Passos

1. **Instale o APK** (`lori-release.apk`) no aparelho Android.
2. **Escolha e baixe um modelo:**
   - Na tela inicial, toque no card de modelo ou entre em **Modelos**.
   - No topo da lista aparece o card **MELHOR MODELO PARA SEU APARELHO**, selecionado automaticamente de acordo com a RAM e o espaço livre do dispositivo.
   - Toque em **Baixar** no modelo desejado. Os downloads rodam em segundo plano em fila (FIFO) e validam a integridade do arquivo por **SHA-256**.
3. **Armazenamento público (`Lori/models`):**
   - Os arquivos `.gguf` ficam salvos na pasta pública `Lori/models` do aparelho, evitando ter que baixar novamente caso reinstale o app. Se você copiar um `.gguf` manualmente para lá, toque em **Verificar pasta** na aba **Modelos** para detectá-lo e ativá-lo.
4. **Comece a conversar:** volte à tela inicial e toque em **Conversar com a Lori**.

---

### 3. Como Usar o Chat

O chat abre diretamente na mensagem mais recente e oferece um fluxo híbrido entre **linguagem natural** e **ferramentas locais**:

- **Conversa offline com IA:** qualquer pergunta livre (código, resumos, traduções, estudos, ideias) é respondida pelo modelo GGUF ativo na memória.
- **Ações inteligentes em português:** sem precisar usar comandos especiais, você pode pedir:
  - **Alarmes:** *"Coloca um alarme para amanhã às 7 da manhã"* (com confirmação rápida via chips `✓ Sim` / `✕ Não` e desambiguação de período quando necessário).
  - **Timers no app:** *"Timer de 10 minutos"*, *"pausar timer"*, *"retomar timer"*, *"quanto falta no timer?"*, *"cancelar timer"*.
  - **Tarefas:** *"Anota a tarefa comprar café até sexta"*, *"marca comprar café como feita"*, *"apaga a tarefa..."*.
  - **Agenda:** *"Agenda dentista dia 20 às 14h30"*.
  - **Calculadora determinística:** *"Quanto é 15% de 240?"* ou expressões matemáticas diretas.
- **Barra de atalhos rápidos (acima do teclado):** acesso direto para iniciar **Alarme**, **Timer**, **Tarefa**, **Agenda** ou **Calculadora**.
- **Menu de 3 pontos (`⋮`) no topo do chat:**
  - **Nova conversa** — inicia um novo chat preservando o histórico anterior.
  - **Histórico** — alterna entre conversas salvas ou exclui conversas antigas.
  - **Trocar modelo** — abre diretamente a tela de seleção/download de modelos.
  - **Aumentar tamanho da resposta** — leva direto para o slider de tokens de resposta nas **Configurações** caso uma resposta longa tenha sido cortada.
  - **Limpar conversa** — limpa as mensagens da conversa atual.
  - **Configurações** — abre a tela completa de configurações.
- **Header de estatísticas (opcional):** quando habilitado nas Configurações, exibe abaixo do topo do chat uma barra compacta com **tok/s**, **tokens totais no chat**, **tokens da última pergunta**, **temperatura da CPU** (ou da bateria em aparelhos com sensor restrito), **RAM usada pelo app** e **modelo + backend ativo**.

---

### 4. Aba Modelos (Pesquisa, Ordenação e Modo Avançado)

1. **Barra de pesquisa:** pesquise por nome (`Qwen 3.5`, `Gemma 4`, `S5-Nano`), tamanho (`270M`, `E2B`, `4B`) ou, no Modo Avançado, pelo formato de quantização (`Q8_0`, `Q3_K_M`, `2 bits`).
2. **Ordenação (`Ordenar:`):** organize por **Versão** (ordem de família), **Alfabética**, **Parâmetros** ou **Tamanho (MB)**, invertendo crescente/decrescente com o botão de seta ao lado.
3. **Organização por família:** modelos são agrupados por família (**Qwen 3.5**, **Qwen 3**, **Qwen 2.5**, **Gemma 4**, **Gemma 3**, **Llama 3.2**, **SmolLM3**, **Granite 4.1**, **Ministral 3**, **S5**).
4. **Modo Avançado:** por padrão o app exibe a quantização recomendada (`Q4_K_M`). Ativando o **Modo Avançado**, cada card libera todas as quantizações disponíveis de **2 a 8 bits** com filtros por precisão:
   - **6–8 bits (`Q6_K`, `Q8_0`):** máxima fidelidade e precisão, porém arquivos maiores e maior consumo de RAM.
   - **4 bits (`Q4_K_M`, `IQ4_XS`):** melhor equilíbrio geral entre qualidade, velocidade e memória.
   - **2–3 bits (`Q3_K_M`, `IQ2_M`, `Q2_K`):** arquivos bem menores para economizar espaço/RAM, com perda gradual de qualidade em tarefas complexas.

---

### 5. Minhas Tarefas, Agenda e Alarmes

- **Minhas Tarefas:**
  - Crie tarefas pelo botão **Criar** (com nome, prazo opcional e descrição) ou diretamente pelo chat.
  - Alterne entre as abas **Em Andamento** e **Histórico** (`Feito` / `Não concluído`), com agrupamento por data de criação e filtros/ordenação.
  - Ao mover uma tarefa para o histórico, uma notificação com botão **Desfazer** em ciano fica visível por **5 segundos** para reverter imediatamente se precisar.
- **Agenda e Alarmes:** visualize compromissos salvos localmente pela Lori e exporte eventos para o aplicativo de Calendário do Android quando desejar.

---

### 6. Guia Completo de Configurações

> **Salvamento automático:** não existe botão de salvar — **todas as configurações são gravadas automaticamente** assim que você ajusta um controle, alterna uma opção ou edita um campo de texto. Alterações em contexto, modo CPU/GPU ou camadas GPU também descarregam o modelo atual com segurança para que ele seja recarregado com a nova configuração na próxima mensagem.

#### Parâmetros de Geração
- **Temperatura (`0.10` a `1.20`, padrão `0.60`):**
  - Valores **menores** (`0.10–0.40`): respostas mais diretas, determinísticas e previsíveis (ótimo para código, comandos e fatos).
  - Valores **maiores** (`0.80–1.20`): respostas mais variadas e criativas, com maior chance de divagação em modelos pequenos.
- **Tamanho máximo da resposta (`512` a `8192` tokens, padrão `1024`, incrementos de `512`):**
  - Define quantos tokens a Lori pode gerar em **uma única resposta**.
  - Se uma resposta longa (como código completo ou textos extensos) parar antes do fim, aumente este slider — ou use o atalho **Aumentar tamanho da resposta** no menu `⋮` do chat.
  - **Aviso a partir de `4096` tokens:** o app exibe um lembrete explicando que respostas muito longas aumentam o tempo de espera, aquecimento/consumo de bateria, reduzem o histórico mantido na memória e podem gerar repetições em modelos compactos.
- **Contexto máximo (`2048`, `4096` ou `8192` tokens, padrão `4096`):**
  - Controla a janela total de memória da conversa (instrução do sistema + histórico recente + pergunta atual + espaço da resposta).
  - Valores maiores preservam conversas mais longas, mas consomem mais RAM.
- **Mostrar estatísticas nas conversas (`Desligado` por padrão):**
  - Liga/desliga a barra técnica compacta abaixo do cabeçalho do chat (`tok/s`, tokens, temperatura, RAM e modelo).

#### Aceleração de Hardware (CPU / GPU Vulkan)
- **Compatibilidade Vulkan:** exibe se o aparelho possui suporte a Vulkan, versão do driver e GPUs detectadas.
- **Modo de processamento:**
  - **Automático (Recomendado):** usa GPU Vulkan com segurança quando compatível e cai automaticamente para CPU se detectar incompatibilidade.
  - **Somente CPU:** executa 100% na CPU ARM64 (`arm64-v8a`), útil caso seu aparelho seja mais rápido ou estável na CPU.
  - **GPU Vulkan:** força aceleração Vulkan com offload de camadas para a GPU.
- **Offload automático de camadas na GPU + Execução híbrida (`0` a `40` camadas):**
  - Quando o modo não está em CPU, você pode deixar o offload em **Automático** ou escolher manualmente quantas camadas rodam na GPU (`0`, `8`, `16`, `24`, `32` ou via slider `0–40`); tokenização, sampling e camadas excedentes seguem na CPU.
- **Sentinel de segurança (Fallback automático):** se o app detectar falha ao carregar um modelo via Vulkan, ele bloqueia Vulkan preventivamente e alterna para CPU; quando quiser testar novamente (por exemplo, após trocar de modelo ou atualizar o sistema), toque em **Tentar reativar Vulkan**.
- **Benchmark CPU vs. Vulkan:** executa prompts padronizados medindo **prompt processing (tok/s)**, **geração (tok/s)**, **TTFT (tempo até o primeiro token)**, **RAM**, **estabilidade** e recomenda a melhor configuração para o seu celular, com botão de 1 toque para aplicá-la.

#### Persona, Hugging Face e Dados
- **Persona da Lori:** exibe o prompt base da assistente e permite adicionar **Instruções extras (opcional)** (ex.: *"Responda sempre em tópicos curtos"*), com botão **Restaurar padrão da Lori** para limpar as instruções extras.
- **Token de acesso Hugging Face (`hf_...`):** necessário apenas caso utilize modelos privados ou *gated* no futuro; armazenado com segurança no **Android Keystore**.
- **Dados e Armazenamento:** permite apagar o histórico de conversas, tarefas e eventos locais (mantendo os arquivos `.gguf` baixados intactos).

---

### 7. Dicas Rápidas e Solução de Problemas

- **A resposta parou no meio de um código ou lista:** abra o menu `⋮` no chat → **Aumentar tamanho da resposta** e suba o slider para `1536`, `2048` ou mais.
- **App lento ou fechando por falta de memória:** escolha um modelo menor ou uma quantização de **3 ou 4 bits** na aba **Modelos**, reduza o **Contexto máximo** para `2048` e rode o **Benchmark CPU vs. Vulkan** para confirmar se **CPU** ou **Vulkan** é mais veloz no seu chipset.
- **Aparelho esquentando em respostas longas:** mantenha o tamanho máximo de resposta em `1024`–`2048` tokens e evite offload exagerado na GPU se a CPU já entregar boa taxa de `tok/s`.

---

## Para Desenvolvedores

```bash
# Instalar dependências
flutter pub get

# Validar o catálogo de modelos (assets/catalog.json)
dart run tool/build_catalog.dart --check

# Atualizar quantizações 2-8 bits via Hugging Face API
dart run tool/build_catalog.dart --update

# Executar análise estática e suíte de testes
dart analyze
flutter test

# Gerar APK Release
flutter build apk --release
```

### Documentação Adicional

- [Guia do Agente](AGENT_GUIDE.md)
- [Progresso das Fases](docs/PROGRESS.md)
- [Decisões Arquiteturais](docs/DECISIONS.md)
- [Schema do Catálogo](docs/CATALOG_SCHEMA.md)
- [Build Nativo (llama.cpp + Vulkan)](docs/NATIVE_BUILD.md)
- [Release e Assinatura](docs/RELEASE.md)
