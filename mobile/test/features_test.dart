import 'dart:convert';

import 'package:auramind_mobile/data/notes_repository.dart';

import 'package:auramind_mobile/screens/records_screen.dart';

import 'package:auramind_mobile/screens/notes_tab.dart';
import 'package:auramind_mobile/services/device_schedule.dart';
import 'package:auramind_mobile/services/music_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('órdenes de notas conservan el contenido y respetan negaciones', () {
    expect(
      NotesRepository.parse('Victoria, agrega que hoy corrí 12km de trote'),
      'hoy corrí 12km de trote',
    );
    expect(
      NotesRepository.parse('Agrega a mis notas que fui al parque.'),
      'fui al parque.',
    );
    expect(
      NotesRepository.parse('Guarda una nota: Comprar café'),
      'Comprar café',
    );
    expect(
      NotesRepository.parse('Anota que entrené 30 minutos'),
      'entrené 30 minutos',
    );
    for (final text in [
      'No agregues que corrí',
      'agrega que',
      'agrega que...',
      'Guarda mi peso 60 kg',
      'Hoy corrí',
      'Pon una alarma a las ocho',
    ]) {
      expect(NotesRepository.parse(text), isNull, reason: text);
    }
  });
  test('un error de cuenta no confirma el guardado', () async {
    expect(await NotesRepository('invalid').add('prueba'), contains('No pude'));
  });
  test('las órdenes de registro preparan datos para revisar', () {
    expect(RecordDraft.parse('Guarda mi peso 65,5 kg')?.value, '65,5');
    expect(RecordDraft.parse('Registra un gasto de 10')?.type, 'expense');
    expect(RecordDraft.parse('Anota presión 120/80')?.type, 'blood_pressure');
    expect(RecordDraft.parse('No guardes mi peso 65'), isNull);
  });
  test('alarma nocturna, hora ambigua y hora inválida', () {
    final now = DateTime(2026, 12, 31, 20);
    DeviceSchedule parse(String hour) =>
        DeviceSchedule.fromText('Pon una alarma $hour', now: now)!;
    expect(parse('a las 07:30').kind, ScheduleKind.alarm);
    expect(parse('a las 07:30').start, DateTime(2027, 1, 1, 7, 30));
    expect(parse('mañana a las siete').timeChoices.length, 2);
    expect(parse('a las 25:03').hasTime, false);
    expect(parse('hoy a las 07:30').hasTime, false);
  });
  test('Spotify mantiene la consulta en una sola ruta', () {
    final uri = MusicService.spotifySearch('Pon AC/DC & rock en Spotify')!;
    expect(uri.host, 'open.spotify.com');
    expect(uri.pathSegments, ['search', 'AC/DC & rock']);
    expect(
      MusicService.spotifySearch('Busca en Spotify Rosalía')!.pathSegments.last,
      'Rosalía',
    );
    expect(MusicService.spotifySearch('Pon jazz'), isNull);
  });
  testWidgets('las notas persisten y se separan por cuenta', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    Future<void> open(String user) async {
      final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': user})));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotesTab(key: ValueKey(user), token: 'x.$payload.y'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open('uno');
    await tester.enterText(find.byType(TextField), 'Prueba');
    await tester.tap(find.text('Guardar nota'));
    await tester.pumpAndSettle();
    final payload = base64Url.encode(utf8.encode(jsonEncode({'sub': 'uno'})));
    final notes = NotesRepository('x.$payload.y');
    final body = NotesRepository.parse('agrega que hoy corrí 12km de trote')!;
    expect(await notes.add(body), contains('Nota guardada'));
    expect(await notes.read(), [body, 'Prueba']);
    await open('dos');
    expect(find.text(body), findsNothing);
    expect(find.text('Prueba'), findsNothing);
    await open('uno');
    expect(find.text('Prueba'), findsOneWidget);
    expect(find.text(body), findsOneWidget);
  });
}
