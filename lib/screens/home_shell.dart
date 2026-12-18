import 'package:material_ui/material_ui.dart';

import '../constants/app_config.dart';
import '../controllers/app_controller.dart';
import '../controllers/chat_controller.dart';
import '../services/firestore_service.dart';
import '../services/gemini_service.dart';
import '../theme/app_theme.dart';
import 'chat_tab.dart';
import 'reviews_tab.dart';
import 'settings_tab.dart';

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
        final isCompact = MediaQuery.sizeOf(context).width < 920;

        return Scaffold(
          appBar: AppBar(
            toolbarHeight: isCompact ? 56 : 64,
            titleSpacing: isCompact ? 12 : 20,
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
                  width: isCompact ? 30 : 34,
                  height: isCompact ? 30 : 34,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    Icons.support_agent_rounded,
                    size: isCompact ? 18 : 20,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Copiloto Apolar',
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: isCompact ? 15 : null,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message:
                      'Versão do app: v$kAppVersion • Manual oficial: ${appState.manualVersionLabel}',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'v$kAppVersion',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
                if (!isCompact) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: appState.hasManual
                        ? 'Versão ativa do manual oficial em tempo real'
                        : 'Nenhum manual oficial publicado',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: appState.hasManual
                            ? colorScheme.surfaceContainerHighest
                            : AppTheme.warningAmber.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Manual ${appState.manualVersionLabel}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: appState.hasManual
                              ? colorScheme.onSurfaceVariant
                              : AppTheme.warningAmber,
                        ),
                      ),
                    ),
                  ),
                ],
                if (!isCompact) ...[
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
                    const SizedBox(width: 8),
                    _HeaderTabButton(
                      label: 'Configurações',
                      icon: Icons.settings_outlined,
                      selected: activeIndex == 2,
                      onTap: () => _selectTab(2),
                    ),
                  ],
                ],
              ],
            ),
            actions: [
              if (activeIndex == 0)
                if (isCompact)
                  IconButton(
                    tooltip: 'Novo atendimento',
                    onPressed: widget.chatController.resetSession,
                    icon: const Icon(Icons.add_comment_outlined),
                  )
                else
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
              SizedBox(width: isCompact ? 4 : 12),
            ],
          ),
          bottomNavigationBar: isCompact && canReview
              ? NavigationBar(
                  selectedIndex: activeIndex,
                  onDestinationSelected: _selectTab,
                  height: 64,
                  destinations: [
                    const NavigationDestination(
                      icon: Icon(Icons.chat_outlined),
                      selectedIcon: Icon(Icons.chat_rounded),
                      label: 'Atendimento',
                    ),
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: pendingCount > 0,
                        label: Text('$pendingCount'),
                        child: const Icon(Icons.fact_check_outlined),
                      ),
                      selectedIcon: Badge(
                        isLabelVisible: pendingCount > 0,
                        label: Text('$pendingCount'),
                        child: const Icon(Icons.fact_check_rounded),
                      ),
                      label: 'Revisões',
                    ),
                    const NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings_rounded),
                      label: 'Configurações',
                    ),
                  ],
                )
              : null,
          body: IndexedStack(
            index: activeIndex,
            children: [
              ChatTab(
                appController: widget.appController,
                chatController: widget.chatController,
                firestoreService: widget.firestoreService,
                onGoToSettings: () {
                  if (canReview) _selectTab(2);
                },
              ),
              if (canReview)
                ReviewsTab(
                  appController: widget.appController,
                  geminiService: widget.geminiService,
                  firestoreService: widget.firestoreService,
                ),
              if (canReview)
                SettingsTab(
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

