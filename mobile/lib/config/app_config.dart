import 'package:flutter/foundation.dart';

class AppConfig {
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://cine-backend-fwn5.onrender.com',
  );

  static String validatedBaseUrl({
    bool isRelease = kReleaseMode,
    String? rawUrl,
  }) {
    final candidate = (rawUrl ?? apiBaseUrl).trim();
    final uri = Uri.tryParse(candidate);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError.value(
        candidate,
        'API_BASE_URL',
        'Debe ser una URL HTTP o HTTPS válida.',
      );
    }
    if (isRelease && uri.scheme != 'https') {
      throw ArgumentError.value(
        candidate,
        'API_BASE_URL',
        'Las builds de producción (release) requieren HTTPS.',
      );
    }
    return candidate;
  }
}
