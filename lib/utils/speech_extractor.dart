import 'package:nano_core/nano_core.dart';

/// Fala pronta para copiar e enviar ao cliente no WhatsApp, extraída de uma
/// resposta do Copiloto.
class ExtractedSpeech extends NanoEquatable {
  const ExtractedSpeech({required this.text, this.scenarioTitle});

  /// Título do cenário quando a resposta contém múltiplos cenários
  /// (ex.: `CENÁRIO A - SE O IMÓVEL FOR RESIDENCIAL`), ou `null` para fala única.
  final String? scenarioTitle;

  /// Texto da fala limpo para envio no WhatsApp.
  final String text;

  @override
  List<Object?> get props => [scenarioTitle, text];
}

/// Extrai uma ou mais falas prontas do bloco `*2. Falar / Enviar ao cliente:*`
/// de uma resposta do Copiloto, já limpas para colar no WhatsApp.
abstract final class SpeechExtractor {
  static final RegExp _leadingStopRegex = RegExp(
    r'^\s*(?:#{1,6}\s*)?(?:>\s*)?(?:\*{1,2}|_{1,2})?\s*🛑',
  );

  static final RegExp _notInManualRegex = RegExp(
    r'^\s*(?:#{1,6}\s*)?(?:>\s*)?(?:\*{1,2}|_{1,2})?\s*n[ãa]o\s+consta\s+no\s+manual\.?\s*(?:\*{1,2}|_{1,2})?\s*$',
    caseSensitive: false,
  );

  /// Retorna `true` quando a resposta não contém fala para o cliente
  /// (ex.: trava `🛑 PARE` ou `"Não consta no manual."`).
  static bool isNonSpeechResponse(String response) {
    final trimmed = response.trim();
    if (trimmed.isEmpty) return true;
    return _leadingStopRegex.hasMatch(trimmed) ||
        _notInManualRegex.hasMatch(trimmed);
  }

  static final RegExp _block2HeaderRegex = RegExp(
    r'^[ \t]*(?:'
    r'(?:#{1,6}[ \t]*)(?:\*{1,2}|_{1,2})?2\.\s*[^\n*:]{2,60}?:?(?:\*{1,2}|_{1,2})?\s*:?[ \t]*'
    r'|(?:>\s*)?(?:\*{1,2}|_{1,2})2\.\s*[^\n*:]{2,60}?:?(?:\*{1,2}|_{1,2})\s*:?[ \t]*'
    r'|(?:>\s*)?2\.\s*(?:Falar(?:\s*/\s*Enviar)?|Enviar)\s+ao\s+cliente\s*:?[ \t]*'
    r')',
    multiLine: true,
    caseSensitive: false,
  );

  static final RegExp _scenarioHeaderRegex = RegExp(
    r'^[ \t]*(?:#{1,6}[ \t]*)?(?:>\s*)?(?:\*{1,2}|_{1,2})?'
    r'(CEN[ÁA]RIO\s+[A-Z0-9][^\n]*)',
    multiLine: true,
    caseSensitive: false,
  );

  static final RegExp _sectionBoundaryRegex = RegExp(
    r'^[ \t]*(?:#{1,6}[ \t]*)?(?:>\s*)?(?:'
    r'(?:\*{1,2}|_{1,2})[134]\.\s*[^\n*:]{2,60}?:?(?:\*{1,2}|_{1,2})'
    r'|(?:\*{1,2}|_{1,2})?(?:1\.\s*Checar|3\.\s*Fazer|4\.\s*Trava|CEN[ÁA]RIO\s+[A-Z0-9])'
    r')',
    multiLine: true,
    caseSensitive: false,
  );

  static final RegExp _markdownLinkRegex = RegExp(
    r'\[([^\]]+)\]\((https?://[^\s)]+)\)',
  );
  static final RegExp _doubleAsteriskBoldRegex = RegExp(r'\*\*([^\n*]+?)\*\*');
  static final RegExp _headingPrefixRegex = RegExp(
    r'^[ \t]*#{1,6}[ \t]+',
    multiLine: true,
  );
  static final RegExp _blockquotePrefixRegex = RegExp(
    r'^[ \t]*>[ \t]?',
    multiLine: true,
  );
  static final RegExp _trailingRuleRegex = RegExp(
    r'(?:\n[ \t]*(?:---+|\*\*\*+|___+)[ \t]*)+\s*$',
  );
  static final RegExp _leadingRuleRegex = RegExp(
    r'^\s*(?:(?:---+|\*\*\*+|___+)[ \t]*\n)+',
  );
  static final RegExp _excessiveBlankLinesRegex = RegExp(r'\n{3,}');

