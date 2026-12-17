import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nano_core/nano_core.dart';

import '../constants/app_config.dart';
import '../models/gemini_secrets.dart';
import '../models/manual_doc.dart';
import '../models/suggestion.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';

/// Estado de autenticação e autorização do usuário na aplicação.
enum AppAuthStatus { initializing, unauthenticated, unauthorized, authorized }

/// Estado global imutável gerenciado pelo [AppController].
class AppViewState extends NanoViewState {
  const AppViewState({
    this.authStatus = AppAuthStatus.initializing,
    this.userEmail,
    this.userDisplayName,
    this.userPhotoUrl,
    this.canAccessReviews = false,
    this.themeMode = ThemeMode.dark,
    this.manual,
    this.secrets = const GeminiSecrets.empty(),
    this.suggestions = const <Suggestion>[],
    this.isManualLoaded = false,
    this.isSecretsLoaded = false,
    this.isSuggestionsLoaded = false,
    this.isSigningIn = false,
    this.authError,
    this.firestoreError,
  });

  final AppAuthStatus authStatus;
  final String? userEmail;
  final String? userDisplayName;
  final String? userPhotoUrl;
  final bool canAccessReviews;
  final ThemeMode themeMode;
  final ManualDoc? manual;
  final GeminiSecrets secrets;
  final List<Suggestion> suggestions;
  final bool isManualLoaded;
  final bool isSecretsLoaded;
  final bool isSuggestionsLoaded;
  final bool isSigningIn;
  final String? authError;
  final String? firestoreError;

  bool get isDarkMode => themeMode == ThemeMode.dark;
  bool get isAuthorized => authStatus == AppAuthStatus.authorized;
  bool get hasManual => manual != null && manual!.isConfigured;
  bool get hasGeminiConfig => secrets.isConfigured;
  bool get isReadyForChat => hasManual && hasGeminiConfig;

  /// Quantidade de sugestões pendentes para o badge da aba Revisões.
  int get pendingSuggestionsCount =>
      suggestions.where((suggestion) => suggestion.isPending).length;

  /// Lista de sugestões pendentes ordenadas conforme o stream (`createdAt` desc).
  List<Suggestion> get pendingSuggestions => List<Suggestion>.unmodifiable(
    suggestions.where((suggestion) => suggestion.isPending),
  );

  /// Lista de sugestões já revisadas (aprovadas ou reprovadas).
  List<Suggestion> get historySuggestions => List<Suggestion>.unmodifiable(
    suggestions.where((suggestion) => !suggestion.isPending),
  );

  /// Rótulo de versão para o badge do cabeçalho (ex.: `v3`).
  String get manualVersionLabel =>
      manual != null && manual!.versao > 0 ? manual!.versionLabel : 'v0';

  AppViewState copyWith({
    AppAuthStatus? authStatus,
    String? userEmail,
    String? userDisplayName,
    String? userPhotoUrl,
    bool? canAccessReviews,
    ThemeMode? themeMode,
    ManualDoc? manual,
    GeminiSecrets? secrets,
    List<Suggestion>? suggestions,
    bool? isManualLoaded,
    bool? isSecretsLoaded,
    bool? isSuggestionsLoaded,
    bool? isSigningIn,
    String? authError,
    String? firestoreError,
    bool clearUser = false,
    bool clearManual = false,
    bool clearAuthError = false,
    bool clearFirestoreError = false,
  }) {
    return AppViewState(
      authStatus: authStatus ?? this.authStatus,
      userEmail: clearUser ? null : (userEmail ?? this.userEmail),
      userDisplayName: clearUser
          ? null
          : (userDisplayName ?? this.userDisplayName),
      userPhotoUrl: clearUser ? null : (userPhotoUrl ?? this.userPhotoUrl),
      canAccessReviews: canAccessReviews ?? this.canAccessReviews,
      themeMode: themeMode ?? this.themeMode,
      manual: clearManual ? null : (manual ?? this.manual),
      secrets: secrets ?? this.secrets,
      suggestions: suggestions ?? this.suggestions,
      isManualLoaded: isManualLoaded ?? this.isManualLoaded,
      isSecretsLoaded: isSecretsLoaded ?? this.isSecretsLoaded,
      isSuggestionsLoaded: isSuggestionsLoaded ?? this.isSuggestionsLoaded,
      isSigningIn: isSigningIn ?? this.isSigningIn,
      authError: clearAuthError ? null : (authError ?? this.authError),
      firestoreError: clearFirestoreError
          ? null
          : (firestoreError ?? this.firestoreError),
    );
  }

