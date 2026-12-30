import 'package:auramind_mobile/services/voice_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VoiceCalendar', () {
    test('una orden negada no inicia el registro de una cita', () {
      expect(VoiceCalendar.parse('No agendes una cita'), isNull);
      expect(VoiceCalendar.parse('Victoria, no agendes una cita'), isNull);
    });

    test('aclara la hora antes de preparar la reunión de mañana', () {
      final now = DateTime(2026, 12, 31, 18);
      const text = 'Agenda una reunión mañana a las tres';
      final request = VoiceCalendar.parse(text, now: now)!;
      final turn = VoiceCalendar(request, text, now: now);
      expect(turn.missing(now), '¿De la mañana o de la tarde?');
      expect(turn.start, isNull);
      turn.answer('De la tarde', now: now);
      expect(turn.start, DateTime(2027, 1, 1, 15));
      expect(turn.confirmed, isFalse);
    });
  });
}
