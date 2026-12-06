import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'data/api_client.dart';
import 'data/auth_repository.dart';
import 'data/chat_repository.dart';
import 'services/voice_service.dart';
import 'services/wake_word_service.dart';
import 'services/gemini_live_service.dart';
import 'screens/auth_screen.dart';
import 'screens/chat_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient(baseUrl: AppConfig.apiBaseUrl);
  runApp(
    AuraMindApp(
      auth: AuthRepository(api: api, tokenStore: SecureTokenStore()),
      chat: ChatRepository(api: api),
      voice: VoiceService(),
    ),
  );
}

class AuraMindApp extends StatefulWidget {
  const AuraMindApp({
    required this.auth,
    required this.chat,
    this.voice,
    this.wakeWord,
    this.liveVoice,
    super.key,
  });

  final AuthRepository auth;
  final ChatRepository chat;
  final VoiceService? voice;
  final WakeWordController? wakeWord;
  final GeminiLiveController? liveVoice;

  @override
  State<AuraMindApp> createState() => _AuraMindAppState();
}

class _AuraMindAppState extends State<AuraMindApp> {
  AuthResult? _session;
  bool _isRestoringSession = true;
  late final VoiceService _voice;
  late final WakeWordController _wakeWord;
  late final GeminiLiveController _liveVoice;

  @override
  void initState() {
    super.initState();
    _voice = widget.voice ?? VoiceService();
    _wakeWord = widget.wakeWord ?? WakeWordService();
    _liveVoice = widget.liveVoice ?? GeminiLiveService(chat: widget.chat);
    _restoreSession();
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

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF39766A);
    return MaterialApp(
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
            )
          : ChatScreen(
              auth: _session!,
              authRepository: widget.auth,
              chat: widget.chat,
              voice: _voice,
              wakeWord: _wakeWord,
              liveVoice: _liveVoice,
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
