import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakekit/wakekit.dart';

enum WakeWordFailureReason { modelMissing, microphonePermissionDenied }

class WakeWordUnavailableException implements Exception {
  const WakeWordUnavailableException(this.reason);

  final WakeWordFailureReason reason;

  String get message => switch (reason) {
    WakeWordFailureReason.modelMissing =>
      'El modelo para activar “Victoria” aún no está instalado. Puedes tocar '
          'el orb para hablar o cambiar a escritura.',
    WakeWordFailureReason.microphonePermissionDenied =>
      'Android no concedió el permiso del micrófono. Actívalo en los permisos '
          'de AuraMind o cambia a escritura.',
  };
}

abstract interface class WakeWordController {
  Future<void> start({
    required VoidCallback onWakeWord,
    required ValueChanged<Object> onError,
  });

  Future<void> stop();
}

class WakeWordService implements WakeWordController {
  WakeKit? _kit;
  MicSession? _mic;
  Future<void>? _startFuture;
  int _generation = 0;
  bool _hit = false;

  @override
  Future<void> start({
    required VoidCallback onWakeWord,
    required ValueChanged<Object> onError,
  }) async {
    if (_mic != null) return;

    final pending = _startFuture;
    if (pending != null) {
      await pending;
      if (_mic != null) return;
    }

    final concurrentStart = _startFuture;
    if (concurrentStart != null) {
      await concurrentStart;
      if (_mic != null) return;
    }

    final generation = ++_generation;
    late final Future<void> task;
    task = _start(generation, onWakeWord, onError).whenComplete(() {
      if (identical(_startFuture, task)) _startFuture = null;
    });
    _startFuture = task;
    await task;
  }

  Future<void> _start(
    int generation,
    VoidCallback onWakeWord,
    ValueChanged<Object> onError,
  ) async {
    final model = WakeModel(
      id: 'victoria',
      label: 'Victoria',
      lang: 'es',
      file: 'victoria.onnx',
      threshold: 0.95,
    );
    late final WakeKit kit;
    try {
      kit = await WakeKit.load(
        WakeKitOptions(
          model: model,
          onHit: (_) {
            if (generation == _generation && !_hit) {
              _hit = true;
              onWakeWord();
            }
          },
          onError: onError,
        ),
      );
    } on FlutterError catch (error) {
      if (error.message.contains(model.file)) {
        throw const WakeWordUnavailableException(
          WakeWordFailureReason.modelMissing,
        );
      }
      rethrow;
    }
    if (generation != _generation) {
      await kit.dispose();
      return;
    }

    _kit = kit;
    try {
      final mic = await listenMic(kit);
      if (generation != _generation) {
        await mic.stop();
        if (identical(_kit, kit)) {
          _kit = null;
          await kit.dispose();
        }
        return;
      }
      _mic = mic;
    } catch (error) {
      if (identical(_kit, kit)) {
        _kit = null;
        await kit.dispose();
      }
      if (error is PlatformException &&
          (error.code == 'PERMISSION_DENIED' ||
              error.code == 'error_permission')) {
        throw const WakeWordUnavailableException(
          WakeWordFailureReason.microphonePermissionDenied,
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    _hit = false;
    final mic = _mic;
    final kit = _kit;
    _mic = null;
    _kit = null;

    try {
      if (mic != null) await mic.stop();
    } finally {
      if (kit != null) await kit.dispose();
    }
  }
}
