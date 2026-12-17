import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../constants/app_config.dart';

/// Exceção amigável lançada pelo [AuthService] em falhas de autenticação.
class AuthServiceException implements Exception {
  const AuthServiceException(this.message);

  /// Mensagem em PT-BR segura para exibição direta na interface.
  final String message;

  @override
  String toString() => message;
}

/// Serviço de autenticação Google Sign-In para Flutter Web via `firebase_auth`.
class AuthService {
  AuthService({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  /// Stream de mudanças no estado de autenticação do Firebase Auth.
  Stream<User?> authStateChanges() => _auth.authStateChanges();

  /// Usuário autenticado atualmente, ou `null` se deslogado.
  User? get currentUser => _auth.currentUser;

  /// Verifica se o [user] possui e-mail verificado e pertence à allowlist do MVP.
  ///
  /// Espelha `isAllowedUser()` em `firestore.rules`.
  bool isUserAllowed(User? user) {
    if (user == null) return false;
    return user.emailVerified && isAllowedEmail(user.email);
  }

  /// Verifica se o [user] autorizado pode acessar a aba Revisões.
  bool canUserAccessReviews(User? user) {
    return isUserAllowed(user) && canAccessReviews(user?.email);
  }

  /// Inicia o fluxo de login com conta Google via popup no navegador (Web).
  Future<User?> signInWithGoogle() async {
    final provider = GoogleAuthProvider()
      ..setCustomParameters(<String, String>{
        'prompt': 'select_account',
      });

    try {
      final UserCredential credential;
      if (kIsWeb) {
        credential = await _auth.signInWithPopup(provider);
      } else {
        credential = await _auth.signInWithProvider(provider);
      }
      return credential.user;
    } on FirebaseAuthException catch (error) {
      throw _mapAuthError(error);
    } catch (_) {
      throw const AuthServiceException(
        'Não foi possível concluir o login com o Google. Tente novamente.',
      );
    }
  }

  /// Encerra a sessão atual no Firebase Auth.
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (_) {
      throw const AuthServiceException(
        'Não foi possível sair da conta no momento. Tente novamente.',
      );
    }
  }

  AuthServiceException _mapAuthError(FirebaseAuthException error) {
    switch (error.code) {
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
        return const AuthServiceException(
          'Login cancelado antes da conclusão.',
        );
      case 'popup-blocked':
        return const AuthServiceException(
          'O navegador bloqueou a janela de login do Google. Libere popups para este site e tente novamente.',
        );
      case 'unauthorized-domain':
        return const AuthServiceException(
          'Domínio não autorizado no Firebase Authentication. Verifique os domínios autorizados no Console do Firebase.',
        );
      case 'operation-not-allowed':
        return const AuthServiceException(
          'Login com Google não está ativado no Firebase Authentication.',
        );
      case 'network-request-failed':
        return const AuthServiceException(
          'Sem conexão com a internet para autenticar. Verifique sua rede e tente novamente.',
        );
      default:
        return AuthServiceException(
          'Erro ao autenticar com o Google (${error.code}). Tente novamente.',
        );
    }
  }
}