  @override
  List<Object?> get props => [
    authStatus,
    userEmail,
    userDisplayName,
    userPhotoUrl,
    canAccessReviews,
    themeMode,
    manual,
    secrets,
    Object.hashAll(suggestions),
    isManualLoaded,
    isSecretsLoaded,
    isSuggestionsLoaded,
    isSigningIn,
    authError,
    firestoreError,
  ];
}

/// Controlador principal da aplicação (`NanoController`).
///
/// Gerencia autenticação Google, validação de allowlist, alternância de tema
/// (Dark padrão / Light) e streams em tempo real do Cloud Firestore para
/// `config/manual_atual`, `config/secrets` e `sugestoes`.
class AppController extends NanoController<AppViewState> {
  AppController({required this.authService, required this.firestoreService})
    : super(initialState: const AppViewState());

  final AuthService authService;
  final FirestoreService firestoreService;

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<ManualDoc?>? _manualSubscription;
  StreamSubscription<GeminiSecrets>? _secretsSubscription;
  StreamSubscription<List<Suggestion>>? _suggestionsSubscription;
  bool _initialized = false;

  @override
  Future<void> init(String? id) async {
    if (_initialized) return;
    _initialized = true;

    _authSubscription = authService.authStateChanges().listen(
      _handleAuthChanged,
      onError: (_) {
        emitLoaded(
          viewState.copyWith(
            authStatus: AppAuthStatus.unauthenticated,
            clearUser: true,
            canAccessReviews: false,
            isSigningIn: false,
            authError: 'Não foi possível verificar o estado de autenticação. Recarregue a página.',
          ),
        );
      },
    );
  }

  /// Realiza login com Google Sign-In Web.
  Future<void> signInWithGoogle() async {
    if (viewState.isSigningIn) return;
    emitLoaded(viewState.copyWith(isSigningIn: true, clearAuthError: true));

    try {
      await authService.signInWithGoogle();
      if (!isDisposed) {
        emitLoaded(viewState.copyWith(isSigningIn: false));
      }
    } on AuthServiceException catch (error) {
      emitLoaded(
        viewState.copyWith(isSigningIn: false, authError: error.message),
      );
    } catch (_) {
      emitLoaded(
        viewState.copyWith(
          isSigningIn: false,
          authError: 'Falha inesperada ao fazer login com o Google.',
        ),
      );
    }
  }

  /// Encerra a sessão do usuário atual e cancela os streams do Firestore.
  Future<void> signOut() async {
    await _cancelFirestoreSubscriptions();
    try {
      await authService.signOut();
    } on AuthServiceException catch (error) {
      emitLoaded(viewState.copyWith(authError: error.message));
    }
  }

  /// Alterna entre Dark Mode (padrão) e Light Mode.
  void toggleTheme() {
    final nextMode = viewState.isDarkMode ? ThemeMode.light : ThemeMode.dark;
    emitLoaded(viewState.copyWith(themeMode: nextMode));
  }

  /// Limpa o erro de autenticação exibido na interface.
  void clearAuthError() {
    if (viewState.authError == null) return;
    emitLoaded(viewState.copyWith(clearAuthError: true));
  }

  /// Limpa o erro de sincronização do Firestore exibido na interface.
  void clearFirestoreError() {
    if (viewState.firestoreError == null) return;
    emitLoaded(viewState.copyWith(clearFirestoreError: true));
  }

