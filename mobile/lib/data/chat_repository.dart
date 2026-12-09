import '../models/evidence_citation.dart';
import '../services/music_service.dart';
import '../services/device_schedule.dart';
import 'api_client.dart';

class ChatReply {
  const ChatReply({
    required this.conversationId,
    required this.activeAgent,
    required this.reply,
    required this.evidence,
  });

  final String conversationId;
  final String activeAgent;
  final String reply;
  final List<EvidenceCitation> evidence;
}

class LiveSessionCredentials {
  const LiveSessionCredentials({
    required this.accessToken,
    required this.model,
    required this.systemInstruction,
    required this.expiresAt,
    this.tools = const [],
  });

  final String accessToken;
  final String model;
  final String systemInstruction;
  final DateTime expiresAt;
  final List<Object?> tools;

  factory LiveSessionCredentials.fromJson(Map<String, dynamic> json) {
    final token = json['access_token'];
    final model = json['model'];
    final instruction = json['system_instruction'];
    final expiresAt = json['expires_at'];
    final tools = json['tools'];
    if (token is! String ||
        token.isEmpty ||
        model is! String ||
        model.isEmpty ||
        instruction is! String ||
        expiresAt is! String) {
      throw const ApiException('El servidor devolvió datos de voz inválidos.');
    }
    final parsedExpiry = DateTime.tryParse(expiresAt);
    if (parsedExpiry == null) {
      throw const ApiException('El servidor devolvió una expiración inválida.');
    }
    return LiveSessionCredentials(
      accessToken: token,
      model: model,
      systemInstruction: instruction,
      expiresAt: parsedExpiry,
      tools: tools is List ? List<Object?>.of(tools) : const [],
    );
  }
}

class LiveSafetyResult {
  const LiveSafetyResult({required this.emergency, this.reply});

  final bool emergency;
  final String? reply;

  factory LiveSafetyResult.fromJson(Map<String, dynamic> json) {
    final emergency = json['emergency'];
    final reply = json['reply'];
    if (emergency is! bool || (reply != null && reply is! String)) {
      throw const ApiException(
        'El servidor devolvió una revisión de voz inválida.',
      );
    }
    return LiveSafetyResult(
      emergency: emergency,
      reply: reply is String ? reply : null,
    );
  }
}

class LiveTurnResult {
  const LiveTurnResult({
    required this.conversationId,
    required this.emergency,
    required this.reply,
    this.musicCommand,
    this.schedule,
  });

  final String conversationId;
  final bool emergency;
  final String reply;
  final MusicCommand? musicCommand;
  final DeviceSchedule? schedule;

  factory LiveTurnResult.fromJson(Map<String, dynamic> json) {
    final id = json['conversation_id'];
    final emergency = json['emergency'];
    final reply = json['reply'];
    if (id is! String || emergency is! bool || reply is! String) {
      throw const ApiException(
        'El servidor devolvió un turno de voz inválido.',
      );
    }
    return LiveTurnResult(
      conversationId: id,
      emergency: emergency,
      reply: reply,
    );
  }
}

class ChatRepository {
  const ChatRepository({required this.api});

  final ApiClient api;

  Future<ChatReply> send({
    required String token,
    required String message,
    String? conversationId,
    bool externalAiConsent = false,
  }) async {
    final body = <String, Object?>{
      'message': message,
      'conversation_id': ?conversationId,
      'external_ai_consent': externalAiConsent,
    };
    final response = await api.post('/api/v1/chat', body, token: token);

    final id = response['conversation_id'];
    final agent = response['active_agent'];
    final reply = response['reply'];
    final evidenceJson = response['evidence'] ?? const <dynamic>[];
    if (id is! String || agent is! String || reply is! String) {
      throw const ApiException(
        'El servidor devolvió una respuesta de chat inválida.',
      );
    }
    if (evidenceJson is! List) {
      throw const ApiException('El servidor devolvió citas inválidas.');
    }
    final evidence = evidenceJson
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const ApiException('El servidor devolvió una cita inválida.');
          }
          return EvidenceCitation.fromJson(item);
        })
        .toList(growable: false);

    return ChatReply(
      conversationId: id,
      activeAgent: agent,
      reply: reply,
      evidence: evidence,
    );
  }

  Future<LiveSessionCredentials> createLiveSession({
    required String token,
    required bool externalAudioConsent,
  }) async {
    final response = await api.post('/api/v1/chat/live-session', {
      'external_audio_consent': externalAudioConsent,
      'music_controls': true,
    }, token: token);
    return LiveSessionCredentials.fromJson(response);
  }

  Future<LiveSafetyResult> checkLiveSafety({
    required String token,
    required String message,
  }) async {
    final response = await api.post('/api/v1/chat/live-safety', {
      'message': message,
    }, token: token);
    return LiveSafetyResult.fromJson(response);
  }

  Future<LiveTurnResult> persistLiveTurn({
    required String token,
    required String message,
    required String reply,
    String? conversationId,
  }) async {
    final response = await api.post('/api/v1/chat/live-turn', {
      'message': message,
      'reply': reply,
      'conversation_id': ?conversationId,
    }, token: token);
    return LiveTurnResult.fromJson(response);
  }
}
