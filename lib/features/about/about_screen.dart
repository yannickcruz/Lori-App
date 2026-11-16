import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../shared_widgets/chat_widgets.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return LoriScaffold(
      appBar: AppBar(
        leading: const BackButton(color: LoriTokens.accent),
        title: const SectionTitle('SOBRE O LORI'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(LoriTokens.screenPaddingH),
        children: [
          const Center(child: LoriAvatar(size: 84)),
          const SizedBox(height: 12),
          const Center(
            child: Text('Lori v1.0.0+1', style: LoriTypography.chatHeaderName),
          ),
          const SizedBox(height: 4),
          const Center(
            child: Text(
              'SUA ASSISTENTE LOCAL, SEMPRE COM VOCÊ',
              style: LoriTypography.heroSlogan,
            ),
          ),
          const SizedBox(height: 20),
          const LoriCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle('PRIVACIDADE E EXECUÇÃO LOCAL'),
                SizedBox(height: 8),
                Text(
                  'A Lori roda 100% no seu aparelho Android usando modelos locais quantizados (GGUF / llama.cpp). '
                  'Nenhuma conversa, tarefa ou evento é enviado para servidores externos. '
                  'A única conexão de rede usada pelo app é para baixar os arquivos de modelo diretamente do Hugging Face.',
                  style: LoriTypography.messageBody,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const LoriCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionTitle('AVISO SOBRE MODELOS COMPACTOS'),
                SizedBox(height: 8),
                Text(
                  'Modelos compactos (0.6B a 1.7B parâmetros) são otimizados para rodar em celulares, mas podem cometer erros factuais. '
                  'Para cálculos, alarmes e timers, a Lori utiliza ferramentas determinísticas do próprio aplicativo para garantir precisão.',
                  style: LoriTypography.ctaSubtitle,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: NeonOutlinedButton(
              label: 'Licenças de código aberto',
              icon: Icons.description_outlined,
              onPressed: () {
                showLicensePage(
                  context: context,
                  applicationName: 'Lori',
                  applicationVersion: '1.0.0+1',
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
