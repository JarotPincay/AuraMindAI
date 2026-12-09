import 'package:auramind_mobile/services/gemini_live_service.dart';
import 'package:auramind_mobile/services/music_service.dart';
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

    expect(uri.scheme, 'wss');
    expect(uri.path, contains('BidiGenerateContentConstrained'));
    expect(uri.queryParameters['access_token'], 'auth_tokens/test-token');
  });

  test('Live setup uses the server tool declarations unchanged', () {
    final tools = [
      {
        'functionDeclarations': [
          {'name': 'buscar_musica'},
        ],
      },
    ];
    final setup =
        buildGeminiLiveSetupMessage(
              model: 'gemini-4-live',
              systemInstruction: 'Responde brevemente.',
              tools: tools,
            )['setup']!
            as Map;
    expect(setup['tools'], tools);
  });

  test('music tools accept known actions and validate search arguments', () {
    expect(
      MusicCommand.fromTool('pausar_musica', {})?.action,
      MusicAction.pause,
    );
    expect(
      MusicCommand.fromTool('siguiente_cancion', {})?.action,
      MusicAction.next,
    );
    expect(
      MusicCommand.fromTool('buscar_musica', {'consulta': ' Juanes '})?.query,
      'Juanes',
    );
    expect(MusicCommand.fromTool('buscar_musica', {'consulta': ' '}), isNull);
    expect(MusicCommand.fromTool('otra_herramienta', {}), isNull);
    expect(
      MusicCommand.fromText('Victoria, pon otra.', hasQueue: true)?.action,
      MusicAction.next,
    );
  });
}
