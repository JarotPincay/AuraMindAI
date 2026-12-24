import 'dart:convert';

import 'package:flutter/services.dart';

/// Local MASSIVE 1.1 model. Predictions alone never dispatch an action.
class MassiveSpanish {
  static List<String> _labels = const [];
  static Map<String, dynamic> _weights = const {};

  static Future<void> load() async {
    try {
      final data = jsonDecode(
        await rootBundle.loadString('assets/massive/es.json'),
      ) as Map<String, dynamic>;
      final labels = List<String>.from(data['labels']);
      final weights = data['weights'] as Map<String, dynamic>;
      if (labels.length != 60 || weights.isEmpty) {
        throw const FormatException();
      }
      _labels = labels;
      _weights = weights;
    } catch (_) {
      // Keep existing explicit commands available if the asset is missing.
      _labels = const [];
      _weights = const {};
    }
  }

  static final _words = RegExp(r'[a-zñ]+|[0-9]+');
  static final _intro = RegExp(
    r'^[¡¿\s]*(?:victoria[,.:!?\s]+)?(?:por favor[,\s]+)?(?:me puedes |puedes |podr[ií]as )?',
    caseSensitive: false,
  );
  static final _end = RegExp(r'(?:,? por favor)?[.?!]*$', caseSensitive: false);
  static final _negative = RegExp(
    r'\b(?:no|nunca|cancelar|cancela|borra|elimina|quita|excepto)\b',
    caseSensitive: false,
  );

  static String? classify(String text) {
    if (_labels.isEmpty || text.length > 300) return null;
    final folded = text
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll(RegExp('[úü]'), 'u');
    final tokens = <String>{};
    var previous = '^';
    for (final match in _words.allMatches(folded)) {
      final word = match[0]!.codeUnitAt(0) > 57 ? match[0]! : '#';
      tokens.add(word);
      tokens.add('${previous}_$word');
      previous = word;
    }
    if (tokens.isEmpty) return null;
    tokens.add('${previous}_\$');
    final scores = List<int>.filled(_labels.length, 0);
    for (final token in tokens) {
      final row = _weights[token] as List<dynamic>?;
      if (row == null) continue;
      for (var i = 0; i < row.length; i += 2) {
        scores[row[i] as int] += row[i + 1] as int;
      }
    }
    var best = 0;
    for (var i = 1; i < scores.length; i++) {
      if (scores[i] > scores[best]) best = i;
    }
    for (var i = 0; i < scores.length; i++) {
      if (i != best && scores[best] - scores[i] < 25) return null;
    }
    return _labels[best];
  }

  static final _alarm = RegExp(
    r'^(?:despi[eé]rtame|lev[aá]ntame|(?:quiero|necesito) (?:una )?alarma|necesito levantarme) (?:para )?((?:(?:hoy|mañana) )?a las? .+)$',
    caseSensitive: false,
  );
  static final _query = RegExp(
    r'^(?:qu[eé] hay en|c[oó]mo tengo|qu[eé] tengo en|mu[eé]strame) (?:mi |el |la )?(?:agenda|calendario) (?:para )?(hoy|esta semana|la (?:pr[oó]xima semana|semana pasada))$',
    caseSensitive: false,
  );
  static final _event = RegExp(
    r'^(?:añade|agrega|anade|a[nñ]adir|agregar) (?:al calendario )?(?:una? )?(cita|evento|reuni[oó]n) (.+)$',
    caseSensitive: false,
  );
  static final _music = RegExp(
    r'^(?:toca|t[oó]came|abre|escuchar) (?:la |las )?(?:m[uú]sica|canciones|canci[oó]n) (?:de )?(.+)$',
    caseSensitive: false,
  );
  static final _list = RegExp(
    r'^(?:añade|agrega|a[nñ]adir|agregar|apunta|pon) (.{1,120}?) (?:a|en) (?:mi|la) lista (?:de |del )(compras|la compra|supermercado|tareas|pendientes)$',
    caseSensitive: false,
  );

  /// Preserve the original transcript for display and any ordinary chat.
  static String command(String input) {
    if (input.length > 300 || _labels.isEmpty) return input;
    final text = input
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(_intro, '')
        .replaceFirst(_end, '');
    if (_negative.hasMatch(text)) return input;
    switch (classify(text)) {
      case 'alarm_set':
        final match = _alarm.firstMatch(text);
        if (match != null &&
            !RegExp(
              r'\b(?:lunes|martes|mi[eé]rcoles|jueves|viernes|s[aá]bado|domingo|cada|todos|semana|pasado)\b',
              caseSensitive: false,
            ).hasMatch(text)) {
          return 'Pon una alarma ${match[1]}';
        }
      case 'calendar_query':
        final match = _query.firstMatch(text);
        if (match != null) return 'Agenda ${match[1]}';
      case 'calendar_set':
        final match = _event.firstMatch(text);
        if (match != null &&
            RegExp(
              r'\b(?:hoy|mañana) a las? ',
              caseSensitive: false,
            ).hasMatch(text)) {
          return 'Agenda ${match[1]} ${match[2]}';
        }
      case 'play_music':
        final match = _music.firstMatch(text);
        if (match != null && !text.toLowerCase().contains('spotify')) {
          return 'Reproduce ${match[1]}';
        }
      case 'lists_createoradd':
        final match = _list.firstMatch(text);
        if (match != null) {
          final task = [
            'tareas',
            'pendientes',
          ].contains(match[2]!.toLowerCase());
          return 'Guarda una nota: ${task ? 'Tareas' : 'Compras'} · ${match[1]}';
        }
    }
    return input;
  }
}
