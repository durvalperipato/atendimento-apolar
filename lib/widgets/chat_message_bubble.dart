import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/chat_message.dart';
import '../theme/app_theme.dart';
import '../utils/speech_extractor.dart';

/// Bolha de mensagem do chat na aba Atendimento.
///
/// Para respostas da IA:
/// - Renderiza Markdown com links clicáveis via `url_launcher` e destaque
///   visual para alertas `⚠️` e travas `🛑`.
/// - Exibe um botão "Copiar fala" para cada fala retornada por
///   [SpeechExtractor.extract] (com rótulo do cenário quando houver múltiplos,
///   e nenhum botão "Copiar fala" quando a lista vier vazia como em `🛑`).
/// - Exibe ações rápidas "Cliente não entendeu" e "Sugerir melhoria".
class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
    required this.isBusy,
    required this.onClientDidNotUnderstand,
    required this.onSuggestImprovement,
  });

  final ChatMessage message;
  final bool isBusy;
  final VoidCallback onClientDidNotUnderstand;
  final VoidCallback onSuggestImprovement;

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return _UserMessageBubble(message: message);
    }
    return _ModelMessageBubble(
      message: message,
      isBusy: isBusy,
      onClientDidNotUnderstand: onClientDidNotUnderstand,
      onSuggestImprovement: onSuggestImprovement,
    );
  }
}

class _UserMessageBubble extends StatelessWidget {
  const _UserMessageBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: SelectableText(
            message.text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onPrimaryContainer,
              height: 1.45,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelMessageBubble extends StatelessWidget {
  const _ModelMessageBubble({
    required this.message,
    required this.isBusy,
    required this.onClientDidNotUnderstand,
    required this.onSuggestImprovement,
  });

  final ChatMessage message;
  final bool isBusy;
  final VoidCallback onClientDidNotUnderstand;
  final VoidCallback onSuggestImprovement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final trimmed = message.text.trim();
    final isStopAlert = trimmed.startsWith('🛑');
    final isWarningAlert = !isStopAlert && trimmed.contains('⚠️');
    final speeches = SpeechExtractor.extract(message.text);

    final Color borderColor;
    final Color? bannerColor;
    final String? bannerLabel;
    final IconData? bannerIcon;

    if (isStopAlert) {
      borderColor = AppTheme.dangerRed.withValues(alpha: 0.7);
      bannerColor = AppTheme.dangerRed;
      bannerLabel = 'PARE — Faltam informações antes de responder ao cliente';
      bannerIcon = Icons.pan_tool_rounded;
    } else if (isWarningAlert) {
      borderColor = AppTheme.warningAmber.withValues(alpha: 0.65);
      bannerColor = AppTheme.warningAmber;
      bannerLabel = 'ATENÇÃO — Confirme os dados antes de falar ao cliente';
      bannerIcon = Icons.warning_amber_rounded;
    } else {
      borderColor = colorScheme.outlineVariant.withValues(alpha: 0.6);
      bannerColor = null;
      bannerLabel = null;
      bannerIcon = null;
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(4),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(16),
            ),
            border: Border.all(
              color: borderColor,
              width: isStopAlert || isWarningAlert ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bannerColor != null && bannerLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: bannerColor.withValues(alpha: 0.14),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(3),
                      topRight: Radius.circular(15),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(bannerIcon, size: 18, color: bannerColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          bannerLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: bannerColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: MarkdownBody(
                  data: message.text,
                  selectable: true,
                  onTapLink: (_, href, _) => _openLink(context, href),
                  styleSheet: MarkdownStyleSheet(
                    p: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                    h1: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    h2: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    h3: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    strong: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    em: theme.textTheme.bodyMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                    ),
                    listBullet: theme.textTheme.bodyMedium,
                    a: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.primary,
                      decoration: TextDecoration.underline,
                    ),
                    code: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      backgroundColor: colorScheme.surfaceContainerHigh,
                    ),
                    blockquoteDecoration: BoxDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border(
                        left: BorderSide(
                          color: colorScheme.primary,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Divider(
                height: 1,
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < speeches.length; i++)
                      FilledButton.tonalIcon(
                        onPressed: () => _copySpeech(
                          context,
                          speeches[i],
                          multiple: speeches.length > 1,
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: Text(
                          _copyButtonLabel(
                            speeches[i],
                            index: i,
                            total: speeches.length,
                          ),
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onClientDidNotUnderstand,
                      icon: const Icon(Icons.help_outline_rounded, size: 16),
                      label: const Text('Cliente não entendeu'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onSuggestImprovement,
                      icon: const Icon(Icons.lightbulb_outline_rounded, size: 16),
                      label: const Text('Sugerir melhoria'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _copyButtonLabel(
    ExtractedSpeech speech, {
    required int index,
    required int total,
  }) {
    if (total <= 1) return 'Copiar fala';
    final title = speech.scenarioTitle;
    if (title != null && title.isNotEmpty) {
      final compact = title.length > 34 ? '${title.substring(0, 34)}…' : title;
      return 'Copiar fala ($compact)';
    }
    return 'Copiar fala (Cenário ${index + 1})';
  }

  Future<void> _copySpeech(
    BuildContext context,
    ExtractedSpeech speech, {
    required bool multiple,
  }) async {
    await Clipboard.setData(ClipboardData(text: speech.text));
    if (!context.mounted) return;
    final label = multiple && speech.scenarioTitle != null
        ? 'Fala copiada (${speech.scenarioTitle})!'
        : 'Fala pronta para WhatsApp copiada!';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(label),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _openLink(BuildContext context, String? href) async {
    if (href == null || href.trim().isEmpty) return;
    final uri = Uri.tryParse(href.trim());
    if (uri == null) return;
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível abrir o link no navegador.'),
        ),
      );
    }
  }
}
