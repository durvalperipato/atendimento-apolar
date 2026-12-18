import 'dart:async';
import 'dart:convert';

import 'package:nano_core/nano_core.dart';

import '../models/chat_message.dart';
import '../models/gemini_model_info.dart';
import '../models/manual_update_proposal.dart';
import '../models/suggestion.dart';

/// Resultado de uma chamada de chat no [GeminiService].
class GeminiChatResult {
  const GeminiChatResult({
    required this.text,
    this.fallbackModelUsed,
  });

  /// Texto retornado pelo modelo.
  final String text;

  /// ID do modelo reserva caso o fallback tenha sido acionado, ou `null` se
  /// o modelo principal respondeu.
  final String? fallbackModelUsed;
}

/// Exceção amigável lançada pelo [GeminiService] em falhas da Gemini API.
class GeminiServiceException implements Exception {
  const GeminiServiceException(
    this.message, {
    this.statusCode,
  });

  /// Mensagem em PT-BR segura para exibição direta na interface.
  final String message;

  /// Código HTTP original, quando disponível.
  final int? statusCode;

  @override
  String toString() => message;
}

/// Serviço isolado de integração com a API REST `v1beta` do Gemini.
///
/// Regras de segurança e arquitetura:
/// - A API Key é enviada exclusivamente no header `x-goog-api-key` (nunca na URL).
/// - Nunca registra chave, conteúdo do manual ou conversa em log.
/// - Não envia `temperature`, `top_p`, `top_k`, `tools` nem `google_search`.
class GeminiService {
  GeminiService({required this.httpClient});

  static const String _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta';
  static const int _maxModelPages = 20;

  final NanoHttpClient httpClient;

  /// Lista os modelos disponíveis para a [apiKey] tratando paginação
  /// (`nextPageToken`/`pageToken`), filtrando `generateContent`, removendo o
  /// prefixo `models/` e ordenando modelos `gemini` + `flash` no topo.
  Future<List<GeminiModelInfo>> listAvailableModels({
    required String apiKey,
  }) async {
    final normalizedKey = _requireApiKey(apiKey);
    final byId = <String, GeminiModelInfo>{};
    final visitedTokens = <String>{};
    String? pageToken;

    try {
      for (var page = 0; page < _maxModelPages; page++) {
        final queryParams = <String, dynamic>{
          'pageSize': 100,
          if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
        };

        final response = await httpClient.get<Map<String, dynamic>>(
          '$_baseUrl/models',
          queryParameters: queryParams,
          headers: <String, String>{
            'x-goog-api-key': normalizedKey,
          },
        );

        final data = response.data ?? const <String, dynamic>{};
        final rawModels = data['models'];
        if (rawModels is List) {
          for (final item in rawModels) {
            if (item is Map<String, dynamic>) {
              final info = GeminiModelInfo.fromJson(item);
              if (info.id.isNotEmpty &&
                  info.supportsGenerateContent &&
                  _isTextChatModel(info.id)) {
                byId[info.id] = info;
              }
            }
          }
        }

        final nextToken = (data['nextPageToken'] as String?)?.trim();
        if (nextToken == null ||
            nextToken.isEmpty ||
            !visitedTokens.add(nextToken)) {
          break;
        }
        pageToken = nextToken;
      }
    } on NanoHttpError catch (error) {
      throw _mapHttpError(error);
    }

    final models = byId.values.toList()..sort(_compareModels);
    return List<GeminiModelInfo>.unmodifiable(models);
  }

  /// Envia uma mensagem do atendente com o manual completo em `system_instruction`
  /// e o histórico da sessão atual em `contents`.
  ///
  /// Se o modelo principal falhar por instabilidade (`500`/`502`/`503`/`504`,
  /// `429` ou timeout) e houver [fallbackModel] configurado, tenta
  /// automaticamente o modelo reserva antes de propagar o erro.
  Future<GeminiChatResult> sendChatMessage({
    required String apiKey,
    required String model,
    required String systemPrompt,
    required String manualMd,
    required List<ChatMessage> history,
    required String userMessage,
    String thinkingLevel = 'LOW',
    String? fallbackModel,
    void Function(int attempt, int? statusCode)? onRetry,
    void Function(String fallbackModelId)? onFallback,
    bool Function()? isCancelled,
  }) async {
    final normalizedKey = _requireApiKey(apiKey);
    final normalizedModel = _requireModel(model);
    final normalizedFallback = _normalizeOptionalModel(fallbackModel);
    final canFallback = normalizedFallback.isNotEmpty &&
        normalizedFallback != normalizedModel;
    final trimmedMessage = userMessage.trim();
    if (trimmedMessage.isEmpty) {
      throw const GeminiServiceException(
        'Digite uma pergunta antes de enviar ao Copiloto.',
      );
    }

    final combinedInstruction =
        '${systemPrompt.trim()}\n\n--- MANUAL OFICIAL ---\n\n${manualMd.trim()}';

    final contents = <Map<String, dynamic>>[
      ...history.map((message) => message.toGeminiContent()),
      <String, dynamic>{
        'role': ChatRole.user.apiRole,
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': trimmedMessage},
        ],
      },
    ];

