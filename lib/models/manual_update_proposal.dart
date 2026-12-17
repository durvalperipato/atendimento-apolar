import 'package:nano_core/nano_core.dart';

/// Proposta estruturada de atualização do manual retornada pelo Gemini
/// (`responseMimeType: "application/json"` + `responseSchema`).
class ManualUpdateProposal extends NanoEquatable {
  const ManualUpdateProposal({
    required this.secaoAfetada,
    required this.resumoAlteracao,
    required this.trechoAnterior,
    required this.trechoNovo,
    required this.novoMd,
    required this.baseVersion,
  });

  /// Título ou identificação da seção do manual alterada.
  final String secaoAfetada;

  /// Resumo objetivo da mudança (persistido em `sugestoes.resumo_alteracao`).
  final String resumoAlteracao;

  /// Trecho anterior relevante do manual para pré-visualização Antes vs. Depois.
  final String trechoAnterior;

  /// Novo trecho proposto para pré-visualização Antes vs. Depois.
  final String trechoNovo;

  /// Conteúdo Markdown completo do manual atualizado pronto para publicação.
  final String novoMd;

  /// Versão do manual utilizada como base para gerar esta proposta.
  ///
  /// Enviada para `approveSuggestionAndPublish` para impedir sobrescrita se o
  /// manual tiver sido alterado por outro usuário nesse intervalo.
  final int baseVersion;

  /// Indica se a proposta contém conteúdo mínimo válido para publicação.
  bool get isValid =>
      novoMd.trim().isNotEmpty && resumoAlteracao.trim().isNotEmpty;

  /// Cria uma instância a partir do JSON estruturado retornado pela Gemini API.
  factory ManualUpdateProposal.fromJson(
    Map<String, dynamic> json, {
    required int baseVersion,
  }) {
    return ManualUpdateProposal(
      secaoAfetada: ((json['secao_afetada'] as String?) ?? '').trim(),
      resumoAlteracao: ((json['resumo_alteracao'] as String?) ?? '').trim(),
      trechoAnterior: (json['trecho_anterior'] as String?) ?? '',
      trechoNovo: (json['trecho_novo'] as String?) ?? '',
      novoMd: (json['novo_md'] as String?) ?? '',
      baseVersion: baseVersion,
    );
  }

  /// Serializa a proposta para JSON.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'secao_afetada': secaoAfetada,
      'resumo_alteracao': resumoAlteracao,
      'trecho_anterior': trechoAnterior,
      'trecho_novo': trechoNovo,
      'novo_md': novoMd,
      'base_version': baseVersion,
    };
  }

  /// Retorna uma cópia com os campos informados atualizados.
  ManualUpdateProposal copyWith({
    String? secaoAfetada,
    String? resumoAlteracao,
    String? trechoAnterior,
    String? trechoNovo,
    String? novoMd,
    int? baseVersion,
  }) {
    return ManualUpdateProposal(
      secaoAfetada: secaoAfetada ?? this.secaoAfetada,
      resumoAlteracao: resumoAlteracao ?? this.resumoAlteracao,
      trechoAnterior: trechoAnterior ?? this.trechoAnterior,
      trechoNovo: trechoNovo ?? this.trechoNovo,
      novoMd: novoMd ?? this.novoMd,
      baseVersion: baseVersion ?? this.baseVersion,
    );
  }

  @override
  List<Object?> get props => [
        secaoAfetada,
        resumoAlteracao,
        trechoAnterior,
        trechoNovo,
        novoMd,
        baseVersion,
      ];
}

