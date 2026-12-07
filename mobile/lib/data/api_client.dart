import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;
  final String? code;

  bool get isUnauthorized => statusCode == 401;
  bool get requiresExternalAiConsent => code == 'external_ai_consent_required';

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 80),
  }) : _baseUri = _parseBaseUrl(baseUrl),
       _client = client ?? http.Client();

  final Uri _baseUri;
  final http.Client _client;
  final Duration timeout;

  Future<Map<String, dynamic>> get(
    String path, {
    String? token,
    Map<String, String>? query,
    Duration? requestTimeout,
  }) async {
    var uri = _baseUri.resolve(path);
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
    return _sendRequest(
      () => _client.get(uri, headers: headers),
      requestTimeout: requestTimeout,
    );
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, Object?> body, {
    String? token,
    Duration? requestTimeout,
  }) async {
    final uri = _baseUri.resolve(path);
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
    return _sendRequest(
      () => _client.post(uri, headers: headers, body: jsonEncode(body)),
      requestTimeout: requestTimeout,
    );
  }

  /// Verifica conectividad y ayuda a despertar Render Free antes de sesiones Live.
  Future<bool> pingHealth({
    Duration requestTimeout = const Duration(seconds: 8),
  }) async {
    try {
      final response = await get('/health', requestTimeout: requestTimeout);
      return response['status'] == 'ok';
    } on ApiException {
      return false;
    }
  }

  Future<Map<String, dynamic>> _sendRequest(
    Future<http.Response> Function() requestFn, {
    Duration? requestTimeout,
  }) async {
    late final http.Response response;
    try {
      response = await requestFn().timeout(requestTimeout ?? timeout);
    } on TimeoutException {
      throw const ApiException(
        'El servidor tarda en responder. Tu mensaje se conservó; verifica la '
        'conversación antes de volver a enviarlo.',
      );
    } on http.ClientException {
      throw const ApiException(
        'No se pudo conectar con AuraMind. Revisa tu conexión e inténtalo de nuevo.',
      );
    }

    late final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw ApiException(
        response.statusCode >= 400
            ? 'El servicio no pudo completar la solicitud.'
            : 'El servidor devolvió una respuesta inválida.',
        statusCode: response.statusCode,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw ApiException(
        'El servidor devolvió una respuesta inválida.',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded['detail'];
      final detailMessage = detail is String
          ? detail
          : detail is Map<String, dynamic> && detail['message'] is String
          ? detail['message'] as String
          : null;
      final detailCode =
          detail is Map<String, dynamic> && detail['code'] is String
          ? detail['code'] as String
          : null;
      final message = switch (response.statusCode) {
        401 => 'Tu sesión venció. Inicia sesión de nuevo.',
        409 => 'Ese correo ya tiene una cuenta.',
        422 => 'Revisa los datos ingresados.',
        429 =>
          'Hay muchas solicitudes. Espera un momento e inténtalo de nuevo.',
        503 =>
          detailMessage ??
              'El servicio está iniciando o no disponible. Inténtalo más tarde.',
        _ =>
          detailMessage ??
              'No se pudo completar la solicitud (${response.statusCode}).',
      };
      throw ApiException(
        message,
        statusCode: response.statusCode,
        code: detailCode,
      );
    }

    return decoded;
  }

  void close() => _client.close();

  static Uri _parseBaseUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError.value(value, 'baseUrl', 'Debe ser una URL HTTP(S).');
    }
    return uri;
  }
}
