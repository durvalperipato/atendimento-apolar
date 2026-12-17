import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nano_core/nano_core.dart';

/// Status do ciclo de vida de uma sugestão em `sugestoes/{sugestaoId}`.
enum SuggestionStatus {
  pendente('pendente', 'Pendente'),
  aprovada('aprovada', 'Aprovada'),
  reprovada('reprovada', 'Reprovada');

  const SuggestionStatus(this.value, this.label);

  /// Valor persistido no Firestore (deve bater com `firestore.rules`).
  final String value;

  /// Rótulo amigável em PT-BR para a interface.
  final String label;

  /// Converte a string persistida no Firestore para [SuggestionStatus].
  static SuggestionStatus fromValue(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final status in SuggestionStatus.values) {
      if (status.value == normalized) return status;
    }
    return SuggestionStatus.pendente;
  }
}

/// Categoria da melhoria sugerida para o manual oficial.
enum SuggestionCategory {
  informacaoDesatualizada(
    'informacao_desatualizada',
    'Informação desatualizada',
  ),
  regraFaltando(
    'regra_faltando',
    'Regra ou procedimento faltando',
  ),
  falaPoucoClara(
    'fala_pouco_clara',
    'Fala pouco clara para o cliente',
  ),
  excecaoFranquia(
    'excecao_franquia',
    'Exceção por franquia',
  ),
  outro(
    'outro',
    'Outro',
  );

  const SuggestionCategory(this.value, this.label);

  /// Valor persistido no Firestore.
  final String value;

  /// Rótulo amigável em PT-BR para exibição no modal e nos cards.
  final String label;

  /// Converte a string persistida no Firestore para [SuggestionCategory].
  static SuggestionCategory fromValue(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final category in SuggestionCategory.values) {
      if (category.value == normalized) return category;
    }
    return SuggestionCategory.outro;
  }
}

/// Sugestão de melhoria do manual armazenada em `sugestoes/{sugestaoId}`.
class Suggestion extends NanoEntity<String> {
  const Suggestion({
    super.id,
    required this.status,
    required this.categoria,
    required this.perguntaAtendente,
    required this.respostaIa,
    required this.descricaoMelhoria,
    required this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.reviewedAt,
    this.reviewedBy,
    this.motivoReprovacao,
    this.resumoAlteracao,
    this.versaoGerada,
  });

  /// Status atual (`pendente`, `aprovada` ou `reprovada`).
  final SuggestionStatus status;

  /// Categoria da melhoria reportada.
  final SuggestionCategory categoria;

  /// Pergunta enviada pelo atendente no atendimento.
  final String perguntaAtendente;

  /// Resposta gerada pela IA no momento da sugestão.
  final String respostaIa;

  /// Descrição da correção ou melhoria sugerida.
  final String descricaoMelhoria;

  /// Data/hora de criação da sugestão.
  final DateTime? createdAt;

  /// E-mail do autor da sugestão.
  final String createdBy;

  /// Data/hora da última edição enquanto pendente.
  final DateTime? updatedAt;

  /// Data/hora da aprovação ou reprovação.
  final DateTime? reviewedAt;

  /// E-mail do revisor que aprovou ou reprovou.
  final String? reviewedBy;

  /// Motivo obrigatório registrado em caso de reprovação.
  final String? motivoReprovacao;

  /// Resumo da alteração aplicada ao manual em caso de aprovação.
  final String? resumoAlteracao;

  /// Número da versão do manual gerada pela aprovação.
  final int? versaoGerada;

  bool get isPending => status == SuggestionStatus.pendente;
  bool get isApproved => status == SuggestionStatus.aprovada;
  bool get isRejected => status == SuggestionStatus.reprovada;

  /// Verifica se o [email] informado corresponde ao autor da sugestão.
  bool isOwnedBy(String? email) {
    if (email == null) return false;
    return createdBy.trim().toLowerCase() == email.trim().toLowerCase();
  }

  /// Cria uma instância a partir de um [DocumentSnapshot] do Firestore.
  factory Suggestion.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return Suggestion.fromJson(
      doc.data() ?? const <String, dynamic>{},
      id: doc.id,
    );
  }

  /// Cria uma instância a partir de um mapa JSON/Firestore.
  factory Suggestion.fromJson(
    Map<String, dynamic> json, {
    String? id,
  }) {
    return Suggestion(
      id: id ?? (json['id'] as String?),
      status: SuggestionStatus.fromValue(json['status'] as String?),
      categoria: SuggestionCategory.fromValue(json['categoria'] as String?),
      perguntaAtendente: (json['pergunta_atendente'] as String?) ?? '',
      respostaIa: (json['resposta_ia'] as String?) ?? '',
      descricaoMelhoria: (json['descricao_melhoria'] as String?) ?? '',
      createdAt: _parseDateTime(json['createdAt']),
      createdBy: (json['createdBy'] as String?) ?? '',
      updatedAt: _parseDateTime(json['updatedAt']),
      reviewedAt: _parseDateTime(json['reviewedAt']),
      reviewedBy: json['reviewedBy'] as String?,
      motivoReprovacao: json['motivo_reprovacao'] as String?,
      resumoAlteracao: json['resumo_alteracao'] as String?,
      versaoGerada: (json['versao_gerada'] as num?)?.toInt(),
    );
  }

  /// Serializa a sugestão para persistência no Firestore.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'status': status.value,
      'categoria': categoria.value,
      'pergunta_atendente': perguntaAtendente,
      'resposta_ia': respostaIa,
      'descricao_melhoria': descricaoMelhoria,
      'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : null,
      'createdBy': createdBy,
      'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
      'reviewedAt': reviewedAt != null ? Timestamp.fromDate(reviewedAt!) : null,
      'reviewedBy': reviewedBy,
      'motivo_reprovacao': motivoReprovacao,
      'resumo_alteracao': resumoAlteracao,
      'versao_gerada': versaoGerada,
    };
  }

  /// Retorna uma cópia com os campos informados atualizados.
  Suggestion copyWith({
    String? id,
    SuggestionStatus? status,
    SuggestionCategory? categoria,
    String? perguntaAtendente,
    String? respostaIa,
    String? descricaoMelhoria,
    DateTime? createdAt,
    String? createdBy,
    DateTime? updatedAt,
    DateTime? reviewedAt,
    String? reviewedBy,
    String? motivoReprovacao,
    String? resumoAlteracao,
    int? versaoGerada,
  }) {
    return Suggestion(
      id: id ?? this.id,
      status: status ?? this.status,
      categoria: categoria ?? this.categoria,
      perguntaAtendente: perguntaAtendente ?? this.perguntaAtendente,
      respostaIa: respostaIa ?? this.respostaIa,
      descricaoMelhoria: descricaoMelhoria ?? this.descricaoMelhoria,
      createdAt: createdAt ?? this.createdAt,
      createdBy: createdBy ?? this.createdBy,
      updatedAt: updatedAt ?? this.updatedAt,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      motivoReprovacao: motivoReprovacao ?? this.motivoReprovacao,
      resumoAlteracao: resumoAlteracao ?? this.resumoAlteracao,
      versaoGerada: versaoGerada ?? this.versaoGerada,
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
        id,
        status,
        categoria,
        perguntaAtendente,
        respostaIa,
        descricaoMelhoria,
        createdAt,
        createdBy,
        updatedAt,
        reviewedAt,
        reviewedBy,
        motivoReprovacao,
        resumoAlteracao,
        versaoGerada,
      ];
}

