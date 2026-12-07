import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:record/record.dart';

import '../data/chat_repository.dart';
import 'voice_service.dart';

typedef LiveTurnCallback = void Function(
  String userMessage,
  LiveTurnResult result,
);

abstract interface class GeminiLiveController {
  Future<void> startSession({
    required String authToken,
    required bool externalAudioConsent,
    required String? conversationId,
    required VoiceStatusCallback onStatus,
    required ValueChanged<String> onTranscript,
    required LiveTurnCallback onTurn,
    required VoiceErrorCallback onError,
  });

  Future<void> startListening();
  Future<void> stopListening();
  Future<void> close();
  Future<void> dispose();
}

class GeminiLiveService implements GeminiLiveController {
  GeminiLiveService({
    required this._chat,
    AudioRecorder? recorder,
    FlutterSoundPlayer? player,
  }) : _recorder = recorder ?? AudioRecorder(),
       _player = player ?? FlutterSoundPlayer();

  final ChatRepository _chat;
  final AudioRecorder _recorder;
  final FlutterSoundPlayer _player;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  StreamSubscription<Uint8List>? _recordingSubscription;
  Completer<void>? _setupCompleter;
  ValueChanged<VoiceStatus>? _onStatus;
  ValueChanged<String>? _onTranscript;
  LiveTurnCallback? _onTurn;
  VoiceErrorCallback? _onError;
  String? _authToken;
  String? _conversationId;
  String _userTranscript = '';
  StringBuffer _assistantTranscript = StringBuffer();
  final List<Uint8List> _pendingAudio = [];
  int _pendingAudioBytes = 0;
  bool _playerOpened = false;
  bool _playerStreaming = false;
  bool _closing = false;
  bool _disposed = false;
  bool _safetyPassed = false;
  bool _safetyCheckInFlight = false;
  bool _turnCompletePending = false;

