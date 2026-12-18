import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nano_core/nano_core.dart';

/// Contadores enxutos de uso por usuário armazenados em `uso/{userEmail}`.
///
/// O próprio `doc.id` representa o e-mail do usuário; nenhum conteúdo de
/// conversa é persistido.
class UsageMetrics extends NanoEquatable {
  const UsageMetrics({
    required this.email,
    this.lastActiveAt,
    this.totalQuestions = 0,
    this.totalCopies = 0,
    this.totalNotUnderstood = 0,
    this.totalNewSessions = 0,
  });

  /// E-mail do usuário (lido diretamente de `doc.id`).
  final String email;

  /// Data/hora da última interação registrada.
  final DateTime? lastActiveAt;

  /// Total de perguntas respondidas pelo Copiloto.
  final int totalQuestions;

  /// Total de cliques em "Copiar texto para cliente / Cenário".
  final int totalCopies;

  /// Total de cliques em "Cliente não entendeu".
  final int totalNotUnderstood;

  /// Total de atendimentos encerrados/reiniciados via "+ Novo atendimento".
  final int totalNewSessions;

  factory UsageMetrics.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return UsageMetrics(
      email: doc.id,
      lastActiveAt: _parseDateTime(data['lastActiveAt']),
      totalQuestions: (data['totalQuestions'] as num?)?.toInt() ?? 0,
      totalCopies: (data['totalCopies'] as num?)?.toInt() ?? 0,
      totalNotUnderstood: (data['totalNotUnderstood'] as num?)?.toInt() ?? 0,
      totalNewSessions: (data['totalNewSessions'] as num?)?.toInt() ?? 0,
    );
  }

  static DateTime? _parseDateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  @override
  List<Object?> get props => [
        email,
        lastActiveAt,
        totalQuestions,
        totalCopies,
        totalNotUnderstood,
        totalNewSessions,
      ];
}