  void _handleAuthChanged(User? user) {
    if (isDisposed) return;

    if (user == null) {
      unawaited(_cancelFirestoreSubscriptions());
      emitLoaded(
        viewState.copyWith(
          authStatus: AppAuthStatus.unauthenticated,
          clearUser: true,
          canAccessReviews: false,
          clearManual: true,
          secrets: const GeminiSecrets.empty(),
          suggestions: const <Suggestion>[],
          isManualLoaded: false,
          isSecretsLoaded: false,
          isSuggestionsLoaded: false,
          isSigningIn: false,
          clearFirestoreError: true,
        ),
      );
      return;
    }

    final allowed = authService.isUserAllowed(user);
    if (!allowed) {
      unawaited(_cancelFirestoreSubscriptions());
      emitLoaded(
        viewState.copyWith(
          authStatus: AppAuthStatus.unauthorized,
          userEmail: user.email,
          userDisplayName: user.displayName,
          userPhotoUrl: user.photoURL,
          canAccessReviews: false,
          clearManual: true,
          secrets: const GeminiSecrets.empty(),
          suggestions: const <Suggestion>[],
          isManualLoaded: false,
          isSecretsLoaded: false,
          isSuggestionsLoaded: false,
          isSigningIn: false,
          clearAuthError: true,
          clearFirestoreError: true,
        ),
      );
      return;
    }

    emitLoaded(
      viewState.copyWith(
        authStatus: AppAuthStatus.authorized,
        userEmail: user.email,
        userDisplayName: user.displayName,
        userPhotoUrl: user.photoURL,
        canAccessReviews: canAccessReviews(user.email),
        isSigningIn: false,
        clearAuthError: true,
        clearFirestoreError: true,
      ),
    );

    _startFirestoreSubscriptions();
  }

  void _startFirestoreSubscriptions() {
    unawaited(_cancelFirestoreSubscriptions());

    _manualSubscription = firestoreService.watchManualAtual().listen(
      (manual) {
        emitLoaded(
          viewState.copyWith(
            manual: manual,
            clearManual: manual == null,
            isManualLoaded: true,
            clearFirestoreError: true,
          ),
        );
      },
      onError: (_) {
        emitLoaded(
          viewState.copyWith(
            isManualLoaded: true,
            firestoreError: 'Não foi possível sincronizar o manual oficial no Firestore. Verifique as regras de segurança e sua conexão.',
          ),
        );
      },
    );

    _secretsSubscription = firestoreService.watchGeminiSecrets().listen(
      (secrets) {
        emitLoaded(
          viewState.copyWith(
            secrets: secrets,
            isSecretsLoaded: true,
            clearFirestoreError: true,
          ),
        );
      },
      onError: (_) {
        emitLoaded(
          viewState.copyWith(
            isSecretsLoaded: true,
            firestoreError: 'Não foi possível sincronizar as configurações da Gemini API no Firestore.',
          ),
        );
      },
    );

    _suggestionsSubscription = firestoreService.watchSuggestions().listen(
      (suggestions) {
        emitLoaded(
          viewState.copyWith(
            suggestions: suggestions,
            isSuggestionsLoaded: true,
            clearFirestoreError: true,
          ),
        );
      },
      onError: (_) {
        emitLoaded(
          viewState.copyWith(
            isSuggestionsLoaded: true,
            firestoreError: 'Não foi possível sincronizar a fila de sugestões no Firestore.',
          ),
        );
      },
    );
  }

  Future<void> _cancelFirestoreSubscriptions() async {
    final manualSub = _manualSubscription;
    final secretsSub = _secretsSubscription;
    final suggestionsSub = _suggestionsSubscription;
    _manualSubscription = null;
    _secretsSubscription = null;
    _suggestionsSubscription = null;

    await manualSub?.cancel();
    await secretsSub?.cancel();
    await suggestionsSub?.cancel();
  }

  @override
  void dispose() {
    unawaited(_authSubscription?.cancel());
    unawaited(_cancelFirestoreSubscriptions());
    super.dispose();
  }
}
