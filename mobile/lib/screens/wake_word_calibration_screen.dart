import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../services/wake_word_calibration_service.dart';

class WakeWordCalibrationScreen extends StatefulWidget {
  const WakeWordCalibrationScreen({this.calibrator, super.key});

  final WakeWordCalibrator? calibrator;

  @override
  State<WakeWordCalibrationScreen> createState() =>
      _WakeWordCalibrationScreenState();
}

class _WakeWordCalibrationScreenState extends State<WakeWordCalibrationScreen>
    with WidgetsBindingObserver {
  static const _hardWords = [
    'historia',
    'victoriosa',
    'Vicky',
    'Víctor',
    'veterinaria',
  ];

  late final WakeWordCalibrator _calibration;
  final _counts = <WakeSampleKind, int>{
    WakeSampleKind.positive: 0,
    WakeSampleKind.hardNegative: 0,
    WakeSampleKind.everydaySpeech: 0,
  };
  Timer? _timer;
  WakeSampleKind? _activeKind;
  String? _activeLabel;
  String? _error;
  bool _isRecording = false;
  bool _consentAccepted = false;
  int _remainingSeconds = 0;
  String? _statusMessage;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached) &&
        _isRecording) {
      unawaited(_cancelSample());
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _calibration = widget.calibrator ?? WakeWordCalibrationService();
    unawaited(_loadCounts());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    unawaited(_calibration.dispose());
    super.dispose();
  }

  Future<void> _loadCounts() async {
    try {
      final values = await Future.wait(
        WakeSampleKind.values.map(_calibration.countSamples),
      );
      if (!mounted) return;
      setState(() {
        for (var index = 0; index < WakeSampleKind.values.length; index++) {
          _counts[WakeSampleKind.values[index]] = values[index];
        }
      });
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudieron leer las muestras locales guardadas.',
        );
      }
    }
  }

  Future<bool> _confirmLocalRecording() async {
    if (_consentAccepted) return true;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Guardar muestras de calibración'),
        content: const Text(
          'Esta herramienta guardará temporalmente archivos WAV de tu voz en '
          'el almacenamiento local de este teléfono. No se envían a AuraMind '
          'ni a ningún servidor. Copia las muestras para entrenar el detector '
          'y elimínalas al terminar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Entiendo y continuar'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      setState(() => _consentAccepted = true);
    }
    return accepted == true;
  }

  Future<void> _startSample(
    WakeSampleKind kind, {
    required String label,
    required int durationSeconds,
  }) async {
    if (_isRecording || !await _confirmLocalRecording()) return;
    try {
      await _calibration.start(kind: kind, label: label);
      if (!mounted) return;
      setState(() {
        _activeKind = kind;
        _activeLabel = label;
        _remainingSeconds = durationSeconds;
        _isRecording = true;
        _error = null;
        _statusMessage = null;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_remainingSeconds <= 1) {
          timer.cancel();
          unawaited(_stopSample());
        } else if (mounted) {
          setState(() => _remainingSeconds--);
        }
      });
    } on PlatformException {
      if (mounted) {
        setState(
          () => _error = 'No se pudo iniciar la grabación. Revisa el permiso del micrófono.',
        );
      }
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'No se pudo guardar la muestra en el almacenamiento local.',
        );
      }
    }
  }

  Future<void> _stopSample() async {
    _timer?.cancel();
    try {
      final path = await _calibration.stop();
      if (!mounted) return;
      final kind = _activeKind;
      setState(() {
        _isRecording = false;
        _activeKind = null;
        _activeLabel = null;
        _remainingSeconds = 0;
        _error = path == null
            ? 'La muestra no se guardó. Inténtalo otra vez.'
            : null;
        _statusMessage = path == null
            ? null
            : 'Muestra guardada solo en este teléfono.';
        if (path != null && kind != null) {
          _counts[kind] = (_counts[kind] ?? 0) + 1;
        }
      });
    } on PlatformException {
      if (mounted) {
        setState(() {
          _isRecording = false;
          _activeKind = null;
          _error = 'No se pudo finalizar la grabación.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isRecording = false;
          _activeKind = null;
          _error = 'No se pudo guardar la muestra en el teléfono.';
        });
      }
    }
  }

  Future<void> _cancelSample() async {
    _timer?.cancel();
    try {
      await _calibration.cancel();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _activeKind = null;
        _activeLabel = null;
        _remainingSeconds = 0;
        _statusMessage =
            'Grabación descartada al dejar la app en segundo plano.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _activeKind = null;
        _activeLabel = null;
        _remainingSeconds = 0;
        _error = 'No se pudo descartar la grabación incompleta.';
      });
    }
  }

  Future<void> _deleteSamples() async {
    if (_isRecording) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar muestras locales'),
        content: const Text(
          'Se borrarán del teléfono todas las grabaciones de calibración.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Conservar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    try {
      await _calibration.deleteSamples();
      if (mounted) {
        setState(() {
          for (final kind in WakeSampleKind.values) {
            _counts[kind] = 0;
          }
          _error = null;
        });
      }
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudieron eliminar las muestras locales.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeLabel = _activeLabel;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calibrar “Victoria”'),
        actions: [
          IconButton(
            tooltip: 'Eliminar todas las muestras',
            onPressed: _isRecording ? null : _deleteSamples,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Las muestras de esta pantalla se guardan solo en este teléfono. '
              'La conversación normal no se graba.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Graba 20 ejemplos de “Victoria”, 20 palabras parecidas y 10 '
              'muestras de habla natural. Varía un poco el volumen y la distancia.',
            ),
            const SizedBox(height: 20),
            _SampleCard(
              title: 'Palabra de activación',
              instruction:
                  _isRecording && _activeKind == WakeSampleKind.positive
                  ? 'Di “Victoria” ahora · $_remainingSeconds s'
                  : 'Di solo “Victoria”, una vez por muestra.',
              count: _counts[WakeSampleKind.positive] ?? 0,
              target: 20,
              recording: _isRecording && _activeKind == WakeSampleKind.positive,
              onRecord: _isRecording
                  ? null
                  : () => _startSample(
                      WakeSampleKind.positive,
                      label: 'victoria',
                      durationSeconds: 3,
                    ),
            ),
            _SampleCard(
              title: 'Palabras parecidas',
              instruction:
                  _isRecording && _activeKind == WakeSampleKind.hardNegative
                  ? 'Di “$activeLabel” ahora · $_remainingSeconds s'
                  : 'Di palabras similares sin decir “Victoria”.',
              count: _counts[WakeSampleKind.hardNegative] ?? 0,
              target: 20,
              recording:
                  _isRecording && _activeKind == WakeSampleKind.hardNegative,
              onRecord: _isRecording
                  ? null
                  : () {
                      final count = _counts[WakeSampleKind.hardNegative] ?? 0;
                      final word = _hardWords[count % _hardWords.length];
                      _startSample(
                        WakeSampleKind.hardNegative,
                        label: word,
                        durationSeconds: 3,
                      );
                    },
            ),
            _SampleCard(
              title: 'Habla normal',
              instruction:
                  _isRecording && _activeKind == WakeSampleKind.everydaySpeech
                  ? 'Habla sin decir “Victoria” · $_remainingSeconds s'
                  : 'Di una frase cotidiana sin mencionar el nombre.',
              count: _counts[WakeSampleKind.everydaySpeech] ?? 0,
              target: 10,
              recording:
                  _isRecording && _activeKind == WakeSampleKind.everydaySpeech,
              onRecord: _isRecording
                  ? null
                  : () => _startSample(
                      WakeSampleKind.everydaySpeech,
                      label: 'habla',
                      durationSeconds: 5,
                    ),
            ),
            if (_isRecording) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _stopSample,
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Detener y guardar muestra'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_statusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _statusMessage!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'Para copiarlas al equipo por USB, ejecuta en PowerShell:\n'
              'adb pull /sdcard/Android/data/com.auramind.auramind_mobile/files/'
              'AuraMind/wake_training '
              '"\$env:TEMP\\auramind-wake-training"\n'
              'Procesa las muestras solo localmente y elimina tanto esta copia '
              'temporal como las grabaciones del teléfono al terminar.',
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _SampleCard extends StatelessWidget {
  const _SampleCard({
    required this.title,
    required this.instruction,
    required this.count,
    required this.target,
    required this.recording,
    required this.onRecord,
  });

  final String title;
  final String instruction;
  final int count;
  final int target;
  final bool recording;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(instruction),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: (count / target).clamp(0, 1).toDouble(),
            ),
            const SizedBox(height: 6),
            Text('$count de $target muestras'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onRecord,
              icon: Icon(recording ? Icons.mic : Icons.mic_none_rounded),
              label: Text(recording ? 'Grabando…' : 'Grabar muestra'),
            ),
          ],
        ),
      ),
    );
  }
}
