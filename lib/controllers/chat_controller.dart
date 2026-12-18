import 'dart:async';

import 'package:nano_core/nano_core.dart';

import '../constants/default_prompt.dart';
import '../models/chat_message.dart';
import '../services/gemini_service.dart';
import 'app_controller.dart';

/// Estado imutável da sessão de atendimento em memória.
class ChatViewState extends NanoViewState {
  const ChatViewState({
    this.messages = const <ChatMessage>[],
    this.isSending = false,
    this.loadingStatusMessage,
    this.errorMessage,
    this.lastFailedMessage,
  });

  /// Histórico da conversa atual (mantido apenas em memória).
  final List<ChatMessage> messages;

  /// Indica se há uma consulta em andamento na Gemini API.
  final bool isSending;

  /// Mensagem contextual exibida durante o carregamento (ex.: 2ª tentativa).
  final String? loadingStatusMessage;

  /// Mensagem de erro amigável da última tentativa, se houver.
  final String? errorMessage;

  /// Última pergunta que falhou no envio, usada pelo botão "Tentar novamente".
  final String? lastFailedMessage;

  bool get hasMessages => messages.isNotEmpty;

  ChatViewState copyWith({
    List<ChatMessage>? messages,
    bool? isSending,
    String? loadingStatusMessage,
    String? errorMessage,
    String? lastFailedMessage,
    bool clearLoadingStatus = false,
    bool clearError = false,
    bool clearLastFailed = false,
  }) {
    return ChatViewState(
      messages: messages ?? this.messages,
      isSending: isSending ?? this.isSending,
      loadingStatusMessage: clearLoadingStatus
          ? null
          : (loadingStatusMessage ?? this.loadingStatusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lastFailedMessage: clearLastFailed
          ? null
          : (lastFailedMessage ?? this.lastFailedMessage),
    );
  }

  @override
  List<Object?> get props => [
    Object.hashAll(messages),
    isSending,
    loadingStatusMessage,
    errorMessage,
    lastFailedMessage,
  ];
}

/// Controlador de atendimento em memória (`NanoController`).
///
/// Gerencia o envio de perguntas ao [GeminiService] com o manual oficial em
/// tempo real vindo do [AppController], o atalho da Regra 8 ("Cliente não
/// entendeu") e o reinício da sessão ("+ Novo atendimento").
class ChatController extends NanoController<ChatViewState> {
  ChatController({required this.geminiService, required this.appController})
    : super(initialState: const ChatViewState());

  final GeminiService geminiService;
  final AppController appController;

  int _messageCounter = 0;
  int _sessionId = 0;
  int _activeRequestId = 0;
  List<ChatMessage>? _historyBeforeActiveRequest;
  String? _inFlightMessageText;

  @override
  Future<void> init(String? id) async {}

  /// Envia uma pergunta do atendente para o Copiloto usando o histórico atual.
  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || viewState.isSending) return;

    final appState = appController.viewState;
    if (!appState.hasGeminiConfig) {
      emitLoaded(
        viewState.copyWith(
          errorMessage: 'Configure a API Key e o modelo do Gemini na aba Revisões antes de iniciar o atendimento.',
        ),
      );
      return;
    }

    if (!appState.hasManual || appState.manual == null) {
      emitLoaded(
        viewState.copyWith(
          errorMessage: 'Suba o manual oficial (.md) na aba Revisões antes de iniciar o atendimento.',
        ),
      );
      return;
    }

    final activeSessionId = _sessionId;
    final requestId = ++_activeRequestId;
    final historyBeforeSend = List<ChatMessage>.unmodifiable(
      viewState.messages,
    );
    _historyBeforeActiveRequest = historyBeforeSend;
    _inFlightMessageText = trimmed;

    final userMessage = ChatMessage(
      id: _nextMessageId('user'),
      role: ChatRole.user,
      text: trimmed,
      timestamp: DateTime.now(),
    );

    emitLoaded(
      viewState.copyWith(
        messages: List<ChatMessage>.unmodifiable(<ChatMessage>[
          ...historyBeforeSend,
          userMessage,
        ]),
        isSending: true,
        clearLoadingStatus: true,
        clearError: true,
        clearLastFailed: true,
      ),
    );

    final manual = appState.manual!;
    final effectivePrompt = manual.systemPrompt.trim().isNotEmpty
        ? manual.systemPrompt
        : DEFAULT_SYSTEM_PROMPT;

