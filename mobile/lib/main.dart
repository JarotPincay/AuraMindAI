import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'core/native_sos.dart';
import 'data/api_client.dart';
import 'data/auth_repository.dart';
import 'data/chat_repository.dart';
import 'data/expenses_repository.dart';
import 'data/vitals_repository.dart';
import 'screens/auth_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/sos_screen.dart';
import 'services/gemini_live_service.dart';
import 'services/location_sync_service.dart';
import 'services/massive_spanish.dart';
import 'services/music_service.dart';
import 'services/voice_service.dart';
import 'services/wake_word_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'MASSIVE 1.1 / SLURP',
    ], await rootBundle.loadString('assets/massive/NOTICE.txt'));
  });
  await MassiveSpanish.load();
  final api = ApiClient(baseUrl: AppConfig.apiBaseUrl);
  unawaited(api.pingHealth());
  runApp(
    AuraMindApp(
      auth: AuthRepository(api: api, tokenStore: SecureTokenStore()),
      chat: ChatRepository(api: api),
      vitals: VitalsRepository(api: api),
      expenses: ExpensesRepository(api: api),
      voice: VoiceService(),
    ),
  );
}

class AuraMindApp extends StatefulWidget {
  const AuraMindApp({
    required this.auth,
    required this.chat,
    this.vitals,
    this.expenses,
    this.voice,
    this.wakeWord,
    this.liveVoice,
    this.sosService,
    this.sosStorage,
    this.musicService,
    this.locationSync,
    super.key,
  });

  final AuthRepository auth;
  final ChatRepository chat;
  final VitalsRepository? vitals;
  final ExpensesRepository? expenses;
  final VoiceService? voice;
  final WakeWordController? wakeWord;
  final GeminiLiveController? liveVoice;
  final INativeSosService? sosService;
  final SosStorage? sosStorage;
  final IMusicService? musicService;
  final ILocationSyncService? locationSync;

  @override
  State<AuraMindApp> createState() => _AuraMindAppState();
}

class _AuraMindAppState extends State<AuraMindApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  AuthResult? _session;
  bool _isRestoringSession = true;
  late final VitalsRepository _vitals;
  late final ExpensesRepository _expenses;
  late final VoiceService _voice;
  late final WakeWordController _wakeWord;
  late final GeminiLiveController _liveVoice;
  late final SosStorage _sosStorage;
  late final INativeSosService _sosService;
  late final IMusicService _music;
  late final ILocationSyncService _locationSync;

  @override
  void initState() {
    super.initState();
    _vitals = widget.vitals ?? VitalsRepository(api: widget.auth.api);
    _expenses = widget.expenses ?? ExpensesRepository(api: widget.auth.api);
    _voice = widget.voice ?? VoiceService();
    _wakeWord = widget.wakeWord ?? WakeWordService();
    _liveVoice = widget.liveVoice ?? GeminiLiveService(chat: widget.chat);
    _sosStorage = widget.sosStorage ?? SecureSosStorage();
    _sosService = widget.sosService ?? NativeSosService(storage: _sosStorage);
    _music = widget.musicService ?? MusicService();
    _locationSync = widget.locationSync ?? LocationSyncService();
    unawaited(_restoreSession());
  }

  @override
  void dispose() {
    unawaited(_liveVoice.dispose());
    super.dispose();
  }

  Future<void> _restoreSession() async {
    final session = await widget.auth.restoreSession();
    if (!mounted) return;
    setState(() {
      _session = session;
      _isRestoringSession = false;
    });
  }

  Future<void> _signOut() async {
    await widget.auth.logout();
    if (!mounted) return;
    setState(() => _session = null);
  }

  void _openOfflineSos() {
    _navigatorKey.currentState?.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SosScreen(
          sosService: _sosService,
          storage: _sosStorage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF39766A);
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'AuraMind',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seedColor),
        scaffoldBackgroundColor: const Color(0xFFF7F8F5),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
      ),
      home: _isRestoringSession
          ? const _LoadingScreen()
          : _session == null
          ? AuthScreen(
              repository: widget.auth,
              onAuthenticated: (session) {
                setState(() => _session = session);
              },
              onOpenSos: _openOfflineSos,
            )
          : ChatScreen(
              auth: _session!,
              authRepository: widget.auth,
              chat: widget.chat,
              vitals: _vitals,
              expenses: _expenses,
              voice: _voice,
              wakeWord: _wakeWord,
              liveVoice: _liveVoice,
              sosService: _sosService,
              sosStorage: _sosStorage,
              musicService: _music,
              locationSync: _locationSync,
              onSessionExpired: _signOut,
            ),
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