  static const int _maxPendingAudioBytes = 5 * 1024 * 1024;
  static const RecordConfig _recordConfig = RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: 16000,
    numChannels: 1,
    autoGain: true,
    echoCancel: true,
    noiseSuppress: true,
    streamBufferSize: 2048,
  );

  @override
  Future<void> startSession({
    required String authToken,
    required bool externalAudioConsent,
    required String? conversationId,
    required VoiceStatusCallback onStatus,
    required ValueChanged<String> onTranscript,
    required LiveTurnCallback onTurn,
    required VoiceErrorCallback onError,
  }) async {
    if (_disposed) throw StateError('La sesión de voz ya fue cerrada.');
    _onStatus = onStatus;
    _onTranscript = onTranscript;
    _onTurn = onTurn;
    _onError = onError;
    _authToken = authToken;
    _conversationId = conversationId;
    if (_socket != null) return;
    if (!externalAudioConsent) {
      throw StateError('Debes aceptar el envío de audio a Gemini Live.');
    }

    final permissionGranted = await _recorder.hasPermission();
    if (!permissionGranted) {
      throw StateError(
        'Android no concedió el permiso del micrófono. Puedes volver a '
        'intentarlo o escribir.',
      );
    }

    final credentials = await _chat.createLiveSession(
      token: authToken,
      externalAudioConsent: externalAudioConsent,
    );
    final socket = await WebSocket.connect(
      buildGeminiLiveWebSocketUri(credentials.accessToken).toString(),
    ).timeout(const Duration(seconds: 15));
    _socket = socket;
    _closing = false;

    try {
      await _openPlayer();
      _setupCompleter = Completer<void>();
      _socketSubscription = socket.listen(
        (data) => unawaited(_handleServerMessage(data)),
        onError: (Object error, StackTrace stackTrace) {
          final message =
              'La conexión con Gemini se interrumpió (${error.runtimeType}).';
          _failPendingSetup(message);
          unawaited(_fail(message));
        },
        onDone: () {
          if (!_closing) {
            final closeCode = socket.closeCode;
            final closeReason = socket.closeReason?.trim();
            final message = closeReason == null || closeReason.isEmpty
                ? 'Gemini cerró la sesión (código ${closeCode ?? "desconocido"}).'
                : 'Gemini cerró la sesión: $closeReason';
            _failPendingSetup(message);
            unawaited(_fail(message));
          }
        },
        cancelOnError: true,
      );
      socket.add(
        jsonEncode(
          buildGeminiLiveSetupMessage(
            model: credentials.model,
            systemInstruction: credentials.systemInstruction,
          ),
        ),
      );
      await _setupCompleter!.future.timeout(const Duration(seconds: 15));
    } on Object {
      await close();
      rethrow;
    }
  }

  @override
  Future<void> startListening() async {
    final socket = _socket;
    if (socket == null || socket.readyState != WebSocket.open) {
      throw StateError('La sesión de Gemini Live no está conectada.');
    }
    if (_recordingSubscription != null) return;

    if (!await _recorder.hasPermission()) {
      throw StateError(
        'El permiso del micrófono ya no está disponible. Autorízalo de nuevo '
        'en Android y vuelve a tocar el orb.',
      );
    }
    if (_player.isPlaying) {
      await _player.stopPlayer();
      _playerStreaming = false;
      await _startPlayerStream();
    }

    final audioStream = await _recorder.startStream(_recordConfig);
    _recordingSubscription = audioStream.listen(
      (chunk) {
        final activeSocket = _socket;
        if (activeSocket == null || activeSocket.readyState != WebSocket.open) {
          return;
        }
        activeSocket.add(jsonEncode(buildGeminiLiveAudioMessage(chunk)));
      },
      onError: (Object error, StackTrace stackTrace) {
        unawaited(_fail(_microphoneFailureMessage(error)));
      },
      cancelOnError: true,
    );
    _onStatus?.call(VoiceStatus.listening);
  }

  @override
  Future<void> stopListening() async {
    await _stopCapture(sendAudioEnd: true);
    if (_socket != null && _userTranscript.isEmpty) {
      _onStatus?.call(VoiceStatus.idle);
    }
  }

  @override
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    final socket = _socket;
    _socket = null;
    final subscription = _socketSubscription;
    _socketSubscription = null;

    try {
      await _stopCapture(sendAudioEnd: false);
    } finally {
      try {
        await subscription?.cancel();
      } finally {
        try {
          if (socket != null) await socket.close(WebSocketStatus.normalClosure);
        } finally {
          try {
            if (_playerStreaming) await _player.stopPlayer();
          } finally {
            _playerStreaming = false;
            if (_playerOpened) {
              await _player.closePlayer();
              _playerOpened = false;
            }
            _resetTurn();
            _authToken = null;
            _setupCompleter = null;
            _onStatus?.call(VoiceStatus.idle);
          }
        }
      }
    }
    _closing = false;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await close();
    } finally {
      await _recorder.dispose();
    }
  }

  Future<void> _openPlayer() async {
    if (!_playerOpened) {
      await _player.openPlayer();
      _playerOpened = true;
    }
    await _startPlayerStream();
  }

  Future<void> _startPlayerStream() async {
    await _player.startPlayerFromStream(
      codec: Codec.pcm16,
      interleaved: true,
      numChannels: 1,
      sampleRate: 24000,
      bufferSize: 2048,
    );
    _playerStreaming = true;
  }

  Future<void> _stopCapture({required bool sendAudioEnd}) async {
    final subscription = _recordingSubscription;
    _recordingSubscription = null;
    try {
      if (subscription != null) {
        await subscription.cancel();
        await _recorder.stop();
      }
    } finally {
      final socket = _socket;
      if (sendAudioEnd &&
          socket != null &&
          socket.readyState == WebSocket.open) {
        socket.add(
          jsonEncode(const {
            'realtimeInput': {'audioStreamEnd': true},
          }),
        );
      }
    }
  }

  Future<void> _handleServerMessage(dynamic data) async {
    if (_closing) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(
        data is String ? data : utf8.decode(data as List<int>),
      );
    } on FormatException {
      await _fail('Gemini Live devolvió un mensaje inválido.');
      return;
    } on TypeError {
      await _fail('Gemini Live devolvió un mensaje de voz incompatible.');
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      await _fail('Gemini Live devolvió un mensaje de voz incompatible.');
      return;
    }

    final serverError = decoded['error'];
    if (serverError is Map<String, dynamic>) {
      final code = serverError['code'];
      final detail = serverError['message'];
      final message = detail is String && detail.isNotEmpty
          ? detail
          : 'Gemini rechazó la configuración de voz.';
      final formattedError = code is int
          ? 'Gemini Live ($code): $message'
          : 'Gemini Live: $message';
      _failPendingSetup(formattedError);
      await _fail(formattedError);
      return;
    }

    if (decoded.containsKey('setupComplete')) {
      final completer = _setupCompleter;
      if (completer != null && !completer.isCompleted) completer.complete();
    }
    final serverContent = decoded['serverContent'];
    if (serverContent is! Map<String, dynamic>) return;

    final inputTranscription = serverContent['inputTranscription'];
    if (inputTranscription is Map<String, dynamic>) {
      final text = inputTranscription['text'];
      if (text is String && text.trim().isNotEmpty) {
        _userTranscript = mergeLiveTranscriptChunk(_userTranscript, text);
        _onTranscript?.call(_userTranscript);
        _startSafetyCheck(_userTranscript);
      }
    }

    final modelTurn = serverContent['modelTurn'];
    if (modelTurn is Map<String, dynamic>) {
      final parts = modelTurn['parts'];
      if (parts is List) {
        for (final part in parts) {
          if (part is! Map<String, dynamic>) continue;
          final inlineData = part['inlineData'];
          if (inlineData is Map<String, dynamic>) {
            final encodedAudio = inlineData['data'];
            if (encodedAudio is String) {
              await _handleAudioChunk(encodedAudio);
            }
          }
        }
      }
    }

    final outputTranscription = serverContent['outputTranscription'];
    if (outputTranscription is Map<String, dynamic>) {
      final text = outputTranscription['text'];
      if (text is String && text.isNotEmpty) _assistantTranscript.write(text);
    }

    if (serverContent['interrupted'] == true && _player.isPlaying) {
      await _player.stopPlayer();
      _playerStreaming = false;
      await _startPlayerStream();
    }
    if (serverContent['turnComplete'] == true) {
      await _completeTurn();
    }
  }

  void _startSafetyCheck(String message) {
    if (_safetyPassed || _safetyCheckInFlight || _authToken == null) return;
    unawaited(_checkSafety(message));
  }

  Future<void> _checkSafety(String message) async {
    final authToken = _authToken;
    if (authToken == null || _safetyCheckInFlight) return;
    _safetyCheckInFlight = true;
    try {
      final result = await _chat.checkLiveSafety(
        token: authToken,
        message: message,
      );
      if (_closing) return;
      if (result.emergency) {
        await _handleEmergency(message, result.reply);
        return;
      }
      _safetyPassed = true;
      final pendingAudio = List<Uint8List>.of(_pendingAudio);
      _pendingAudio.clear();
      _pendingAudioBytes = 0;
      for (final chunk in pendingAudio) {
        await _player.feedUint8FromStream(chunk);
      }
      if (_turnCompletePending) {
        _turnCompletePending = false;
        await _completeTurn();
      }
    } on Object {
      await _fail(
        'No se pudo revisar la seguridad de la transcripción. La respuesta '
        'de Gemini no se reproducirá; intenta de nuevo o escribe.',
      );
    } finally {
      _safetyCheckInFlight = false;
    }
  }

  Future<void> _handleAudioChunk(String encodedAudio) async {
    final Uint8List chunk;
    try {
      chunk = Uint8List.fromList(base64Decode(encodedAudio));
    } on FormatException {
      await _fail('Gemini Live envió audio en un formato inválido.');
      return;
    }
    if (_safetyPassed) {
      if (_recordingSubscription != null) {
        await _stopCapture(sendAudioEnd: false);
      }
      _onStatus?.call(VoiceStatus.speaking);
      await _player.feedUint8FromStream(chunk);
      return;
    }
    if (_pendingAudioBytes + chunk.length > _maxPendingAudioBytes) {
      await _fail('La respuesta de voz superó el límite temporal de memoria.');
      return;
    }
    _pendingAudio.add(chunk);
    _pendingAudioBytes += chunk.length;
  }

  Future<void> _completeTurn() async {
    final userMessage = _userTranscript.trim();
    if (userMessage.isEmpty) {
      await _fail(
        'No se recibió una transcripción para revisar. Intenta hablar de nuevo.',
      );
      return;
    }
    if (!_safetyPassed) {
      _turnCompletePending = true;
      await _checkSafety(userMessage);
      if (_closing || !_safetyPassed || _turnCompletePending) return;
    }

    await _stopCapture(sendAudioEnd: false);
    final assistantMessage = _assistantTranscript.toString().trim();
    if (assistantMessage.isEmpty) {
      await _fail(
        'Gemini respondió por voz, pero no entregó una transcripción para '
        'guardar. Puedes continuar o cambiar a escritura.',
      );
      return;
    }

    final authToken = _authToken;
    if (authToken == null) return;
    try {
      final result = await _chat.persistLiveTurn(
        token: authToken,
        message: userMessage,
        reply: assistantMessage,
        conversationId: _conversationId,
      );
      _conversationId = result.conversationId;
      if (result.emergency) {
        if (_player.isPlaying) await _player.stopPlayer();
        _playerStreaming = false;
      }
      _onTurn?.call(userMessage, result);
      _resetTurn();
      _onStatus?.call(VoiceStatus.idle);
    } on Object {
      await _fail(
        'La respuesta se escuchó, pero no se pudo guardar la conversación. '
        'Revisa la conexión antes de continuar.',
      );
    }
  }

  Future<void> _handleEmergency(String userMessage, String? safetyReply) async {
    final reply = safetyReply?.trim();
    if (reply == null || reply.isEmpty || _authToken == null) {
      await _fail('No se pudo preparar una respuesta segura.');
      return;
    }
    _pendingAudio.clear();
    _pendingAudioBytes = 0;
    final authToken = _authToken!;
    await _stopCapture(sendAudioEnd: false);
    final socket = _socket;
    _socket = null;
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    if (socket != null) await socket.close(WebSocketStatus.normalClosure);
    if (_player.isPlaying) await _player.stopPlayer();
    _playerStreaming = false;
    try {
      final result = await _chat.persistLiveTurn(
        token: authToken,
        message: userMessage,
        reply: reply,
        conversationId: _conversationId,
      );
      _conversationId = result.conversationId;
      _onTurn?.call(userMessage, result);
      _resetTurn();
      _onStatus?.call(VoiceStatus.idle);
    } on Object {
      await _fail(
        'Se detectó una posible emergencia, pero no se pudo guardar la '
        'respuesta segura. Si hay peligro inmediato, contacta emergencias.',
      );
    }
  }

  Future<void> _fail(String message) async {
    if (_closing) return;
    _onError?.call(message);
    await close();
    _onStatus?.call(VoiceStatus.error);
  }

  void _failPendingSetup(String message) {
    final completer = _setupCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(StateError(message));
    }
  }

  String _microphoneFailureMessage(Object error) {
    if (error is PlatformException &&
        (error.code == 'PERMISSION_DENIED' ||
            error.code == 'error_permission')) {
      return 'Android revocó el permiso del micrófono. Autorízalo de nuevo '
          'en los ajustes de AuraMind.';
    }
    return 'Se interrumpió la captura del micrófono. Toca el orb para '
        'reintentar o cambia a escritura.';
  }

  void _resetTurn() {
    _userTranscript = '';
    _assistantTranscript = StringBuffer();
    _pendingAudio.clear();
    _pendingAudioBytes = 0;
    _safetyPassed = false;
    _safetyCheckInFlight = false;
    _turnCompletePending = false;
  }
}

