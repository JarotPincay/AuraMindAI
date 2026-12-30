import 'device_schedule.dart';

String _plain(String text) => text
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ñ', 'n')
    .replaceAll(RegExp(r'[¿?¡!,;.]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String spokenDate(DateTime date, {bool allDay = false}) {
  const months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];
  final day = '${date.day} de ${months[date.month - 1]}';
  if (allDay) return '$day, todo el día';
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute == 0
      ? ''
      : ':${date.minute.toString().padLeft(2, "0")}';
  final period = date.hour < 12
      ? 'mañana'
      : date.hour < 19
      ? 'tarde'
      : 'noche';
  return '$day a ${hour == 1 ? "la" : "las"} $hour$minute de la $period';
}

/// A single local voice request. Only an explicit answer to the final
/// question can authorize a write.
class VoiceCalendar {
  static final _medicine = RegExp(
    r'\b(?:medicinas?|medicamentos?|pastillas?|medicacion|capsulas?|tabletas?|remedios?)\b',
  );
  static final _add = RegExp(
    r'^(?:(?:quiero|necesito) (?:que )?)?(?:me )?(?:agreg|anad|anot|registr|guard|cre|pon|program|agend|recuerd|record|inclu)\w*\b',
  );
  static final _daily = RegExp(
    r'\b(?:todos los dias|todas las mananas|cada dia|diari[oa]|diariamente)\b',
  );
  static final _once = RegExp(
    r'\b(?:solo una vez|una sola vez|una vez|solo hoy|solo manana|sin repetir)\b',
  );
  static final _day = RegExp(r'\b(pasado manana|manana|hoy)\b');
  static final _query = RegExp(
    r'\b(?:agenda|agendas|calendario|reuniones?|reunion|citas?|eventos?|compromisos?|agendado|programado|calendar)\b',
  );
  static final _ask = RegExp(
    r'^(?:que|cual|cuales|cuando|cuantas?|tengo|hay|dime|dame|lee(?:r)?(?:me)?|leas|dictame|revis\w*|consult\w*|muestr\w*|ver|cuentame|hablame|decir(?:me)?|quiero saber|quiero conocer|quiero escuchar|quiero ver|quiero que (?:me )?(?:digas|leas|revises|consultes))\b',
  );

