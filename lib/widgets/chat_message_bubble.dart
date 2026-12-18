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
    this.onSpeechCopied,
  });

  final ChatMessage message;
  final bool isBusy;
  final VoidCallback onClientDidNotUnderstand;
  final VoidCallback onSuggestImprovement;
  final VoidCallback? onSpeechCopied;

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
      onSpeechCopied: onSpeechCopied,
    );
  }
}

class _UserMessageBubble extends StatelessWidget {
  const _UserMessageBubble({required this.message});

  final ChatMessage message;

  Future<void> _copyUserText(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: message.text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Mensagem copiada!'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, right: 4, bottom: 2),
                  child: SelectableText(
                    message.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copiar mensagem',
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                color: colorScheme.onPrimaryContainer.withValues(alpha: 0.75),
                onPressed: () => _copyUserText(context),
                icon: const Icon(Icons.copy_rounded),
              ),
            ],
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
    this.onSpeechCopied,
  });

  final ChatMessage message;
  final bool isBusy;
  final VoidCallback onClientDidNotUnderstand;
  final VoidCallback onSuggestImprovement;
  final VoidCallback? onSpeechCopied;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final trimmed = message.text.trim();
    final isStopAlert = trimmed.startsWith('🛑');
    final isWarningAlert = !isStopAlert && trimmed.contains('⚠️');
    final isNonSpeech = SpeechExtractor.isNonSpeechResponse(message.text);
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
                padding: const EdgeInsets.all(18),
                child: MarkdownBody(
                  data: _formatMarkdownForDisplay(message.text),
                  selectable: true,
                  onTapLink: (_, href, _) => _openLink(context, href),
                  styleSheet: MarkdownStyleSheet(
                    blockSpacing: 10,
                    p: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      height: 1.6,
                      color: colorScheme.onSurface,
                    ),
                    h1: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.onSurface,
                    ),
                    h2: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                    h2Padding: const EdgeInsets.only(top: 14, bottom: 4),
                    h3: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: colorScheme.onSurface,
                    ),
                    h3Padding: const EdgeInsets.only(top: 14, bottom: 4),
                    strong: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                    em: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      fontStyle: FontStyle.italic,
                      color: colorScheme.onSurface,
                    ),
                    blockquote: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      height: 1.6,
                      color: colorScheme.onSurface,
                    ),
                    blockquotePadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    listBullet: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
                    ),
                    horizontalRuleDecoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: colorScheme.outlineVariant.withValues(
                            alpha: 0.5,
                          ),
                        ),
                      ),
                    ),
                    a: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      color: colorScheme.primary,
                      decoration: TextDecoration.underline,
                    ),
                    code: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13.5,
                      height: 1.55,
                      fontFamily: 'monospace',
                      color: colorScheme.onSurface,
                      backgroundColor: colorScheme.surfaceContainerHigh,
                    ),
                    codeblockPadding: const EdgeInsets.all(12),
                    codeblockDecoration: BoxDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.45,
                        ),
                      ),
                    ),
                    blockquoteDecoration: BoxDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border(
                        left: BorderSide(color: colorScheme.primary, width: 3),
                      ),
                    ),
                    tableBody: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                    ),
                    tableHead: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
              if (message.fallbackModelUsed != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.warningAmber.withValues(alpha: 0.12),
                    border: Border(
                      top: BorderSide(
                        color: AppTheme.warningAmber.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: AppTheme.warningAmber,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Usando modelo reserva (${message.fallbackModelUsed}) — pode haver imprecisões, revise antes de enviar.',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppTheme.warningAmber,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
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
                      Tooltip(
                        message:
                            speeches[i].scenarioTitle ??
                            'Copiar texto pronto para enviar ao cliente',
                        child: FilledButton.tonalIcon(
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
                      ),
                    if (!isNonSpeech)
                      OutlinedButton.icon(
                        onPressed: isBusy ? null : onClientDidNotUnderstand,
                        icon: const Icon(Icons.help_outline_rounded, size: 16),
                        label: const Text('Cliente não entendeu'),
                      ),
                    OutlinedButton.icon(
                      onPressed: onSuggestImprovement,
                      icon: const Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 16,
                      ),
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

  /// Melhora a leitura visual das 4 seções numeradas (mesmo quando o usuário
  /// customiza o título em Configurações → Instruções) e destaca cenários.
  static String _formatMarkdownForDisplay(String raw) {
    var text = raw.replaceAll('\r\n', '\n');

    text = text.replaceAllMapped(
      RegExp(
        r'^[ \t]*(?:#{1,6}[ \t]*)?(?:\*{1,2}|_{1,2})?(CEN[ÁA]RIO\s+[A-Z0-9][^\n]*?)(?:\*{1,2}|_{1,2})?[ \t]*$',
        multiLine: true,
        caseSensitive: false,
      ),
      (m) => '\n---\n\n## 📌 ${m.group(1)!.trim()}\n',
    );

    const sectionIcons = <String, String>{
      '1': '🔍',
      '2': '💬',
      '3': '💻',
      '4': '⏱️',
    };

    // Promove qualquer cabeçalho no formato `*1. Título:*`, `**2. Título:**` ou
    // `### 3. Título:` para H3 em negrito com ícone, preservando o título exato
    // configurado pelo usuário em Instruções.
    text = text.replaceAllMapped(
      RegExp(
        r'^[ \t]*(?:#{1,6}[ \t]*)?(?:\*{1,2}|_{1,2})([1-4])\.\s*([^\n*:]{2,60}?)\s*:?(?:\*{1,2}|_{1,2})\s*:?[ \t]*',
        multiLine: true,
      ),
      (m) {
        final number = m.group(1)!;
        final title = m.group(2)!.trim();
        final icon = sectionIcons[number] ?? '•';
        return '\n### $icon $number. $title\n\n';
      },
    );

    return text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  String _copyButtonLabel(
    ExtractedSpeech speech, {
    required int index,
    required int total,
  }) {
    if (total <= 1) return 'Copiar texto para cliente';
    final title = speech.scenarioTitle;
    if (title != null && title.isNotEmpty) {
      final match = RegExp(
        r'CEN[ÁA]RIO\s+([A-Z0-9]+)',
        caseSensitive: false,
      ).firstMatch(title);
      if (match != null) {
        return 'Copiar Cenário ${match.group(1)!.toUpperCase()}';
      }
    }
    return 'Copiar Cenário ${String.fromCharCode(65 + index)}';
  }

  Future<void> _copySpeech(
    BuildContext context,
    ExtractedSpeech speech, {
    required bool multiple,
  }) async {
    await Clipboard.setData(ClipboardData(text: speech.text));
    onSpeechCopied?.call();
    if (!context.mounted) return;
    final label = multiple && speech.scenarioTitle != null
        ? 'Texto para o cliente copiado (${speech.scenarioTitle})!'
        : 'Texto para o cliente copiado!';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(label), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _openLink(BuildContext context, String? href) async {
    if (href == null || href.trim().isEmpty) return;
    final uri = Uri.tryParse(href.trim());
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível abrir o link no navegador.'),
        ),
      );
    }
  }
}
