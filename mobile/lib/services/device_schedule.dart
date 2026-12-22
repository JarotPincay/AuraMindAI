import 'package:flutter/services.dart';

enum ScheduleKind { timer, alarm, appointment, agendaToday, agendaWeek }

class DeviceSchedule {
  const DeviceSchedule({
    required this.kind,
    required this.title,
    this.seconds,
    this.start,
    this.end,
    this.timeChoices = const [],
  });

  final ScheduleKind kind;
  final String title;
  final int? seconds;
  final DateTime? start;
  final DateTime? end;
  final List<DateTime> timeChoices;
  bool get isAgenda =>
      kind == ScheduleKind.agendaToday || kind == ScheduleKind.agendaWeek;

  bool get hasTime => seconds != null || start != null;

  String get chatReply => isAgenda
      ? 'Consultando tu calendario.'
      : timeChoices.isNotEmpty
      ? '¿A qué hora te refieres? Elige la hora antes de confirmar.'
      : hasTime
      ? 'Revisa los datos antes de confirmar.'
      : kind == ScheduleKind.alarm
      ? 'Indica una hora futura, por ejemplo «Pon una alarma a las 07:30».'
      : kind == ScheduleKind.timer
      ? 'Indica cuánto debe esperar el reloj. Por ejemplo: «Pon una alarma en dos minutos».'
      : 'Indica cuándo empieza la cita. Por ejemplo: «Agenda una cita mañana a las 15:00».';

  static final _prefix = RegExp(
    r'^[¡¿\s]*(?:victoria[,.:!¡¿\s]+)?(?:por favor[,\s]+)?'
    r'(?:(?:me\s+)?(?:puedes|podrias)\s+)?',
  );
  static final _relative = RegExp(
    r'\b(?:en|dentro de)\s+(\d{1,5}|[a-z]+(?: y [a-z]+)?)\s+'
    r'(segundos?|minutos?|horas?)\b',
  );
  static final _clock = RegExp(
    r'\b(?:(hoy|manana)\s+(?:a las?\s+)?|a las?\s+)'
    r'(\d{1,2}|una|uno|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce)'
    r'(?::(\d{2})|\s+y\s+(media|cuarto|\d{1,2}|[a-z]+))?'
    r'(?:\s*(a\.?\s?m\.?|p\.?\s?m\.?|de la (?:manana|madrugada|tarde|noche)|del mediodia))?\b',
  );
  static final _timer = RegExp(
    r'^(?:pon(?:me|er)?|programa(?:me|r)?|crea(?:me|r)?|configura(?:me|r)?)\s+'
    r'(?:una?\s+)?(?:alarma|temporizador|recordatorio)\b|^recuerdame\b',
  );
  static final _appointment = RegExp(
    r'^(?:agenda(?:me|r)?|registra(?:me|r)?|crea(?:me|r)?|programa(?:me|r)?)\s+'
    r'(?:una?\s+)?(?:cita|evento|reunion)\b',
  );
  static final _agenda = RegExp(
    r'^(?:(?:muestra(?:me)?|consulta|revisa|lee|dime)\s+)?(?:mi\s+)?(?:agenda|calendario|citas|eventos)\b'
    r'|^que\s+(?:tengo\s+(?:para\s+)?(?:hoy|esta semana)|(?:citas|eventos|actividades)\s+(?:tengo|hay))\b',
  );
  static const _calendarChannel = MethodChannel(
    'com.auramind.auramind_mobile/calendar',
  );
  static final _numberWords = <String, int>{
    for (final (index, word)
        in 'cero uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece catorce quince'
            .split(' ')
            .indexed)
      word: index,
    'un': 1,
    'una': 1,
    'dieciseis': 16,
    'diecisiete': 17,
    'dieciocho': 18,
    'diecinueve': 19,
    'veinte': 20,
    'veintiuno': 21,
    'veintidos': 22,
    'veintitres': 23,
    'veinticuatro': 24,
    'veinticinco': 25,
    'veintiseis': 26,
    'veintisiete': 27,
    'veintiocho': 28,
    'veintinueve': 29,
    'treinta': 30,
    'cuarenta': 40,
    'cincuenta': 50,
    'sesenta': 60,
  };

