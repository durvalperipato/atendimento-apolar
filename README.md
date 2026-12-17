# Copiloto de Atendimento Apolar (MVP)

Aplicação **100% Flutter Web + Firebase Spark (gratuito)** + **Gemini API REST `v1beta`** isolada em Dart, usando `nano_core` em modo enxuto (sem Cloud Functions, sem TypeScript e sem RAG).

## Arquitetura resumida

- **Autenticação:** Firebase Authentication (Google Sign-In Web) + allowlist de 2 e-mails verificados (`firestore.rules` + `lib/constants/app_config.dart`).
- **Dados em tempo real (Cloud Firestore):**
  - `config/manual_atual`: `{ conteudo_md, system_prompt, versao, updatedAt, updatedBy }`
  - `config/secrets`: `{ gemini_api_key, gemini_model }`
  - `config/manual_backups/versoes/{versao}`: `{ conteudo_md, versao, savedAt, savedBy }`
  - `sugestoes/{sugestaoId}`: fila de melhorias pendentes e histórico imutável.
- **IA (Gemini REST `v1beta`):**
  - Manual oficial `.md` injetado integralmente em `system_instruction`.
  - API Key enviada **somente** no header `x-goog-api-key` (nunca na URL e nunca logada).
  - Modelo selecionado dinamicamente via `GET /v1beta/models` no modal de configuração.

---

## Passo a passo de setup e deploy (Firebase Spark)

### 1. Criar projeto no Firebase (plano Spark — gratuito)

1. Acesse o [Console do Firebase](https://console.firebase.google.com/) e crie um novo projeto (mantenha no plano **Spark**, sem cartão de crédito).
2. No menu lateral, ative **Authentication → Sign-in method → Google** e salve.
3. Ative **Firestore Database → Criar banco de dados** (modo produção, região `southamerica-east1` recomendada).
4. Ative **Hosting** no menu lateral.

### 2. Gerar `lib/firebase_options.dart` com `flutterfire configure`

Instale o CLI do Firebase e o FlutterFire CLI (caso ainda não tenha) e vincule o projeto:

```bash
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --platforms=web
```

Isso substituirá o placeholder em `lib/firebase_options.dart` pelas credenciais reais do seu projeto Firebase.

### 3. Configurar a allowlist dos 2 e-mails autorizados

Substitua `'EMAIL_1@gmail.com'` e `'EMAIL_2@gmail.com'` pelos **2 e-mails Google reais** nos dois arquivos abaixo (mantendo ambos idênticos):

1. `firestore.rules` (função `isAllowedUser()`)
2. `lib/constants/app_config.dart` (constante `kAllowedEmails`)

> **Importante:** `firestore.rules` exige `email_verified == true`. Contas Gmail/Google Workspace já possuem e-mail verificado automaticamente.

### 4. Build Web e deploy no Firebase Hosting + Firestore Rules

```bash
flutter pub get
dart analyze
flutter build web
firebase deploy
```

O `firebase.json` já publica `build/web` com SPA rewrite (`** -> /index.html`), além de subir `firestore.rules` e `firestore.indexes.json`.

Após o deploy, copie o domínio gerado (ex.: `https://SEU-PROJETO.web.app` e `https://SEU-PROJETO.firebaseapp.com`) e confirme em **Firebase Console → Authentication → Settings → Authorized domains** que o domínio está autorizado.

### 5. Restringir a API Key do Gemini (obrigatório em produção)

Como o MVP faz a chamada REST à Gemini API diretamente do navegador (sem Cloud Functions), restrinja sua chave no [Google Cloud Console → APIs & Services → Credentials](https://console.cloud.google.com/apis/credentials):

1. **Application restrictions → Websites (HTTP referrers):**
   - Adicione apenas os domínios do seu site (ex.: `https://SEU-PROJETO.web.app/*` e `https://SEU-PROJETO.firebaseapp.com/*`; adicione `http://localhost:*/*` apenas durante desenvolvimento local).
2. **API restrictions → Restrict key:**
   - Libere **exclusivamente** a **Generative Language API** (Gemini API).

### 6. Configuração inicial pela própria tela do app

1. Abra o site publicado e faça login com um dos 2 e-mails Google da allowlist.
2. Acesse a aba **Revisões**.
3. Clique em **Configurar Gemini API**:
   - Cole sua API Key restrita;
   - Clique em **Buscar modelos disponíveis** (modelos `Flash` aparecem destacados no topo);
   - Selecione o modelo desejado (ou informe o ID manualmente) e clique em **Salvar configuração**.
4. Clique em **Importar manual (.md)**:
   - Selecione o arquivo `.md` oficial em UTF-8;
   - Confirme a publicação (o app criará automaticamente a versão `v1` com o `DEFAULT_SYSTEM_PROMPT`).
5. Volte para a aba **Atendimento** e comece a usar o Copiloto em tempo real.
