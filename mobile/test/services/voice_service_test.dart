import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auramind_mobile/services/voice_service.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

class _FakeSpeechToText implements SpeechRecognizer {
  bool initialized = false;
  bool? requestedOnDevice;

  @override
  bool get isListening => false;

  @override
  Future<bool> initialize({
    required stt.SpeechErrorListener onError,
    required stt.SpeechStatusListener onStatus,
  }) async {
    initialized = true;
    return true;
  }

  @override
  Future<List<stt.LocaleName>> locales() async => [
    stt.LocaleName('es-EC', 'Spanish (Ecuador)'),
  ];

  @override
  Future<void> listen({
    required stt.SpeechResultListener onResult,
    required stt.SpeechListenOptions listenOptions,
  }) async {
    requestedOnDevice = listenOptions.onDevice;
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('prefers Ecuadorian Spanish when it is available', () {
    final locale = selectSpanishSpeechLocale([
      stt.LocaleName('es-MX', 'Spanish (Mexico)'),
      stt.LocaleName('es-EC', 'Spanish (Ecuador)'),
    ]);

    expect(locale, 'es-EC');
  });

  test('falls back to an available Spanish locale or system default', () {
    expect(
      selectSpanishSpeechLocale([
        stt.LocaleName('en-US', 'English (United States)'),
        stt.LocaleName('es-ES', 'Spanish (Spain)'),
      ]),
      'es-ES',
    );
    expect(
      selectSpanishSpeechLocale([
        stt.LocaleName('en-US', 'English (United States)'),
      ]),
      isNull,
    );
  });

  test(
    'uses the Android on-device recognizer and never opts into network speech',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel(
        'com.auramind.auramind_mobile/on_device_speech',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      });

      final speech = _FakeSpeechToText();
      final voice = VoiceService(speech: speech);
      addTearDown(voice.dispose);
      expect(await voice.initialize(onStatus: (_) {}, onError: (_) {}), isTrue);
      await voice.listen(onResult: (_, _) {});

      expect(speech.initialized, isTrue);
      expect(speech.requestedOnDevice, isTrue);
    },
  );

  test(
    'refuses to initialize speech when Android has no local recognizer',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel(
        'com.auramind.auramind_mobile/on_device_speech',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => false);
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      });

      final speech = _FakeSpeechToText();
      final voice = VoiceService(speech: speech);
      addTearDown(voice.dispose);
      expect(
        await voice.initialize(onStatus: (_) {}, onError: (_) {}),
        isFalse,
      );
      expect(speech.initialized, isFalse);
    },
  );
}
