import 'package:material_ui/material_ui.dart';

import '../controllers/app_controller.dart';
import '../models/gemini_model_info.dart';
import '../services/firestore_service.dart';
import '../services/gemini_service.dart';
import '../theme/app_theme.dart';

/// Modal de configuração da Gemini API (`config/secrets`).
///
/// Permite informar a API Key mascarada, buscar dinamicamente os modelos
/// disponíveis via [GeminiService.listAvailableModels] (destacando modelos
/// `flash`), escolher pelo dropdown ou informar um ID manual, e salvar no
/// Firestore.
class GeminiConfigDialog extends StatefulWidget {
  const GeminiConfigDialog({
    super.key,
    required this.appController,
    required this.geminiService,
    required this.firestoreService,
  });

  final AppController appController;
  final GeminiService geminiService;
  final FirestoreService firestoreService;

  static Future<bool?> show(
    BuildContext context, {
    required AppController appController,
    required GeminiService geminiService,
    required FirestoreService firestoreService,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => GeminiConfigDialog(
        appController: appController,
        geminiService: geminiService,
        firestoreService: firestoreService,
      ),
    );
  }

  @override
  State<GeminiConfigDialog> createState() => _GeminiConfigDialogState();
}

class _GeminiConfigDialogState extends State<GeminiConfigDialog> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _manualModelController;
  late final TextEditingController _manualFallbackModelController;

  bool _obscureApiKey = true;
  bool _useManualModel = false;
  bool _isLoadingModels = false;
  bool _isSaving = false;

  List<GeminiModelInfo> _availableModels = const <GeminiModelInfo>[];
  String? _selectedModelId;
  String _selectedFallbackModelId = '';
  late String _selectedThinkingLevel;
  String? _errorMessage;
  String? _infoMessage;

  static const List<({String value, String label})> _thinkingOptions = [
    (value: 'MINIMAL', label: 'MINIMAL — Mínimo (mais rápido)'),
    (value: 'LOW', label: 'LOW — Baixo (equilibrado — recomendado)'),
    (value: 'MEDIUM', label: 'MEDIUM — Médio (mais detalhado)'),
    (value: 'HIGH', label: 'HIGH — Alto (máximo raciocínio, mais lento)'),
  ];

  @override
  void initState() {
    super.initState();
    final secrets = widget.appController.viewState.secrets;
    _apiKeyController = TextEditingController(text: secrets.apiKey);
    _manualModelController = TextEditingController(text: secrets.model);
    _manualFallbackModelController = TextEditingController(
      text: secrets.fallbackModel,
    );
    _selectedModelId = secrets.hasModel ? secrets.model : null;
    _selectedFallbackModelId = secrets.fallbackModel;
    _selectedThinkingLevel =
        _thinkingOptions.any((o) => o.value == secrets.thinkingLevel)
            ? secrets.thinkingLevel
            : 'LOW';
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _manualModelController.dispose();
    _manualFallbackModelController.dispose();
    super.dispose();
  }

  Future<void> _fetchModels() async {
    final apiKey = _apiKeyController.text.trim();
    if (apiKey.isEmpty) {
      setState(() {
        _errorMessage = 'Informe a API Key do Gemini para buscar os modelos.';
        _infoMessage = null;
      });
      return;
    }

    setState(() {
      _isLoadingModels = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final models = await widget.geminiService.listAvailableModels(
        apiKey: apiKey,
      );
      if (!mounted) return;

      if (models.isEmpty) {
        setState(() {
          _availableModels = const <GeminiModelInfo>[];
          _isLoadingModels = false;
          _errorMessage =
              'Nenhum modelo compatível com generateContent foi retornado para esta chave.';
        });
        return;
      }

      final currentSelection = _selectedModelId?.trim();
      final matchesCurrent = currentSelection != null &&
          models.any((model) => model.id == currentSelection);

      final nextSelected = matchesCurrent ? currentSelection : models.first.id;

      setState(() {
        _availableModels = models;
        _selectedModelId = nextSelected;
        _manualModelController.text = nextSelected;
        _useManualModel = false;
        _isLoadingModels = false;
        _infoMessage =
            '${models.length} modelos compatíveis carregados (modelos Flash destacados no topo).';
      });
    } on GeminiServiceException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoadingModels = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingModels = false;
        _errorMessage =
            'Não foi possível buscar os modelos disponíveis. Tente novamente.';
      });
    }
  }

  Future<void> _save() async {
    final apiKey = _apiKeyController.text.trim();
    final model = _useManualModel
        ? _manualModelController.text.trim()
        : (_selectedModelId ?? _manualModelController.text).trim();
    final fallbackModel = _useManualModel || _availableModels.isEmpty
        ? _manualFallbackModelController.text.trim()
        : _selectedFallbackModelId.trim();

    if (apiKey.isEmpty) {
      setState(() {
        _errorMessage = 'Informe a API Key do Gemini.';
      });
      return;
    }

    if (model.isEmpty) {
      setState(() {
        _errorMessage =
            'Busque e selecione um modelo na lista ou informe um ID manual.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.firestoreService.saveGeminiConfig(
        apiKey: apiKey,
        model: model,
        fallbackModel: fallbackModel,
        thinkingLevel: _selectedThinkingLevel,
      );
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
            'Erro ao salvar a configuração no Firestore. Verifique sua conexão e permissões.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.tune_rounded),
          SizedBox(width: 10),
          Text('Configurar Gemini API'),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'A API Key e o modelo selecionado ficam salvos em config/secrets no Firestore e são compartilhados em tempo real entre os usuários autorizados.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _apiKeyController,
                obscureText: _obscureApiKey,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Gemini API Key',
                  hintText: 'AIza...',
                  suffixIcon: IconButton(
                    tooltip: _obscureApiKey ? 'Mostrar chave' : 'Ocultar chave',
                    onPressed: () {
                      setState(() => _obscureApiKey = !_obscureApiKey);
                    },
                    icon: Icon(
                      _obscureApiKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _isLoadingModels || _isSaving ? null : _fetchModels,
                  icon: _isLoadingModels
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    _isLoadingModels
                        ? 'Buscando modelos...'
                        : 'Buscar modelos disponíveis',
                  ),
                ),
              ),
              if (_infoMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.successGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppTheme.successGreen.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    _infoMessage!,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (_availableModels.isNotEmpty && !_useManualModel) ...[
                DropdownButtonFormField<String>(
                  initialValue: _availableModels.any((m) => m.id == _selectedModelId)
                      ? _selectedModelId
                      : _availableModels.first.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Modelo Gemini ativo',
                  ),
                  items: _availableModels.map((model) {
                    return DropdownMenuItem<String>(
                      value: model.id,
                      child: Row(
                        children: [
                          if (model.isFlash) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.warningAmber
                                    .withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'FLASH',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.warningAmber,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              model.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: _isSaving
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() {
                            _selectedModelId = value;
                            _manualModelController.text = value;
                          });
                        },
                ),
                const SizedBox(height: 8),
              ],
              if (_useManualModel || _availableModels.isEmpty)
                TextField(
                  controller: _manualModelController,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'ID do modelo (manual)',
                    hintText: 'Ex.: gemini-2.5-flash',
                    helperText:
                        'Sem o prefixo "models/". Você também pode clicar em "Buscar modelos disponíveis".',
                  ),
                  onChanged: (value) => _selectedModelId = value.trim(),
                ),
              if (_availableModels.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _isSaving
                        ? null
                        : () {
                            setState(() {
                              _useManualModel = !_useManualModel;
                            });
                          },
                    child: Text(
                      _useManualModel
                          ? 'Voltar para lista de modelos'
                          : 'Informar ID do modelo manualmente',
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              if (_availableModels.isNotEmpty && !_useManualModel)
                DropdownButtonFormField<String>(
                  initialValue: _availableModels.any(
                          (m) => m.id == _selectedFallbackModelId)
                      ? _selectedFallbackModelId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Modelo reserva (fallback em caso de 503)',
                    helperText:
                        'Usado automaticamente se o modelo principal falhar por instabilidade (exibe aviso na resposta).',
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: '',
                      child: Text('Nenhum (desativado)'),
                    ),
                    ..._availableModels.map((model) {
                      return DropdownMenuItem<String>(
                        value: model.id,
                        child: Text(
                          model.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }),
                  ],
                  onChanged: _isSaving
                      ? null
                      : (value) {
                          setState(() {
                            _selectedFallbackModelId = value ?? '';
                            _manualFallbackModelController.text =
                                _selectedFallbackModelId;
                          });
                        },
                )
              else
                TextField(
                  controller: _manualFallbackModelController,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Modelo reserva (opcional — fallback em 503)',
                    hintText: 'Ex.: gemini-3.5-flash-lite (deixe vazio para desativar)',
                    helperText:
                        'Usado automaticamente se o modelo principal estiver instável.',
                  ),
                  onChanged: (value) =>
                      _selectedFallbackModelId = value.trim(),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _selectedThinkingLevel,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Nível de raciocínio (Thinking)',
                  helperText:
                      'Aplicado em modelos Gemini 3+ (modelos sem suporte usam fallback automático).',
                ),
                items: _thinkingOptions.map((option) {
                  return DropdownMenuItem<String>(
                    value: option.value,
                    child: Text(
                      option.label,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: _isSaving
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() => _selectedThinkingLevel = value);
                        }
                      },
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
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
          onPressed: _isSaving ? null : _save,
          icon: _isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: Text(_isSaving ? 'Salvando...' : 'Salvar configuração'),
        ),
      ],
    );
  }
}

