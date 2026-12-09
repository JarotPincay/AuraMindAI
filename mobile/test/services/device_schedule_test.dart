import 'package:auramind_mobile/services/device_schedule.dart';
import 'package:auramind_mobile/services/music_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('convierte un recordatorio hablado en temporizador con etiqueta', () {
    final request = DeviceSchedule.fromText(
      'Victoria, ponme una alarma en dos minutos con un recordatorio para tomar agua.',
    )!;
    expect(request.kind, ScheduleKind.timer);
    expect(request.seconds, 120);
    expect(request.title, 'tomar agua');
  });

  test('interpreta citas relativas y fechas del reloj local', () {
    final now = DateTime(2026, 12, 8, 11, 0);
    expect(
      DeviceSchedule.fromText(
        'Agéndame una cita en dos minutos',
        now: now,
      )?.start,
      DateTime(2026, 12, 8, 11, 2),
    );
    final request = DeviceSchedule.fromText(
      'Agenda una cita para revisión mañana a las 3 pm',
      now: now,
    )!;
    expect(request.start, DateTime(2026, 12, 9, 15));
    expect(request.title, 'revisión');
    expect(
      DeviceSchedule.fromText('Agenda una cita hoy a las 8', now: now)?.hasTime,
      false,
    );
  });

  test('una hora ambigua requiere elegir a. m. o p. m.', () {
    final now = DateTime(2026, 12, 9, 11);
    final ambiguous = DeviceSchedule.fromText(
      'Agéndame una cita mañana a las tres',
      now: now,
    )!;
    expect(ambiguous.start, isNull);
    expect(ambiguous.timeChoices, [
      DateTime(2026, 12, 10, 3),
      DateTime(2026, 12, 10, 15),
    ]);
    expect(
      DeviceSchedule.fromText(
        'Agenda una cita hoy a las 8',
        now: now,
      )?.timeChoices,
      [DateTime(2026, 12, 9, 20)],
    );
    for (final hour in ['tres de la tarde', '3 p. m.', '15:00']) {
      expect(
        DeviceSchedule.fromText(
          'Agenda una cita mañana a las $hour',
          now: now,
        )?.start,
        DateTime(2026, 12, 10, 15),
      );
    }
    expect(
      DeviceSchedule.fromText(
        'Agenda una cita mañana a las 03:00',
        now: now,
      )?.start,
      DateTime(2026, 12, 10, 3),
    );
  });

  test('pide fecha o duración y no confunde conversación con una orden', () {
    expect(DeviceSchedule.fromText('Programa una alarma')?.hasTime, false);
    expect(DeviceSchedule.fromText('¿Cómo se agenda una cita?'), isNull);
    expect(
      DeviceSchedule.fromText('No pongas una alarma en dos minutos'),
      isNull,
    );
    expect(DeviceSchedule.fromText('Pon otra canción'), isNull);
  });

  test(
    'consultas de agenda usan el día local y la semana de lunes a domingo',
    () {
      final now = DateTime(2026, 12, 8, 11);
      final today = DeviceSchedule.fromText(
        'Victoria, ¿qué tengo hoy?',
        now: now,
      )!;
      expect(today.kind, ScheduleKind.agendaToday);
      expect(today.start, DateTime(2026, 12, 8));
      expect(today.end, DateTime(2026, 12, 9));

      final week = DeviceSchedule.fromText(
        '¿Qué actividades hay para esta semana?',
        now: now,
      )!;
      expect(week.kind, ScheduleKind.agendaWeek);
      expect(week.start, DateTime(2026, 12, 7));
      expect(week.end, DateTime(2026, 12, 14));
      expect(
        DeviceSchedule.fromText('¿Qué tengo para comer hoy?', now: now),
        isNull,
      );
    },
  );

  test('reanudar mantiene la pista actual', () {
    expect(
      MusicCommand.fromTool('reanudar_musica', {})?.action,
      MusicAction.resume,
    );
    expect(
      MusicCommand.fromText(
        'Victoria, reanuda la música',
        hasQueue: true,
      )?.action,
      MusicAction.resume,
    );
  });
}
