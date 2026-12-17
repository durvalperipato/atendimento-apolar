import 'package:material_ui/material_ui.dart';

import '../models/manual_update_proposal.dart';
import '../theme/app_theme.dart';

/// Modal de pré-visualização Antes vs. Depois (vermelho/verde) antes de
/// publicar uma atualização aprovada do manual oficial.
class ManualDiffDialog extends StatelessWidget {
  const ManualDiffDialog({
    super.key,
    required this.proposal,
  });

  final ManualUpdateProposal proposal;

  /// Exibe o modal e retorna `true` quando o revisor confirma a publicação.
  static Future<bool?> show(
    BuildContext context, {
    required ManualUpdateProposal proposal,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManualDiffDialog(proposal: proposal),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.difference_outlined),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Revisar alteração do manual (base v${proposal.baseVersion} → v${proposal.baseVersion + 1})',
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (proposal.secaoAfetada.isNotEmpty) ...[
                Text(
                  'Seção afetada',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  proposal.secaoAfetada,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                'Resumo da alteração',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  proposal.resumoAlteracao,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final sideBySide = constraints.maxWidth >= 640;
                  final beforeBox = _DiffPanel(
                    title: 'Antes (v${proposal.baseVersion})',
                    content: proposal.trechoAnterior.trim().isEmpty
                        ? '(Novo trecho adicionado ao manual)'
                        : proposal.trechoAnterior,
                    accentColor: AppTheme.dangerRed,
                    prefixSymbol: '−',
                  );
                  final afterBox = _DiffPanel(
                    title: 'Depois (v${proposal.baseVersion + 1})',
                    content: proposal.trechoNovo.trim().isEmpty
                        ? '(Trecho removido)'
                        : proposal.trechoNovo,
                    accentColor: AppTheme.successGreen,
                    prefixSymbol: '+',
                  );

                  if (sideBySide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: beforeBox),
                        const SizedBox(width: 12),
                        Expanded(child: afterBox),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      beforeBox,
                      const SizedBox(height: 12),
                      afterBox,
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Text(
                'Ao confirmar, a versão atual v${proposal.baseVersion} será salva em backup silencioso e a v${proposal.baseVersion + 1} entrará em vigor imediatamente para todos os atendentes.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.publish_rounded, size: 18),
          label: Text('Aprovar e publicar v${proposal.baseVersion + 1}'),
        ),
      ],
    );
  }
}

class _DiffPanel extends StatelessWidget {
  const _DiffPanel({
    required this.title,
    required this.content,
    required this.accentColor,
    required this.prefixSymbol,
  });

  final String title;
  final String content;
  final Color accentColor;
  final String prefixSymbol;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.16),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(11),
                topRight: Radius.circular(11),
              ),
            ),
            child: Row(
              children: [
                Text(
                  prefixSymbol,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: accentColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: accentColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              content,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

