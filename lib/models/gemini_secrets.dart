import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nano_core/nano_core.dart';

/// Credenciais e modelo ativo da Gemini API armazenados em `config/secrets`.
class GeminiSecrets extends NanoEquatable {
  const GeminiSecrets({
    required this.apiKey,
    required this.model,
    this.thinkingLevel = defaultThinkingLevel,
  });

  /// Nível de raciocínio padrão para modelos Gemini 3+ no atendimento.
  static const String defaultThinkingLevel = 'LOW';

  /// Instância vazia usada quando `config/secrets` ainda não foi configurado.
  const GeminiSecrets.empty()
      : apiKey = '',
        model = '',
        thinkingLevel = defaultThinkingLevel;

  /// Chave da Gemini API (enviada apenas no header `x-goog-api-key`).
  final String apiKey;

  /// Identificador do modelo ativo (sem prefixo `models/`).
  final String model;

  /// Nível de raciocínio (`MINIMAL`, `LOW`, `MEDIUM` ou `HIGH`).
  final String thinkingLevel;

  /// Indica se a API Key foi informada.
  bool get hasApiKey => apiKey.trim().isNotEmpty;

  /// Indica se o modelo ativo foi informado.
  bool get hasModel => model.trim().isNotEmpty;

  /// Indica se tanto a API Key quanto o modelo estão configurados.
  bool get isConfigured => hasApiKey && hasModel;

  /// Cria uma instância a partir de um [DocumentSnapshot] do Firestore.
  factory GeminiSecrets.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return GeminiSecrets.fromJson(doc.data() ?? const <String, dynamic>{});
  }

  /// Cria uma instância a partir de um mapa JSON/Firestore.
  factory GeminiSecrets.fromJson(Map<String, dynamic> json) {
    final rawLevel =
        ((json['gemini_thinking_level'] as String?) ?? '').trim().toUpperCase();
    return GeminiSecrets(
      apiKey: ((json['gemini_api_key'] as String?) ?? '').trim(),
      model: ((json['gemini_model'] as String?) ?? '').trim(),
      thinkingLevel:
          rawLevel.isNotEmpty ? rawLevel : defaultThinkingLevel,
    );
  }

  /// Serializa o modelo para persistência no Firestore.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'gemini_api_key': apiKey.trim(),
      'gemini_model': model.trim(),
      'gemini_thinking_level': thinkingLevel.trim().toUpperCase(),
    };
  }

  /// Retorna uma cópia com os campos informados atualizados.
  GeminiSecrets copyWith({
    String? apiKey,
    String? model,
    String? thinkingLevel,
  }) {
    return GeminiSecrets(
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      thinkingLevel: thinkingLevel ?? this.thinkingLevel,
    );
  }

  @override
  List<Object?> get props => [apiKey, model, thinkingLevel];

  @override
  String toString() =>
      'GeminiSecrets(apiKey: ${hasApiKey ? '***' : '<empty>'}, model: $model, thinkingLevel: $thinkingLevel)';
}

