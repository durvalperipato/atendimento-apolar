import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/app_controller.dart';
import '../models/suggestion.dart';
import '../services/firestore_service.dart';
import '../services/gemini_service.dart';
import '../theme/app_theme.dart';
import '../widgets/gemini_config_dialog.dart';
import '../widgets/manual_diff_dialog.dart';
import '../widgets/suggest_improvement_dialog.dart';

enum _ReviewsFilter { pendentes, historico }

/// Aba de Revisões e governança do manual oficial.
///
/// Recursos:
/// - Importar/substituir manual `.md` em UTF-8 via `file_picker` com confirmação.
/// - Abrir modal de configuração da Gemini API (`config/secrets`).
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
  bool _isUploadingManual = false;
  String? _processingSuggestionId;

  Future<void> _openGeminiConfig() async {
    final saved = await GeminiConfigDialog.show(
      context,
      appController: widget.appController,
      geminiService: widget.geminiService,
      firestoreService: widget.firestoreService,
    );
    if (saved == true && mounted) {
      _showSnackBar('Configuração da Gemini API salva com sucesso!');
    }
  }

  Future<void> _pickAndUploadManual() async {
    final userEmail = widget.appController.viewState.userEmail ?? '';
    final existingManual = widget.appController.viewState.manual;

    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const <String>['md', 'txt'],
    );

    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      if (mounted) {
        _showSnackBar('Não foi possível ler o conteúdo do arquivo selecionado.');
      }
      return;
    }

    final decodedMd = utf8.decode(bytes, allowMalformed: true);
    if (decodedMd.trim().isEmpty) {
      if (mounted) {
        _showSnackBar('O arquivo selecionado está vazio.');
      }
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final hasExisting = existingManual != null && existingManual.versao > 0;
        return AlertDialog(
          title: Text(
            hasExisting
                ? 'Substituir manual oficial?'
                : 'Publicar manual oficial inicial?',
          ),
          content: Text(
            hasExisting
                ? 'O arquivo "${file.name}" substituirá a versão atual v${existingManual.versao} e criará a versão v${existingManual.versao + 1} (com backup silencioso da v${existingManual.versao}).'
                : 'O arquivo "${file.name}" será publicado como versão v1 com o prompt padrão do Copiloto Apolar.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Confirmar publicação'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isUploadingManual = true);
    try {
      final newVersion = await widget.firestoreService.uploadManualDirect(
        conteudoMd: decodedMd,
        userEmail: userEmail,
      );
      if (!mounted) return;
      _showSnackBar('Manual oficial publicado com sucesso (v$newVersion)!');
    } on FirestoreServiceException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } catch (_) {
      if (mounted) {
        _showSnackBar('Erro ao publicar o manual no Firestore.');
      }
    } finally {
      if (mounted) {
        setState(() => _isUploadingManual = false);
      }
    }
  }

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
              padding: const EdgeInsets.all(20),
              children: [
                _GovernanceHeaderCard(
                  appState: appState,
                  isUploadingManual: _isUploadingManual,
                  dateFormat: _dateFormat,
                  onUploadManual: _pickAndUploadManual,
                  onOpenGeminiConfig: _openGeminiConfig,
                ),
                const SizedBox(height: 20),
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

class _GovernanceHeaderCard extends StatelessWidget {
  const _GovernanceHeaderCard({
    required this.appState,
    required this.isUploadingManual,
    required this.dateFormat,
    required this.onUploadManual,
    required this.onOpenGeminiConfig,
  });

  final AppViewState appState;
  final bool isUploadingManual;
  final DateFormat dateFormat;
  final VoidCallback onUploadManual;
  final VoidCallback onOpenGeminiConfig;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final manual = appState.manual;

    final manualSubtitle = manual != null && manual.isConfigured
        ? 'Versão atual: ${manual.versionLabel}'
            '${manual.updatedAt != null ? ' • Atualizado em ${dateFormat.format(manual.updatedAt!)}' : ''}'
            '${manual.updatedBy.isNotEmpty ? ' por ${manual.updatedBy}' : ''}'
        : 'Nenhum manual publicado ainda. Suba o arquivo .md inicial.';

    final geminiSubtitle = appState.hasGeminiConfig
        ? 'Modelo ativo: ${appState.secrets.model} • Thinking: ${appState.secrets.thinkingLevel} • API Key configurada'
        : 'API Key e modelo ainda não configurados.';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 20,
          runSpacing: 16,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Manual oficial & Gemini API',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    manualSubtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    geminiSubtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: appState.hasGeminiConfig
                          ? colorScheme.onSurfaceVariant
                          : AppTheme.warningAmber,
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed: onOpenGeminiConfig,
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Configurar Gemini API'),
                ),
                FilledButton.icon(
                  onPressed: isUploadingManual ? null : onUploadManual,
                  icon: isUploadingManual
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.upload_file_rounded, size: 18),
                  label: Text(
                    appState.hasManual
                        ? 'Substituir manual (.md)'
                        : 'Importar manual (.md)',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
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
