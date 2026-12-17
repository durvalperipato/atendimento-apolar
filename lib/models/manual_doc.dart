import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nano_core/nano_core.dart';

/// Documento do manual oficial armazenado em `config/manual_atual`.
class ManualDoc extends NanoEquatable {
  const ManualDoc({
    required this.conteudoMd,
    required this.systemPrompt,
    required this.versao,
    required this.updatedBy,
    this.updatedAt,
  });

  /// Conteúdo integral do manual em Markdown.
  final String conteudoMd;

  /// Prompt de sistema combinado ao manual na instrução do modelo.
  final String systemPrompt;

  /// Versão incremental do manual (inicia em 1 no primeiro upload).
  final int versao;

  /// Data/hora da última publicação do manual.
  final DateTime? updatedAt;

  /// E-mail do usuário que publicou a versão atual.
  final String updatedBy;

  /// Indica se já existe conteúdo de manual publicado.
  bool get isConfigured => conteudoMd.trim().isNotEmpty;

  /// Rótulo curto da versão para exibição no cabeçalho (ex.: `v3`).
  String get versionLabel => 'v$versao';

  /// Cria uma instância a partir de um [DocumentSnapshot] do Firestore.
  factory ManualDoc.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    return ManualDoc.fromJson(doc.data() ?? const <String, dynamic>{});
  }

  /// Cria uma instância a partir de um mapa JSON/Firestore.
  factory ManualDoc.fromJson(Map<String, dynamic> json) {
    return ManualDoc(
      conteudoMd: (json['conteudo_md'] as String?) ?? '',
      systemPrompt: (json['system_prompt'] as String?) ?? '',
      versao: (json['versao'] as num?)?.toInt() ?? 0,
      updatedAt: _parseDateTime(json['updatedAt']),
      updatedBy: (json['updatedBy'] as String?) ?? '',
    );
  }

  /// Serializa o modelo para persistência no Firestore.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'conteudo_md': conteudoMd,
      'system_prompt': systemPrompt,
      'versao': versao,
      'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
      'updatedBy': updatedBy,
    };
  }

  /// Retorna uma cópia com os campos informados atualizados.
  ManualDoc copyWith({
    String? conteudoMd,
    String? systemPrompt,
    int? versao,
    DateTime? updatedAt,
    String? updatedBy,
  }) {
    return ManualDoc(
      conteudoMd: conteudoMd ?? this.conteudoMd,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      versao: versao ?? this.versao,
      updatedAt: updatedAt ?? this.updatedAt,
      updatedBy: updatedBy ?? this.updatedBy,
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
    conteudoMd,
    systemPrompt,
    versao,
    updatedAt,
    updatedBy,
  ];
}
