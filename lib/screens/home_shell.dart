import 'package:material_ui/material_ui.dart';

import '../controllers/app_controller.dart';
import '../controllers/chat_controller.dart';
import '../services/firestore_service.dart';
import '../services/gemini_service.dart';
import '../theme/app_theme.dart';
import 'chat_tab.dart';
import 'reviews_tab.dart';

/// Estrutura principal autenticada com cabeçalho fixo e abas Atendimento | Revisões.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.appController,
    required this.chatController,
    required this.geminiService,
    required this.firestoreService,
  });

  final AppController appController;
  final ChatController chatController;
  final GeminiService geminiService;
  final FirestoreService firestoreService;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedTabIndex = 0;

  void _selectTab(int index) {
    if (_selectedTabIndex == index) return;
    setState(() => _selectedTabIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.appController,
      builder: (context, _) {
        final appState = widget.appController.viewState;
        final canReview = appState.canAccessReviews;
        final activeIndex = canReview ? _selectedTabIndex : 0;
        final pendingCount = appState.pendingSuggestionsCount;

        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 64,
            titleSpacing: 20,
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            title: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.support_agent_rounded,
                    size: 20,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Copiloto Apolar',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                Tooltip(
                  message: appState.hasManual
                      ? 'Versão ativa do manual oficial em tempo real'
                      : 'Nenhum manual oficial publicado',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: appState.hasManual
                          ? colorScheme.secondaryContainer
                          : AppTheme.warningAmber.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      appState.manualVersionLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: appState.hasManual
                            ? colorScheme.onSecondaryContainer
                            : AppTheme.warningAmber,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                _HeaderTabButton(
                  label: 'Atendimento',
                  icon: Icons.chat_outlined,
                  selected: activeIndex == 0,
                  onTap: () => _selectTab(0),
                ),
                if (canReview) ...[
                  const SizedBox(width: 8),
                  _HeaderTabButton(
                    label: 'Revisões',
                    icon: Icons.fact_check_outlined,
                    selected: activeIndex == 1,
                    badgeCount: pendingCount,
                    onTap: () => _selectTab(1),
                  ),
                ],
              ],
            ),
            actions: [
              if (activeIndex == 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.tonalIcon(
                    onPressed: widget.chatController.resetSession,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Novo atendimento'),
                  ),
                ),
              IconButton(
                tooltip: appState.isDarkMode
                    ? 'Alternar para tema claro'
                    : 'Alternar para tema escuro',
                onPressed: widget.appController.toggleTheme,
                icon: Icon(
                  appState.isDarkMode
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
              ),
              IconButton(
                tooltip: 'Sair (${appState.userEmail ?? ''})',
                onPressed: () {
                  widget.chatController.resetSession();
                  widget.appController.signOut();
                },
                icon: const Icon(Icons.logout_rounded),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: IndexedStack(
            index: activeIndex,
            children: [
              ChatTab(
                appController: widget.appController,
                chatController: widget.chatController,
                firestoreService: widget.firestoreService,
                onGoToReviews: () {
                  if (canReview) _selectTab(1);
                },
              ),
              if (canReview)
                ReviewsTab(
                  appController: widget.appController,
                  geminiService: widget.geminiService,
                  firestoreService: widget.firestoreService,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _HeaderTabButton extends StatelessWidget {
  const _HeaderTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? colorScheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? colorScheme.primary.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$badgeCount',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

