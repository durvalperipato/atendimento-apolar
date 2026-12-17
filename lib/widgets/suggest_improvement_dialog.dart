import 'package:material_ui/material_ui.dart';

import '../models/suggestion.dart';
import '../services/firestore_service.dart';

/// Modal para criar uma nova sugestão de melhoria (aba Atendimento) ou editar
/// uma sugestão pendente própria (aba Revisões).
class SuggestImprovementDialog extends StatefulWidget {
  const SuggestImprovementDialog({
    super.key,
    required this.firestoreService,
    required this.userEmail,
    required this.perguntaAtendente,
    required this.respostaIa,
    this.existingSuggestion,
  });

  final FirestoreService firestoreService;
  final String userEmail;
  final String perguntaAtendente;
  final String respostaIa;
  final Suggestion? existingSuggestion;

  static Future<bool?> showCreate(
    BuildContext context, {
    required FirestoreService firestoreService,
    required String userEmail,
    required String perguntaAtendente,
    required String respostaIa,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SuggestImprovementDialog(
        firestoreService: firestoreService,
        userEmail: userEmail,
        perguntaAtendente: perguntaAtendente,
        respostaIa: respostaIa,
      ),
    );
  }

  static Future<bool?> showEdit(
    BuildContext context, {
    required FirestoreService firestoreService,
    required String userEmail,
    required Suggestion suggestion,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SuggestImprovementDialog(
        firestoreService: firestoreService,
        userEmail: userEmail,
        perguntaAtendente: suggestion.perguntaAtendente,
        respostaIa: suggestion.respostaIa,
        existingSuggestion: suggestion,
      ),
    );
  }

  @override
  State<SuggestImprovementDialog> createState() =>
      _SuggestImprovementDialogState();
}

class _SuggestImprovementDialogState extends State<SuggestImprovementDialog> {
  late SuggestionCategory _selectedCategory;
  late final TextEditingController _descriptionController;

  bool _isSaving = false;
  String? _errorMessage;

  bool get _isEditing => widget.existingSuggestion != null;

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.existingSuggestion?.categoria ??
        SuggestionCategory.informacaoDesatualizada;
    _descriptionController = TextEditingController(
      text: widget.existingSuggestion?.descricaoMelhoria ?? '',
    );
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final description = _descriptionController.text.trim();
    if (description.isEmpty) {
      setState(() {
        _errorMessage = 'Descreva o que precisa ser corrigido ou incluído.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      if (_isEditing) {
        final suggestionId = widget.existingSuggestion!.id;
        if (suggestionId == null || suggestionId.isEmpty) {
          throw const FirestoreServiceException(
            'Identificador da sugestão inválido.',
          );
        }
        await widget.firestoreService.updatePendingSuggestion(
          suggestionId: suggestionId,
          categoria: _selectedCategory,
          descricaoMelhoria: description,
          userEmail: widget.userEmail,
        );
      } else {
        await widget.firestoreService.createSuggestion(
          categoria: _selectedCategory,
          perguntaAtendente: widget.perguntaAtendente,
          respostaIa: widget.respostaIa,
          descricaoMelhoria: description,
          userEmail: widget.userEmail,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FirestoreServiceException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage =
            'Não foi possível salvar a sugestão no Firestore. Tente novamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.lightbulb_outline_rounded),
          const SizedBox(width: 10),
          Text(_isEditing ? 'Editar sugestão' : 'Sugerir melhoria no manual'),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.perguntaAtendente.trim().isNotEmpty) ...[
                Text(
                  'Pergunta do atendente',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.perguntaAtendente,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              DropdownButtonFormField<SuggestionCategory>(
                initialValue: _selectedCategory,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Categoria da melhoria',
                ),
                items: SuggestionCategory.values.map((category) {
                  return DropdownMenuItem<SuggestionCategory>(
                    value: category,
                    child: Text(category.label),
                  );
                }).toList(),
                onChanged: _isSaving
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _selectedCategory = value);
                        }
                      },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _descriptionController,
                minLines: 4,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'O que deve ser ajustado no manual?',
                  hintText:
                      'Ex.: Atualizar o prazo de envio do boleto final ou adicionar exceção da franquia Centro...',
                  alignLabelWithHint: true,
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isSaving ? null : _submit,
          icon: _isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.send_rounded, size: 18),
          label: Text(
            _isSaving
                ? 'Salvando...'
                : (_isEditing ? 'Salvar alterações' : 'Enviar para revisão'),
          ),
        ),
      ],
    );
  }
}

