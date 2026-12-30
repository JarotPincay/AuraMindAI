import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/native_sos.dart';
import '../data/api_client.dart';
import '../data/auth_repository.dart';
import '../data/chat_repository.dart';
import '../data/notes_repository.dart';
import '../services/massive_spanish.dart';
import '../data/expenses_repository.dart';
import '../data/vitals_repository.dart';
import '../models/evidence_citation.dart';
import 'records_screen.dart';
import 'medicines_tab.dart';
import 'whatsapp_screen.dart';
import '../services/whatsapp_request.dart';
import 'music_screen.dart';
import 'sos_screen.dart';
import 'wake_word_calibration_screen.dart';
import '../services/voice_service.dart';
import '../services/wake_word_service.dart';
import '../services/gemini_live_service.dart';
import '../services/location_sync_service.dart';
import '../services/music_service.dart';

import 'package:url_launcher/url_launcher.dart';

import '../services/device_schedule.dart';
import '../services/voice_calendar.dart';
import '../widgets/citation_card.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    required this.auth,
    required this.authRepository,
    required this.chat,
    required this.voice,
    required this.wakeWord,
    required this.liveVoice,
    required this.onSessionExpired,
    this.vitals,
    this.expenses,
    this.sosService,
    this.sosStorage,
    this.musicService,
    this.locationSync,
    super.key,
  });

  final AuthResult auth;
  final AuthRepository authRepository;
  final ChatRepository chat;
  final VoiceService voice;
  final WakeWordController wakeWord;
  final GeminiLiveController liveVoice;
  final VoidCallback onSessionExpired;
  final VitalsRepository? vitals;
  final ExpensesRepository? expenses;
  final INativeSosService? sosService;
  final SosStorage? sosStorage;
  final IMusicService? musicService;
  final ILocationSyncService? locationSync;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatMessage {
  const _ChatMessage({
    required this.text,
    required this.isUser,
    this.evidence = const [],
  });

  final String text;
  final bool isUser;
  final List<EvidenceCitation> evidence;
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final _messages = <_ChatMessage>[];
  String? _conversationId;
  String? _error;
  String? _voiceError;
  bool _isSending = false;
  bool _speakReplies = true;
  bool _externalTextConsentAccepted = false;
  bool _voiceDisclosureAccepted = false;
  bool _dictationDisclosureAccepted = false;
  bool _isStartingLiveSession = false;
  bool _liveConnected = false;
  bool _disposing = false;
  bool _voiceMode = true;
  bool _isForeground = true;
  bool _wakeEnabled = false;
  bool _wakeArmed = false;
  bool _wakeStarting = false;
  bool _openingMicrophone = false;
  bool _scheduleDialogOpen = false;
  VoiceCalendar? _pendingCalendar;
  Timer? _calendarTimeout;

  void _clearCalendar() {
    _calendarTimeout?.cancel();
    _pendingCalendar = null;
  }

  VoiceStatus _voiceStatus = VoiceStatus.idle;
  String _liveTranscript = '';
  bool _emergencyDetected = false;
  final _musicKey = GlobalKey<MusicScreenState>();
  String? _musicQuery;

  @override
  void dispose() {
    _clearCalendar();
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    _inputController.dispose();
    _scrollController.dispose();
    unawaited(widget.voice.dispose());
    unawaited(widget.wakeWord.stop());
    unawaited(widget.liveVoice.close());
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_enterVoiceMode());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isForeground = true;
      if (mounted && _voiceMode) {
        setState(() {
          _liveConnected = false;
          _voiceStatus = VoiceStatus.idle;
        });
        unawaited(_armWakeWord());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _isForeground = false;
      _clearCalendar();
      _liveConnected = false;
      _voiceStatus = VoiceStatus.idle;
      _wakeArmed = false;
      _musicKey.currentState?.pause();
      unawaited(_stopWakeWord());
      unawaited(widget.voice.stop());
      unawaited(widget.liveVoice.close());
    }
  }

  Future<void> _send() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || _isSending) return;
    final share = WhatsAppRequest.parse(text);
    if (share != null) {
      _inputController.clear();
      await _openWhatsApp(share);
      return;
    }
    final draft = RecordDraft.parse(text);
    if (draft != null) {
      _inputController.clear();
      await _openRecords(draft);
      return;
    }
    final command = MassiveSpanish.command(text);
    final note = NotesRepository.parse(command);
    if (note != null) {
      setState(() => _isSending = true);
      final reply = await NotesRepository(widget.auth.token).add(note);
      if (!mounted) return;
      setState(() => _isSending = false);
      if (_inputController.text.trim() == text) _inputController.clear();
      _showNoteResult(text, reply);
      return;
    }
    final schedule = DeviceSchedule.fromText(command);
    if (schedule != null) {
      setState(() {
        _inputController.clear();
        _messages.add(_ChatMessage(text: text, isUser: true));
        _messages.add(_ChatMessage(text: schedule.chatReply, isUser: false));
      });
      _scrollToLatest();
      await _showSchedule(schedule);
      return;
    }
    final spotify = MusicService.spotifySearch(text);
    if (spotify != null) {
      var opened = false;
      try {
        _musicKey.currentState?.pause();
        opened = await launchUrl(spotify, mode: LaunchMode.externalApplication);
      } on PlatformException {
        opened = false;
      }
      if (!mounted) return;
      if (opened) {
        if (_inputController.text.trim() == text) _inputController.clear();
      } else {
        _showMusicStatus('No se pudo abrir Spotify.');
      }
      return;
    }
    final music = MusicCommand.fromText(command, hasQueue: _musicQuery != null);
    if (music != null) {
      _inputController.clear();
      _applyMusicCommand(music);
      return;
    }

    setState(() {
      _isSending = true;
      _error = null;
    });
    try {
      final response = await _sendWithExternalConsent(text);
      if (response == null) return;
      if (!mounted) return;
      setState(() {
        _conversationId = response.conversationId;
        _messages.add(_ChatMessage(text: text, isUser: true));
        _messages.add(
          _ChatMessage(
            text: response.reply,
            isUser: false,
            evidence: response.evidence,
          ),
        );
        _inputController.clear();
      });
      _scrollToLatest();
      if (_speakReplies) {
        await widget.voice.speak(
          response.reply,
          onStatus: _setVoiceStatus,
          onError: _setVoiceError,
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _error = error.message;
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<ChatReply?> _sendWithExternalConsent(String text) async {
    try {
      return await widget.chat.send(
        token: widget.auth.token,
        message: text,
        conversationId: _conversationId,
        externalAiConsent: _externalTextConsentAccepted,
      );
    } on ApiException catch (error) {
      if (!error.requiresExternalAiConsent || _externalTextConsentAccepted) {
        rethrow;
      }
      if (!await _showExternalTextConsent()) return null;
      if (!mounted) return null;
      await widget.authRepository.setAiProcessingConsent(
        token: widget.auth.token,
        consent: true,
      );
      if (!mounted) return null;
      setState(() => _externalTextConsentAccepted = true);
      return widget.chat.send(
        token: widget.auth.token,
        message: text,
        conversationId: _conversationId,
        externalAiConsent: true,
      );
    }
  }

  Future<bool> _showExternalTextConsent() async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Procesamiento con Google Gemini'),
            content: const Text(
              'Si aceptas, los mensajes de texto que envíes durante esta sesión '
              'se compartirán con Google Gemini para generar respuestas y '
              'AuraMind los guardará en tu conversación. Google procesa el '
              'contenido según sus condiciones. Usa únicamente datos ficticios '
              'de prueba y no compartas información sensible. Si no aceptas, '
              'el mensaje no se enviará a Gemini. Al cerrar la app, volveremos '
              'a preguntarte.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No enviar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Aceptar para esta sesión'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _revokeExternalTextConsent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revocar consentimiento de IA'),
        content: const Text(
          'AuraMind dejará de permitir que tus mensajes de texto se procesen '
          'con Google Gemini. Para volver a usar el chat externo tendrás que '
          'aceptar otra vez. La voz Live solicita consentimiento por separado '
          'en cada sesión.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revocar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.authRepository.setAiProcessingConsent(
        token: widget.auth.token,
        consent: false,
      );
      if (!mounted) return;
      setState(() => _externalTextConsentAccepted = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Consentimiento de IA revocado.')),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        widget.onSessionExpired();
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _toggleListening() async {
    if (_voiceMode) {
      await _toggleGeminiLiveListening();
      return;
    }
    if (_voiceStatus == VoiceStatus.listening) {
      await widget.voice.stopListening();
      return;
    }
    if (_isSending) return;

    if (!_dictationDisclosureAccepted && !await _showDictationDisclosure()) {
      return;
    }

    setState(() => _voiceError = null);
    try {
      final available = await widget.voice.initialize(
        onStatus: _setVoiceStatus,
        onError: _handleVoiceError,
      );
      if (!mounted) return;
      if (!available) {
        _setVoiceError(
          'El reconocimiento local en español no está disponible. Puedes escribir.',
        );
        return;
      }
      await widget.voice.listen(
        onResult: (transcript, isFinal) {
          if (!mounted) return;
          setState(() {
            _inputController.value = TextEditingValue(
              text: transcript,
              selection: TextSelection.collapsed(offset: transcript.length),
            );
          });
          if (isFinal) _setVoiceStatus(VoiceStatus.idle);
        },
      );
    } on PlatformException catch (error) {
      _setVoiceError(_voiceFailureMessage(error));
    } on StateError catch (error) {
      _setVoiceError(error.message);
    }
  }

  Future<void> _enterVoiceMode() async {
    if (!_voiceDisclosureAccepted && !await _showVoiceDisclosure()) {
      if (mounted) setState(() => _voiceMode = false);
      return;
    }
    if (!mounted) return;
    setState(() => _voiceMode = true);
    await _prepareGeminiLiveSession();
    await _armWakeWord();
  }

  Future<void> _toggleWakeWord() async {
    if (_wakeEnabled) {
      setState(() => _wakeEnabled = false);
      await _stopWakeWord();
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Activar «Victoria»'),
        content: const Text(
          'Mientras este chat esté visible en modo voz, el teléfono escucha '
          'localmente la palabra Victoria. El audio se envía a Gemini solo '
          'después de que se detecta la palabra y el orb indica «Te escucho». '
          'Puedes desactivar la escucha en cualquier momento.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Activar'),
          ),
        ],
      ),
    );
    if (!mounted || accepted != true || !_voiceMode) return;
    setState(() => _wakeEnabled = true);
    await _armWakeWord();
  }

  bool get _canArmWakeWord =>
      mounted &&
      _wakeEnabled &&
      _voiceDisclosureAccepted &&
      _voiceMode &&
      _isForeground &&
      !_openingMicrophone &&
      !_scheduleDialogOpen &&
      _pendingCalendar == null &&
      _voiceStatus == VoiceStatus.idle;

  Future<void> _armWakeWord() async {
    if (!_canArmWakeWord || _wakeArmed || _wakeStarting) return;
    setState(() => _wakeStarting = true);
    try {
      await widget.wakeWord.start(
        onWakeWord: () {
          if (_canArmWakeWord) unawaited(_toggleGeminiLiveListening());
        },
        onError: (_) => unawaited(_reportWakeError()),
      );
      if (_canArmWakeWord) {
        setState(() => _wakeArmed = true);
      } else {
        await _stopWakeWord();
      }
    } on Object {
      if (_canArmWakeWord) await _reportWakeError();
    } finally {
      if (mounted) setState(() => _wakeStarting = false);
    }
  }

  Future<void> _stopWakeWord() async {
    if (mounted && _wakeArmed) setState(() => _wakeArmed = false);
    await widget.wakeWord.stop();
  }

  Future<void> _reportWakeError() async {
    if (!mounted) return;
    setState(() => _wakeEnabled = false);
    await _stopWakeWord();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'No se pudo activar «Victoria». Puedes seguir usando el orb.',
        ),
      ),
    );
  }

  Future<bool> _showVoiceDisclosure() async {
    if (!mounted) return false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Activar la conversación por voz'),
        content: const Text(
          'Al tocar el orb, el micrófono enviará audio en vivo a Google Gemini '
          'para entenderte y responderte con voz. Al agendar o registrar medicinas, '
          'el micrófono se reabre para escuchar cada respuesta. Di «cancelar» para salir. '
          'AuraMind no guarda audio '
          'crudo; guarda las transcripciones y respuestas en tu conversación. '
          'Google procesa el audio según sus condiciones. Usa únicamente datos '
          'ficticios en esta beta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Escribir por ahora'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Activar voz'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      setState(() => _voiceDisclosureAccepted = true);
    }
    return accepted == true;
  }

  Future<bool> _showDictationDisclosure() async {
    if (!mounted) return false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Activar dictado local'),
        content: const Text(
          'El teléfono transcribe tu voz localmente. AuraMind envía y guarda '
          'solo el texto transcrito cuando lo envías. Usa datos ficticios en '
          'esta beta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      setState(() => _dictationDisclosureAccepted = true);
    }
    return accepted == true;
  }

  Future<bool> _prepareGeminiLiveSession() async {
    if (!mounted || !_voiceMode || !_isForeground) return false;
    if (_liveConnected) return true;
    if (_isStartingLiveSession) return false;

    setState(() {
      _isStartingLiveSession = true;
      _voiceError = null;
    });
    try {
      await widget.liveVoice.startSession(
        authToken: widget.auth.token,
        externalAudioConsent: _voiceDisclosureAccepted,
        conversationId: _conversationId,
        onStatus: _setVoiceStatus,
        onTranscript: (transcript) {
          if (mounted) setState(() => _liveTranscript = transcript);
        },
        onTurn: _handleLiveTurn,
        awaitingSchedule: () => _pendingCalendar != null,
        onSchedule: _onVoiceSchedule,
        onWhatsApp: (share) {
          if (mounted && _isForeground && _voiceMode) {
            unawaited(_openWhatsApp(share));
          }
        },
        onNote: (request, reply) {
          if (!mounted || !_isForeground || !_voiceMode) return;
          _showNoteResult(request, reply);
          unawaited(
            widget.voice.speak(
              reply,
              onStatus: _setVoiceStatus,
              onError: _setVoiceError,
            ),
          );
        },
        onError: _handleLiveError,
      );
      if (!mounted || !_voiceMode || !_isForeground) {
        await widget.liveVoice.close();
        return false;
      }
      setState(() {
        _liveConnected = true;
        _voiceError = null;
      });
      return true;
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        widget.onSessionExpired();
      } else if (mounted) {
        _setVoiceError(error.message);
      }
    } on PlatformException catch (error) {
      if (mounted) _setVoiceError(_voiceFailureMessage(error));
    } on StateError catch (error) {
      if (mounted) _setVoiceError(error.message);
    } on SocketException {
      if (mounted) {
        _setVoiceError('No se pudo conectar con Gemini Live. Revisa internet.');
      }
    } on TimeoutException {
      if (mounted) {
        _setVoiceError(
          'Gemini Live tardó demasiado en iniciar. Intenta de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _isStartingLiveSession = false);
    }
    return false;
  }

  Future<void> _toggleGeminiLiveListening() async {
    if (_openingMicrophone ||
        _scheduleDialogOpen ||
        !_isForeground ||
        !_voiceMode) {
      return;
    }
    if (_voiceStatus == VoiceStatus.listening) {
      try {
        await widget.liveVoice.stopListening();
        if (mounted) setState(() => _voiceStatus = VoiceStatus.idle);
      } on Object catch (error) {
        _handleLiveError('No se pudo detener el micrófono: $error');
      }
      return;
    }
    if (_isSending || _isStartingLiveSession) return;
    if (!_voiceDisclosureAccepted && !await _showVoiceDisclosure()) return;

    _openingMicrophone = true;
    setState(() => _voiceError = null);
    try {
      await _stopWakeWord();
      final ready = await _prepareGeminiLiveSession();
      if (!ready || !mounted || !_voiceMode || !_isForeground) return;
      await widget.liveVoice.startListening();
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        widget.onSessionExpired();
      } else {
        _handleLiveError(error.message);
      }
    } on StateError catch (error) {
      _handleLiveError(error.message);
    } on PlatformException catch (error) {
      _handleLiveError(_voiceFailureMessage(error));
    } finally {
      _openingMicrophone = false;
      if (mounted) setState(() {});
      unawaited(_armWakeWord());
    }
  }

  Future<void> _switchConversationMode() async {
    _clearCalendar();
    if (_voiceMode) {
      setState(() {
        _voiceMode = false;
        _liveConnected = false;
        _liveTranscript = '';
        _voiceError = null;
        _voiceStatus = VoiceStatus.idle;
      });
      await _stopWakeWord();
      await widget.voice.stop();
      await widget.liveVoice.close();
      return;
    }
    await _enterVoiceMode();
  }

  Future<void> _openWakeWordCalibration() async {
    await _pauseAudioBeforeRoute();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const WakeWordCalibrationScreen(),
      ),
    );
  }

  Future<void> _openSos() async {
    await _pauseAudioBeforeRoute();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SosScreen(
          sosService: widget.sosService,
          storage: widget.sosStorage,
        ),
      ),
    );
  }

  Future<void> _openRecords([
    RecordDraft? draft,
    bool medicines = false,
  ]) async {
    await _pauseAudioBeforeRoute();
    if (!mounted) return;
    final vitalsRepo =
        widget.vitals ?? VitalsRepository(api: widget.authRepository.api);
    final expensesRepo =
        widget.expenses ?? ExpensesRepository(api: widget.authRepository.api);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => RecordsScreen(
          draft: draft,
          openMedicines: medicines,
          token: widget.auth.token,
          vitalsRepository: vitalsRepo,
          expensesRepository: expensesRepo,
          onSessionExpired: widget.onSessionExpired,
        ),
      ),
    );
  }

  Future<void> _openWhatsApp([WhatsAppRequest? request]) async {
    await _pauseAudioBeforeRoute();
    if (!mounted || !_isForeground) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => WhatsAppScreen(request: request)),
    );
  }

  Future<void> _pauseAudioBeforeRoute() async {
    _clearCalendar();
    _musicKey.currentState?.pause();
    setState(() {
      _voiceMode = false;
      _liveConnected = false;
      _liveTranscript = '';
      _voiceError = null;
      _voiceStatus = VoiceStatus.idle;
    });
    await _stopWakeWord();
    await widget.voice.stop();
    await widget.liveVoice.close();
  }

  void _applyMusicCommand(MusicCommand command) {
    if (!mounted || !_isForeground) return;
    final player = _musicKey.currentState;
    switch (command.action) {
      case MusicAction.search:
        setState(() => _musicQuery = command.query);
      case MusicAction.next:
        if (player?.next() != true) {
          _showMusicStatus(
            'No hay otra canción en la cola. Pide una canción o un artista.',
          );
        }
      case MusicAction.pause:
        if (player?.pause() != true) {
          _showMusicStatus('No hay música reproduciéndose.');
        }
      case MusicAction.resume:
        if (player?.resume() != true) {
          _showMusicStatus('Primero elige una canción.');
        }
    }
  }

  void _showMusicStatus(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _onVoiceSchedule(String text, DeviceSchedule? schedule) {
    if (!mounted || !_isForeground || !_voiceMode) return;
    setState(() {
      _messages.add(_ChatMessage(text: text, isUser: true));
      _liveTranscript = text;
    });
    if (schedule != null && schedule.kind != ScheduleKind.appointment) {
      if (!schedule.isAgenda &&
          !schedule.hasTime &&
          schedule.timeChoices.isEmpty &&
          schedule.kind != ScheduleKind.medicines) {
        _calendarFeedback(schedule.chatReply);
        return;
      }
      unawaited(_showSchedule(schedule));
      return;
    }
    if (schedule != null) {
      _pendingCalendar = VoiceCalendar(schedule, text);
    } else {
      _pendingCalendar?.answer(text);
    }
    final draft = _pendingCalendar;
    if (draft != null) unawaited(_advanceCalendar(draft));
  }

  Future<void> _advanceCalendar(VoiceCalendar draft) async {
    _calendarTimeout?.cancel();
    _scheduleDialogOpen = true;
    bool resume = false;
    try {
      await _stopWakeWord();
      if (!mounted || _pendingCalendar != draft) return;
      if (draft.cancelled || ++draft.attempts > 10) {
        _clearCalendar();
        _calendarFeedback('Cancelado. No se guardó el evento.');
        return;
      }
      final missing = draft.missing(DateTime.now());
      if (missing == null) {
        draft.calendars ??= await DeviceSchedule.writableCalendars();
        if (!mounted || _pendingCalendar != draft) return;
        if (draft.calendars!.isEmpty) {
          _clearCalendar();
          _calendarFeedback(
            'No encontré un calendario visible y editable en Android. No guardé nada.',
          );
          return;
        }
        if (draft.confirmed) {
          _clearCalendar();
          final id = await draft.event.saveAppointment(
            draft.chosen!['id'] as int,
            draft.start!,
          );
          if (mounted && _voiceMode && _isForeground) {
            _calendarFeedback(
              'Guardé y verifiqué ${draft.event.title} para el ${spokenDate(draft.start!)}${draft.daily == true ? ", con repetición diaria" : ""}.',
              id: id,
            );
          }
          return;
        }
      }
      final question = missing ?? draft.calendarQuestion();
      setState(() {
        _liveTranscript = question;
        _messages.add(_ChatMessage(text: question, isUser: false));
      });
      if (_speakReplies) {
        bool failed = false;
        await widget.voice.speak(
          question,
          onStatus: _setVoiceStatus,
          onError: (message) {
            failed = true;
            _setVoiceError(message);
          },
        );
        resume = !failed;
      }
      if (_pendingCalendar != draft || !mounted) return;
      _calendarTimeout = Timer(const Duration(minutes: 2), () {
        if (mounted && _pendingCalendar == draft) {
          _clearCalendar();
          setState(
            () =>
                _liveTranscript = 'Solicitud vencida. No se guardó el evento.',
          );
          unawaited(_armWakeWord());
        }
      });
    } on PlatformException catch (error) {
      _clearCalendar();
      _calendarFeedback(
        error.message ?? 'No pude verificar el calendario. Revisa la agenda antes de repetirlo.',
      );
    } finally {
      _scheduleDialogOpen = false;
      if (mounted) unawaited(_armWakeWord());
    }
    if (mounted &&
        resume &&
        _pendingCalendar == draft &&
        _voiceMode &&
        _isForeground &&
        _voiceStatus != VoiceStatus.listening) {
      await _toggleGeminiLiveListening();
    }
  }

  void _calendarFeedback(String message, {int? id}) {
    if (!mounted) return;
    setState(() {
      _messages.add(_ChatMessage(text: message, isUser: false));
      if (_voiceMode) _liveTranscript = message;
    });
    _scrollToLatest();
    if (id != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: 'Abrir',
            onPressed: () => openCalendarEvent(context, id),
          ),
        ),
      );
    }
    if (_voiceMode && _isForeground && _speakReplies) {
      unawaited(
        widget.voice.speak(
          message,
          onStatus: _setVoiceStatus,
          onError: _setVoiceError,
        ),
      );
    }
  }

  Future<void> _showSchedule(DeviceSchedule schedule) async {
    if (schedule.kind == ScheduleKind.medicines) {
      await _openRecords(null, true);
      return;
    }
    if (!mounted ||
        !_isForeground ||
        _scheduleDialogOpen ||
        (!schedule.hasTime &&
            schedule.pendingDay == null &&
            schedule.timeChoices.isEmpty)) {
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      _showMusicStatus(
        'El reloj y el calendario están disponibles en Android.',
      );
      return;
    }
    _scheduleDialogOpen = true;
    try {
      await _stopWakeWord();
      if (!mounted || !_isForeground) return;
      if (schedule.isAgenda) {
        await _viewAgenda(schedule);
        return;
      }
      if (schedule.kind == ScheduleKind.appointment) {
        await _chooseCalendar(schedule);
        return;
      }
      final alarm = schedule.kind == ScheduleKind.alarm;
      final date = alarm ? await _chooseTime(schedule) : null;
      if (!mounted || !_isForeground || (alarm && date == null)) return;
      final seconds = schedule.seconds ?? 0;
      final details = date != null
          ? _agendaDateTime(date)
          : seconds % 60 == 0
          ? '${seconds ~/ 60} min'
          : '$seconds s';
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(alarm ? 'Alarma' : 'Temporizador'),
          content: Text('${schedule.title}\n$details'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enviar al reloj'),
            ),
          ],
        ),
      );
      if (accepted == true && mounted && _isForeground) {
        await schedule.openAndroid(alarmTime: date);
        if (mounted) {
          _showMusicStatus('Solicitud enviada al reloj de Android.');
        }
      }
    } on PlatformException catch (error) {
      if (mounted) {
        _calendarFeedback(
          error.message ?? 'No pude verificar la operación en Android.',
        );
      }
    } finally {
      _scheduleDialogOpen = false;
      if (mounted) unawaited(_armWakeWord());
    }
  }

  Future<DateTime?> _chooseTime(DeviceSchedule schedule) async {
    final day = schedule.pendingDay;
    if (day != null) {
      final time = await showTimePicker(
        context: context,
        helpText: MaterialLocalizations.of(context).formatFullDate(day),
        initialTime: TimeOfDay.now(),
      );
      if (!mounted || time == null) return null;
      final start = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
      if (!start.isAfter(DateTime.now())) {
        _showMusicStatus('Esa hora ya pasó. Vuelve a pedir una hora futura.');
        return null;
      }
      return start;
    }
    final date =
        schedule.start ??
        await showDialog<DateTime>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('¿Es a. m. o p. m.?'),
            children: [
              for (final choice in schedule.timeChoices)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, choice),
                  child: Text(
                    '${_agendaDateTime(choice)} · ${choice.hour < 12 ? 'a. m.' : 'p. m.'}',
                  ),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        );
    return date;
  }

  Future<void> _chooseCalendar(DeviceSchedule schedule) async {
    final date = await _chooseTime(schedule);
    if (!mounted) return;
    if (date == null) {
      _calendarFeedback('No se guardó la cita.');
      return;
    }
    final saved = await confirmCalendar(context, schedule, date);
    if (!mounted) return;
    if (saved == null) {
      _calendarFeedback('Cancelado. No se guardó el evento.');
      return;
    }
    _calendarFeedback(
      'Verifiqué “${schedule.title}” en el calendario de Android ${saved.name}, ${calendarDate(date)}.',
      id: saved.id,
    );
  }

  Future<void> _viewAgenda(DeviceSchedule schedule) async {
    final events = await schedule.loadAgenda();
    if (!mounted) return;
    final entries = <Widget>[];
    final summary = <String>[];
    for (final event in events) {
      if (schedule.medicine &&
          !(event['title'] as String).startsWith(
            DeviceSchedule.medicinePrefix,
          )) {
        continue;
      }
      final allDay = event['allDay'] == true;
      final date = _agendaDate(event['start'] as int, allDay);
      final end = _agendaDate(event['end'] as int, allDay);
      if (!date.isBefore(schedule.end!) ||
          (date.isBefore(schedule.start!) && !end.isAfter(schedule.start!))) {
        continue;
      }
      summary.add('${event["title"]}, el ${spokenDate(date, allDay: allDay)}');
      entries.add(
        ListTile(
          onTap: () => openCalendarEvent(context, event['id'] as int),
          title: Text(event['title'] as String),
          subtitle: Text(
            '${_agendaDateTime(date, allDay: allDay)} · ${event['calendar']}',
          ),
        ),
      );
    }
    _calendarFeedback(
      entries.isEmpty
          ? '${schedule.title}. No hay ${schedule.medicine ? "tomas de AuraMind" : "eventos"} en los calendarios visibles.'
          : '${schedule.title}. ${entries.length} ${entries.length == 1 ? "evento" : "eventos"}. ${summary.join(". ")}.',
    );
    if (_voiceMode) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(schedule.title),
        scrollable: true,
        content: SizedBox(
          width: double.maxFinite,
          child: entries.isEmpty
              ? const Text(
                  'No hay eventos en tus calendarios visibles para este período.',
                )
              : Column(mainAxisSize: MainAxisSize.min, children: entries),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  DateTime _agendaDate(int milliseconds, bool allDay) {
    final date = DateTime.fromMillisecondsSinceEpoch(
      milliseconds,
      isUtc: allDay,
    );
    return allDay ? DateTime(date.year, date.month, date.day) : date;
  }

  String _agendaDateTime(DateTime date, {bool allDay = false}) =>
      calendarDate(date, allDay: allDay);

  void _handleVoiceError(String message) {
    _setVoiceError(message);
  }

  void _showNoteResult(String request, String reply) {
    setState(() {
      _liveTranscript = _voiceMode ? reply : '';
      _messages.add(_ChatMessage(text: request, isUser: true));
      _messages.add(_ChatMessage(text: reply, isUser: false));
    });
    _scrollToLatest();
  }

  void _handleLiveTurn(String userMessage, LiveTurnResult result) {
    if (!mounted) return;
    if (result.emergency) _clearCalendar();
    final schedule = result.emergency ? null : result.schedule;
    final music = result.emergency || schedule != null
        ? null
        : result.musicCommand ??
              MusicCommand.fromText(userMessage, hasQueue: _musicQuery != null);
    setState(() {
      _conversationId = result.conversationId;
      _messages.add(_ChatMessage(text: userMessage, isUser: true));
      _messages.add(
        _ChatMessage(
          text: music?.action == MusicAction.search
              ? 'Buscando en YouTube.'
              : result.reply,
          isUser: false,
        ),
      );
      _liveTranscript = '';
      if (result.emergency) _emergencyDetected = true;
    });
    _scrollToLatest();
    if (schedule != null) {
      unawaited(_showSchedule(schedule));
      return;
    }
    if (music != null) {
      _applyMusicCommand(music);
      return;
    }
    if (result.emergency) {
      _musicKey.currentState?.pause();
      unawaited(
        widget.voice.speak(
          result.reply,
          onStatus: _setVoiceStatus,
          onError: _setVoiceError,
        ),
      );
    }
  }

  void _handleLiveError(String message) {
    if (!mounted) return;
    setState(() {
      _liveConnected = false;
      _voiceError = message;
      _voiceStatus = VoiceStatus.error;
    });
  }

  String _voiceFailureMessage(PlatformException error) {
    if (error.code == 'PERMISSION_DENIED' || error.code == 'error_permission') {
      return 'Falta permiso para usar el micrófono. Puedes escribir el mensaje.';
    }
    return 'No se pudo iniciar el micrófono local. Revisa los permisos o escribe.';
  }

  void _setVoiceStatus(VoiceStatus status) {
    if (_disposing || !mounted) return;
    setState(() => _voiceStatus = status);
    if (status == VoiceStatus.idle) unawaited(_armWakeWord());
    if (status == VoiceStatus.speaking) unawaited(_stopWakeWord());
  }

  int get _musicVolumePercent {
    if (!_voiceMode || !_isForeground) return 100;
    if (_openingMicrophone ||
        _voiceStatus == VoiceStatus.listening ||
        _voiceStatus == VoiceStatus.speaking) {
      return 15;
    }
    return _wakeArmed || _wakeStarting ? 35 : 100;
  }

  void _setVoiceError(String message) {
    if (!mounted) return;
    setState(() {
      _voiceError = message;
      _voiceStatus = VoiceStatus.error;
    });
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Victoria · AuraMind'),
        backgroundColor: _voiceMode ? const Color(0xFF090719) : null,
        foregroundColor: _voiceMode ? Colors.white : null,
        actions: [
          IconButton(
            tooltip: 'Emergencia SOS',
            onPressed: _openSos,
            icon: Icon(Icons.sos_rounded, color: colors.error),
          ),
          IconButton(
            tooltip: 'Calibrar “Victoria”',
            onPressed: _isSending ? null : _openWakeWordCalibration,
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            tooltip: 'Salud, gastos y notas',
            onPressed: _openRecords,
            icon: const Icon(Icons.assignment_outlined),
          ),
          IconButton(
            tooltip: 'Revocar consentimiento de IA',
            onPressed: _isSending ? null : _revokeExternalTextConsent,
            icon: const Icon(Icons.privacy_tip_outlined),
          ),
          IconButton(
            tooltip: _voiceMode ? 'Escribir' : 'Volver a voz',
            onPressed: _switchConversationMode,
            icon: Icon(
              _voiceMode ? Icons.keyboard_rounded : Icons.graphic_eq_rounded,
            ),
          ),
          IconButton(
            tooltip: _speakReplies ? 'Silenciar respuestas' : 'Leer respuestas',
            onPressed: () => setState(() => _speakReplies = !_speakReplies),
            icon: Icon(
              _speakReplies
                  ? Icons.volume_up_rounded
                  : Icons.volume_off_rounded,
            ),
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: widget.onSessionExpired,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      backgroundColor: _voiceMode ? const Color(0xFF090719) : null,
      body: Column(
        children: [
          if (_musicQuery case final query?)
            Expanded(
              child: MusicScreen(
                key: _musicKey,
                api: widget.authRepository.api,
                token: widget.auth.token,
                query: query,
                volumePercent: _musicVolumePercent,
                onAlternative: () {
                  if (!_voiceMode ||
                      !_isForeground ||
                      _openingMicrophone ||
                      _voiceStatus != VoiceStatus.idle ||
                      _emergencyDetected) {
                    return;
                  }
                  unawaited(
                    widget.voice.speak(
                      'No puedo reproducir ese vídeo aquí. Buscaré otra versión.',
                      onStatus: _setVoiceStatus,
                      onError: (_) {},
                    ),
                  );
                },
                onClose: () => setState(() => _musicQuery = null),
              ),
            ),
          Expanded(
            child: _voiceMode
                ? _buildVoiceBody(colors)
                : _buildTextBody(colors),
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceBody(ColorScheme colors) {
    final firstName = widget.auth.fullName.trim().split(RegExp(r'\s+')).first;
    final latestReply = _messages.lastWhere(
      (message) => !message.isUser,
      orElse: () => const _ChatMessage(text: '', isUser: false),
    );
    final prompt = _voiceError != null
        ? 'La conexión necesita atención'
        : _voiceStatus == VoiceStatus.listening
        ? 'Te escucho'
        : _voiceStatus == VoiceStatus.speaking
        ? 'Victoria te responde'
        : _isSending
        ? 'Estoy pensando…'
        : _isStartingLiveSession
        ? 'Conectando con Gemini Live…'
        : _wakeArmed
        ? 'Di «Victoria» o toca el orb'
        : _liveConnected
        ? 'Toca el orb para conversar'
        : 'Activa la voz para conversar con Victoria';

    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    firstName.isEmpty ? 'Hola' : 'Hola, $firstName',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _messages.isEmpty
                        ? 'Qué gusto saber de ti otra vez.'
                        : 'Aquí estoy contigo.',
                    style: Theme.of(context).textTheme.bodyLarge
                        ?.copyWith(color: const Color(0xFFB7B5CA)),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 36),
                  Semantics(
                    button: true,
                    label: 'Tocar para hablar con Victoria',
                    child: GestureDetector(
                      onTap: _isSending
                          ? null
                          : () => unawaited(_toggleGeminiLiveListening()),
                      child: _VictoriaOrb(
                        active:
                            _voiceStatus == VoiceStatus.listening ||
                            _voiceStatus == VoiceStatus.speaking ||
                            _isSending,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    prompt,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: const Color(0xFFE2DFFF),
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (defaultTargetPlatform == TargetPlatform.android)
                    TextButton(
                      onPressed: _wakeStarting ? null : _toggleWakeWord,
                      child: Text(
                        _wakeStarting
                            ? 'Preparando detección local…'
                            : _wakeEnabled
                            ? 'Desactivar «Victoria»'
                            : 'Activar «Victoria»',
                      ),
                    ),
                  if (_liveTranscript.isNotEmpty &&
                      _liveTranscript != latestReply.text) ...[
                    const SizedBox(height: 12),
                    Text(
                      _liveTranscript,
                      style: const TextStyle(
                        color: Color(0xFFB7B5CA),
                        fontStyle: FontStyle.italic,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  if (_emergencyDetected) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _openSos,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.error,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 14,
                        ),
                      ),
                      icon: const Icon(Icons.sos_rounded, size: 20),
                      label: const Text(
                        'Abrir SOS ahora',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                  if (_voiceError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _voiceError!,
                      style: TextStyle(color: colors.error),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => unawaited(_toggleGeminiLiveListening()),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Reintentar Gemini Live'),
                    ),
                    TextButton.icon(
                      onPressed: () => unawaited(_openWakeWordCalibration()),
                      icon: const Icon(Icons.tune_rounded),
                      label: const Text('Calibrar “Victoria” en este teléfono'),
                    ),
                  ],
                  if (latestReply.text.isNotEmpty) ...[
                    const SizedBox(height: 28),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF17132B),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFF342A59)),
                      ),
                      child: Text(
                        latestReply.text,
                        style: const TextStyle(
                          color: Color(0xFFE8E5F5),
                          height: 1.4,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                '$_error No se reenvió automáticamente.',
                style: TextStyle(color: colors.error),
                textAlign: TextAlign.center,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: _switchConversationMode,
                  icon: const Icon(Icons.keyboard_rounded),
                  label: const Text('Prefiero escribir'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB7B5CA),
                  ),
                ),
                const Text(
                  'Solo datos ficticios en esta beta.',
                  style: TextStyle(color: Color(0xFF89869F), fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextBody(ColorScheme colors) {
    return Column(
      children: [
        Expanded(
          child: _messages.isEmpty
              ? _WelcomePanel(name: widget.auth.fullName)
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) =>
                      _MessageBubble(message: _messages[index]),
                ),
        ),
        if (_isSending)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Conectando… el servicio puede tardar en despertar. '
                    'No cierres la app.',
                  ),
                ),
              ],
            ),
          ),
        if (_error != null)
          Container(
            width: double.infinity,
            color: colors.errorContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              '$_error No se reenvió automáticamente.',
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
        if (_voiceStatus == VoiceStatus.listening)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Te escucho. Puedes corregir la transcripción antes de enviarla.',
              ),
            ),
          ),
        if (_voiceStatus == VoiceStatus.speaking)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Victoria está respondiendo en voz alta.'),
            ),
          ),
        if (_voiceError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_voiceError!, style: TextStyle(color: colors.error)),
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (defaultTargetPlatform == TargetPlatform.android)
                  IconButton(
                    tooltip: 'Compartir por WhatsApp',
                    onPressed: _isSending ? null : _openWhatsApp,
                    icon: const Icon(Icons.share_outlined),
                  ),
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'Escribe tu mensaje (usa datos ficticios)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(24)),
                      ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: _voiceStatus == VoiceStatus.listening
                      ? 'Detener micrófono'
                      : 'Dictar mensaje',
                  onPressed: _isSending ? null : _toggleListening,
                  icon: Icon(
                    _voiceStatus == VoiceStatus.listening
                        ? Icons.stop_rounded
                        : Icons.mic_rounded,
                  ),
                ),
                const SizedBox(width: 4),
                IconButton.filled(
                  tooltip: 'Enviar',
                  onPressed: _isSending ? null : _send,
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final trimmedName = name.trim();
    final firstName = trimmedName.isEmpty
        ? ''
        : trimmedName.split(RegExp(r'\s+')).first;
    final displayName = firstName.isEmpty ? 'Hola' : 'Hola, $firstName';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 42,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              displayName,
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Soy Victoria, una asistente de IA. Puedes hablar conmigo o '
              'escribir. Este es un entorno de prueba: no compartas datos reales '
              'de salud.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _VictoriaOrb extends StatefulWidget {
  const _VictoriaOrb({required this.active});

  final bool active;

  @override
  State<_VictoriaOrb> createState() => _VictoriaOrbState();
}

class _VictoriaOrbState extends State<_VictoriaOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.active ? 1100 : 2400),
  )..repeat(reverse: true);

  @override
  void didUpdateWidget(covariant _VictoriaOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _pulse.duration = Duration(milliseconds: widget.active ? 1100 : 2400);
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glow = widget.active
        ? const Color(0xFFBC67FF)
        : const Color(0xFF754BFF);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) => Transform.scale(
        scale: 0.97 + _pulse.value * (widget.active ? 0.055 : 0.025),
        child: child,
      ),
      child: Container(
        width: 232,
        height: 232,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: glow.withValues(alpha: 0.42),
              blurRadius: widget.active ? 70 : 52,
              spreadRadius: 4,
            ),
          ],
        ),
        child: ClipOval(
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(-0.2, -0.3),
                      radius: 0.9,
                      colors: [
                        Color(0xFFF9E6FF),
                        Color(0xFF9E6BFF),
                        Color(0xFF5313D8),
                        Color(0xFF130B39),
                      ],
                      stops: [0, 0.18, 0.56, 1],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: -20,
                right: 38,
                top: 76,
                height: 66,
                child: Transform.rotate(
                  angle: -0.18,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(80),
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFF35E9FF).withValues(alpha: 0.15),
                          const Color(0xFF42EFFF).withValues(alpha: 0.95),
                          const Color(0xFFF5CEFF).withValues(alpha: 0.9),
                          const Color(0xFF663DFF).withValues(alpha: 0.15),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF35E9FF)
                              .withValues(alpha: 0.65),
                          blurRadius: 25,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 52,
                right: 6,
                top: 88,
                height: 84,
                child: Transform.rotate(
                  angle: 0.36,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(90),
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFF6C20FF).withValues(alpha: 0.2),
                          const Color(0xFFB63DFF).withValues(alpha: 0.88),
                          const Color(0xFF5722FF).withValues(alpha: 0.48),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFEBD7FF).withValues(alpha: 0.55),
                    width: 1.4,
                  ),
                ),
              ),
              Icon(
                Icons.graphic_eq_rounded,
                size: 78,
                color: Colors.white.withValues(alpha: 0.9),
                shadows: [
                  Shadow(
                    color: const Color(0xFF35E9FF).withValues(alpha: 0.85),
                    blurRadius: 26,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final _ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final alignment = message.isUser
        ? Alignment.centerRight
        : Alignment.centerLeft;
    final bubbleColor = message.isUser
        ? colors.primaryContainer
        : colors.surface;
    final textColor = message.isUser
        ? colors.onPrimaryContainer
        : colors.onSurface;
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.86,
        ),
        child: Card(
          color: bubbleColor,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message.text, style: TextStyle(color: textColor)),
                for (final citation in message.evidence)
                  CitationCard(citation: citation),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