    try {
      final result = await geminiService.sendChatMessage(
        apiKey: appState.secrets.apiKey,
        model: appState.secrets.model,
        systemPrompt: effectivePrompt,
        manualMd: manual.conteudoMd,
        history: historyBeforeSend,
        userMessage: trimmed,
        thinkingLevel: appState.secrets.thinkingLevel,
        fallbackModel: appState.secrets.fallbackModel,
        isCancelled: () =>
            isDisposed ||
            activeSessionId != _sessionId ||
            requestId != _activeRequestId,
        onRetry: (attempt, statusCode) {
          if (isDisposed ||
              activeSessionId != _sessionId ||
              requestId != _activeRequestId) {
            return;
          }
          final codeText = statusCode != null ? ' (HTTP $statusCode)' : '';
          emitLoaded(
            viewState.copyWith(
              loadingStatusMessage:
                  'Instabilidade na Gemini API$codeText — tentando novamente ($attemptª tentativa)...',
            ),
          );
        },
        onFallback: (fallbackModelId) {
          if (isDisposed ||
              activeSessionId != _sessionId ||
              requestId != _activeRequestId) {
            return;
          }
          emitLoaded(
            viewState.copyWith(
              loadingStatusMessage:
                  'Modelo principal instável — tentando modelo reserva ($fallbackModelId)...',
            ),
          );
        },
      );

      if (isDisposed ||
          activeSessionId != _sessionId ||
          requestId != _activeRequestId) {
        return;
      }

      _historyBeforeActiveRequest = null;
      _inFlightMessageText = null;

      final modelMessage = ChatMessage(
        id: _nextMessageId('model'),
        role: ChatRole.model,
        text: result.text,
        timestamp: DateTime.now(),
        sourceQuestion: trimmed,
        fallbackModelUsed: result.fallbackModelUsed,
      );

      emitLoaded(
        viewState.copyWith(
          messages: List<ChatMessage>.unmodifiable(<ChatMessage>[
            ...viewState.messages,
            modelMessage,
          ]),
          isSending: false,
          clearLoadingStatus: true,
          clearError: true,
          clearLastFailed: true,
        ),
      );

      _recordUsage(questions: 1);
    } on GeminiServiceException catch (error) {
      if (isDisposed ||
          activeSessionId != _sessionId ||
          requestId != _activeRequestId) {
        return;
      }
      _historyBeforeActiveRequest = null;
      _inFlightMessageText = null;
      emitLoaded(
        viewState.copyWith(
          messages: historyBeforeSend,
          isSending: false,
          clearLoadingStatus: true,
          errorMessage: error.message,
          lastFailedMessage: trimmed,
        ),
      );
    } catch (_) {
      if (isDisposed ||
          activeSessionId != _sessionId ||
          requestId != _activeRequestId) {
        return;
      }
      _historyBeforeActiveRequest = null;
      _inFlightMessageText = null;
      emitLoaded(
        viewState.copyWith(
          messages: historyBeforeSend,
          isSending: false,
          clearLoadingStatus: true,
          errorMessage: 'Erro inesperado ao consultar o Copiloto. Tente novamente em instantes.',
          lastFailedMessage: trimmed,
        ),
      );
    }
  }

  /// Cancela a consulta em andamento, restaura o histórico anterior e retorna
  /// o texto enviado para devolvê-lo ao campo de digitação.
  String? cancelCurrentRequest() {
    if (!viewState.isSending) return null;
    _activeRequestId++;
    final restoredHistory = _historyBeforeActiveRequest ?? viewState.messages;
    final cancelledText = _inFlightMessageText;
    _historyBeforeActiveRequest = null;
    _inFlightMessageText = null;

    emitLoaded(
      viewState.copyWith(
        messages: restoredHistory,
        isSending: false,
        clearLoadingStatus: true,
        clearError: true,
        clearLastFailed: true,
      ),
    );
    return cancelledText;
  }

  /// Reenvia a última pergunta que falhou sem precisar copiar/colar novamente.
  Future<void> retryLastMessage() {
    final failed = viewState.lastFailedMessage;
    if (failed == null || failed.trim().isEmpty) return Future<void>.value();
    return sendMessage(failed);
  }

  /// Aciona a Regra 8 do prompt pedindo uma nova versão ainda mais simples
  /// apenas do bloco `*2. Falar / Enviar ao cliente:*`.
  Future<void> sendClientDidNotUnderstand({String? specificPart}) {
    _recordUsage(notUnderstood: 1);
    final trimmedPart = specificPart?.trim();
    final prompt = (trimmedPart != null && trimmedPart.isNotEmpty)
        ? 'O cliente não entendeu a seguinte parte: $trimmedPart'
        : 'O cliente não entendeu. Explique de forma ainda mais simples e didática.';
    return sendMessage(prompt);
  }

  /// Limpa a conversa atual em memória para iniciar um novo atendimento.
  void resetSession() {
    if (viewState.hasMessages) {
      _recordUsage(newSessions: 1);
    }
    _sessionId++;
    _activeRequestId++;
    _historyBeforeActiveRequest = null;
    _inFlightMessageText = null;
    emitLoaded(const ChatViewState());
  }

  void _recordUsage({
    int questions = 0,
    int notUnderstood = 0,
    int newSessions = 0,
  }) {
    final email = appController.viewState.userEmail;
    if (email == null || email.trim().isEmpty) return;
    unawaited(
      appController.firestoreService
          .recordUsageEvent(
            userEmail: email,
            questions: questions,
            notUnderstood: notUnderstood,
            newSessions: newSessions,
          )
          .catchError((_) {}),
    );
  }

  /// Limpa o erro exibido na aba de atendimento.
  void clearError() {
    if (viewState.errorMessage == null && viewState.lastFailedMessage == null) {
      return;
    }
    emitLoaded(viewState.copyWith(clearError: true, clearLastFailed: true));
  }

  String _nextMessageId(String prefix) {
    _messageCounter++;
    return '${prefix}_${_sessionId}_$_messageCounter';
  }
}
