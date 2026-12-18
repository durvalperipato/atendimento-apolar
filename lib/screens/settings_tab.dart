import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/default_prompt.dart';
import '../controllers/app_controller.dart';
import '../models/usage_metrics.dart';
import '../services/firestore_service.dart';
import '../services/gemini_service.dart';
import '../theme/app_theme.dart';
import '../widgets/gemini_config_dialog.dart';

/// Aba dedicada de Configurações do Copiloto Apolar.
///
/// Organizada em 3 seções:
/// 1. Manual oficial (.md)
/// 2. Gemini API (chave, modelo ativo e nível de Thinking)
/// 3. Instruções do Copiloto (edição do system_prompt em tempo real)
class SettingsTab extends StatefulWidget {
  const SettingsTab({
    super.key,
    required this.appController,
    required this.geminiService,
    required this.firestoreService,
  });

  final AppController appController;
  final GeminiService geminiService;
  final FirestoreService firestoreService;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy HH:mm');

  late final TextEditingController _promptController;
  String _lastSyncedPrompt = '';
  bool _hasLocalPromptEdits = false;
  bool _isUploadingManual = false;
  bool _isSavingPrompt = false;

  @override
  void initState() {
    super.initState();
    final initialPrompt = _effectivePrompt(widget.appController.viewState);
    _lastSyncedPrompt = initialPrompt;
    _promptController = TextEditingController(text: initialPrompt);
    _promptController.addListener(_onPromptTextChanged);
    widget.appController.addListener(_onAppStateChanged);
  }

  @override
  void dispose() {
    widget.appController.removeListener(_onAppStateChanged);
    _promptController.removeListener(_onPromptTextChanged);
    _promptController.dispose();
    super.dispose();
  }

  String _effectivePrompt(AppViewState state) {
    final stored = state.manual?.systemPrompt.trim() ?? '';
    return stored.isNotEmpty ? stored : DEFAULT_SYSTEM_PROMPT;
  }

  void _onPromptTextChanged() {
    final dirty = _promptController.text.trim() != _lastSyncedPrompt.trim();
    if (dirty != _hasLocalPromptEdits) {
      setState(() => _hasLocalPromptEdits = dirty);
    }
  }

  void _onAppStateChanged() {
    final remotePrompt = _effectivePrompt(widget.appController.viewState);
    if (remotePrompt == _lastSyncedPrompt) return;
    _lastSyncedPrompt = remotePrompt;
    if (!_hasLocalPromptEdits && mounted) {
      _promptController.text = remotePrompt;
    }
  }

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

