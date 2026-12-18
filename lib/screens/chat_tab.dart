import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/app_controller.dart';
import '../controllers/chat_controller.dart';
import '../models/chat_message.dart';
import '../services/firestore_service.dart';
import '../theme/app_theme.dart';
import '../widgets/chat_message_bubble.dart';
import '../widgets/suggest_improvement_dialog.dart';

/// Aba principal de atendimento em tempo real com o Copiloto Apolar.
class ChatTab extends StatefulWidget {
  const ChatTab({
    super.key,
    required this.appController,
    required this.chatController,
    required this.firestoreService,
    required this.onGoToSettings,
  });

  final AppController appController;
  final ChatController chatController;
  final FirestoreService firestoreService;
  final VoidCallback onGoToSettings;

  @override
  State<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<ChatTab> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();

  int _lastMessageCount = 0;

  @override
  void initState() {
    super.initState();
    widget.chatController.addListener(_onChatChanged);
  }

  @override
  void dispose() {
    widget.chatController.removeListener(_onChatChanged);
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _onChatChanged() {
    final count = widget.chatController.viewState.messages.length;
    if (count != _lastMessageCount) {
      _lastMessageCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      });
    }
  }

  Future<void> _sendCurrentInput() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    _inputController.clear();
    await widget.chatController.sendMessage(text);
    if (mounted) {
      _inputFocusNode.requestFocus();
    }
  }

  void _cancelCurrentRequest() {
    final cancelledText = widget.chatController.cancelCurrentRequest();
    if (cancelledText != null && cancelledText.isNotEmpty) {
      _inputController.text = cancelledText;
      _inputController.selection = TextSelection.fromPosition(
        TextPosition(offset: cancelledText.length),
      );
    }
    _inputFocusNode.requestFocus();
  }

  Future<void> _openSuggestDialog(ChatMessage modelMessage) async {
    final userEmail = widget.appController.viewState.userEmail ?? '';
    final created = await SuggestImprovementDialog.showCreate(
      context,
      firestoreService: widget.firestoreService,
      userEmail: userEmail,
      perguntaAtendente: modelMessage.sourceQuestion ?? '',
      respostaIa: modelMessage.text,
    );

    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sugestão enviada para a fila de Revisões!'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        widget.appController,
        widget.chatController,
      ]),
      builder: (context, _) {
        final appState = widget.appController.viewState;
        final chatState = widget.chatController.viewState;

        final waitingInitialSync =
            !appState.isManualLoaded || !appState.isSecretsLoaded;

        if (waitingInitialSync) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Sincronizando manual oficial e configurações...'),
              ],
            ),
          );
        }

        if (!appState.isReadyForChat) {
          return _SetupPendingCard(
            hasManual: appState.hasManual,
            hasGeminiConfig: appState.hasGeminiConfig,
            canAccessReviews: appState.canAccessReviews,
            onGoToSettings: widget.onGoToSettings,
          );
        }

        return Column(
          children: [
            if (appState.firestoreError != null)
              _InlineBanner(
                message: appState.firestoreError!,
                onDismiss: widget.appController.clearFirestoreError,
              ),
            Expanded(
              child: chatState.messages.isEmpty
                  ? _EmptyChatState(
                      manualVersion: appState.manualVersionLabel,
                      modelId: appState.secrets.model,
                    )
                  : ListView.separated(
                      controller: _scrollController,
                      padding: EdgeInsets.symmetric(
                        horizontal: MediaQuery.sizeOf(context).width < 600
                            ? 12
                            : 20,
                        vertical: 16,
                      ),
                      itemCount:
                          chatState.messages.length +
                          (chatState.isSending ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 16),
                      itemBuilder: (context, index) {
                        if (index == chatState.messages.length) {
                          return _ThinkingIndicator(
                            statusText: chatState.loadingStatusMessage,
                          );
                        }
                        final message = chatState.messages[index];
                        return ChatMessageBubble(
                          message: message,
                          isBusy: chatState.isSending,
                          onClientDidNotUnderstand: () => widget.chatController
                              .sendClientDidNotUnderstand(),
                          onSuggestImprovement: () =>
                              _openSuggestDialog(message),
                          onSpeechCopied: () {
                            final email = appState.userEmail;
                            if (email == null || email.trim().isEmpty) return;
                            unawaited(
                              widget.firestoreService
                                  .recordUsageEvent(userEmail: email, copies: 1)
                                  .catchError((_) {}),
                            );
                          },
                        );
                      },
                    ),
            ),
            if (chatState.errorMessage != null)
              _InlineBanner(
                message: chatState.errorMessage!,
                onDismiss: widget.chatController.clearError,
                onRetry:
                    chatState.lastFailedMessage != null && !chatState.isSending
                    ? widget.chatController.retryLastMessage
                    : null,
              ),
            _ChatComposer(
              controller: _inputController,
              focusNode: _inputFocusNode,
              isSending: chatState.isSending,
              onSend: _sendCurrentInput,
              onCancel: _cancelCurrentRequest,
            ),
          ],
        );
      },
    );
  }
}

