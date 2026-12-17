import 'package:nano_core/nano_core.dart';

/// Metadados de um modelo retornado por `GET /v1beta/models` da Gemini API.
class GeminiModelInfo extends NanoEquatable {
  const GeminiModelInfo({
    required this.id,
    required this.displayName,
    this.description = '',
    this.supportedGenerationMethods = const <String>[],
    this.inputTokenLimit,
    this.outputTokenLimit,
  });

  /// Identificador do modelo já sem o prefixo `models/` (ex.: `gemini-2.5-flash`).
  final String id;

  /// Nome amigável retornado pela API.
  final String displayName;

  /// Descrição resumida do modelo.
  final String description;

  /// Métodos suportados pelo modelo (ex.: `generateContent`).
  final List<String> supportedGenerationMethods;

  /// Limite máximo de tokens de entrada, quando informado pela API.
  final int? inputTokenLimit;

  /// Limite máximo de tokens de saída, quando informado pela API.
  final int? outputTokenLimit;

  /// Indica se o modelo suporta geração de conteúdo via `:generateContent`.
  bool get supportsGenerateContent =>
      supportedGenerationMethods.contains('generateContent');

  /// Indica se pertence à família Gemini.
  bool get isGemini => id.toLowerCase().contains('gemini');

  /// Indica se é uma variante Flash (priorizada na ordenação).
  bool get isFlash => id.toLowerCase().contains('flash');

  /// Rótulo amigável para exibição em dropdowns.
  String get label =>
      displayName.isNotEmpty && displayName != id ? '$displayName ($id)' : id;

  /// Cria uma instância a partir de um item do array `models` da Gemini API.
  factory GeminiModelInfo.fromJson(Map<String, dynamic> json) {
    final rawName = ((json['name'] as String?) ?? '').trim();
    final normalizedId =
        rawName.startsWith('models/') ? rawName.substring('models/'.length) : rawName;
    final rawDisplayName = ((json['displayName'] as String?) ?? '').trim();
    final methods = List<String>.unmodifiable(
      ((json['supportedGenerationMethods'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<String>(),
    );

    return GeminiModelInfo(
      id: normalizedId,
      displayName: rawDisplayName.isNotEmpty ? rawDisplayName : normalizedId,
      description: ((json['description'] as String?) ?? '').trim(),
      supportedGenerationMethods: methods,
      inputTokenLimit: (json['inputTokenLimit'] as num?)?.toInt(),
      outputTokenLimit: (json['outputTokenLimit'] as num?)?.toInt(),
    );
  }

  /// Serializa o modelo para JSON.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': 'models/$id',
      'displayName': displayName,
      'description': description,
      'supportedGenerationMethods': supportedGenerationMethods,
      'inputTokenLimit': inputTokenLimit,
      'outputTokenLimit': outputTokenLimit,
    };
  }

  /// Retorna uma cópia com os campos informados atualizados.
  GeminiModelInfo copyWith({
    String? id,
    String? displayName,
    String? description,
    List<String>? supportedGenerationMethods,
    int? inputTokenLimit,
    int? outputTokenLimit,
  }) {
    return GeminiModelInfo(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      description: description ?? this.description,
      supportedGenerationMethods:
          supportedGenerationMethods ?? this.supportedGenerationMethods,
      inputTokenLimit: inputTokenLimit ?? this.inputTokenLimit,
      outputTokenLimit: outputTokenLimit ?? this.outputTokenLimit,
    );
  }

  @override
  List<Object?> get props => [
        id,
        displayName,
        description,
        supportedGenerationMethods.join(','),
        inputTokenLimit,
        outputTokenLimit,
      ];
}

