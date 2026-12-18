/// Versão atual do aplicativo Flutter Web (incrementada a cada deploy).
const String kAppVersion = '0.0.8';

/// Allowlist de e-mails Google autorizados a acessar o MVP.
///
/// Deve permanecer sincronizada com `isAllowedUser()` em `firestore.rules`.
const List<String> kAllowedEmails = <String>[
  'anacsf54@gmail.com',
  'durvalperipatoneto@gmail.com',
];

/// Verifica se o [email] informado pertence à allowlist do MVP.
bool isAllowedEmail(String? email) {
  if (email == null) return false;
  final normalized = email.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  return kAllowedEmails.any(
    (allowed) => allowed.trim().toLowerCase() == normalized,
  );
}

/// Verifica se o usuário autenticado pode acessar a aba de Revisões.
///
/// No MVP, todos os e-mails em [kAllowedEmails] têm acesso a Atendimento e
/// Revisões. Para restringir a um perfil revisor no futuro, basta substituir
/// esta implementação por uma allowlist dedicada (ex.: `kReviewerEmails`) ou
/// leitura de papel/custom claim no usuário autenticado.
bool canAccessReviews(String? email) => isAllowedEmail(email);