Uri buildGeminiLiveWebSocketUri(String accessToken) => Uri.https(
  'generativelanguage.googleapis.com',
  '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained',
  {'access_token': accessToken},
);

Map<String, Object?> buildGeminiLiveSetupMessage({
  required String model,
  required String systemInstruction,
}) => {
  'setup': {
    'model': 'models/$model',
    'generationConfig': {
      'responseModalities': ['AUDIO'],
    },
    'systemInstruction': {
      'parts': [
        {'text': systemInstruction},
      ],
    },
    'inputAudioTranscription': <String, Object?>{},
    'outputAudioTranscription': <String, Object?>{},
  },
};

Map<String, Object?> buildGeminiLiveAudioMessage(Uint8List pcmAudio) => {
  'realtimeInput': {
    'audio': {
      'data': base64Encode(pcmAudio),
      'mimeType': 'audio/pcm;rate=16000',
    },
  },
};

String mergeLiveTranscriptChunk(String current, String incoming) {
  final next = incoming.trim();
  if (next.isEmpty) return current;
  if (current.isEmpty) return next;
  if (next.startsWith(current)) return next;
  if (current.endsWith(next)) return current;
  if (incoming.startsWith(RegExp(r'[\s.,!?;:]'))) {
    return '$current$incoming'.trim();
  }
  return '$current $next';
}