  static DeviceSchedule? fromText(String message, {DateTime? now}) {
    final original = message.trim().replaceAll(RegExp(r'\s+'), ' ');
    final normalized = original
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ñ', 'n');
    final offset = _prefix.matchAsPrefix(normalized)!.end;
    final request = normalized.substring(offset);
    final timer = _timer.matchAsPrefix(request);
    final appointment = _appointment.matchAsPrefix(request);
    final instant = now ?? DateTime.now();
    if (timer == null &&
        appointment == null &&
        _agenda.hasMatch(request) &&
        RegExp(r'\b(?:hoy|dia|semana)\b').hasMatch(request)) {
      final week = RegExp(r'\bsemana\b').hasMatch(request);
      final lastWeek = RegExp(r'\bsemana\s+pasada\b').hasMatch(request);
      final nextWeek = RegExp(
        r'\b(?:proxima\s+semana|semana\s+(?:siguiente|proxima))\b',
      ).hasMatch(request);
      final day = week
          ? instant.day -
                instant.weekday +
                1 +
                (nextWeek
                    ? 7
                    : lastWeek
                    ? -7
                    : 0)
          : instant.day;
      return DeviceSchedule(
        kind: week ? ScheduleKind.agendaWeek : ScheduleKind.agendaToday,
        title: week ? 'Agenda de la semana' : 'Agenda de hoy',
        start: DateTime(instant.year, instant.month, day),
        end: DateTime(instant.year, instant.month, day + (week ? 7 : 1)),
      );
    }
    if (timer == null && appointment == null) return null;
    final kind = timer == null
        ? ScheduleKind.appointment
        : request.contains('alarma') && !_relative.hasMatch(request)
        ? ScheduleKind.alarm
        : ScheduleKind.timer;
    final relative = _relative.firstMatch(request);
    final clock = _clock.firstMatch(request);
    final seconds = _duration(relative);
    final (clockTime, timeChoices) =
        kind != ScheduleKind.timer &&
            seconds == null &&
            (kind == ScheduleKind.alarm || clock?[1] != null)
        ? _calendarTime(clock, instant)
        : (null, const <DateTime>[]);
    final start = kind != ScheduleKind.timer
        ? seconds != null
              ? instant.add(Duration(seconds: seconds))
              : clockTime
        : null;
    final title = _title(
      original.substring(offset),
      (timer ?? appointment!).end,
      relative ?? clock,
      kind,
    );
    return DeviceSchedule(
      kind: kind,
      title: title,
      seconds: kind == ScheduleKind.timer ? seconds : null,
      start: start,
      timeChoices: timeChoices,
    );
  }

  static int? _duration(RegExpMatch? match) {
    if (match == null) return null;
    final phrase = match[1]!;
    final parts = phrase.split(' y ');
    final count =
        int.tryParse(phrase) ??
        (parts.every(_numberWords.containsKey)
            ? parts.fold<int>(0, (total, part) => total + _numberWords[part]!)
            : 0);
    final unit = match[2]!;
    final seconds =
        count *
        (unit.startsWith('hora')
            ? 3600
            : unit.startsWith('min')
            ? 60
            : 1);
    return seconds > 0 && seconds <= 86400 ? seconds : null;
  }