class _SetupPendingCard extends StatelessWidget {
  const _SetupPendingCard({
    required this.hasManual,
    required this.hasGeminiConfig,
    required this.canAccessReviews,
    required this.onGoToSettings,
  });

  final bool hasManual;
  final bool hasGeminiConfig;
  final bool canAccessReviews;
  final VoidCallback onGoToSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppTheme.warningAmber.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.settings_suggest_rounded,
                          color: AppTheme.warningAmber,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Configuração inicial pendente',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Conclua os itens abaixo para liberar o Copiloto.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _SetupChecklistRow(
                    done: hasGeminiConfig,
                    title: 'API Key e modelo do Gemini configurados',
                    subtitle: 'Configurado no modal "Configurar Gemini API".',
                  ),
                  const SizedBox(height: 12),
                  _SetupChecklistRow(
                    done: hasManual,
                    title: 'Manual oficial (.md) publicado',
                    subtitle: 'Importado em UTF-8 pela aba Configurações (gera a versão v1).',
                  ),
                  if (canAccessReviews) ...[
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: onGoToSettings,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Ir para Configurações'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SetupChecklistRow extends StatelessWidget {
  const _SetupChecklistRow({
    required this.done,
    required this.title,
    required this.subtitle,
  });

  final bool done;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          done ? Icons.check_circle_rounded : Icons.radio_button_unchecked,
          size: 20,
          color: done ? AppTheme.successGreen : AppTheme.warningAmber,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EmptyChatState extends StatelessWidget {
  const _EmptyChatState({required this.manualVersion, required this.modelId});

  final String manualVersion;
  final String modelId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 30,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Pronto para apoiar o atendimento',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Descreva a dúvida do cliente ou o caso em atendimento. O Copiloto responde exclusivamente com base no manual oficial ($manualVersion).',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Modelo ativo: $modelId • Pressione Enter para enviar ou Shift+Enter para quebrar linha',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThinkingIndicator extends StatelessWidget {
  const _ThinkingIndicator({this.statusText});

  final String? statusText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isRetry = statusText != null && statusText!.isNotEmpty;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isRetry
              ? AppTheme.warningAmber.withValues(alpha: 0.12)
              : colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isRetry
                ? AppTheme.warningAmber.withValues(alpha: 0.55)
                : colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: isRetry ? AppTheme.warningAmber : null,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                statusText ?? 'Consultando o manual oficial...',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isRetry
                      ? AppTheme.warningAmber
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineBanner extends StatelessWidget {
  const _InlineBanner({
    required this.message,
    required this.onDismiss,
    this.onRetry,
  });

  final String message;
  final VoidCallback onDismiss;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: colorScheme.errorContainer,
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onErrorContainer,
              ),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onErrorContainer,
              ),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Tentar novamente'),
            ),
          ],
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: onDismiss,
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: colorScheme.onErrorContainer,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatComposer extends StatelessWidget {
  const _ChatComposer({
    required this.controller,
    required this.focusNode,
    required this.isSending,
    required this.onSend,
    required this.onCancel,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSending;
  final VoidCallback onSend;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isCompact = MediaQuery.sizeOf(context).width < 520;

    return Container(
      padding: EdgeInsets.fromLTRB(
        isCompact ? 12 : 20,
        10,
        isCompact ? 12 : 20,
        isCompact ? 12 : 16,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Focus(
                  onKeyEvent: (_, event) {
                    if (event is KeyDownEvent &&
                        (event.logicalKey == LogicalKeyboardKey.enter ||
                            event.logicalKey ==
                                LogicalKeyboardKey.numpadEnter) &&
                        !HardwareKeyboard.instance.isShiftPressed) {
                      if (!isSending) {
                        onSend();
                      }
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    enabled: !isSending,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: isCompact
                          ? 'Descreva a situação do cliente...'
                          : 'Descreva a situação do cliente... (Enter envia, Shift+Enter quebra linha)',
                    ),
                  ),
                ),
              ),
              SizedBox(width: isCompact ? 8 : 12),
              if (isSending)
                if (isCompact)
                  IconButton.outlined(
                    tooltip: 'Cancelar',
                    onPressed: onCancel,
                    style: IconButton.styleFrom(
                      foregroundColor: AppTheme.dangerRed,
                      side: BorderSide(
                        color: AppTheme.dangerRed.withValues(alpha: 0.6),
                      ),
                    ),
                    icon: const Icon(Icons.stop_circle_outlined),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: onCancel,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.dangerRed,
                      side: BorderSide(
                        color: AppTheme.dangerRed.withValues(alpha: 0.6),
                      ),
                    ),
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: const Text('Cancelar'),
                  )
              else if (isCompact)
                IconButton.filled(
                  tooltip: 'Enviar',
                  onPressed: onSend,
                  icon: const Icon(Icons.send_rounded, size: 20),
                )
              else
                FilledButton.icon(
                  onPressed: onSend,
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: const Text('Enviar'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
