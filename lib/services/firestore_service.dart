import 'package:cloud_firestore/cloud_firestore.dart';

import '../constants/default_prompt.dart';
import '../models/gemini_secrets.dart';
import '../models/manual_doc.dart';
import '../models/suggestion.dart';
import '../models/usage_metrics.dart';

/// Exceção de domínio lançada pelo [FirestoreService] em validações ou conflitos
/// transacionais no Cloud Firestore.
class FirestoreServiceException implements Exception {
  const FirestoreServiceException(
    this.message, {
    this.isVersionConflict = false,
  });

  /// Mensagem amigável em PT-BR segura para exibição direta na interface.
  final String message;

  /// Indica conflito de versão do manual durante `approveSuggestionAndPublish`.
  final bool isVersionConflict;

  @override
  String toString() => message;
}

/// Serviço direto de acesso em tempo real e transações no Cloud Firestore.
///
/// Coleções e documentos gerenciados:
/// - `config/manual_atual`
/// - `config/secrets`
/// - `config/manual_backups/versoes/{versao}`
/// - `sugestoes/{sugestaoId}`
class FirestoreService {
  FirestoreService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> get _manualAtualRef =>
      _firestore.collection('config').doc('manual_atual');

  DocumentReference<Map<String, dynamic>> get _secretsRef =>
      _firestore.collection('config').doc('secrets');

  DocumentReference<Map<String, dynamic>> _manualBackupRef(int version) =>
      _firestore
          .collection('config')
          .doc('manual_backups')
          .collection('versoes')
          .doc('$version');

  CollectionReference<Map<String, dynamic>> get _sugestoesRef =>
      _firestore.collection('sugestoes');

  CollectionReference<Map<String, dynamic>> get _usoRef =>
      _firestore.collection('uso');

  /// Stream em tempo real do documento `config/manual_atual`.
  Stream<ManualDoc?> watchManualAtual() {
    return _manualAtualRef.snapshots().map(
      (doc) => doc.exists ? ManualDoc.fromFirestore(doc) : null,
    );
  }

  /// Stream em tempo real do documento `config/secrets`.
  Stream<GeminiSecrets> watchGeminiSecrets() {
    return _secretsRef.snapshots().map(
      (doc) => doc.exists
          ? GeminiSecrets.fromFirestore(doc)
          : const GeminiSecrets.empty(),
    );
  }

