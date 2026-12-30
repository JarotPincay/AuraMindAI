import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/services.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:record/record.dart';

import '../data/chat_repository.dart';
import '../data/notes_repository.dart';
import 'massive_spanish.dart';
import 'device_schedule.dart';
import 'voice_calendar.dart';
import 'music_service.dart';
import 'voice_service.dart';
import 'whatsapp_request.dart';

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
    required void Function(String request, String reply) onNote,
    required void Function(WhatsAppRequest) onWhatsApp,
    required void Function(String, DeviceSchedule?) onSchedule,
    required bool Function() awaitingSchedule,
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
  void Function(String, String)? _onNote;
  void Function(WhatsAppRequest)? _onWhatsApp;
  void Function(String, DeviceSchedule?)? _onSchedule;
  bool Function()? _awaitingSchedule;
  VoiceErrorCallback? _onError;
  String? _authToken;
  String? _conversationId;
  String _userTranscript = '';
  String _literalTranscript = '';
  StringBuffer _assistantTranscript = StringBuffer();
  final BytesBuilder _pendingAudio = BytesBuilder(copy: false);
  bool _playerOpened = false;
  bool _closing = false;
  bool _disposed = false;
  final _limit = ListeningLimit();
  bool _processingTurn = false;
  bool _waitingForTranscript = false;
  final Map<String, MusicCommand> _musicCalls = {};

  static const int _maxPendingAudioBytes = 5 * 1024 * 1024;
  static const RecordConfig _recordConfig = RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: 16000,
    numChannels: 1,
    autoGain: false,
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
    required void Function(String request, String reply) onNote,
    required void Function(WhatsAppRequest) onWhatsApp,
    required void Function(String, DeviceSchedule?) onSchedule,
    required bool Function() awaitingSchedule,
    required VoiceErrorCallback onError,
  }) async {
    if (_disposed) throw StateError('La sesión de voz ya fue cerrada.');
    _onStatus = onStatus;
    _onTranscript = onTranscript;
    _onTurn = onTurn;
    _onNote = onNote;
    _onWhatsApp = onWhatsApp;
    _onSchedule = onSchedule;
    _awaitingSchedule = awaitingSchedule;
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
      await _player.openPlayer();
      _playerOpened = true;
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
            tools: credentials.tools,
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
    if (_recordingSubscription != null || _processingTurn) return;

    if (!await _recorder.hasPermission()) {
      throw StateError(
        'El permiso del micrófono ya no está disponible. Autorízalo de nuevo '
        'en Android y vuelve a tocar el orb.',
      );
    }
    if (_player.isPlaying) {
      await _player.stopPlayer();
    }

    final audioStream = await _recorder.startStream(_recordConfig);
    if (_socket != socket || _closing || _disposed) {
      await _recorder.stop();
      return;
    }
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
    _limit.start(() => unawaited(_endTimedCapture()));
    _onStatus?.call(VoiceStatus.listening);
  }

  Future<void> _endTimedCapture() async {
    if (_recordingSubscription == null) return;
    try {
      if (_userTranscript.trim().isEmpty) {
        await _fail(
          'Micrófono cerrado. No detecté palabras claras. Toca el orbe para reintentar.',
        );
      } else {
        final socket = _socket;
        await stopListening();
        if (_socket == socket && !_processingTurn && !_player.isPlaying) {
          _onStatus?.call(VoiceStatus.idle);
        }
      }
    } on Object {
      await _fail('No se pudo finalizar la escucha.');
    }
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
            if (_playerOpened) await _player.closePlayer();
          } finally {
            _playerOpened = false;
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

  Future<void> _stopCapture({required bool sendAudioEnd}) async {
    _limit.cancel();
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
    final cancellation = decoded['toolCallCancellation'];
    if (cancellation is Map && cancellation['ids'] is List) {
      for (final id in cancellation['ids'] as List) {
        _musicCalls.remove(id);
      }
    }
    final toolCall = decoded['toolCall'];
    if (toolCall is Map && toolCall['functionCalls'] is List) {
      _queueMusicCalls(toolCall['functionCalls'] as List);
    }
    final serverContent = decoded['serverContent'];
    if (serverContent is! Map<String, dynamic>) return;

    final inputTranscription = serverContent['inputTranscription'];
    if ((!_processingTurn || _waitingForTranscript) &&
        inputTranscription is Map<String, dynamic>) {
      final text = inputTranscription['text'];
      if (text is String && text.trim().isNotEmpty) {
        final merged = mergeLiveTranscriptChunk(_userTranscript, text);
        if (text.trim().startsWith(_userTranscript)) {
          _literalTranscript = text.trim();
        } else if (merged != _userTranscript) {
          _literalTranscript += text;
        }
        if (merged != _userTranscript) _limit.onWords();
        _userTranscript = merged;
        _onTranscript?.call(_userTranscript);
      }
    }
    if (_processingTurn) return;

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
              if (!_bufferAudioChunk(encodedAudio)) {
                await _fail(
                  'Gemini Live envió audio inválido o demasiado largo.',
                );
                return;
              }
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

    if (serverContent['interrupted'] == true) {
      _pendingAudio.clear();
      _assistantTranscript.clear();
      _musicCalls.clear();
    }
    if (serverContent['turnComplete'] == true) {
      await _completeTurn();
    }
  }

  void _queueMusicCalls(List<dynamic> calls) {
    final socket = _socket;
    if (socket == null || socket.readyState != WebSocket.open) return;
    final responses = <Map<String, Object?>>[];
    for (final call in calls) {
      if (call is! Map) continue;
      final id = call['id'];
      final name = call['name'];
      if (id is! String || name is! String) continue;
      final command = MusicCommand.fromTool(name, call['args']);
      final accepted =
          !_processingTurn &&
          command != null &&
          (_musicCalls.isEmpty || _musicCalls.containsKey(id));
      if (accepted) _musicCalls[id] = command;
      responses.add({
        'id': id,
        'name': name,
        'response': {'status': accepted ? 'pending_review' : 'rejected'},
      });
    }
    if (responses.isNotEmpty) {
      socket.add(
        jsonEncode({
          'toolResponse': {'functionResponses': responses},
        }),
      );
    }
  }

  bool _bufferAudioChunk(String encodedAudio) {
    final Uint8List chunk;
    try {
      chunk = base64Decode(encodedAudio);
    } on FormatException {
      return false;
    }
    if (_pendingAudio.length + chunk.length > _maxPendingAudioBytes) {
      return false;
    }
    _pendingAudio.add(chunk);
    return true;
  }

  Future<void> _completeTurn() async {
    final socket = _socket;
    final authToken = _authToken;
    if (socket == null || authToken == null) return;
    _processingTurn = true;
    _waitingForTranscript = _userTranscript.trim().isEmpty;
    try {
      await _stopCapture(sendAudioEnd: false);
      if (_socket != socket) return;
      if (_waitingForTranscript && _userTranscript.trim().isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      if (_socket != socket) return;
      _waitingForTranscript = false;
      final userMessage = calendarTranscript(
        _userTranscript,
        _literalTranscript,
      );
      if (userMessage.isEmpty) {
        _resetTurn();
        _onTranscript?.call('');
        _onStatus?.call(VoiceStatus.idle);
        return;
      }
      final safety = await _chat.checkLiveSafety(
        token: authToken,
        message: userMessage,
      );
      if (_socket != socket) return;
      if (safety.emergency) {
        await _handleEmergency(userMessage, safety.reply);
        return;
      }
      final command = MassiveSpanish.command(userMessage);
      final waiting = _awaitingSchedule?.call() == true;
      final schedule = waiting
          ? null
          : VoiceCalendar.parse(userMessage) ?? VoiceCalendar.parse(command);
      if (waiting || schedule != null) {
        _resetTurn();
        _onStatus?.call(VoiceStatus.idle);
        _onSchedule?.call(userMessage, schedule);
        return;
      }
      final share = WhatsAppRequest.parse(userMessage);
      if (share != null) {
        _resetTurn();
        _onStatus?.call(VoiceStatus.idle);
        _onWhatsApp?.call(share);
        return;
      }
      final note = NotesRepository.parse(command);
      if (note != null) {
        final reply = await NotesRepository(authToken).add(note);
        if (_socket != socket) return;
        _resetTurn();
        _onStatus?.call(VoiceStatus.idle);
        _onNote?.call(userMessage, reply);
        return;
      }
      final musicCommand =
          _musicCalls.values.firstOrNull ??
          MusicCommand.fromText(command, hasQueue: false);
      final assistantMessage = (musicCommand == null
          ? _assistantTranscript.toString().trim()
          : switch (musicCommand.action) {
              MusicAction.search => 'Buscando en YouTube.',
              MusicAction.next => 'Solicitaste la siguiente canción.',
              MusicAction.pause => 'Solicitaste pausar la música.',
              MusicAction.resume => 'Solicitaste reanudar la música.',
            });
      if (assistantMessage.isEmpty) {
        await _fail('Gemini no entregó la transcripción de su respuesta.');
        return;
      }
      final result = await _chat.persistLiveTurn(
        token: authToken,
        message: userMessage,
        reply: assistantMessage,
        conversationId: _conversationId,
      );
      if (_socket != socket) return;
      _conversationId = result.conversationId;
      final audio = _pendingAudio.takeBytes();
      _resetTurn();
      _onTurn?.call(
        userMessage,
        LiveTurnResult(
          conversationId: result.conversationId,
          emergency: result.emergency,
          reply: result.reply,
          musicCommand: result.emergency ? null : musicCommand,
        ),
      );
      if (result.emergency || audio.isEmpty || musicCommand != null) {
        _onStatus?.call(VoiceStatus.idle);
        return;
      }
      _onStatus?.call(VoiceStatus.speaking);
      await _player.startPlayer(
        fromDataBuffer: audio,
        codec: Codec.pcm16,
        sampleRate: 24000,
        numChannels: 1,
        whenFinished: () {
          if (_socket == socket) _onStatus?.call(VoiceStatus.idle);
        },
      );
    } on Object {
      if (_socket == socket) {
        await _fail(
          'No se pudo completar la respuesta de voz. Intenta de nuevo.',
        );
      }
    }
  }

  Future<void> _handleEmergency(String userMessage, String? safetyReply) async {
    final reply = safetyReply?.trim();
    if (reply == null || reply.isEmpty || _authToken == null) {
      await _fail('No se pudo preparar una respuesta segura.');
      return;
    }
    _pendingAudio.clear();
    final authToken = _authToken!;
    await _stopCapture(sendAudioEnd: false);
    final socket = _socket;
    _socket = null;
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    if (socket != null) await socket.close(WebSocketStatus.normalClosure);
    if (_player.isPlaying) await _player.stopPlayer();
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
    _literalTranscript = '';
    _assistantTranscript = StringBuffer();
    _pendingAudio.clear();
    _processingTurn = false;
    _waitingForTranscript = false;
    _musicCalls.clear();
  }
}

Uri buildGeminiLiveWebSocketUri(String accessToken) => Uri(
  scheme: 'wss',
  host: 'generativelanguage.googleapis.com',
  path: '/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained',
  queryParameters: {'access_token': accessToken},
);

Map<String, Object?> buildGeminiLiveSetupMessage({
  required String model,
  required String systemInstruction,
  List<Object?> tools = const [],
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
    if (tools.isNotEmpty) 'tools': tools,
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

// Live can deliver fragments of a word ("calen" + "dario"). Preserve
// explicit word boundaries when they recover a local calendar command.
String calendarTranscript(String merged, String literal) {
  final original = merged.trim();
  final joined = literal.trim();
  if (joined != original &&
      joined.contains(' ') &&
      original.replaceAll(RegExp(r'\s+'), '') ==
          joined.replaceAll(RegExp(r'\s+'), '') &&
      VoiceCalendar.parse(original) == null &&
      VoiceCalendar.parse(joined) != null) {
    return joined;
  }
  return original;
}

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

/// El volumen ambiental nunca prolonga la captura.
class ListeningLimit {
  Timer? _idle;
  Timer? _maximum;
  VoidCallback? _finish;

  void start(VoidCallback finish) {
    cancel();
    _finish = finish;
    _idle = Timer(const Duration(seconds: 12), _expire);
    _maximum = Timer(const Duration(seconds: 45), _expire);
  }

  void onWords() {
    if (_finish == null) return;
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 4), _expire);
  }

  void _expire() {
    final finish = _finish;
    cancel();
    finish?.call();
  }

  void cancel() {
    _finish = null;
    _idle?.cancel();
    _maximum?.cancel();
  }
}
