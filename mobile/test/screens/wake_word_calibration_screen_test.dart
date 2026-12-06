import 'package:auramind_mobile/screens/wake_word_calibration_screen.dart';
import 'package:auramind_mobile/services/wake_word_calibration_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeWakeWordCalibrator implements WakeWordCalibrator {
  final started = <({WakeSampleKind kind, String label})>[];
  bool recording = false;
  int stops = 0;
  int cancels = 0;

  @override
  Future<int> countSamples(WakeSampleKind kind) async => 0;

  @override
  Future<void> start({
    required WakeSampleKind kind,
    required String label,
  }) async {
    started.add((kind: kind, label: label));
    recording = true;
  }

  @override
  Future<String?> stop() async {
    recording = false;
    stops++;
    return '/local/sample.wav';
  }

  @override
  Future<void> cancel() async {
    recording = false;
    cancels++;
  }

  @override
  Future<void> deleteSamples() async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('requires consent before recording and saves a sample', (
    tester,
  ) async {
    final calibrator = _FakeWakeWordCalibrator();
    await tester.pumpWidget(
      MaterialApp(home: WakeWordCalibrationScreen(calibrator: calibrator)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Grabar muestra').first);
    await tester.pumpAndSettle();
    expect(find.text('Guardar muestras de calibración'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(calibrator.started, isEmpty);

    await tester.tap(find.text('Grabar muestra').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entiendo y continuar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(calibrator.started, [
      (kind: WakeSampleKind.positive, label: 'victoria'),
    ]);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump();
    expect(find.text('Detener y guardar muestra'), findsOneWidget);

    await tester.tap(find.text('Detener y guardar muestra'));
    await tester.pump();

    expect(calibrator.stops, 1);
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pump();
    expect(find.text('1 de 20 muestras'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('discards an active recording when the app is backgrounded', (
    tester,
  ) async {
    final calibrator = _FakeWakeWordCalibrator();
    await tester.pumpWidget(
      MaterialApp(home: WakeWordCalibrationScreen(calibrator: calibrator)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grabar muestra').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entiendo y continuar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(calibrator.recording, isFalse);
    expect(calibrator.cancels, 1);
    expect(calibrator.stops, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
