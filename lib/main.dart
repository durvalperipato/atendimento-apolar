import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nano_core/nano_core.dart';

import 'app/app_injections.dart';
import 'controllers/app_controller.dart';
import 'controllers/chat_controller.dart';
import 'firebase_options.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/restricted_access_screen.dart';
import 'services/firestore_service.dart';
import 'services/gemini_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  await const AppInjections()();
  final appController = GetIt.I<AppController>();
  await appController.init(null);

  runApp(
    CopilotoApolarApp(
      appController: appController,
      chatController: GetIt.I<ChatController>(),
      geminiService: GetIt.I<GeminiService>(),
      firestoreService: GetIt.I<FirestoreService>(),
    ),
  );
}

/// Aplicação raiz do Copiloto de Atendimento Apolar.
class CopilotoApolarApp extends StatelessWidget {
  const CopilotoApolarApp({
    super.key,
    required this.appController,
    required this.chatController,
    required this.geminiService,
    required this.firestoreService,
  });

  final AppController appController;
  final ChatController chatController;
  final GeminiService geminiService;
  final FirestoreService firestoreService;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appController,
      builder: (context, _) {
        final state = appController.viewState;

        return MaterialApp(
          title: 'Copiloto Apolar',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: state.themeMode,
          home: switch (state.authStatus) {
            AppAuthStatus.initializing => const _SplashLoadingScreen(),
            AppAuthStatus.unauthenticated => LoginScreen(
                appController: appController,
              ),
            AppAuthStatus.unauthorized => RestrictedAccessScreen(
                appController: appController,
              ),
            AppAuthStatus.authorized => HomeShell(
                appController: appController,
                chatController: chatController,
                geminiService: geminiService,
                firestoreService: firestoreService,
              ),
          },
        );
      },
    );
  }
}

class _SplashLoadingScreen extends StatelessWidget {
  const _SplashLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('Iniciando Copiloto Apolar...'),
          ],
        ),
      ),
    );
  }
}