  static (DateTime?, List<DateTime>) _calendarTime(
    RegExpMatch? match,
    DateTime now,
  ) {
    if (match == null) return (null, const []);
    final hourText = match[2]!;
    var hour = int.tryParse(hourText) ?? _numberWords[hourText]!;
    final spokenMinutes = match[4];
    final minute = switch (spokenMinutes) {
      null => int.tryParse(match[3] ?? '') ?? 0,
      'media' => 30,
      'cuarto' => 15,
      _ => int.tryParse(spokenMinutes) ?? _numberWords[spokenMinutes] ?? 60,
    };
    final meridiem = match[5];
    if (meridiem != null) {
      if (hour < 1 || hour > 12) return (null, const []);
      final evening =
          meridiem.startsWith('p') ||
          meridiem.endsWith('tarde') ||
          (meridiem.endsWith('noche') && hour != 12) ||
          meridiem.endsWith('mediodia');
      hour = hour % 12 + (evening ? 12 : 0);
    }
    if (hour > 23 || minute > 59) return (null, const []);
    DateTime next(DateTime value) {
      if (match[1] == null && !value.isAfter(now)) {
        return DateTime(
          value.year,
          value.month,
          value.day + 1,
          value.hour,
          value.minute,
        );
      }
      return value;
    }

    final day = now.day + (match[1] == 'manana' ? 1 : 0);
    if (meridiem == null &&
        hour >= 1 &&
        hour <= 12 &&
        !hourText.startsWith('0')) {
      final choices = [
        DateTime(now.year, now.month, day, hour % 12, minute),
        DateTime(now.year, now.month, day, hour % 12 + 12, minute),
      ];
      return (
        null,
        choices.map(next).where((choice) => choice.isAfter(now)).toList(),
      );
    }
    final start = next(DateTime(now.year, now.month, day, hour, minute));
    return (start.isAfter(now) ? start : null, const []);
  }

  static String _title(
    String request,
    int prefixEnd,
    RegExpMatch? time,
    ScheduleKind kind,
  ) {
    final remainder = request.substring(prefixEnd);
    final before = time == null
        ? remainder
        : request.substring(prefixEnd, time.start);
    final after = time == null ? '' : request.substring(time.end);
    final title = [before, after]
        .join(' ')
        .trim()
        .replaceFirst(
          RegExp(
            r'^[,.:\s]*(?:(?:con\s+un\s+recordatorio(?:\s+(?:de|para))?|para|llamada|tit[úu]lo)\b\s*)?',
            caseSensitive: false,
          ),
          '',
        )
        .replaceFirst(RegExp(r'[,.:;!?\s]+$'), '')
        .trim();
    if (title.isEmpty) {
      if (kind == ScheduleKind.alarm) return 'Alarma de Victoria';
      return kind == ScheduleKind.timer ? 'Recordatorio de Victoria' : 'Cita';
    }
    return title.length > 120 ? title.substring(0, 120) : title;
  }

  Future<void> openAndroid({DateTime? alarmTime}) {
    const channel = MethodChannel('com.auramind.auramind_mobile/schedule');
    if (kind == ScheduleKind.alarm) {
      final date = alarmTime ?? start!;
      final now = DateTime.now();
      final today = DateTime(
        now.year,
        now.month,
        now.day,
        date.hour,
        date.minute,
      );
      final next = today.isAfter(now)
          ? today
          : DateTime(now.year, now.month, now.day + 1, date.hour, date.minute);
      if (date != next) {
        throw PlatformException(
          code: 'alarm_date',
          message: 'El reloj solo permite la próxima vez que llegue esa hora. Revisa el día.',
        );
      }
      return channel.invokeMethod<void>('alarm', {
        'title': title,
        'hour': date.hour,
        'minute': date.minute,
      });
    }
    return channel.invokeMethod<void>('timer', {
      'title': title,
      'seconds': ?seconds,
    });
  }

  static Future<List<Map<Object?, Object?>>> writableCalendars() async =>
      await _calendarChannel.invokeListMethod<Map<Object?, Object?>>(
        'calendars',
      ) ??
      const [];

  Future<void> saveAppointment(int calendar, DateTime selectedTime) async {
    final id = await _calendarChannel.invokeMethod<int>('saveAppointment', {
      'calendar': calendar,
      'title': title,
      'start': selectedTime.millisecondsSinceEpoch,
    });
    if (id == null) throw PlatformException(code: 'calendar_unavailable');
  }

  Future<List<Map<Object?, Object?>>> loadAgenda() async =>
      await _calendarChannel.invokeListMethod<Map<Object?, Object?>>('agenda', {
        'start': start!.millisecondsSinceEpoch,
        'end': end!.millisecondsSinceEpoch,
      }) ??
      const [];
}
