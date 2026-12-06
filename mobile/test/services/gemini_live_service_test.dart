import 'package:auramind_mobile/services/gemini_live_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('setup matches the server token transcription constraints', () {
    final message = buildGeminiLiveSetupMessage(
      model: 'gemini-4-live',
      systemInstruction: 'Responde brevemente.',
    );
    final setup = message['setup']! as Map<String, Object?>;

    expect(setup['model'], 'models/gemini-4-live');
    expect(setup['generationConfig'], {
      'responseModalities': ['AUDIO'],
    });
    expect(setup['inputAudioTranscription'], isEmpty);
    expect(setup['outputAudioTranscription'], isEmpty);
  });

  test('ephemeral token is passed to the constrained Live endpoint', () {
    final uri = buildGeminiLiveWebSocketUri('auth_tokens/test-token');

    expect(uri.path, contains('BidiGenerateContentConstrained'));
    expect(uri.queryParameters['access_token'], 'auth_tokens/test-token');
  });
}