  Future<void> _savePrompt() async {
    final trimmed = _promptController.text.trim();
    if (trimmed.isEmpty) {
      _showSnackBar('As instruções não podem ficar vazias.');
      return;
    }

    setState(() => _isSavingPrompt = true);
    try {
      await widget.firestoreService.saveSystemPrompt(
        systemPrompt: trimmed,
        userEmail: widget.appController.viewState.userEmail ?? '',
      );
      if (!mounted) return;
      _lastSyncedPrompt = trimmed;
      setState(() => _hasLocalPromptEdits = false);
      _showSnackBar(
        'Instruções salvas! Já valem imediatamente para os próximos atendimentos.',
      );
    } on FirestoreServiceException catch (error) {
      if (mounted) _showSnackBar(error.message);
    } catch (_) {
      if (mounted) {
        _showSnackBar('Erro ao salvar as instruções no Firestore.');
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingPrompt = false);
      }
    }
  }

  Future<void> _restoreDefaultPrompt() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restaurar instruções padrão?'),
        content: const Text(
          'O campo será preenchido com o prompt padrão original do Copiloto Apolar. Depois clique em "Salvar instruções" para aplicar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restaurar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    _promptController.text = DEFAULT_SYSTEM_PROMPT;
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
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    return ListenableBuilder(
      listenable: widget.appController,
      builder: (context, _) {
        final appState = widget.appController.viewState;
        final manual = appState.manual;

        final manualSubtitle = manual != null && manual.isConfigured
            ? 'Versão atual: ${manual.versionLabel}'
                '${manual.updatedAt != null ? ' • Atualizado em ${_dateFormat.format(manual.updatedAt!)}' : ''}'
                '${manual.updatedBy.isNotEmpty ? ' por ${manual.updatedBy}' : ''}'
            : 'Nenhum manual publicado ainda. Suba o arquivo .md inicial.';

        final geminiSubtitle = appState.hasGeminiConfig
            ? 'Modelo ativo: ${appState.secrets.model}'
                '${appState.secrets.hasFallbackModel ? ' • Reserva: ${appState.secrets.fallbackModel}' : ''}'
                ' • Thinking: ${appState.secrets.thinkingLevel} • API Key configurada'
            : 'API Key e modelo ainda não configurados.';

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: ListView(
              padding: EdgeInsets.all(isCompact ? 12 : 20),
              children: [
                // 1. Manual oficial
                Card(
                  child: Padding(
                    padding: EdgeInsets.all(isCompact ? 16 : 20),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 14,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.menu_book_rounded,
                                    size: 20,
                                    color: colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Manual oficial (.md)',
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                manualSubtitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: appState.hasManual
                                      ? colorScheme.onSurfaceVariant
                                      : AppTheme.warningAmber,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.icon(
                          onPressed:
                              _isUploadingManual ? null : _pickAndUploadManual,
                          icon: _isUploadingManual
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
                  ),
                ),
                const SizedBox(height: 16),

                // 2. Gemini API
                Card(
                  child: Padding(
                    padding: EdgeInsets.all(isCompact ? 16 : 20),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 14,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 20,
                                    color: colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Gemini API',
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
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
                        OutlinedButton.icon(
                          onPressed: _openGeminiConfig,
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: const Text('Configurar Gemini API'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 3. Instruções do Copiloto (System Prompt)
                Card(
                  child: Padding(
                    padding: EdgeInsets.all(isCompact ? 16 : 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.psychology_alt_outlined,
                              size: 20,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Instruções do Copiloto (System Prompt)',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (_hasLocalPromptEdits)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.warningAmber
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Alterações não salvas',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.warningAmber,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Edite livremente as regras e o formato de resposta do Copiloto. Ao salvar, a nova instrução entra em vigor imediatamente para todos os usuários sem precisar subir nova versão do app.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _promptController,
                          enabled: !_isSavingPrompt,
                          minLines: 12,
                          maxLines: 24,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            height: 1.5,
                          ),
                          decoration: const InputDecoration(
                            hintText:
                                'Cole ou edite aqui as instruções do Copiloto...',
                            alignLabelWithHint: true,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _isSavingPrompt
                                  ? null
                                  : _restoreDefaultPrompt,
                              icon: const Icon(Icons.restore_rounded, size: 18),
                              label: const Text('Restaurar padrão'),
                            ),
                            FilledButton.icon(
                              onPressed:
                                  _isSavingPrompt || !_hasLocalPromptEdits
                                      ? null
                                      : _savePrompt,
                              icon: _isSavingPrompt
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colorScheme.onPrimary,
                                      ),
                                    )
                                  : const Icon(Icons.save_outlined, size: 18),
                              label: Text(
                                _isSavingPrompt
                                    ? 'Salvando...'
                                    : 'Salvar instruções',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // 4. Uso do Copiloto (contadores em tempo real)
                _UsageMetricsCard(
                  firestoreService: widget.firestoreService,
                  dateFormat: _dateFormat,
                  isCompact: isCompact,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _UsageMetricsCard extends StatelessWidget {
  const _UsageMetricsCard({
    required this.firestoreService,
    required this.dateFormat,
    required this.isCompact,
  });

  final FirestoreService firestoreService;
  final DateFormat dateFormat;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: EdgeInsets.all(isCompact ? 16 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.bar_chart_rounded,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Uso do Copiloto (tempo real)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Apenas contadores agregados por usuário (nenhum conteúdo de conversa é gravado).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            StreamBuilder<List<UsageMetrics>>(
              stream: firestoreService.watchUsageMetrics(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }

                final items = snapshot.data ?? const <UsageMetrics>[];
                if (items.isEmpty) {
                  return Text(
                    'Nenhum atendimento registrado ainda.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  );
                }

                return Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 18,
                          color: colorScheme.outlineVariant
                              .withValues(alpha: 0.4),
                        ),
                      _UsageUserRow(
                        metrics: items[i],
                        dateFormat: dateFormat,
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _UsageUserRow extends StatelessWidget {
  const _UsageUserRow({
    required this.metrics,
    required this.dateFormat,
  });

  final UsageMetrics metrics;
  final DateFormat dateFormat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final lastActive = metrics.lastActiveAt != null
        ? dateFormat.format(metrics.lastActiveAt!)
        : '—';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              metrics.email,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'Último uso: $lastActive',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _MetricPill(
              label: 'Perguntas',
              value: metrics.totalQuestions,
              color: colorScheme.primary,
            ),
            _MetricPill(
              label: 'Copiados',
              value: metrics.totalCopies,
              color: AppTheme.successGreen,
            ),
            _MetricPill(
              label: 'Não entendeu',
              value: metrics.totalNotUnderstood,
              color: AppTheme.warningAmber,
            ),
            _MetricPill(
              label: 'Novos atend.',
              value: metrics.totalNewSessions,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ],
    );
  }
}

class _MetricPill extends StatelessWidget {
  const _MetricPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Text(
        '$label: $value',
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