    final basePayload = <String, dynamic>{
      'system_instruction': <String, dynamic>{
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': combinedInstruction},
        ],
      },
      'contents': contents,
    };

    final normalizedLevel = thinkingLevel.trim().isEmpty
        ? 'LOW'
        : thinkingLevel.trim().toUpperCase();

    final fastPayload = <String, dynamic>{
      ...basePayload,
      'generationConfig': <String, dynamic>{
        'thinkingConfig': <String, dynamic>{
          'thinkingLevel': normalizedLevel,
        },
      },
    };

    final headers = <String, String>{
      'x-goog-api-key': normalizedKey,
    };

    try {
      final text = await _callGenerateContent(
        modelId: normalizedModel,
        fastPayload: fastPayload,
        basePayload: basePayload,
        headers: headers,
        allowRetry: true,
        onRetry: onRetry,
        isCancelled: isCancelled,
      );
      return GeminiChatResult(text: text);
    } on NanoHttpError catch (error) {
      final shouldTryFallback = canFallback &&
          isCancelled?.call() != true &&
          _isFallbackEligibleError(error);

      if (shouldTryFallback) {
        onFallback?.call(normalizedFallback);
        try {
          final fallbackText = await _callGenerateContent(
            modelId: normalizedFallback,
            fastPayload: fastPayload,
            basePayload: basePayload,
            headers: headers,
            allowRetry: false,
            isCancelled: isCancelled,
          );
          return GeminiChatResult(
            text: fallbackText,
            fallbackModelUsed: normalizedFallback,
          );
        } on NanoHttpError catch (fallbackError) {
          throw _mapHttpError(fallbackError);
        }
      }

      throw _mapHttpError(error);
    }
  }

  Future<String> _callGenerateContent({
    required String modelId,
    required Map<String, dynamic> fastPayload,
    required Map<String, dynamic> basePayload,
    required Map<String, String> headers,
    required bool allowRetry,
    void Function(int attempt, int? statusCode)? onRetry,
    bool Function()? isCancelled,
  }) async {
    final endpoint =
        '$_baseUrl/models/${Uri.encodeComponent(modelId)}:generateContent';

    try {
      final response = allowRetry
          ? await _postWithTransientRetry(
              endpoint: endpoint,
              payload: fastPayload,
              headers: headers,
              onRetry: onRetry,
              isCancelled: isCancelled,
            )
          : await httpClient.post<Map<String, dynamic>>(
              endpoint,
              data: fastPayload,
              headers: headers,
            );
      return _extractCandidateText(response.data);
    } on NanoHttpError catch (error) {
      if (_isUnsupportedThinkingConfigError(error)) {
        final fallbackResponse = allowRetry
            ? await _postWithTransientRetry(
                endpoint: endpoint,
                payload: basePayload,
                headers: headers,
                onRetry: onRetry,
                isCancelled: isCancelled,
              )
            : await httpClient.post<Map<String, dynamic>>(
                endpoint,
                data: basePayload,
                headers: headers,
              );
        return _extractCandidateText(fallbackResponse.data);
      }
      rethrow;
    }
  }

  String _normalizeOptionalModel(String? model) {
    final trimmed = (model ?? '').trim();
    if (trimmed.isEmpty) return '';
    return trimmed.startsWith('models/')
        ? trimmed.substring('models/'.length)
        : trimmed;
  }

  bool _isFallbackEligibleError(NanoHttpError error) {
    if (error.error is TimeoutException) return true;
    final code = error.statusCode;
    return code == 429 ||
        code == 500 ||
        code == 502 ||
        code == 503 ||
        code == 504;
  }

  /// Faz 1 tentativa extra após curto atraso em caso de erro transitório
  /// (`500`, `502`, `503`, `504`), notificando a UI via [onRetry] e
  /// respeitando cancelamento via [isCancelled].
  Future<NanoHttpResponse<Map<String, dynamic>>> _postWithTransientRetry({
    required String endpoint,
    required Map<String, dynamic> payload,
    required Map<String, String> headers,
    void Function(int attempt, int? statusCode)? onRetry,
    bool Function()? isCancelled,
  }) async {
    try {
      return await httpClient.post<Map<String, dynamic>>(
        endpoint,
        data: payload,
        headers: headers,
      );
    } on NanoHttpError catch (error) {
      final code = error.statusCode;
      final isTransientServerError =
          code == 500 || code == 502 || code == 503 || code == 504;
      if (!isTransientServerError || isCancelled?.call() == true) rethrow;

      onRetry?.call(2, code);
      await Future<void>.delayed(const Duration(milliseconds: 1500));

      if (isCancelled?.call() == true) rethrow;
      return httpClient.post<Map<String, dynamic>>(
        endpoint,
        data: payload,
        headers: headers,
      );
    }
  }

  /// Gera uma proposta estruturada de atualização do manual oficial a partir de
  /// uma [suggestion], utilizando JSON estruturado (`responseMimeType` +
  /// `responseSchema`) sem `temperature`, `top_p`, `top_k` nem grounding.
  Future<ManualUpdateProposal> proposeManualUpdate({
    required String apiKey,
    required String model,
    required String currentManualMd,
    required int currentManualVersion,
    required Suggestion suggestion,
  }) async {
    final normalizedKey = _requireApiKey(apiKey);
    final normalizedModel = _requireModel(model);

    const editorInstruction = '''
Você é o editor oficial do Manual de Atendimento da Apolar Imóveis.
Sua tarefa é aplicar exclusivamente a melhoria aprovada pelo revisor no manual Markdown atual, preservando integralmente toda a estrutura, títulos, regras e informações não relacionadas à sugestão.
Não invente regras, taxas, prazos ou e-mails que não estejam no manual atual ou na melhoria descrita.
Retorne estritamente o JSON definido no schema, incluindo o documento Markdown completo e atualizado em `novo_md`.
''';

    final userPrompt = '''
## Contexto da Sugestão
- Categoria: ${suggestion.categoria.label}
- Pergunta original do atendente:
${suggestion.perguntaAtendente}

- Resposta anterior da IA:
${suggestion.respostaIa}

- Melhoria solicitada:
${suggestion.descricaoMelhoria}

--- MANUAL ATUAL (v$currentManualVersion) ---

$currentManualMd
''';

    final payload = <String, dynamic>{
      'system_instruction': <String, dynamic>{
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': editorInstruction.trim()},
        ],
      },
      'contents': <Map<String, dynamic>>[
        <String, dynamic>{
          'role': ChatRole.user.apiRole,
          'parts': <Map<String, dynamic>>[
            <String, dynamic>{'text': userPrompt.trim()},
          ],
        },
      ],
      'generationConfig': <String, dynamic>{
        'responseMimeType': 'application/json',
        'responseSchema': <String, dynamic>{
          'type': 'OBJECT',
          'properties': <String, dynamic>{
            'secao_afetada': <String, dynamic>{
              'type': 'STRING',
              'description': 'Título ou seção do manual que foi alterada.',
            },
            'resumo_alteracao': <String, dynamic>{
              'type': 'STRING',
              'description':
                  'Resumo objetivo em 1 a 2 frases da mudança aplicada no manual.',
            },
            'trecho_anterior': <String, dynamic>{
              'type': 'STRING',
              'description':
                  'Trecho original antes da mudança (ou vazio se for conteúdo novo).',
            },
            'trecho_novo': <String, dynamic>{
              'type': 'STRING',
              'description': 'Novo trecho do manual após aplicar a melhoria.',
            },
            'novo_md': <String, dynamic>{
              'type': 'STRING',
              'description':
                  'Conteúdo Markdown completo e atualizado do manual oficial.',
            },
          },
          'required': <String>[
            'secao_afetada',
            'resumo_alteracao',
            'trecho_anterior',
            'trecho_novo',
            'novo_md',
          ],
        },
      },
    };

    try {
      final response = await httpClient.post<Map<String, dynamic>>(
        '$_baseUrl/models/${Uri.encodeComponent(normalizedModel)}:generateContent',
        data: payload,
        headers: <String, String>{
          'x-goog-api-key': normalizedKey,
        },
      );

      final rawJsonText = _extractCandidateText(response.data);
      final parsedMap = _decodeProposalJson(rawJsonText);
      final proposal = ManualUpdateProposal.fromJson(
        parsedMap,
        baseVersion: currentManualVersion,
      );

      if (!proposal.isValid) {
        throw const GeminiServiceException(
          'O modelo retornou uma proposta incompleta. Tente gerar a proposta novamente.',
        );
      }

      return proposal;
    } on NanoHttpError catch (error) {
      throw _mapHttpError(error);
    }
  }

  String _requireApiKey(String apiKey) {
    final normalized = apiKey.trim();
    if (normalized.isEmpty) {
      throw const GeminiServiceException(
        'API Key do Gemini não configurada. Abra o modal de configuração na aba Revisões.',
      );
    }
    return normalized;
  }

  String _requireModel(String model) {
    final trimmed = model.trim();
    final normalized = trimmed.startsWith('models/')
        ? trimmed.substring('models/'.length)
        : trimmed;
    if (normalized.isEmpty) {
      throw const GeminiServiceException(
        'Modelo do Gemini não configurado. Abra o modal de configuração na aba Revisões.',
      );
    }
    return normalized;
  }

  String _extractCandidateText(Map<String, dynamic>? data) {
    if (data == null) {
      throw const GeminiServiceException(
        'Resposta vazia da Gemini API. Tente novamente em instantes.',
      );
    }

    final candidates = data['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      final promptFeedback = data['promptFeedback'];
      if (promptFeedback is Map<String, dynamic> &&
          promptFeedback['blockReason'] != null) {
        throw const GeminiServiceException(
          'A solicitação foi bloqueada pelas políticas de segurança do modelo. Reformule a mensagem e tente novamente.',
        );
      }
      throw const GeminiServiceException(
        'O modelo não retornou resposta. Tente novamente em instantes.',
      );
    }

    final firstCandidate = candidates.first;
    if (firstCandidate is! Map<String, dynamic>) {
      throw const GeminiServiceException(
        'Formato inesperado na resposta da Gemini API.',
      );
    }

    final content = firstCandidate['content'];
    if (content is! Map<String, dynamic>) {
      throw const GeminiServiceException(
        'O modelo retornou uma resposta sem conteúdo textual.',
      );
    }

    final parts = content['parts'];
    if (parts is! List || parts.isEmpty) {
      throw const GeminiServiceException(
        'O modelo retornou uma resposta sem conteúdo textual.',
      );
    }

    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is Map<String, dynamic>) {
        if (part['thought'] == true) continue;
        final text = part['text'];
        if (text is String && text.isNotEmpty) {
          buffer.write(text);
        }
      }
    }

    final result = buffer.toString().trim();
    if (result.isEmpty) {
      throw const GeminiServiceException(
        'O modelo retornou uma resposta vazia. Tente novamente.',
      );
    }

    return result;
  }

  Map<String, dynamic> _decodeProposalJson(String rawText) {
    var cleaned = rawText.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }

    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } on FormatException {
      // Tratado abaixo com exceção amigável.
    }

    throw const GeminiServiceException(
      'Não foi possível interpretar a proposta JSON retornada pelo modelo. Tente novamente.',
    );
  }

  GeminiServiceException _mapHttpError(NanoHttpError error) {
    final code = error.statusCode;

    if (error.error is TimeoutException) {
      return const GeminiServiceException(
        'O modelo demorou mais de 60s para responder (timeout). Tente novamente ou selecione um modelo Flash mais rápido no modal de configuração.',
      );
    }

    if (code == 400 || code == 401 || code == 403) {
      return GeminiServiceException(
        'Chave da Gemini API inválida, sem permissão ou bloqueada para este domínio (HTTP $code). Verifique a API Key no modal de configuração da aba Revisões.',
        statusCode: code,
      );
    }

    if (code == 404) {
      return const GeminiServiceException(
        'Modelo configurado indisponível ou não encontrado na Gemini API (HTTP 404). Abra o modal de configuração na aba Revisões e selecione outro modelo disponível.',
        statusCode: 404,
      );
    }

    if (code == 429) {
      return const GeminiServiceException(
        'Cota ou limite de requisições da Gemini API excedido (HTTP 429). Aguarde alguns instantes ou verifique a chave e o modelo no modal de configuração.',
        statusCode: 429,
      );
    }

    if (code != null && code >= 500) {
      return GeminiServiceException(
        'Instabilidade temporária na Gemini API (HTTP $code). Tente novamente em alguns instantes.',
        statusCode: code,
      );
    }

    return GeminiServiceException(
      'Não foi possível se comunicar com a Gemini API. Verifique sua conexão e a configuração da chave/modelo no modal de configuração.',
      statusCode: code,
    );
  }

  static bool _isUnsupportedThinkingConfigError(NanoHttpError error) {
    if (error.statusCode != 400) return false;
    final lower = error.message.toLowerCase();
    return lower.contains('thinking') || lower.contains('generationconfig');
  }

  static bool _isTextChatModel(String modelId) {
    final lower = modelId.toLowerCase();
    const excludedTokens = <String>[
      '-tts',
      '-image',
      'embedding',
      'imagen',
      'veo',
      'aqa',
      'lyria',
      'robotics',
      'computer-use',
    ];
    return !excludedTokens.any(lower.contains);
  }

  static int _compareModels(GeminiModelInfo a, GeminiModelInfo b) {
    final priorityDiff = _modelPriority(a).compareTo(_modelPriority(b));
    if (priorityDiff != 0) return priorityDiff;
    return b.id.compareTo(a.id);
  }

  static int _modelPriority(GeminiModelInfo model) {
    if (model.isGemini && model.isFlash) return 0;
    if (model.isGemini) return 1;
    if (model.isFlash) return 2;
    return 3;
  }
}
