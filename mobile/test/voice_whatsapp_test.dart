import 'package:auramind_mobile/screens/whatsapp_screen.dart';
import 'package:auramind_mobile/services/gemini_live_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('corta ruido sin palabras y respeta la cancelación', (
    tester,
  ) async {
    final limit = ListeningLimit();
    int ends = 0;
    limit.start(() => ends++);
    await tester.pump(const Duration(seconds: 12));
    expect(ends, 1);
    limit.start(() => ends++);
    limit.cancel();
    await tester.pump(const Duration(seconds: 50));
    expect(ends, 1);
  });
  testWidgets('pausa después de palabras y límite aunque siga transcribiendo', (
    tester,
  ) async {
    final limit = ListeningLimit();
    int ends = 0;
    limit.start(() => ends++);
    limit.onWords();
    await tester.pump(const Duration(seconds: 4));
    expect(ends, 1);
    limit.start(() => ends++);
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(seconds: 3));
      limit.onWords();
    }
    expect(ends, 2);
  });
  testWidgets(
    'WhatsApp separa audio y texto y conserva el borrador al cancelar',
    (tester) async {
      const channel = MethodChannel('com.auramind.auramind_mobile/whatsapp');
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        if (call.method == 'text') {
          throw PlatformException(
            code: 'unavailable',
            message: 'Instala WhatsApp',
          );
        }
        return false;
      });
      await tester.pumpWidget(const MaterialApp(home: WhatsAppScreen()));
      await tester.tap(find.text('Compartir texto'));
      await tester.pump();
      expect(calls, isEmpty);
      await tester.enterText(find.byType(TextField), 'Hola');
      await tester.tap(find.text('Compartir texto'));
      await tester.pumpAndSettle();
      expect(calls.single.arguments, {'text': 'Hola'});
      expect(find.text('Instala WhatsApp'), findsOneWidget);
      await tester.ensureVisible(find.text('Elegir audio'));
      await tester.tap(find.text('Elegir audio'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'audio');
      expect(calls.last.arguments, isNull);
      expect(find.text('Hola'), findsOneWidget);
    },
  );
}
