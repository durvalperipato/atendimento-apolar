import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/app_controller.dart';
import '../models/suggestion.dart';
import '../services/firestore_service.dart';
import '../services/gemini_service.dart';
import '../theme/app_theme.dart';
import '../widgets/manual_diff_dialog.dart';
import '../widgets/suggest_improvement_dialog.dart';

enum _ReviewsFilter { pendentes, historico }

/// Aba de Revisões dedicada à fila de sugestões de melhoria do manual oficial.
///
/// Recursos:
/// - Filtrar sugestões entre Pendentes e Histórico (somente leitura).
/// - Editar/excluir sugestões pendentes do próprio autor.
/// - Aprovar com proposta gerada pela IA e diff Antes vs. Depois, validando
///   a versão base do manual na transação do Firestore.
/// - Reprovar com motivo obrigatório.
class ReviewsTab extends StatefulWidget {
  const ReviewsTab({
    super.key,
    required this.appController,
    required this.geminiService,
    required this.firestoreService,
  });

  final AppController appController;
  final GeminiService geminiService;
  final FirestoreService firestoreService;

  @override
  State<ReviewsTab> createState() => _ReviewsTabState();
}

class _ReviewsTabState extends State<ReviewsTab> {
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  _ReviewsFilter _filter = _ReviewsFilter.pendentes;
  String? _processingSuggestionId;

  Future<void> _editSuggestion(Suggestion suggestion) async {
    final userEmail = widget.appController.viewState.userEmail ?? '';
    final updated = await SuggestImprovementDialog.showEdit(
      context,
      firestoreService: widget.firestoreService,
      userEmail: userEmail,
      suggestion: suggestion,
    );
    if (updated == true && mounted) {
      _showSnackBar('Sugestão atualizada com sucesso!');
    }
  }

  Future<void> _deleteSuggestion(Suggestion suggestion) async {
    final suggestionId = suggestion.id;
    if (suggestionId == null || suggestionId.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir sugestão?'),
        content: const Text(
          'Esta ação remove permanentemente a sugestão pendente da fila.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _processingSuggestionId = suggestionId);
    try {
      await widget.firestoreService.deletePendingSuggestion(
        suggestionId: suggestionId,
        userEmail: widget.appController.viewState.userEmail ?? '',
      );
      if (mounted) _showSnackBar('Sugestão excluída.');
    } on FirestoreServiceException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } catch (_) {
      if (mounted) _showSnackBar('Erro ao excluir a sugestão.');
    } finally {
      if (mounted) setState(() => _processingSuggestionId = null);
    }
  }

  Future<void> _approveSuggestion(Suggestion suggestion) async {
    final suggestionId = suggestion.id;
    if (suggestionId == null || suggestionId.isEmpty) return;

    final appState = widget.appController.viewState;
    if (!appState.hasGeminiConfig) {
      _showSnackBar(
        'Configure a API Key e o modelo do Gemini antes de gerar a proposta.',
      );
      return;
    }
    if (!appState.hasManual || appState.manual == null) {
      _showSnackBar(
        'Suba o manual oficial (.md) antes de aprovar sugestões.',
      );
      return;
    }

    final manualSnapshot = appState.manual!;
    setState(() => _processingSuggestionId = suggestionId);

    try {
      final proposal = await widget.geminiService.proposeManualUpdate(
        apiKey: appState.secrets.apiKey,
        model: appState.secrets.model,
        currentManualMd: manualSnapshot.conteudoMd,
        currentManualVersion: manualSnapshot.versao,
        suggestion: suggestion,
      );

      if (!mounted) return;
      final confirmed = await ManualDiffDialog.show(
        context,
        proposal: proposal,
      );

      if (confirmed != true || !mounted) return;

      final publishedVersion =
          await widget.firestoreService.approveSuggestionAndPublish(
        suggestionId: suggestionId,
        expectedManualVersion: proposal.baseVersion,
        novoMd: proposal.novoMd,
        resumoAlteracao: proposal.resumoAlteracao,
        reviewerEmail: appState.userEmail ?? '',
      );

      if (!mounted) return;
      _showSnackBar(
        'Sugestão aprovada! Manual atualizado para v$publishedVersion.',
      );
    } on GeminiServiceException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } on FirestoreServiceException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } catch (_) {
      if (mounted) {
        _showSnackBar(
          'Não foi possível concluir a aprovação. Tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => _processingSuggestionId = null);
    }
  }

  Future<void> _rejectSuggestion(Suggestion suggestion) async {
    final suggestionId = suggestion.id;
    if (suggestionId == null || suggestionId.isEmpty) return;

    final reason = await _showRejectReasonDialog();
    if (reason == null || reason.trim().isEmpty || !mounted) return;

    setState(() => _processingSuggestionId = suggestionId);
    try {
      await widget.firestoreService.rejectSuggestion(
        suggestionId: suggestionId,
        motivo: reason,
        reviewerEmail: widget.appController.viewState.userEmail ?? '',
      );
      if (mounted) _showSnackBar('Sugestão reprovada e movida para o histórico.');
    } on FirestoreServiceException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } catch (_) {
      if (mounted) _showSnackBar('Erro ao reprovar a sugestão.');
    } finally {
      if (mounted) setState(() => _processingSuggestionId = null);
    }
  }

