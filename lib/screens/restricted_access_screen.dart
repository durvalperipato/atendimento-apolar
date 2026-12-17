import 'package:material_ui/material_ui.dart';

import '../controllers/app_controller.dart';

/// Tela exibida quando o usuário autenticou no Google, mas seu e-mail não
/// consta na allowlist autorizada do MVP.
class RestrictedAccessScreen extends StatelessWidget {
  const RestrictedAccessScreen({
    super.key,
    required this.appController,
  });

  final AppController appController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: appController,
      builder: (context, _) {
        final state = appController.viewState;
        final email = state.userEmail ?? 'conta desconhecida';

        return Scaffold(
          body: Stack(
            children: [
              Positioned(
                top: 16,
                right: 16,
                child: IconButton(
                  tooltip: state.isDarkMode
                      ? 'Alternar para tema claro'
                      : 'Alternar para tema escuro',
                  onPressed: appController.toggleTheme,
                  icon: Icon(
                    state.isDarkMode
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                  ),
                ),
              ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Icon(
                                  Icons.lock_outline_rounded,
                                  size: 32,
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              'Acesso restrito',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'A conta "$email" não está autorizada a utilizar o Copiloto de Atendimento Apolar.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Entre com uma conta Google liberada ou solicite a inclusão do seu e-mail ao administrador.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 24),
                            FilledButton.icon(
                              onPressed: appController.signOut,
                              icon: const Icon(Icons.logout_rounded),
                              label: const Text('Sair e trocar de conta'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

