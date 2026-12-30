import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

enum VoiceStatus { idle, listening, speaking, error }

typedef VoiceResultCallback = void Function(String transcript, bool isFinal);
typedef VoiceStatusCallback = void Function(VoiceStatus status);
typedef VoiceErrorCallback = void Function(String message);

abstract interface class SpeechRecognizer {
  bool get isListening;

  Future<bool> initialize({
    required stt.SpeechErrorListener onError,
    required stt.SpeechStatusListener onStatus,
  });

  Future<List<stt.LocaleName>> locales();

  Future<void> listen({
    required stt.SpeechResultListener onResult,
    required stt.SpeechListenOptions listenOptions,
  });

  Future<void> stop();
  Future<void> cancel();
}

class VoiceService {
  VoiceService({SpeechRecognizer? speech, FlutterTts? tts})
    : _speech = speech ?? _SpeechToTextRecognizer(),
      _tts = tts ?? FlutterTts();

  final SpeechRecognizer _speech;
  final FlutterTts _tts;
  bool _speechInitialized = false;
  bool _speechAvailable = false;
  bool _ttsConfigured = false;
  VoiceStatusCallback? _statusCallback;
  VoiceErrorCallback? _errorCallback;

  static const _localSpeechChannel = MethodChannel(
    'com.auramind.auramind_mobile/on_device_speech',
  );

  Future<bool> initialize({
    required VoiceStatusCallback onStatus,
    required VoiceErrorCallback onError,
  }) async {
    _statusCallback = onStatus;
    _errorCallback = onError;
    if (_speechInitialized) return _speechAvailable;
    if (!await isOnDeviceRecognitionAvailable()) return false;

    _speechAvailable = await _speech.initialize(
      onStatus: _handleSpeechStatus,
      onError: _handleSpeechError,
    );
    _speechInitialized = _speechAvailable;
    return _speechAvailable;
  }

  Future<bool> isOnDeviceRecognitionAvailable() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _localSpeechChannel.invokeMethod<bool>('isAvailable') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> listen({required VoiceResultCallback onResult}) async {
    final locale = selectSpanishSpeechLocale(await _speech.locales());
    if (locale == null) {
      throw StateError(
        'No hay reconocimiento de voz en español disponible en el dispositivo.',
      );
    }
    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        onResult(result.recognizedWords, result.finalResult);
      },
      listenOptions: stt.SpeechListenOptions(
        cancelOnError: true,
        partialResults: true,
        onDevice: true,
        listenMode: stt.ListenMode.dictation,
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(seconds: 3),
        localeId: locale,
        contextualPhrases: const ['Victoria', 'AuraMind'],
      ),
    );
  }

  Future<void> stopListening() async {
    if (_speech.isListening) await _speech.stop();
  }

  Future<void> speak(
    String text, {
    required VoiceStatusCallback onStatus,
    required VoiceErrorCallback onError,
  }) async {
    _statusCallback = onStatus;
    _errorCallback = onError;
    if (text.trim().isEmpty) return;
    _statusCallback?.call(VoiceStatus.speaking);
    try {
      if (!await _configureTts()) {
        _errorCallback?.call(
          'El teléfono no tiene una voz en español disponible. '
          'Puedes leer la respuesta en pantalla.',
        );
        return;
      }
      final result = await _tts.speak(text);
      if (result != 1) {
        _errorCallback?.call(
          'No se pudo reproducir la respuesta. Puedes leerla en pantalla.',
        );
      }
    } on PlatformException {
      _errorCallback?.call(
        'No se pudo iniciar la voz del teléfono. Puedes leer la respuesta.',
      );
    } finally {
      _statusCallback?.call(VoiceStatus.idle);
    }
  }

  Future<void> stop() async {
    if (_speech.isListening) await _speech.cancel();
    if (_ttsConfigured) await _tts.stop();
  }

  Future<void> dispose() => stop();

  Future<bool> _configureTts() async {
    if (_ttsConfigured) return true;

    final languagesValue = await _tts.getLanguages;
    final languages = languagesValue is List
        ? languagesValue.map((language) => language.toString().toLowerCase())
        : const <String>[];
    final supported = languages
        .map((language) => language.replaceAll('_', '-'))
        .toSet();
    final locale = ['es-ec', 'es-mx', 'es-es', ...supported]
        .where(
          (code) =>
              supported.contains(code) &&
              (code == 'es' || code.startsWith('es-')),
        )
        .firstOrNull;
    if (locale == null) return false;

    final result = await _tts.setLanguage(locale);
    if (result != 1) return false;
    await _tts.setSpeechRate(0.48);
    await _tts.awaitSpeakCompletion(true);
    _ttsConfigured = true;
    return true;
  }

  void _handleSpeechStatus(String status) {
    _statusCallback?.call(
      status == 'listening' ? VoiceStatus.listening : VoiceStatus.idle,
    );
  }

  void _handleSpeechError(SpeechRecognitionError error) {
    final message = switch (error.errorMsg) {
      'error_permission' =>
        'Falta permiso para usar el micrófono. Puedes escribir el mensaje.',
      'error_network' || 'error_network_timeout' =>
        'El reconocimiento local no está disponible. Revisa los paquetes de voz '
            'instalados o escribe.',
      'error_no_match' || 'error_speech_timeout' =>
        'No entendí lo que dijiste. Inténtalo otra vez o escribe.',
      _ => 'No se pudo transcribir la voz. Puedes escribir el mensaje.',
    };
    _errorCallback?.call(message);
    _statusCallback?.call(VoiceStatus.error);
  }
}

class _SpeechToTextRecognizer implements SpeechRecognizer {
  final stt.SpeechToText _speech = stt.SpeechToText();

  @override
  bool get isListening => _speech.isListening;

  @override
  Future<bool> initialize({
    required stt.SpeechErrorListener onError,
    required stt.SpeechStatusListener onStatus,
  }) => _speech.initialize(onError: onError, onStatus: onStatus);

  @override
  Future<List<stt.LocaleName>> locales() => _speech.locales();

  @override
  Future<void> listen({
    required stt.SpeechResultListener onResult,
    required stt.SpeechListenOptions listenOptions,
  }) => _speech.listen(onResult: onResult, listenOptions: listenOptions);

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() => _speech.cancel();
}

String? selectSpanishSpeechLocale(Iterable<stt.LocaleName> locales) {
  final normalized = {
    for (final locale in locales)
      locale.localeId.toLowerCase().replaceAll('-', '_'): locale.localeId,
  };
  for (final preferred in ['es_ec', 'es_mx', 'es_es']) {
    if (normalized.containsKey(preferred)) return normalized[preferred];
  }
  for (final locale in locales) {
    final normalizedId = locale.localeId.toLowerCase().replaceAll('-', '_');
    if (normalizedId.startsWith('es_')) return locale.localeId;
  }
  return null;
}
