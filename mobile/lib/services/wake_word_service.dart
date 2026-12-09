import 'package:flutter/services.dart';

abstract interface class WakeWordController {
  Future<void> start({
    required VoidCallback onWakeWord,
    required ValueChanged<Object> onError,
  });

  Future<void> stop();
}

class WakeWordService implements WakeWordController {
  static const _channel = MethodChannel(
    'com.auramind.auramind_mobile/wake_word',
  );
  int _generation = 0;
  bool _started = false;

  @override
  Future<void> start({
    required VoidCallback onWakeWord,
    required ValueChanged<Object> onError,
  }) async {
    if (_started) return;
    _started = true;
    final generation = ++_generation;
    _channel.setMethodCallHandler((call) async {
      if (generation != _generation) return;
      switch (call.method) {
        case 'detected':
          onWakeWord();
        case 'error':
          onError(StateError('Se interrumpió la detección de Victoria.'));
      }
    });
    try {
      final active = await _channel.invokeMethod<bool>('start');
      if (generation == _generation && active != true) {
        throw StateError('El detector de Victoria no está listo.');
      }
    } on Object {
      if (generation == _generation) {
        _started = false;
        _channel.setMethodCallHandler(null);
      }
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    ++_generation;
    _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('stop');
  }
}
