import 'package:auramind_mobile/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppConfig.validatedBaseUrl', () {
    test('modo release rechaza URL http:// con ArgumentError', () {
      expect(
        () => AppConfig.validatedBaseUrl(
          isRelease: true,
          rawUrl: 'http://10.0.2.2:8000',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('modo release acepta URL https://', () {
      expect(
        () => AppConfig.validatedBaseUrl(
          isRelease: true,
          rawUrl: 'https://api.example.com',
        ),
        returnsNormally,
      );
    });

    test('modo debug acepta URL http://', () {
      expect(
        () => AppConfig.validatedBaseUrl(
          isRelease: false,
          rawUrl: 'http://10.0.2.2:8000',
        ),
        returnsNormally,
      );
    });

    test('URL inválida lanza ArgumentError en cualquier modo', () {
      expect(
        () => AppConfig.validatedBaseUrl(isRelease: false, rawUrl: 'no-es-url'),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
