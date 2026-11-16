import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../shared_widgets/chat_widgets.dart';
import '../shared_widgets/lori_card.dart';
import '../shared_widgets/lori_scaffold.dart';
import '../shared_widgets/shared_components.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 0;

  static const _pages = [
    (
      'Conheça a Lori',
      'Sua assistente pessoal local em português do Brasil. Converse e execute ações como alarmes, timers, tarefas, agenda e cálculos.',
      Icons.sms_rounded,
    ),
    (
      '100% Offline e Privada',
      'Sem conta, sem nuvem e sem telemetria. Tudo roda direto no processador do seu Android.',
      Icons.shield_outlined,
    ),
    (
      'Primeiro Modelo Recomendado',
      'O modelo padrão Qwen3 1.7B Q4_K_M oferece ótimo equilíbrio entre inteligência e velocidade para o seu aparelho.',
      Icons.memory_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final page = _pages[_step];

    return LoriScaffold(
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: LoriAvatar(size: 96)),
            const SizedBox(height: 24),
            LoriCard(
              enableGlow: true,
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(page.$3, color: LoriTokens.accent, size: 44),
                  const SizedBox(height: 16),
                  Text(
                    page.$1,
                    style: LoriTypography.ctaTitle,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    page.$2,
                    style: LoriTypography.messageBody,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (_step > 0)
                  TextButton(
                    onPressed: () => setState(() => _step--),
                    child: const Text('Voltar'),
                  )
                else
                  const SizedBox.shrink(),
                NeonOutlinedButton(
                  label: _step < _pages.length - 1 ? 'Próximo' : 'Começar',
                  onPressed: () {
                    if (_step < _pages.length - 1) {
                      setState(() => _step++);
                    } else {
                      context.go('/');
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
