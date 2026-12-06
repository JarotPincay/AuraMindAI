import 'dart:convert';

import 'package:auramind_mobile/data/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('sends JSON and bearer token to the configured API', () async {
    late http.Request request;
    final client = ApiClient(
      baseUrl: 'https://test.example/',
      client: MockClient((incoming) async {
        request = incoming;
        return http.Response('{"ok":true}', 200);
      }),
    );

    final response = await client.post('/api/v1/chat', {
      'message': 'hola',
    }, token: 'test-token');

    expect(request.url.toString(), 'https://test.example/api/v1/chat');
    expect(request.headers['authorization'], 'Bearer test-token');
    expect(jsonDecode(request.body), {'message': 'hola'});
    expect(response['ok'], isTrue);
    client.close();
  });

  test('converts unauthorized response to a session error', () async {
    final client = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient(
        (_) async => http.Response('{"detail":"invalid"}', 401),
      ),
    );

    await expectLater(
      client.post('/api/v1/chat', {}, token: 'expired'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.statusCode, 'statusCode', 401)
            .having((error) => error.isUnauthorized, 'isUnauthorized', isTrue),
      ),
    );
    client.close();
  });

  test('preserves structured consent errors from the backend', () async {
    final client = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'detail': {
              'code': 'external_ai_consent_required',
              'message': 'Se requiere consentimiento explícito.',
            },
          }),
          403,
        ),
      ),
    );

    await expectLater(
      client.post('/api/v1/chat', {}, token: 'test-token'),
      throwsA(
        isA<ApiException>()
            .having(
              (error) => error.code,
              'code',
              'external_ai_consent_required',
            )
            .having(
              (error) => error.requiresExternalAiConsent,
              'requiresExternalAiConsent',
              isTrue,
            )
            .having(
              (error) => error.message,
              'message',
              'Se requiere consentimiento explícito.',
            ),
      ),
    );
    client.close();
  });

  test(
    'shows a safe backend explanation for unavailable external processing',
    () async {
      final client = ApiClient(
        baseUrl: 'https://test.example',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'detail': {
                'code': 'external_processing_disabled',
                'message': 'El procesamiento externo está deshabilitado.',
              },
            }),
            503,
          ),
        ),
      );

      await expectLater(
        client.post('/api/v1/chat', {}, token: 'test-token'),
        throwsA(
          isA<ApiException>()
              .having(
                (error) => error.message,
                'message',
                'El procesamiento externo está deshabilitado.',
              )
              .having(
                (error) => error.code,
                'code',
                'external_processing_disabled',
              ),
        ),
      );
      client.close();
    },
  );
}