  /// Stream em tempo real das sugestões ordenadas por `createdAt` decrescente.
  Stream<List<Suggestion>> watchSuggestions() {
    return _sugestoesRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => List<Suggestion>.unmodifiable(
            snapshot.docs.map(Suggestion.fromFirestore),
          ),
        );
  }

  /// Stream em tempo real dos contadores de uso por usuário (`uso/{email}`).
  Stream<List<UsageMetrics>> watchUsageMetrics() {
    return _usoRef
        .orderBy('lastActiveAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => List<UsageMetrics>.unmodifiable(
            snapshot.docs.map(UsageMetrics.fromFirestore),
          ),
        );
  }

  /// Incrementa contadores enxutos de uso em `uso/{userEmail}` (sem salvar
  /// conteúdo de conversas).
  Future<void> recordUsageEvent({
    required String userEmail,
    int questions = 0,
    int copies = 0,
    int notUnderstood = 0,
    int newSessions = 0,
  }) async {
    final normalizedEmail = userEmail.trim();
    if (normalizedEmail.isEmpty) return;

    final payload = <String, dynamic>{
      'lastActiveAt': FieldValue.serverTimestamp(),
      if (questions > 0) 'totalQuestions': FieldValue.increment(questions),
      if (copies > 0) 'totalCopies': FieldValue.increment(copies),
      if (notUnderstood > 0)
        'totalNotUnderstood': FieldValue.increment(notUnderstood),
      if (newSessions > 0)
        'totalNewSessions': FieldValue.increment(newSessions),
    };

    await _usoRef.doc(normalizedEmail).set(payload, SetOptions(merge: true));
  }

  /// Importa ou substitui diretamente o manual oficial em transação.
  ///
  /// - No primeiro upload, grava `versao = 1` com [DEFAULT_SYSTEM_PROMPT].
  /// - Nos uploads seguintes, salva backup silencioso em
  ///   `config/manual_backups/versoes/{versao}` e incrementa `versao`.
  Future<int> uploadManualDirect({
    required String conteudoMd,
    required String userEmail,
  }) async {
    if (conteudoMd.trim().isEmpty) {
      throw const FirestoreServiceException(
        'O arquivo do manual está vazio. Selecione um arquivo .md válido.',
      );
    }
    final normalizedEmail = _requireEmail(userEmail);

    return _firestore.runTransaction<int>((transaction) async {
      final manualSnap = await transaction.get(_manualAtualRef);

      if (!manualSnap.exists) {
        transaction.set(_manualAtualRef, <String, dynamic>{
          'conteudo_md': conteudoMd,
          'system_prompt': DEFAULT_SYSTEM_PROMPT,
          'versao': 1,
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': normalizedEmail,
        });
        return 1;
      }

      final currentManual = ManualDoc.fromFirestore(manualSnap);
      if (currentManual.versao <= 0) {
        transaction.set(_manualAtualRef, <String, dynamic>{
          'conteudo_md': conteudoMd,
          'system_prompt': currentManual.systemPrompt.trim().isNotEmpty
              ? currentManual.systemPrompt
              : DEFAULT_SYSTEM_PROMPT,
          'versao': 1,
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': normalizedEmail,
        });
        return 1;
      }

      final nextVersion = currentManual.versao + 1;
      final preservedPrompt = currentManual.systemPrompt.trim().isNotEmpty
          ? currentManual.systemPrompt
          : DEFAULT_SYSTEM_PROMPT;

      transaction.set(_manualBackupRef(currentManual.versao), <String, dynamic>{
        'conteudo_md': currentManual.conteudoMd,
        'versao': currentManual.versao,
        'savedAt': FieldValue.serverTimestamp(),
        'savedBy': normalizedEmail,
      });

      transaction.set(_manualAtualRef, <String, dynamic>{
        'conteudo_md': conteudoMd,
        'system_prompt': preservedPrompt,
        'versao': nextVersion,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': normalizedEmail,
      });

      return nextVersion;
    });
  }

  /// Salva `gemini_api_key`, `gemini_model`, `gemini_fallback_model` e
  /// `gemini_thinking_level` em `config/secrets`.
  Future<void> saveGeminiConfig({
    required String apiKey,
    required String model,
    String fallbackModel = '',
    String thinkingLevel = GeminiSecrets.defaultThinkingLevel,
  }) async {
    final normalizedKey = apiKey.trim();
    final trimmedModel = model.trim();
    final normalizedModel = trimmedModel.startsWith('models/')
        ? trimmedModel.substring('models/'.length)
        : trimmedModel;
    final trimmedFallback = fallbackModel.trim();
    final normalizedFallback = trimmedFallback.startsWith('models/')
        ? trimmedFallback.substring('models/'.length)
        : trimmedFallback;
    final normalizedLevel = thinkingLevel.trim().isEmpty
        ? GeminiSecrets.defaultThinkingLevel
        : thinkingLevel.trim().toUpperCase();

    if (normalizedKey.isEmpty) {
      throw const FirestoreServiceException(
        'Informe a API Key do Gemini antes de salvar.',
      );
    }
    if (normalizedModel.isEmpty) {
      throw const FirestoreServiceException(
        'Selecione ou informe o ID do modelo Gemini antes de salvar.',
      );
    }

    await _secretsRef.set(<String, dynamic>{
      'gemini_api_key': normalizedKey,
      'gemini_model': normalizedModel,
      'gemini_fallback_model':
          normalizedFallback == normalizedModel ? '' : normalizedFallback,
      'gemini_thinking_level': normalizedLevel,
    }, SetOptions(merge: true));
  }

  /// Atualiza o `system_prompt` (Instruções do Copiloto) em `config/manual_atual`
  /// em tempo real, preservando `conteudo_md` e `versao`.
  Future<void> saveSystemPrompt({
    required String systemPrompt,
    required String userEmail,
  }) async {
    final trimmedPrompt = systemPrompt.trim();
    if (trimmedPrompt.isEmpty) {
      throw const FirestoreServiceException(
        'As instruções do Copiloto não podem ficar vazias.',
      );
    }
    final normalizedEmail = _requireEmail(userEmail);

    await _manualAtualRef.set(<String, dynamic>{
      'system_prompt': trimmedPrompt,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': normalizedEmail,
    }, SetOptions(merge: true));
  }

  /// Cria uma nova sugestão pendente na coleção `sugestoes`.
  Future<String> createSuggestion({
    required SuggestionCategory categoria,
    required String perguntaAtendente,
    required String respostaIa,
    required String descricaoMelhoria,
    required String userEmail,
  }) async {
    final trimmedDescription = descricaoMelhoria.trim();
    if (trimmedDescription.isEmpty) {
      throw const FirestoreServiceException(
        'Descreva a melhoria desejada antes de enviar a sugestão.',
      );
    }
    final normalizedEmail = _requireEmail(userEmail);

    final docRef = await _sugestoesRef.add(<String, dynamic>{
      'status': SuggestionStatus.pendente.value,
      'categoria': categoria.value,
      'pergunta_atendente': perguntaAtendente.trim(),
      'resposta_ia': respostaIa.trim(),
      'descricao_melhoria': trimmedDescription,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': normalizedEmail,
      'updatedAt': FieldValue.serverTimestamp(),
      'reviewedAt': null,
      'reviewedBy': null,
      'motivo_reprovacao': null,
      'resumo_alteracao': null,
      'versao_gerada': null,
    });

    return docRef.id;
  }

  /// Edita uma sugestão existente exigindo `status == pendente` e autoria.
  Future<void> updatePendingSuggestion({
    required String suggestionId,
    required SuggestionCategory categoria,
    required String descricaoMelhoria,
    required String userEmail,
  }) async {
    final trimmedDescription = descricaoMelhoria.trim();
    if (trimmedDescription.isEmpty) {
      throw const FirestoreServiceException(
        'A descrição da melhoria não pode ficar vazia.',
      );
    }
    final normalizedEmail = _requireEmail(userEmail);

    await _firestore.runTransaction<void>((transaction) async {
      final docRef = _sugestoesRef.doc(suggestionId);
      final snap = await transaction.get(docRef);
      if (!snap.exists) {
        throw const FirestoreServiceException('Sugestão não encontrada.');
      }

      final current = Suggestion.fromFirestore(snap);
      if (!current.isPending) {
        throw const FirestoreServiceException(
          'Apenas sugestões pendentes podem ser editadas.',
        );
      }
      if (!current.isOwnedBy(normalizedEmail)) {
        throw const FirestoreServiceException(
          'Apenas o autor pode editar esta sugestão.',
        );
      }

      transaction.update(docRef, <String, dynamic>{
        'categoria': categoria.value,
        'descricao_melhoria': trimmedDescription,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Exclui uma sugestão existente exigindo `status == pendente` e autoria.
  Future<void> deletePendingSuggestion({
    required String suggestionId,
    required String userEmail,
  }) async {
    final normalizedEmail = _requireEmail(userEmail);

    await _firestore.runTransaction<void>((transaction) async {
      final docRef = _sugestoesRef.doc(suggestionId);
      final snap = await transaction.get(docRef);
      if (!snap.exists) {
        throw const FirestoreServiceException('Sugestão não encontrada.');
      }

      final current = Suggestion.fromFirestore(snap);
      if (!current.isPending) {
        throw const FirestoreServiceException(
          'Apenas sugestões pendentes podem ser excluídas.',
        );
      }
      if (!current.isOwnedBy(normalizedEmail)) {
        throw const FirestoreServiceException(
          'Apenas o autor pode excluir esta sugestão.',
        );
      }

      transaction.delete(docRef);
    });
  }

  /// Aprova uma sugestão pendente e publica [novoMd] em transação atômica.
  ///
  /// Aborta sem publicar se a versão atual do manual diferir de
  /// [expectedManualVersion] (evitando sobrescrever alterações concorrentes).
  Future<int> approveSuggestionAndPublish({
    required String suggestionId,
    required int expectedManualVersion,
    required String novoMd,
    required String resumoAlteracao,
    required String reviewerEmail,
  }) async {
    if (novoMd.trim().isEmpty) {
      throw const FirestoreServiceException(
        'O novo conteúdo do manual não pode estar vazio.',
      );
    }
    final trimmedSummary = resumoAlteracao.trim();
    if (trimmedSummary.isEmpty) {
      throw const FirestoreServiceException(
        'O resumo da alteração não pode estar vazio.',
      );
    }
    final normalizedReviewer = _requireEmail(reviewerEmail);

    return _firestore.runTransaction<int>((transaction) async {
      final suggestionRef = _sugestoesRef.doc(suggestionId);
      final manualSnap = await transaction.get(_manualAtualRef);
      final suggestionSnap = await transaction.get(suggestionRef);

      if (!manualSnap.exists) {
        throw const FirestoreServiceException(
          'Nenhum manual oficial encontrado para publicação.',
        );
      }
      if (!suggestionSnap.exists) {
        throw const FirestoreServiceException('Sugestão não encontrada.');
      }

      final currentManual = ManualDoc.fromFirestore(manualSnap);
      final currentSuggestion = Suggestion.fromFirestore(suggestionSnap);

      if (!currentSuggestion.isPending) {
        throw const FirestoreServiceException(
          'Esta sugestão já foi revisada anteriormente.',
        );
      }

      if (currentManual.versao != expectedManualVersion) {
        throw FirestoreServiceException(
          'O manual foi atualizado para a versão v${currentManual.versao} desde que esta proposta foi gerada (base v$expectedManualVersion). Gere a proposta novamente antes de publicar.',
          isVersionConflict: true,
        );
      }

      final nextVersion = currentManual.versao + 1;
      final preservedPrompt = currentManual.systemPrompt.trim().isNotEmpty
          ? currentManual.systemPrompt
          : DEFAULT_SYSTEM_PROMPT;

      transaction.set(_manualBackupRef(currentManual.versao), <String, dynamic>{
        'conteudo_md': currentManual.conteudoMd,
        'versao': currentManual.versao,
        'savedAt': FieldValue.serverTimestamp(),
        'savedBy': normalizedReviewer,
      });

      transaction.set(_manualAtualRef, <String, dynamic>{
        'conteudo_md': novoMd,
        'system_prompt': preservedPrompt,
        'versao': nextVersion,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': normalizedReviewer,
      });

      transaction.update(suggestionRef, <String, dynamic>{
        'status': SuggestionStatus.aprovada.value,
        'reviewedAt': FieldValue.serverTimestamp(),
        'reviewedBy': normalizedReviewer,
        'resumo_alteracao': trimmedSummary,
        'versao_gerada': nextVersion,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return nextVersion;
    });
  }

  /// Reprova uma sugestão pendente exigindo [motivo] não vazio.
  Future<void> rejectSuggestion({
    required String suggestionId,
    required String motivo,
    required String reviewerEmail,
  }) async {
    final trimmedReason = motivo.trim();
    if (trimmedReason.isEmpty) {
      throw const FirestoreServiceException(
        'Informe o motivo da reprovação antes de confirmar.',
      );
    }
    final normalizedReviewer = _requireEmail(reviewerEmail);

    await _firestore.runTransaction<void>((transaction) async {
      final suggestionRef = _sugestoesRef.doc(suggestionId);
      final snap = await transaction.get(suggestionRef);
      if (!snap.exists) {
        throw const FirestoreServiceException('Sugestão não encontrada.');
      }

      final current = Suggestion.fromFirestore(snap);
      if (!current.isPending) {
        throw const FirestoreServiceException(
          'Esta sugestão já foi revisada anteriormente.',
        );
      }

      transaction.update(suggestionRef, <String, dynamic>{
        'status': SuggestionStatus.reprovada.value,
        'motivo_reprovacao': trimmedReason,
        'reviewedAt': FieldValue.serverTimestamp(),
        'reviewedBy': normalizedReviewer,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  String _requireEmail(String email) {
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      throw const FirestoreServiceException(
        'Usuário autenticado sem e-mail válido.',
      );
    }
    return trimmed;
  }
}
