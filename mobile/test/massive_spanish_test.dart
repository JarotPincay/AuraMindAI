import 'package:auramind_mobile/services/massive_spanish.dart';
import 'package:auramind_mobile/services/device_schedule.dart';
import 'package:auramind_mobile/services/music_service.dart';
import 'package:auramind_mobile/data/notes_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(MassiveSpanish.load);
  final now = DateTime(2026, 12, 24, 10);
  DeviceSchedule? schedule(String text) =>
      DeviceSchedule.fromText(MassiveSpanish.command(text), now: now);
  test('MASSIVE carga el modelo y reconoce alarmas con hora', () {
    expect(
      MassiveSpanish.classify('despiértame mañana a las 07:30'),
      'alarm_set',
    );
    final alarm = schedule('Victoria, despiértame mañana a las 07:30.');
    expect(alarm?.kind, ScheduleKind.alarm);
    expect(alarm?.start, DateTime(2026, 12, 25, 7, 30));
    expect(
      schedule('Necesito una alarma a las ocho')?.timeChoices,
      hasLength(2),
    );
  });
  test('consulta de agenda y cita pasan por los controles del calendario', () {
    expect(
      schedule('¿Qué hay en mi calendario esta semana?')?.kind,
      ScheduleKind.agendaWeek,
    );
    expect(
      schedule('¿Cómo tengo mi calendario hoy?')?.kind,
      ScheduleKind.agendaToday,
    );
    final cita = schedule('Añade una cita mañana a las 15:00');
    expect(cita?.kind, ScheduleKind.appointment);
    expect(cita?.start, DateTime(2026, 12, 25, 15));
  });
  test('música y compras usan los servicios locales existentes', () {
    final music = MusicCommand.fromText(
      MassiveSpanish.command('Toca música de jazz'),
      hasQueue: false,
    );
    expect(music?.query, 'jazz');
    final note = NotesRepository.parse(
      MassiveSpanish.command('Añade Pan a mi lista de compras'),
    );
    expect(note, 'Compras · Pan');
  });
  test(
    'sin acciones por clasificaciones ambiguas, negativas o no admitidas',
    () {
      for (final text in [
        'No me despiertes a las 8',
        'Despiértame a las siete todos los lunes',
        'Qué alarmas tengo',
        'Borra todas mis alarmas',
        'Agrega que hoy corrí 12km',
        'Manda WhatsApp a Ana',
        '¿Cómo está el clima?',
        'Pon una alarma en dos minutos',
        'Añade rock a mi lista de reproducción',
        'Hola',
        '',
      ]) {
        expect(MassiveSpanish.command(text), text, reason: text);
      }
    },
  );
}