  Future<String?> _showRejectReasonDialog() async {
    final controller = TextEditingController();
    String? validationError;

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Reprovar sugestão'),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Informe o motivo da reprovação (obrigatório para o histórico):',
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      minLines: 3,
                      maxLines: 5,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'Motivo da reprovação',
                        errorText: validationError,
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () {
                    final text = controller.text.trim();
                    if (text.isEmpty) {
                      setDialogState(() {
                        validationError = 'Informe um motivo antes de confirmar.';
                      });
                      return;
                    }
                    Navigator.of(context).pop(text);
                  },
                  child: const Text('Confirmar reprovação'),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
    return result;
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.appController,
      builder: (context, _) {
        final appState = widget.appController.viewState;
        final pending = appState.pendingSuggestions;
        final history = appState.historySuggestions;
        final visibleList =
            _filter == _ReviewsFilter.pendentes ? pending : history;

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: ListView(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 600 ? 12 : 20,
              ),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Sugestões de melhoria',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SegmentedButton<_ReviewsFilter>(
                      segments: <ButtonSegment<_ReviewsFilter>>[
                        ButtonSegment<_ReviewsFilter>(
                          value: _ReviewsFilter.pendentes,
                          label: Text('Pendentes (${pending.length})'),
                          icon: const Icon(Icons.pending_actions_rounded, size: 18),
                        ),
                        ButtonSegment<_ReviewsFilter>(
                          value: _ReviewsFilter.historico,
                          label: Text('Histórico (${history.length})'),
                          icon: const Icon(Icons.history_rounded, size: 18),
                        ),
                      ],
                      selected: <_ReviewsFilter>{_filter},
                      onSelectionChanged: (selection) {
                        setState(() => _filter = selection.first);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!appState.isSuggestionsLoaded)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (visibleList.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        children: [
                          Icon(
                            _filter == _ReviewsFilter.pendentes
                                ? Icons.check_circle_outline_rounded
                                : Icons.history_toggle_off_rounded,
                            size: 36,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _filter == _ReviewsFilter.pendentes
                                ? 'Nenhuma sugestão pendente no momento.'
                                : 'Ainda não há sugestões no histórico.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final suggestion in visibleList) ...[
                    _SuggestionCard(
                      suggestion: suggestion,
                      currentUserEmail: appState.userEmail,
                      isBusy: _processingSuggestionId == suggestion.id,
                      anyBusy: _processingSuggestionId != null,
                      dateFormat: _dateFormat,
                      onEdit: () => _editSuggestion(suggestion),
                      onDelete: () => _deleteSuggestion(suggestion),
                      onApprove: () => _approveSuggestion(suggestion),
                      onReject: () => _rejectSuggestion(suggestion),
                    ),
                    const SizedBox(height: 12),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.suggestion,
    required this.currentUserEmail,
    required this.isBusy,
    required this.anyBusy,
    required this.dateFormat,
    required this.onEdit,
    required this.onDelete,
    required this.onApprove,
    required this.onReject,
  });

  final Suggestion suggestion;
  final String? currentUserEmail;
  final bool isBusy;
  final bool anyBusy;
  final DateFormat dateFormat;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isOwner = suggestion.isOwnedBy(currentUserEmail);

    final Color statusColor;
    switch (suggestion.status) {
      case SuggestionStatus.pendente:
        statusColor = AppTheme.warningAmber;
      case SuggestionStatus.aprovada:
        statusColor = AppTheme.successGreen;
      case SuggestionStatus.reprovada:
        statusColor = AppTheme.dangerRed;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _BadgeChip(
                  label: suggestion.status.label,
                  color: statusColor,
                ),
                _BadgeChip(
                  label: suggestion.categoria.label,
                  color: colorScheme.primary,
                ),
                if (suggestion.versaoGerada != null)
                  _BadgeChip(
                    label: 'Gerou v${suggestion.versaoGerada}',
                    color: AppTheme.successGreen,
                  ),
                Text(
                  'por ${suggestion.createdBy}'
                  '${suggestion.createdAt != null ? ' • ${dateFormat.format(suggestion.createdAt!)}' : ''}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              suggestion.descricaoMelhoria,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
            if (suggestion.perguntaAtendente.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pergunta original do atendente',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      suggestion.perguntaAtendente,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
            if (suggestion.respostaIa.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: Text(
                  'Ver resposta original da IA',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                  ),
                ),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      suggestion.respostaIa,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
            if (suggestion.isApproved &&
                (suggestion.resumoAlteracao?.isNotEmpty ?? false)) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.successGreen.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.successGreen.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'Resumo publicado (${suggestion.reviewedBy ?? ''}): ${suggestion.resumoAlteracao}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
            if (suggestion.isRejected &&
                (suggestion.motivoReprovacao?.isNotEmpty ?? false)) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.dangerRed.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.dangerRed.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'Motivo da reprovação (${suggestion.reviewedBy ?? ''}): ${suggestion.motivoReprovacao}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
            if (suggestion.isPending) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (isOwner) ...[
                    OutlinedButton.icon(
                      onPressed: anyBusy ? null : onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('Editar'),
                    ),
                    OutlinedButton.icon(
                      onPressed: anyBusy ? null : onDelete,
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('Excluir'),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: anyBusy ? null : onReject,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Reprovar'),
                  ),
                  FilledButton.icon(
                    onPressed: anyBusy ? null : onApprove,
                    icon: isBusy
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: Text(
                      isBusy
                          ? 'Gerando proposta...'
                          : 'Aprovar e gerar diff',
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
