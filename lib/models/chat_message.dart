import 'package:nano_core/nano_core.dart';

/// Papel do autor de uma mensagem na sessão de chat em memória.
enum ChatRole {
  user('user'),
  model('model');

  const ChatRole(this.apiRole);

  /// Valor esperado pela API REST do Gemini (`user` ou `model`).
  final String apiRole;
}

/// Mensagem imutável da conversa em memória na aba Atendimento.
class ChatMessage extends NanoEquatable {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.timestamp,
    this.sourceQuestion,
    this.fallbackModelUsed,
  });

  /// Identificador único local da mensagem na sessão atual.
  final String id;

  /// Origem da mensagem (atendente ou modelo Gemini).
  final ChatRole role;

  /// Conteúdo textual / Markdown da mensagem.
  final String text;

  /// Instante em que a mensagem foi criada.
  final DateTime timestamp;

  /// Pergunta do atendente que originou esta resposta (usado ao sugerir melhoria).
  final String? sourceQuestion;

  /// Identificador do modelo reserva quando a resposta veio via fallback.
  final String? fallbackModelUsed;

  /// Indica se a mensagem foi enviada pelo atendente.
  bool get isUser => role == ChatRole.user;

  /// Indica se a mensagem foi gerada pela IA.
  bool get isModel => role == ChatRole.model;

  /// Converte a mensagem para o formato `contents` da Gemini API `v1beta`.
  Map<String, dynamic> toGeminiContent() {
    return <String, dynamic>{
      'role': role.apiRole,
      'parts': <Map<String, dynamic>>[
        <String, dynamic>{'text': text},
      ],
    };
  }

  /// Retorna uma cópia com os campos informados atualizados.
  ChatMessage copyWith({
    String? id,
    ChatRole? role,
    String? text,
    DateTime? timestamp,
    String? sourceQuestion,
    String? fallbackModelUsed,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      sourceQuestion: sourceQuestion ?? this.sourceQuestion,
      fallbackModelUsed: fallbackModelUsed ?? this.fallbackModelUsed,
    );
  }

  @override
  List<Object?> get props => [
    id,
    role,
    text,
    timestamp,
    sourceQuestion,
    fallbackModelUsed,
  ];
}
