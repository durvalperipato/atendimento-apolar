import 'package:nano_core/nano_core.dart';

import '../controllers/app_controller.dart';
import '../controllers/chat_controller.dart';
import '../core/http/http_nano_client.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/gemini_service.dart';

/// Escopo raiz de injeção de dependências do MVP Copiloto Apolar.
class AppInjections extends NanoInjections {
  const AppInjections() : super(scope: 'copiloto_apolar');

  @override
  void binds(GetIt i) {
    i.registerLazySingleton<NanoHttpClient>(
      () => HttpNanoClient(),
      dispose: (client) {
        if (client is HttpNanoClient) {
          client.close();
        }
      },
    );

    i.registerLazySingleton<GeminiService>(
      () => GeminiService(httpClient: i<NanoHttpClient>()),
    );

    i.registerLazySingleton<FirestoreService>(
      () => FirestoreService(),
    );

    i.registerLazySingleton<AuthService>(
      () => AuthService(),
    );

    i.registerLazySingleton<AppController>(
      () => AppController(
        authService: i<AuthService>(),
        firestoreService: i<FirestoreService>(),
      ),
      dispose: (controller) => controller.dispose(),
    );

    i.registerLazySingleton<ChatController>(
      () => ChatController(
        geminiService: i<GeminiService>(),
        appController: i<AppController>(),
      ),
      dispose: (controller) => controller.dispose(),
    );
  }
}