  /// Retorna a lista de falas prontas para WhatsApp.
  ///
  /// Regras:
  /// 1. Resposta que começa com `🛑` retorna lista vazia (sem botão "Copiar fala").
  /// 2. Quando houver bloco `*2. Falar / Enviar ao cliente:*`, extrai cada bloco 2
  ///    até o bloco 3 (ou próximo cenário/bloco), associando o título do cenário
  ///    quando houver múltiplos cenários (`CENÁRIO A`, `CENÁRIO B`, etc.).
  /// 3. Quando a resposta for apenas o bloco 2 (Regra 8), retorna item único limpo.
  /// 4. Nunca inclui blocos 1, 3, 4 nem alertas `⚠️`/`🛑` quando o bloco 2 existir.
  /// 5. Sem marcador de bloco 2 (e sem iniciar com `🛑`), retorna fallback em item
  ///    único com o texto completo limpo.
  static List<ExtractedSpeech> extract(String response) {
    final trimmed = response.trim();
    if (trimmed.isEmpty) return const <ExtractedSpeech>[];

    // Regra 6: resposta iniciada com 🛑 ou "Não consta no manual." não oferece cópia.
    if (isNonSpeechResponse(trimmed)) {
      return const <ExtractedSpeech>[];
    }

    final block2Matches = _block2HeaderRegex.allMatches(trimmed).toList();
    if (block2Matches.isEmpty) {
      // Regra 5: fallback para texto completo limpo quando não há marcador de bloco 2.
      final fallback = _cleanForWhatsApp(trimmed);
      if (fallback.isEmpty) return const <ExtractedSpeech>[];
      return <ExtractedSpeech>[ExtractedSpeech(text: fallback)];
    }

    final scenarioMatches = _scenarioHeaderRegex.allMatches(trimmed).toList();
    final boundaryMatches = _sectionBoundaryRegex.allMatches(trimmed).toList();
    final speeches = <ExtractedSpeech>[];

    for (var i = 0; i < block2Matches.length; i++) {
      final current = block2Matches[i];
      final contentStart = current.end;
      var contentEnd = trimmed.length;

      // Limita ao próximo bloco 2, se existir.
      if (i + 1 < block2Matches.length &&
          block2Matches[i + 1].start < contentEnd) {
        contentEnd = block2Matches[i + 1].start;
      }

      // Limita ao próximo bloco 1/3/4 ou próximo cabeçalho de cenário.
      for (final boundary in boundaryMatches) {
        if (boundary.start >= contentStart && boundary.start < contentEnd) {
          contentEnd = boundary.start;
          break;
        }
      }

      final rawSpeech = trimmed.substring(contentStart, contentEnd);
      final cleaned = _cleanForWhatsApp(rawSpeech);
      if (cleaned.isEmpty) continue;

      final scenarioTitle = _findNearestScenarioTitle(
        scenarioMatches: scenarioMatches,
        beforeOffset: current.start,
      );

      speeches.add(
        ExtractedSpeech(text: cleaned, scenarioTitle: scenarioTitle),
      );
    }

    return List<ExtractedSpeech>.unmodifiable(speeches);
  }

  static String? _findNearestScenarioTitle({
    required List<RegExpMatch> scenarioMatches,
    required int beforeOffset,
  }) {
    RegExpMatch? nearest;
    for (final match in scenarioMatches) {
      if (match.start < beforeOffset) {
        nearest = match;
      } else {
        break;
      }
    }
    if (nearest == null) return null;

    final rawTitle = nearest.group(1) ?? '';
    final cleaned = rawTitle
        .replaceAll(RegExp(r'[*_]+'), '')
        .replaceFirst(RegExp(r'[:\s]+$'), '')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String _cleanForWhatsApp(String raw) {
    var text = raw.replaceAll('\r\n', '\n').trim();
    if (text.isEmpty) return '';

    text = text.replaceFirst(_leadingRuleRegex, '');
    text = text.replaceFirst(_trailingRuleRegex, '');
    text = text.replaceAll(_blockquotePrefixRegex, '');
    text = text.replaceAll(_headingPrefixRegex, '');

    // Converte links Markdown [label](url) em texto simples pronto para WhatsApp.
    text = text.replaceAllMapped(_markdownLinkRegex, (match) {
      final label = (match.group(1) ?? '').trim();
      final url = (match.group(2) ?? '').trim();
      if (label.isEmpty ||
          label == url ||
          label.startsWith('http://') ||
          label.startsWith('https://')) {
        return url;
      }
      return '$label: $url';
    });

    // Converte negrito Markdown (**texto**) para o formato do WhatsApp (*texto*).
    text = text.replaceAllMapped(
      _doubleAsteriskBoldRegex,
      (match) => '*${match.group(1)}*',
    );

    text = text.replaceAll(_excessiveBlankLinesRegex, '\n\n').trim();
    return text;
  }
}
