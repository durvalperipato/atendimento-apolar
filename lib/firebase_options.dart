// Placeholder compilável antes da execução de `flutterfire configure`.
//
// Ao configurar seu projeto Firebase Spark, execute:
//   flutterfire configure --platforms=web
// para substituir este arquivo pelas credenciais reais do projeto.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions foi configurado apenas para Flutter Web neste MVP. '
          'Execute `flutterfire configure` para gerar as opções da sua plataforma.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCXOW7YYMI_tjl6XQTk2K3uM1k1j78Y1Eg',
    appId: '1:547486762290:web:2f1c2043b495f65ada832b',
    messagingSenderId: '547486762290',
    projectId: 'apolar-atendimento',
    authDomain: 'apolar-atendimento.firebaseapp.com',
    storageBucket: 'apolar-atendimento.firebasestorage.app',
    measurementId: 'G-5S4LZPBWRH',
  );

}