import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:nano_core/nano_core.dart';

/// Implementação concreta de [NanoHttpClient] sobre `package:http`.
///
/// Por política de privacidade e segurança do MVP, não utiliza
/// `NanoHttpLogInterceptor` e não registra chave de API, conteúdo do manual
/// nem mensagens da conversa em log.
class HttpNanoClient extends NanoHttpClient {
  HttpNanoClient({
    this.baseUrl,
    http.Client? client,
    Map<String, String> defaultHeaders = const <String, String>{},
    this.timeout = const Duration(seconds: 60),
    List<NanoHttpInterceptor> interceptors = const <NanoHttpInterceptor>[],
  }) : _client = client ?? http.Client(),
       _defaultHeaders = Map<String, String>.unmodifiable(defaultHeaders),
       super(interceptors: List<NanoHttpInterceptor>.of(interceptors));

  final String? baseUrl;
  final http.Client _client;
  final Map<String, String> _defaultHeaders;
  final Duration timeout;

  @override
  void addInterceptor(NanoHttpInterceptor interceptor) {
    interceptors.add(interceptor);
  }

  /// Libera os recursos do cliente HTTP subjacente.
  void close() => _client.close();

  @override
  Future<NanoHttpResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    return _send<T>(
      method: 'GET',
      path: path,
      queryParameters: queryParameters,
      headers: headers,
    );
  }

  @override
  Future<NanoHttpResponse<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    return _send<T>(
      method: 'POST',
      path: path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
    );
  }

  @override
  Future<NanoHttpResponse<T>> put<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    return _send<T>(
      method: 'PUT',
      path: path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
    );
  }

  @override
  Future<NanoHttpResponse<T>> delete<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    return _send<T>(
      method: 'DELETE',
      path: path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
    );
  }

  @override
  Future<NanoHttpResponse<T>> patch<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) {
    return _send<T>(
      method: 'PATCH',
      path: path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
    );
  }

  Future<NanoHttpResponse<T>> _send<T>({
    required String method,
    required String path,
    Object? data,
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) async {
    var request = NanoHttpRequest(
      method: method,
      url: path,
      headers: <String, dynamic>{..._defaultHeaders, ...?headers},
      queryParameters: queryParameters ?? const <String, dynamic>{},
      body: data,
    );

    for (final interceptor in interceptors) {
      request = await interceptor.onRequest(request);
    }

    final uri = _buildUri(request.url, request.queryParameters);
    final sanitizedRequest = _sanitizeRequest(request, uri);

    try {
      final httpRequest = http.Request(request.method, uri);
      final mergedHeaders = _normalizeHeaders(request.headers);

      if (request.body != null) {
        final hasContentType = mergedHeaders.keys.any(
          (key) => key.toLowerCase() == 'content-type',
        );
        if (!hasContentType) {
          mergedHeaders['Content-Type'] = 'application/json; charset=utf-8';
        }
        httpRequest.body = request.body is String
            ? request.body as String
            : jsonEncode(request.body);
      }

      httpRequest.headers.addAll(mergedHeaders);

      final streamedResponse = await _client.send(httpRequest).timeout(timeout);
      final rawResponse = await http.Response.fromStream(streamedResponse);
      final decodedBody = _decodeBody(rawResponse);
      final statusCode = rawResponse.statusCode;

      if (statusCode < 200 || statusCode >= 300) {
        final errorResponse = NanoHttpResponse<dynamic>(
          data: decodedBody,
          statusCode: statusCode,
          statusMessage: rawResponse.reasonPhrase,
          headers: rawResponse.headers,
          request: sanitizedRequest,
        );
        final error = NanoHttpError(
          message: _extractErrorMessage(decodedBody, rawResponse),
          statusCode: statusCode,
          request: sanitizedRequest,
          response: errorResponse,
        );
        return await _handleError<T>(error);
      }

      var nanoResponse = NanoHttpResponse<T>(
        data: decodedBody is T ? decodedBody : null,
        statusCode: statusCode,
        statusMessage: rawResponse.reasonPhrase,
        headers: rawResponse.headers,
        request: sanitizedRequest,
      );

      for (final interceptor in interceptors) {
        nanoResponse = await interceptor.onResponse<T>(nanoResponse);
      }

      return nanoResponse;
    } on NanoHttpError {
      rethrow;
    } on TimeoutException catch (e, st) {
      final error = NanoHttpError(
        message: 'Tempo limite da requisição excedido.',
        request: sanitizedRequest,
        error: e,
        stackTrace: st,
      );
      return _handleError<T>(error);
    } catch (e, st) {
      final error = NanoHttpError(
        message: 'Falha de comunicação HTTP.',
        request: sanitizedRequest,
        error: e,
        stackTrace: st,
      );
      return _handleError<T>(error);
    }
  }

  Future<NanoHttpResponse<T>> _handleError<T>(NanoHttpError error) async {
    for (final interceptor in interceptors) {
      final recovered = await interceptor.onError(error);
      if (recovered != null) {
        return NanoHttpResponse<T>(
          data: recovered.data is T ? recovered.data as T : null,
          statusCode: recovered.statusCode,
          statusMessage: recovered.statusMessage,
          headers: recovered.headers,
          request: recovered.request,
        );
      }
    }
    throw error;
  }

  Uri _buildUri(String path, Map<String, dynamic> queryParameters) {
    final trimmedPath = path.trim();
    final Uri baseUri;
    if (trimmedPath.startsWith('http://') ||
        trimmedPath.startsWith('https://')) {
      baseUri = Uri.parse(trimmedPath);
    } else if (baseUrl != null && baseUrl!.trim().isNotEmpty) {
      final normalizedBase = baseUrl!.trim().replaceFirst(RegExp(r'/+$'), '');
      final normalizedPath = trimmedPath.replaceFirst(RegExp(r'^/+'), '');
      baseUri = Uri.parse('$normalizedBase/$normalizedPath');
    } else {
      baseUri = Uri.parse(trimmedPath);
    }

    if (queryParameters.isEmpty) return baseUri;

    final mergedQuery = <String, dynamic>{...baseUri.queryParametersAll};
    for (final entry in queryParameters.entries) {
      final value = entry.value;
      if (value == null) continue;
      if (value is Iterable) {
        mergedQuery[entry.key] = value.map((item) => item.toString()).toList();
      } else {
        mergedQuery[entry.key] = value.toString();
      }
    }

    return baseUri.replace(queryParameters: mergedQuery);
  }

  Map<String, String> _normalizeHeaders(Map<String, dynamic> rawHeaders) {
    final normalized = <String, String>{};
    for (final entry in rawHeaders.entries) {
      final value = entry.value;
      if (value != null) {
        normalized[entry.key] = value.toString();
      }
    }
    return normalized;
  }

  /// Remove cabeçalhos sensíveis e corpo da requisição antes de anexar em
  /// respostas ou exceções, evitando vazamento de API Key, manual ou conversa.
  NanoHttpRequest _sanitizeRequest(NanoHttpRequest request, Uri uri) {
    final safeHeaders = <String, dynamic>{};
    for (final entry in request.headers.entries) {
      final lower = entry.key.toLowerCase();
      if (lower == 'x-goog-api-key' || lower == 'authorization') {
        safeHeaders[entry.key] = '***';
      } else {
        safeHeaders[entry.key] = entry.value;
      }
    }

    return NanoHttpRequest(
      method: request.method,
      url: uri.replace(queryParameters: const <String, String>{}).toString(),
      headers: safeHeaders,
    );
  }

  dynamic _decodeBody(http.Response response) {
    if (response.bodyBytes.isEmpty) return null;

    final text = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    if (text.isEmpty) return null;

    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    final looksJson =
        contentType.contains('json') ||
        text.startsWith('{') ||
        text.startsWith('[');
    if (!looksJson) return text;

    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }

  String _extractErrorMessage(dynamic decodedBody, http.Response rawResponse) {
    if (decodedBody is Map<String, dynamic>) {
      final nestedError = decodedBody['error'];
      if (nestedError is Map<String, dynamic>) {
        final nestedMessage = nestedError['message'];
        if (nestedMessage is String && nestedMessage.trim().isNotEmpty) {
          return nestedMessage.trim();
        }
      }
      final directMessage = decodedBody['message'];
      if (directMessage is String && directMessage.trim().isNotEmpty) {
        return directMessage.trim();
      }
    }
    final reason = rawResponse.reasonPhrase?.trim();
    if (reason != null && reason.isNotEmpty) {
      return 'HTTP ${rawResponse.statusCode}: $reason';
    }
    return 'Erro HTTP ${rawResponse.statusCode}.';
  }
}
