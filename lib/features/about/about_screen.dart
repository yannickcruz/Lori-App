import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../shared_widgets/chat_widgets.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';
import 'author_credits.dart';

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
                  'Modelos compactos (0.6B a 2B parâmetros) são otimizados para rodar em celulares, mas podem cometer erros factuais. '
                  'Para cálculos, alarmes e timers, a Lori utiliza ferramentas determinísticas do próprio aplicativo para garantir precisão.',
                  style: LoriTypography.ctaSubtitle,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          LoriCard(
            borderColor: LoriTokens.borderAccent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('CRÉDITOS E AUTORIA'),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: LoriTokens.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: LoriTokens.borderAccent),
                      ),
                      child: const Icon(
                        Icons.person_rounded,
                        color: LoriTokens.accent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Desenvolvido por',
                            style: LoriTypography.messageTime.copyWith(
                              fontSize: 11.5,
                              color: LoriTokens.textHint,
                            ),
                          ),
                          const Text(
                            LoriAuthorCredits.authorName,
                            style: LoriTypography.modelName,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'Autor e criador da Lori — assistente pessoal offline com inferência local em dispositivos Android.',
                  style: LoriTypography.ctaSubtitle,
                ),
                const SizedBox(height: 12),
                InkWell(
                  key: const Key('about_author_github_button'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => LoriAuthorCredits.openGitHub(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: LoriTokens.surfaceInputInner,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: LoriTokens.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.code_rounded,
                          color: LoriTokens.accent,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'GitHub oficial do autor',
                                style: LoriTypography.messageTime.copyWith(
                                  fontSize: 11,
                                  color: LoriTokens.textHint,
                                ),
                              ),
                              Text(
                                LoriAuthorCredits.githubUrl,
                                style: LoriTypography.ctaSubtitle.copyWith(
                                  color: LoriTokens.accentSoft,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.open_in_new_rounded,
                          color: LoriTokens.accent,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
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
