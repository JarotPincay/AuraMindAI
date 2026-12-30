import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:auramind_mobile/services/device_schedule.dart';
import 'package:auramind_mobile/services/voice_calendar.dart';
import 'package:auramind_mobile/services/whatsapp_request.dart';

import 'package:auramind_mobile/data/api_client.dart';
import 'package:auramind_mobile/data/auth_repository.dart';
import 'package:auramind_mobile/data/chat_repository.dart';
import 'package:auramind_mobile/main.dart';
import 'package:auramind_mobile/services/gemini_live_service.dart';
import 'package:auramind_mobile/services/voice_service.dart';
import 'package:auramind_mobile/services/wake_word_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryTokenStore implements TokenStore {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async => token = value;

  @override
  Future<void> delete() async => token = null;
}

class _FakeVoiceService extends VoiceService {
  final spoken = <String>[];

  @override
  Future<bool> initialize({
    required VoiceStatusCallback onStatus,
    required VoiceErrorCallback onError,
  }) async {
    onStatus(VoiceStatus.idle);
    return true;
  }

  @override
  Future<void> listen({required VoiceResultCallback onResult}) async {
    onResult('Quiero conversar sobre el estrés', true);
  }

  @override
  Future<void> speak(
    String text, {
    required VoiceStatusCallback onStatus,
    required VoiceErrorCallback onError,
  }) async {
    spoken.add(text);
    onStatus(VoiceStatus.speaking);
    onStatus(VoiceStatus.idle);
  }

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> stop() async {}
}

class _FakeWakeWordController implements WakeWordController {
  int starts = 0;
  int stops = 0;
  VoidCallback? _onWakeWord;
  Object? startError;

  @override
  Future<void> start({
    required VoidCallback onWakeWord,
    required ValueChanged<Object> onError,
  }) async {
    starts++;
    final error = startError;
    if (error != null) throw error;
    _onWakeWord = onWakeWord;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  void trigger() => _onWakeWord?.call();
}

class _FakeGeminiLiveController implements GeminiLiveController {
  int sessionStarts = 0;
  int listeningStarts = 0;
  int listeningStops = 0;
  bool disposed = false;
  int closes = 0;
  bool? externalAudioConsent;
  LiveTurnCallback? _onTurn;
  late void Function(String, DeviceSchedule?) deliverSchedule;
  late bool Function() waiting;
  VoiceStatusCallback? _onStatus;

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
    sessionStarts++;
    this.externalAudioConsent = externalAudioConsent;
    _onStatus = onStatus;
    _onTurn = onTurn;
    deliverSchedule = onSchedule;
    waiting = awaitingSchedule;
  }

  @override
  Future<void> startListening() async {
    listeningStarts++;
    _onStatus?.call(VoiceStatus.listening);
  }

  @override
  Future<void> stopListening() async {
    listeningStops++;
    _onStatus?.call(VoiceStatus.idle);
  }

  @override
  Future<void> close() async {
    closes++;
    _onStatus?.call(VoiceStatus.idle);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    closes++;
  }

  void completeTurn() {
    _onTurn?.call(
      'Quiero conversar sobre el estrés',
      const LiveTurnResult(
        conversationId: '123e4567-e89b-12d3-a456-426614174000',
        emergency: false,
        reply: 'Entiendo. ¿Qué ha estado pasando últimamente?',
      ),
    );
    _onStatus?.call(VoiceStatus.idle);
  }
}

