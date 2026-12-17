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
    this.errorMessage,
  });

  /// Histórico da conversa atual (mantido apenas em memória).
  final List<ChatMessage> messages;

  /// Indica se há uma consulta em andamento na Gemini API.
  final bool isSending;

  /// Mensagem de erro amigável da última tentativa, se houver.
  final String? errorMessage;

  bool get hasMessages => messages.isNotEmpty;

  ChatViewState copyWith({
    List<ChatMessage>? messages,
    bool? isSending,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ChatViewState(
      messages: messages ?? this.messages,
      isSending: isSending ?? this.isSending,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        Object.hashAll(messages),
        isSending,
        errorMessage,
      ];
}

/// Controlador de atendimento em memória (`NanoController`).
///
/// Gerencia o envio de perguntas ao [GeminiService] com o manual oficial em
/// tempo real vindo do [AppController], o atalho da Regra 8 ("Cliente não
/// entendeu") e o reinício da sessão ("+ Novo atendimento").
class ChatController extends NanoController<ChatViewState> {
  ChatController({
    required this.geminiService,
    required this.appController,
  }) : super(initialState: const ChatViewState());

  final GeminiService geminiService;
  final AppController appController;

  int _messageCounter = 0;
  int _sessionId = 0;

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
          errorMessage:
              'Configure a API Key e o modelo do Gemini na aba Revisões antes de iniciar o atendimento.',
        ),
      );
      return;
    }

    if (!appState.hasManual || appState.manual == null) {
      emitLoaded(
        viewState.copyWith(
          errorMessage:
              'Suba o manual oficial (.md) na aba Revisões antes de iniciar o atendimento.',
        ),
      );
      return;
    }

    final activeSessionId = _sessionId;
    final historyBeforeSend = List<ChatMessage>.unmodifiable(viewState.messages);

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
        clearError: true,
      ),
    );

    final manual = appState.manual!;
    final effectivePrompt = manual.systemPrompt.trim().isNotEmpty
        ? manual.systemPrompt
        : DEFAULT_SYSTEM_PROMPT;

    try {
      final replyText = await geminiService.sendChatMessage(
        apiKey: appState.secrets.apiKey,
        model: appState.secrets.model,
        systemPrompt: effectivePrompt,
        manualMd: manual.conteudoMd,
        history: historyBeforeSend,
        userMessage: trimmed,
      );

      if (isDisposed || activeSessionId != _sessionId) return;

      final modelMessage = ChatMessage(
        id: _nextMessageId('model'),
        role: ChatRole.model,
        text: replyText,
        timestamp: DateTime.now(),
        sourceQuestion: trimmed,
      );

      emitLoaded(
        viewState.copyWith(
          messages: List<ChatMessage>.unmodifiable(<ChatMessage>[
            ...viewState.messages,
            modelMessage,
          ]),
          isSending: false,
          clearError: true,
        ),
      );
    } on GeminiServiceException catch (error) {
      if (isDisposed || activeSessionId != _sessionId) return;
      emitLoaded(
        viewState.copyWith(
          isSending: false,
          errorMessage: error.message,
        ),
      );
    } catch (_) {
      if (isDisposed || activeSessionId != _sessionId) return;
      emitLoaded(
        viewState.copyWith(
          isSending: false,
          errorMessage:
              'Erro inesperado ao consultar o Copiloto. Tente novamente em instantes.',
        ),
      );
    }
  }

  /// Aciona a Regra 8 do prompt pedindo uma nova versão ainda mais simples
  /// apenas do bloco `*2. Falar / Enviar ao cliente:*`.
  Future<void> sendClientDidNotUnderstand({String? specificPart}) {
    final trimmedPart = specificPart?.trim();
    final prompt = (trimmedPart != null && trimmedPart.isNotEmpty)
        ? 'O cliente não entendeu a seguinte parte: $trimmedPart'
        : 'O cliente não entendeu. Explique de forma ainda mais simples e didática.';
    return sendMessage(prompt);
  }

  /// Limpa a conversa atual em memória para iniciar um novo atendimento.
  void resetSession() {
    _sessionId++;
    emitLoaded(const ChatViewState());
  }

  /// Limpa o erro exibido na aba de atendimento.
  void clearError() {
    if (viewState.errorMessage == null) return;
    emitLoaded(viewState.copyWith(clearError: true));
  }

  String _nextMessageId(String prefix) {
    _messageCounter++;
    return '${prefix}_${_sessionId}_$_messageCounter';
  }
}

