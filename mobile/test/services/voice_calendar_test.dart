import 'package:auramind_mobile/services/voice_calendar.dart';
import 'package:auramind_mobile/services/gemini_live_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reconstruye una consulta con fragmentos sin alterar otras frases', () {
    expect(
      calendarTranscript('Re visa mi calen dario', 'Revisa mi calendario'),
      'Revisa mi calendario',
    );
    expect(
      calendarTranscript('No agendes una cita', 'agendes una cita'),
      'No agendes una cita',
    );
  });
  final now = DateTime(2026, 12, 31, 18);
  VoiceCalendar start(String text) =>
      VoiceCalendar(VoiceCalendar.parse(text, now: now)!, text, now: now);
  test('preguntas conversacionales se resuelven con la agenda local', () {
    for (final question in [
      'Victoria, ¿me puedes decir qué reuniones tengo mañana?',
      'Léeme mis reuniones de mañana.',
      '¿Tengo alguna reunión mañana?',
      '¿Qué tengo en mi agenda mañana?',
    ]) {
      final query = VoiceCalendar.parse(question, now: now)!;
      expect(query.isAgenda, isTrue, reason: question);
      expect(query.start, DateTime(2027), reason: question);
    }
    expect(
      VoiceCalendar.parse('¿Qué medicinas tengo hoy?', now: now)?.medicine,
      isTrue,
    );
    expect(VoiceCalendar.parse('No agendes una reunión mañana'), isNull);
  });
  test('medicina conserva etiqueta, hora y repetición hasta confirmar', () {
    final turn = start('Victoria, agrega una medicina.');
    expect(turn.missing(now), contains('llama'));
    turn.answer('Etiqueta azul', now: now);
    expect(turn.missing(now), contains('hora'));
    turn.answer('A las siete', now: now);
    expect(turn.missing(now), contains('tarde'));
    turn.answer('De la mañana.', now: now);
    expect(turn.missing(now), contains('todos los días'));
    turn.answer('Todos los días.', now: now);
    expect(turn.missing(now), isNull);
    expect(turn.start, DateTime(2027, 1, 1, 7));
    expect(turn.event.daily, isTrue);
    expect(turn.event.title, 'Medicina · Etiqueta azul');
    turn.calendars = [
      {'name': 'Casa', 'id': 2},
      {'name': 'Personal', 'id': 3, 'google': true},
    ];
    expect(turn.calendarQuestion(), contains('número'));
    turn.answer('el segundo');
    expect(turn.calendarQuestion(), contains('Personal'));
    turn.answer('Sí, pero cambia la hora');
    expect(turn.confirmed, isFalse);
    turn.answer('Sí, confirmo.');
    expect(turn.confirmed, isTrue);
  });
  test('medicina completa no pide de nuevo los datos', () {
    final turn = start('Registra la medicina Azul todos los días a las 07:30.');
    expect(turn.missing(now), isNull);
    expect(turn.title, 'Azul');
    expect(turn.start, DateTime(2027, 1, 1, 7, 30));
  });
  test('cita mantiene la hora si falta el día', () {
    final turn = start('Agéndame una cita a las cuatro de la tarde');
    expect(turn.missing(now), contains('día'));
    turn.answer('Mañana', now: now);
    expect(turn.start, DateTime(2027, 1, 1, 16));
    turn.answer('no, gracias');
    expect(turn.cancelled, isTrue);
  });
}