void main() {
  testWidgets('voice consent is explicit and text mode stays available', (
    tester,
  ) async {
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({
            'access_token': 'test-token',
            'token_type': 'bearer',
            'expires_in': 604800,
            'user': {'full_name': 'Usuario de prueba'},
          }),
          200,
        );
      }),
    );
    final auth = AuthRepository(api: api, tokenStore: _MemoryTokenStore());
    final liveVoice = _FakeGeminiLiveController();
    final wakeWord = _FakeWakeWordController();

    await tester.pumpWidget(
      AuraMindApp(
        auth: auth,
        chat: ChatRepository(api: api),
        liveVoice: liveVoice,
        wakeWord: wakeWord,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test@example.org',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.textContaining('enviará audio en vivo a Google Gemini'),
      findsOneWidget,
    );
    await tester.tap(find.text('Escribir por ahora'));
    await tester.pumpAndSettle();
    expect(liveVoice.sessionStarts, 0);
    expect(find.byTooltip('Dictar mensaje'), findsOneWidget);
    expect(wakeWord.starts, 0);
    api.close();
  });

  testWidgets('login opens the test chat and stores the token securely', (
    tester,
  ) async {
    final tokenStore = _MemoryTokenStore();
    final wakeWord = _FakeWakeWordController();
    final liveVoice = _FakeGeminiLiveController();
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/login');
        return http.Response(
          jsonEncode({
            'access_token': 'test-token',
            'token_type': 'bearer',
            'expires_in': 604800,
            'user': {'full_name': 'Usuario de prueba'},
          }),
          200,
        );
      }),
    );
    final auth = AuthRepository(api: api, tokenStore: tokenStore);
    final chat = ChatRepository(api: api);

    await tester.pumpWidget(
      AuraMindApp(
        auth: auth,
        chat: chat,
        wakeWord: wakeWord,
        liveVoice: liveVoice,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Inicia sesión para continuar.'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test@example.org',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(tokenStore.token, 'test-token');
    expect(find.text('Activar voz'), findsOneWidget);
    await tester.tap(find.text('Activar voz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Hola, Usuario'), findsOneWidget);
    expect(liveVoice.sessionStarts, 1);
    expect(liveVoice.externalAudioConsent, isTrue);
    expect(find.textContaining('datos ficticios'), findsOneWidget);
    await tester.tap(find.text('Prefiero escribir'));
    await tester.pump();
    expect(liveVoice.closes, 1);
    expect(wakeWord.starts, 0);
    await tester.tap(find.byIcon(Icons.logout_rounded));
    await tester.pumpAndSettle();
    expect(liveVoice.disposed, isFalse);
    expect(liveVoice.closes, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(liveVoice.disposed, isTrue);
    api.close();
  });

  testWidgets('registration requires the fictional-data acknowledgement', (
    tester,
  ) async {
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((_) async {
        fail('No se debe llamar a la API sin aceptar el aviso de beta.');
      }),
    );
    final auth = AuthRepository(api: api, tokenStore: _MemoryTokenStore());

    await tester.pumpWidget(
      AuraMindApp(
        auth: auth,
        chat: ChatRepository(api: api),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear cuenta de prueba'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Prueba');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'test@example.org',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'password123');
    await tester.ensureVisible(find.text('Crear cuenta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();

    expect(
      find.text('Confirma que usarás únicamente datos ficticios de prueba.'),
      findsOneWidget,
    );
    api.close();
  });

  testWidgets('voice transcript can be sent and the answer is spoken', (
    tester,
  ) async {
    final tokenStore = _MemoryTokenStore();
    final voice = _FakeVoiceService();
    final wakeWord = _FakeWakeWordController();
    final liveVoice = _FakeGeminiLiveController();
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'test-token',
              'token_type': 'bearer',
              'expires_in': 604800,
              'user': {'full_name': 'Usuario de prueba'},
            }),
            200,
          );
        }
        expect(request.url.path, '/api/v1/chat');
        expect(request.headers['authorization'], 'Bearer test-token');
        expect(
          jsonDecode(request.body)['message'],
          'Quiero conversar sobre el estrés',
        );
        return http.Response(
          jsonEncode({
            'conversation_id': '123e4567-e89b-12d3-a456-426614174000',
            'active_agent': 'wellness_rag',
            'reply': 'Entiendo. ¿Qué ha estado pasando últimamente?',
            'evidence': [],
          }),
          200,
        );
      }),
    );
    final auth = AuthRepository(api: api, tokenStore: tokenStore);

    await tester.pumpWidget(
      AuraMindApp(
        auth: auth,
        chat: ChatRepository(api: api),
        voice: voice,
        wakeWord: wakeWord,
        liveVoice: liveVoice,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test@example.org',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Activar voz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Prefiero escribir'));
    await tester.pump();

    await tester.tap(find.byTooltip('Dictar mensaje'));
    await tester.pumpAndSettle();
    expect(find.text('Activar dictado local'), findsOneWidget);
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Quiero conversar sobre el estrés',
    );

    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();

    expect(
      find.text('Entiendo. ¿Qué ha estado pasando últimamente?'),
      findsOneWidget,
    );
    expect(voice.spoken, ['Entiendo. ¿Qué ha estado pasando últimamente?']);
    api.close();
  });

  testWidgets('external text consent blocks then authorizes one chat session', (
    tester,
  ) async {
    final consents = <bool>[];
    final consentUpdates = <bool>[];
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/login') {
          return http.Response(
            jsonEncode({
              'access_token': 'test-token',
              'token_type': 'bearer',
              'expires_in': 604800,
              'user': {'full_name': 'Usuario de prueba'},
            }),
            200,
          );
        }
        if (request.url.path == '/api/v1/auth/consent') {
          final consent =
              (jsonDecode(request.body)
                      as Map<String, dynamic>)['consent_ai_processing']
                  as bool;
          consentUpdates.add(consent);
          return http.Response(
            jsonEncode({'consent_ai_processing': consent}),
            200,
          );
        }
        expect(request.url.path, '/api/v1/chat');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        consents.add(body['external_ai_consent'] as bool);
        if (body['external_ai_consent'] == false) {
          return http.Response(
            jsonEncode({
              'detail': {
                'code': 'external_ai_consent_required',
                'message': 'Se requiere consentimiento explícito.',
              },
            }),
            403,
          );
        }
        return http.Response(
          jsonEncode({
            'conversation_id': '123e4567-e89b-12d3-a456-426614174000',
            'active_agent': 'wellness_rag',
            'reply': 'Respuesta de prueba.',
            'evidence': [],
          }),
          200,
        );
      }),
    );
    final auth = AuthRepository(api: api, tokenStore: _MemoryTokenStore());

    await tester.pumpWidget(
      AuraMindApp(
        auth: auth,
        chat: ChatRepository(api: api),
        voice: _FakeVoiceService(),
        wakeWord: _FakeWakeWordController(),
        liveVoice: _FakeGeminiLiveController(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test@example.org',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'password123');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Escribir por ahora'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Hola, Victoria');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(consents, [false]);
    expect(find.text('Procesamiento con Google Gemini'), findsOneWidget);
    await tester.tap(find.text('No enviar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(consents, [false]);

    await tester.tap(find.byTooltip('Enviar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(consents, [false, false]);
    await tester.tap(find.text('Aceptar para esta sesión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(consents, [false, false, true]);
    expect(find.text('Respuesta de prueba.'), findsOneWidget);

    await tester.tap(find.byTooltip('Revocar consentimiento de IA'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Revocar consentimiento de IA'), findsWidgets);
    await tester.tap(find.text('Revocar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Consentimiento de IA revocado.'), findsOneWidget);
    expect(consentUpdates, [true, false]);
    api.close();
  });

  testWidgets('Victoria lee la agenda de Android y no confirma al cancelar', (
    tester,
  ) async {
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((_) async => fail('Consulta local')),
    );
    addTearDown(api.close);
    final live = _FakeGeminiLiveController();
    final voice = _FakeVoiceService();
    const channel = MethodChannel('com.auramind.auramind_mobile/calendar');
    final writes = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'agenda') {
        final start = call.arguments['start'] as int;
        return [
          {
            'title': 'Revisión de prueba',
            'start': start + 60000,
            'end': start + 120000,
            'calendar': 'Personal',
            'id': 1,
          },
        ];
      }
      if (call.method == 'calendars') {
        return [
          {'name': 'Personal', 'id': 1, 'google': true, 'account': ''},
        ];
      }
      if (call.method == 'saveAppointment') {
        writes.add(call);
        return 42;
      }
      fail('Operación inesperada');
    });
    await tester.pumpWidget(
      AuraMindApp(
        auth: AuthRepository(
          api: api,
          tokenStore: _MemoryTokenStore()..token = 'test',
        ),
        chat: ChatRepository(api: api),
        voice: voice,
        liveVoice: live,
        wakeWord: _FakeWakeWordController(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Activar voz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    const query = 'Revisa mi calendario';
    live.deliverSchedule(query, DeviceSchedule.fromText(query)!);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Revisión de prueba'), findsOneWidget);
    expect(voice.spoken.last, contains('Revisión de prueba'));
    const event = 'Agenda una reunión mañana';
    live.deliverSchedule(event, DeviceSchedule.fromText(event)!);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(voice.spoken.last, contains('hora'));
    expect(live.listeningStarts, 1);
    expect(live.waiting(), isTrue);
    live.deliverSchedule('A las tres de la tarde.', null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(voice.spoken.last, contains('Confirmas'));
    expect(voice.spoken.last, contains('3 de la tarde'));
    expect(live.listeningStarts, 2);
    live.deliverSchedule('Cancelar', null);
    await tester.pump();
    expect(voice.spoken.last, contains('No se guardó'));
    expect(live.waiting(), isFalse);
    expect(writes, isEmpty);
    const medicine = 'Agrega una medicina';
    live.deliverSchedule(medicine, VoiceCalendar.parse(medicine));
    await tester.pump();
    for (final reply in [
      'Azul',
      'A las siete de la mañana',
      'Todos los días',
    ]) {
      expect(live.waiting(), isTrue);
      live.deliverSchedule(reply, null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(writes, isEmpty);
    expect(voice.spoken.last, contains('Confirmas'));
    live.deliverSchedule('Sí', null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(writes.single.arguments['title'], 'Medicina · Azul');
    expect(writes.single.arguments['daily'], isTrue);
    expect(voice.spoken.last, contains('verifiqué'));
    expect(live.waiting(), isFalse);
  });

  testWidgets(
    'tapping the orb starts a Live turn and displays its saved reply',
    (tester) async {
      final liveVoice = _FakeGeminiLiveController();
      final wakeWord = _FakeWakeWordController();
      final api = ApiClient(
        baseUrl: 'https://test.example',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'access_token': 'test-token',
                'token_type': 'bearer',
                'expires_in': 604800,
                'user': {'full_name': 'Usuario de prueba'},
              }),
              200,
            );
          }
          fail('La voz Live no debe usar el endpoint de chat de texto.');
        }),
      );
      final auth = AuthRepository(api: api, tokenStore: _MemoryTokenStore());

      await tester.pumpWidget(
        AuraMindApp(
          auth: auth,
          chat: ChatRepository(api: api),
          wakeWord: wakeWord,
          liveVoice: liveVoice,
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'test@example.org',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'password123');
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Activar voz'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(liveVoice.sessionStarts, 1);
      expect(liveVoice.externalAudioConsent, isTrue);
      await tester.tap(find.bySemanticsLabel('Tocar para hablar con Victoria'));
      await tester.pump();
      expect(liveVoice.listeningStarts, 1);
      liveVoice.completeTurn();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Entiendo. ¿Qué ha estado pasando últimamente?'),
        findsOneWidget,
      );
      expect(wakeWord.starts, 0);
      final wakeToggle = find.widgetWithText(TextButton, 'Activar «Victoria»');
      await tester.ensureVisible(wakeToggle);
      await tester.tap(wakeToggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(wakeWord.starts, 0);
      await tester.tap(find.widgetWithText(FilledButton, 'Activar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(wakeWord.starts, 1);
      wakeWord.trigger();
      await tester.pump();
      expect(liveVoice.listeningStarts, 2);
      liveVoice.completeTurn();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(wakeWord.starts, 2);
      api.close();
    },
  );
}
