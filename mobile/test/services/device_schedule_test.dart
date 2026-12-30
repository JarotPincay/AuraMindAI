import 'package:auramind_mobile/services/device_schedule.dart';
import 'package:auramind_mobile/services/music_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('consulta sin fecha y reuniones con descripción libre', () {
    final now = DateTime(2026, 12, 29, 10);
    for (final text in [
      'Victoria, revisa mi calendario',
      '¿Qué agendas existen?',
      'Lee mi agenda',
      '¿Qué tengo agendado?',
    ]) {
      final agenda = DeviceSchedule.fromText(text, now: now)!;
      expect(agenda.isAgenda, isTrue);
      expect(agenda.start, now);
      expect(agenda.end, DateTime(2027, 1, 5));
    }
    final event = DeviceSchedule.fromText(
      'Agéndame revisión dental mañana a las 15:00',
      now: now,
    )!;
    expect(event.title, 'revisión dental');
    expect(
      DeviceSchedule.fromText(
        'Agéndame para mañana una reunión a las tres de la tarde',
        now: now,
      )?.start,
      DateTime(2026, 12, 30, 15),
    );
    expect(
      DeviceSchedule.fromText(
        'Agenda una cita pasado mañana a las 15:00',
        now: now,
      )?.start,
      DateTime(2026, 12, 31, 15),
    );
    expect(event.start, DateTime(2026, 12, 30, 15));
    expect(DeviceSchedule.fromText('No agendes nada mañana'), isNull);
  });

  test('medicinas diarias requieren un evento verificado en Android', () async {
    expect(
      DeviceSchedule.fromText('Abre mis medicinas')?.kind,
      ScheduleKind.medicines,
    );
    final dose = DeviceSchedule.fromText(
      'Recuérdame tomar mi medicina todos los días a las siete de la mañana',
      now: DateTime(2026, 12, 29, 15),
    )!;
    expect(dose.daily, isTrue);
    expect(dose.start, DateTime(2026, 12, 30, 7));
    const channel = MethodChannel('com.auramind.auramind_mobile/calendar');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['daily'], isTrue);
      expect(call.arguments['medicine'], isTrue);
      return call.arguments['calendar'] == 4 ? 123 : 0;
    });
    expect(await dose.saveAppointment(4, dose.start!), 123);
    await expectLater(
      dose.saveAppointment(5, dose.start!),
      throwsA(isA<PlatformException>()),
    );
  });
  test('reunión pendiente y agenda de mañana al cambiar de año', () {
    final now = DateTime(2026, 12, 31, 18);
    final meeting = DeviceSchedule.fromText(
      'Quiero que me agendes una reunión para mañana',
      now: now,
    )!;
    expect(meeting.pendingDay, DateTime(2027));
    expect(meeting.title, 'Reunión');
    expect(meeting.start, isNull);
    final agenda = DeviceSchedule.fromText('¿Qué tengo mañana?', now: now)!;
    expect(agenda.start, DateTime(2027));
    expect(agenda.end, DateTime(2027, 1, 2));
  });

  test('recordatorio a hora fija usa la próxima alarma local', () {
    for (final hour in [6, 8]) {
      final alarm = DeviceSchedule.fromText(
        'Recuérdame tomarme una pastilla a las 7 de la mañana',
        now: DateTime(2026, 12, 8, hour),
      )!;
      expect(alarm.kind, ScheduleKind.alarm);
      expect(alarm.title, 'tomarme una pastilla');
      expect(alarm.start, DateTime(2026, 12, hour == 6 ? 8 : 9, 7));
    }
  });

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
