import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class NotesRepository {
  NotesRepository(this.token);
  final String token;
  static const _storage = FlutterSecureStorage();

  String get _key {
    final payload = token.split('.')[1];
    final subject = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(payload))),
    )['sub'];
    if (subject is! String || subject.isEmpty) throw const FormatException();
    return 'auramind_notes_$subject';
  }

  Future<List<String>> read() async {
    final raw = await _storage.read(key: _key);
    return List<String>.from(jsonDecode(raw ?? '[]'));
  }

  Future<void> write(List<String> notes) =>
      _storage.write(key: _key, value: jsonEncode(notes));

  Future<String> add(String body) async {
    try {
      final previous = await read();
      await write([body, ...previous]);
      return 'Nota guardada en este dispositivo.';
    } catch (_) {
      return 'No pude guardar la nota. Inténtalo de nuevo.';
    }
  }

  static final _command = RegExp(
    r'^[¡¿\s]*(?:victoria[\s,:.!]+)?(?:por favor[,\s]+)?'
    r'(?:(?:me\s+)?(?:puedes|podr[ií]as)\s+)?'
    r'(?:(?:agrega|añade|guarda|registra|anota|apunta)(?:r|me)?\s+que\b|'
    r'(?:agrega|añade|guarda|crea|escribe|anota|apunta)(?:r|me)?\s+'
    r'(?:(?:una|la|esta)\s+nota\b|(?:en|a) (?:mis |las )?notas\b)(?:\s+que\b)?|'
    r'(?:anota|apunta)\b(?!\s+(?:(?:una|la|esta) nota\b|en |que\b)))'
    r'[\s,:.]+([\s\S]+)$',
    caseSensitive: false,
  );
  static String? parse(String text) {
    final body = _command.firstMatch(text.trim())?[1]?.trim();
    if (body == null || !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(body)) {
      return null;
    }
    return body;
  }
}