  static String clean(String text) => text
      .trim()
      .replaceAll(RegExp(r'[¿?¡!,;]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(
        RegExp(
          r'^(?:(?:hola|oye|ok|buenos días) )?(?:victoria[. ]+)?(?:por favor )?(?:(?:me )?(?:puedes|podr[ií]as) )?',
          caseSensitive: false,
        ),
        '',
      )
      .replaceFirst(RegExp(r'[. ]*por favor[. ]*$', caseSensitive: false), '')
      .trim();

  static DeviceSchedule? parse(String text, {DateTime? now}) {
    final input = clean(text);
    final plain = _plain(input);
    if (plain.startsWith('no ')) return null;
    final meds = _medicine.hasMatch(plain);
    if (meds &&
        _add.hasMatch(plain) &&
        !plain.contains('temporizador') &&
        !plain.contains('alarma')) {
      return const DeviceSchedule(
        kind: ScheduleKind.appointment,
        title: 'Medicina',
        medicine: true,
      );
    }
    if ((_ask.hasMatch(plain) ||
            RegExp(
              r'^(?:hoy|manana|esta semana|para manana|para hoy) (?:que|tengo|hay)\b',
            ).hasMatch(plain)) &&
        (meds ||
            _query.hasMatch(plain) ||
            RegExp(
              r'\bque (?:tengo|hay) (?:para )?(?:hoy|manana|esta semana)\b',
            ).hasMatch(plain))) {
      final result = DeviceSchedule.fromText(
        'Revisa mi calendario $plain',
        now: now,
      )!;
      if (!meds) return result;
      return DeviceSchedule(
        kind: result.kind,
        title: result.title.replaceFirst('Agenda', 'Medicinas'),
        start: result.start,
        end: result.end,
        medicine: true,
      );
    }
    final parsed = DeviceSchedule.fromText(input, now: now);
    if (parsed != null) return parsed;
    if (_add.hasMatch(plain) && _query.hasMatch(plain)) {
      return DeviceSchedule.fromText(
        'Agéndame ${input.substring(input.indexOf(" ") + 1)}',
        now: now,
      );
    }
    return null;
  }

  VoiceCalendar(this.request, String text, {DateTime? now}) {
    final instant = now ?? DateTime.now();
    title = request.medicine ? '' : request.title;
    date = request.start ?? request.pendingDay;
    if (request.start != null) {
      hour = date!.hour;
      minute = date!.minute;
    }
    _read(text, instant, initial: true);
  }

  final DeviceSchedule request;
  late String title;
  DateTime? date;
  int? hour;
  int minute = 0;
  bool ambiguous = false;
  bool? daily;
  bool confirming = false;
  bool confirmed = false;
  bool cancelled = false;
  List<Map<Object?, Object?>>? calendars;
  Map<Object?, Object?>? chosen;
  int attempts = 0;

  DateTime? get start {
    final day = date;
    if (day == null || hour == null || ambiguous) return null;
    return DateTime(day.year, day.month, day.day, hour!, minute);
  }

  DeviceSchedule get event => DeviceSchedule(
    kind: ScheduleKind.appointment,
    title: request.medicine ? DeviceSchedule.medicinePrefix + title : title,
    start: start,
    medicine: request.medicine,
    daily: daily == true,
  );

  void _read(String text, DateTime now, {bool initial = false}) {
    final input = clean(text);
    final plain = _plain(input);
    if (request.medicine) {
      if (_daily.hasMatch(plain)) daily = true;
      if (_once.hasMatch(plain)) daily = false;
      if (title.isEmpty) {
        var label = input.replaceFirst(
          RegExp(
            r'^.*?\b(?:medicinas?|medicamentos?|pastillas?|medicaci[oó]n|c[aá]psulas?|tabletas?|remedios?)\b\s*(?:(?:llamad[ao]|de|que se llama)\s+)?',
            caseSensitive: false,
          ),
          '',
        );
        label = label
            .split(
              RegExp(
                r'\b(?:a las?|todos los d[ií]as|todas las ma[ñn]anas|cada d[ií]a|diariamente|diari[oa]|hoy|ma[ñn]ana|pasado ma[ñn]ana|una vez|solo una vez|para|en \d+|en el calendario)\b',
                caseSensitive: false,
              ),
            )
            .first
            .replaceFirst(
              RegExp(r'^(?:se llama|es|tomar(?:me)?)\s+', caseSensitive: false),
              '',
            )
            .replaceAll(RegExp(r'^[.:\s]+|[.:\s]+$'), '');
        if (label.isNotEmpty &&
            label.length <= 100 &&
            !RegExp(r'^(?:si|no|a las|solo|\d+)$').hasMatch(_plain(label))) {
          title = label;
        }
      }
    }
    final day = _day.firstMatch(plain.replaceAll('de la manana', ''));
    if (day != null && !(ambiguous && plain == 'manana' && date != null)) {
      date = DateTime(
        now.year,
        now.month,
        now.day +
            (day[1] == 'hoy'
                ? 0
                : day[1] == 'manana'
                ? 1
                : 2),
      );
    }
    if (ambiguous &&
        RegExp(r'^(?:por |de )?(?:la )?(?:manana|tarde|noche|a m|p m|am|pm)$')
            .hasMatch(plain)) {
      hour =
          hour! % 12 + (RegExp(r'tarde|noche|p ?m').hasMatch(plain) ? 12 : 0);
      ambiguous = false;
    } else if (!initial || hour == null) {
      final clock = RegExp(
        r'\ba las?\s+.+',
        caseSensitive: false,
      ).firstMatch(input)?[0];
      final time =
          clock ??
          (!initial &&
                  !RegExp(r'^(?:hoy|manana|pasado manana)$').hasMatch(plain)
              ? 'a las $input'
              : '');
      if (time.isNotEmpty) {
        final parsed = DeviceSchedule.fromText(
          'Pon una alarma $time',
          now: now,
        )!;
        final value = parsed.start ?? parsed.timeChoices.firstOrNull;
        if (value != null) {
          hour = value.hour;
          minute = value.minute;
          ambiguous = parsed.timeChoices.isNotEmpty;
        }
      }
    }
    if (request.medicine && date == null && hour != null && !ambiguous) {
      final today = DateTime(now.year, now.month, now.day, hour!, minute);
      date = today.isAfter(now)
          ? today
          : DateTime(now.year, now.month, now.day + 1, hour!, minute);
    }
  }

  String? missing(DateTime now) {
    if (title.isEmpty) {
      return '¿Cómo se llama la medicina? También puedes decir una etiqueta privada.';
    }
    if (!request.medicine && date == null) {
      return '¿Para qué día? Puedes decir hoy, mañana o pasado mañana.';
    }
    if (ambiguous) return '¿De la mañana o de la tarde?';
    if (hour == null || start == null) return '¿A qué hora?';
    if (!start!.isAfter(now)) {
      hour = null;
      date = null;
      calendars = null;
      chosen = null;
      confirming = confirmed = false;
      return 'Esa hora ya pasó. ¿Qué día y a qué hora lo programo?';
    }
    if (request.medicine && daily == null) {
      return '¿Una sola vez o todos los días?';
    }
    return null;
  }

  String calendarQuestion() {
    final options = calendars!;
    if (options.length == 1) chosen = options.single;
    if (chosen == null) {
      final names = [
        for (final (i, c) in options.indexed) '${i + 1}, ${c["name"]}',
      ];
      return '¿En qué calendario lo guardo? ${names.join(". ")}. Dime el número.';
    }
    confirming = true;
    final repeat = daily == true ? 'todos los días desde el' : 'el';
    final detail = request.medicine
        ? 'con aviso al inicio'
        : 'durante treinta minutos';
    return '${event.title}, $repeat ${spokenDate(start!)}, $detail, en ${chosen!["name"]}. ¿Confirmas? Di sí o cancelar.';
  }

  void answer(String text, {DateTime? now}) {
    final value = _plain(clean(text));
    if (RegExp(r'^(?:no|cancela|cancelar|cancelalo|olvidalo|detente|para ya)\b')
        .hasMatch(value)) {
      cancelled = true;
      return;
    }
    if (confirming) {
      confirmed = RegExp(
        r'^(?:si|si confirmo|confirmo|confirmar|si guarda|si guardalo|guardalo|si por favor)$',
      ).hasMatch(value);
      return;
    }
    if (calendars != null) {
      final key = value.replaceFirst(
        RegExp(r'^(?:en )?(?:el |la )?(?:numero |opcion )?'),
        '',
      );
      const words = [
        'uno',
        'dos',
        'tres',
        'cuatro',
        'cinco',
        'seis',
        'siete',
        'ocho',
        'nueve',
        'diez',
      ];
      const order = ['primero', 'segundo', 'tercero', 'cuarto', 'quinto'];
      final ordinal = key.replaceFirst(RegExp(r'a$'), 'o');
      final number =
          int.tryParse(key) ??
          (order.contains(ordinal)
              ? order.indexOf(ordinal) + 1
              : words.indexOf(key) + 1);
      if (number > 0 && number <= calendars!.length) {
        chosen = calendars![number - 1];
      } else {
        final matches = calendars!.where(
          (c) =>
              _plain(c['name'] as String) == key ||
              (key == 'google' && c['google'] == true),
        );
        if (matches.length == 1) chosen = matches.single;
      }
      return;
    }
    _read(text, now ?? DateTime.now());
  }
}
