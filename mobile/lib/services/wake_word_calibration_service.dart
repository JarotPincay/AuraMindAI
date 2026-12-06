import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

enum WakeSampleKind {
  positive,
  hardNegative,
  everydaySpeech;

  String get folderName => switch (this) {
    positive => 'positive',
    hardNegative => 'hard_negative',
    everydaySpeech => 'everyday_speech',
  };
}

abstract interface class WakeWordCalibrator {
  Future<int> countSamples(WakeSampleKind kind);
  Future<void> start({required WakeSampleKind kind, required String label});
  Future<String?> stop();
  Future<void> cancel();
  Future<void> deleteSamples();
  Future<void> dispose();
}

class WakeWordCalibrationService implements WakeWordCalibrator {
  final AudioRecorder _recorder = AudioRecorder();
  String? _activePath;

  bool get isRecording => _activePath != null;

  @override
  Future<int> countSamples(WakeSampleKind kind) async {
    final directory = await _sampleDirectory(kind);
    if (!await directory.exists()) return 0;

    var count = 0;
    await for (final entity in directory.list()) {
      if (entity is File &&
          entity.path.toLowerCase().endsWith('.wav') &&
          await entity.length() > 44) {
        count++;
      }
    }
    return count;
  }

  @override
  Future<void> start({
    required WakeSampleKind kind,
    required String label,
  }) async {
    if (_activePath != null) {
      throw StateError('Detén la grabación actual antes de iniciar otra.');
    }
    if (!await _recorder.hasPermission()) {
      throw StateError('No se concedió permiso para usar el micrófono.');
    }

    final directory = await _sampleDirectory(kind);
    await directory.create(recursive: true);
    final count = await countSamples(kind);
    final safeLabel = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final path =
        '${directory.path}${Platform.pathSeparator}'
        '${safeLabel}_${(count + 1).toString().padLeft(3, '0')}.wav';

    _activePath = path;
    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
    } catch (_) {
      _activePath = null;
      final partialFile = File(path);
      if (await partialFile.exists()) await partialFile.delete();
      rethrow;
    }
  }

  @override
  Future<String?> stop() async {
    final path = _activePath;
    if (path == null) return null;

    try {
      await _recorder.stop();
      _activePath = null;
      final sample = File(path);
      return await sample.exists() && await sample.length() > 44 ? path : null;
    } catch (_) {
      _activePath = null;
      final partialFile = File(path);
      if (await partialFile.exists()) await partialFile.delete();
      rethrow;
    }
  }

  @override
  Future<void> cancel() => _discardActiveSample();

  @override
  Future<void> deleteSamples() async {
    if (_activePath != null) await _discardActiveSample();
    final externalDirectory = await getExternalStorageDirectory();
    if (externalDirectory == null) {
      throw StateError('No está disponible la carpeta local de calibración.');
    }
    final directory = Directory(
      '${externalDirectory.path}${Platform.pathSeparator}AuraMind'
      '${Platform.pathSeparator}wake_training',
    );
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  @override
  Future<void> dispose() async {
    try {
      if (_activePath != null) await _discardActiveSample();
    } finally {
      await _recorder.dispose();
    }
  }

  Future<void> _discardActiveSample() async {
    final path = _activePath;
    if (path == null) return;
    _activePath = null;
    try {
      await _recorder.stop();
    } finally {
      final partialFile = File(path);
      if (await partialFile.exists()) await partialFile.delete();
    }
  }

  Future<Directory> _sampleDirectory(WakeSampleKind kind) async {
    final externalDirectory = await getExternalStorageDirectory();
    if (externalDirectory == null) {
      throw StateError('No está disponible la carpeta local de calibración.');
    }
    return Directory(
      '${externalDirectory.path}${Platform.pathSeparator}AuraMind'
      '${Platform.pathSeparator}wake_training'
      '${Platform.pathSeparator}${kind.folderName}',
    );
  }
}
