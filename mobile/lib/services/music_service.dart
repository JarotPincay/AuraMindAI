import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

enum MusicProvider { spotify, youtube }

enum MusicAction { search, next, pause, resume }

class MusicCommand {
  const MusicCommand(this.action, [this.query]);

  final MusicAction action;
  final String? query;

  static MusicCommand? fromTool(String name, Object? args) {
    if (name == 'siguiente_cancion') {
      return const MusicCommand(MusicAction.next);
    }
    if (name == 'pausar_musica') return const MusicCommand(MusicAction.pause);
    if (name == 'reanudar_musica') {
      return const MusicCommand(MusicAction.resume);
    }
    if (name != 'buscar_musica' || args is! Map) return null;
    final query = args['consulta'];
    if (query is! String ||
        query.trim().length < 2 ||
        query.trim().length > 160) {
      return null;
    }
    return MusicCommand(MusicAction.search, query.trim());
  }

  static MusicCommand? fromText(String message, {required bool hasQueue}) {
    final text = message.toLowerCase().trim().replaceAll(
      RegExp(r'^victoria[,.:!\s]+|[.!?]+$'),
      '',
    );
    if (RegExp(
      r'^(?:reanuda(?:r)?|contin[uú]a(?:r)?|sigue con|vuelve a reproducir)(?:\s+(?:(?:la|esta)\s+)?(?:m[uú]sica|canci[oó]n|reproducci[oó]n|reproduciendo))?$',
    ).hasMatch(text)) {
      return const MusicCommand(MusicAction.resume);
    }
    if (hasQueue &&
        RegExp(
          r'^(?:(?:pon|ponme|reproduce)\s+)?(?:otra(?:\s+canci[oó]n)?|siguiente(?:\s+canci[oó]n)?)$',
        ).hasMatch(text)) {
      return const MusicCommand(MusicAction.next);
    }
    if (hasQueue &&
        RegExp(r'^(?:pausa|pausar|det[eé]n)(?:\s+la m[uú]sica)?$')
            .hasMatch(text)) {
      return const MusicCommand(MusicAction.pause);
    }
    final query = MusicService.youtubeQuery(message);
    return query == null ? null : MusicCommand(MusicAction.search, query);
  }
}

class MusicTrackRequest {
  const MusicTrackRequest({required this.query, required this.provider});
  final String query;
  final MusicProvider provider;
}

abstract interface class IMusicService {
  bool get experimentalExtractionEnabled; // Por defecto false en MVP/producción
  Future<bool> openContextualMusic(MusicTrackRequest request);
}

class MusicService implements IMusicService {
  MusicService();

  static Uri? spotifySearch(String text) {
    final match = RegExp(
      r'^(?:victoria[, ]+)?(?:pon(?:me)?|busca|reproduce|quiero escuchar)\s+(?:en spotify\s+(.+)|(.+?)\s+en spotify)[.!?]*$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    final query = (match?[1] ?? match?[2])?.trim();
    if (query == null || query.isEmpty || query.length > 160) return null;
    return Uri.https(
      'open.spotify.com',
      '',
      null,
    ).replace(pathSegments: ['search', query]);
  }

  static final _youtubeCommand = RegExp(
    r'^(?:[¡¿]\s*)?(?:hola[, ]+)?(?:victoria[,.!: ]+)?(?:por favor[, ]+)?'
    r'(?:(?:me\s+)?puedes\s+|podr[ií]as\s+)?'
    r'(?:ponerme|poner|ponme|pon|reproducir|reproduce|reprod[uú]ceme|quiero escuchar|'
    r'busca(?:r)?\s+en\s+youtube)\s+(.+)$',
    caseSensitive: false,
  );

  // Gemini Live can transcribe introductory speech before the actual request.
  static final _spokenMusicRequest = RegExp(
    r'\b(?:me gustar[ií]a|quisiera|quiero|(?:me\s+)?puedes|podr[ií]as)\s+'
    r'(?:escuchar|o[ií]r|ponerme|poner|reproducir)\s+'
    r'((?:algo de m[uú]sica|(?:la|una)\s+(?:canci[oó]n|m[uú]sica)\b).*)$',
    caseSensitive: false,
  );

  static String? youtubeQuery(String message) {
    final text = message.trim().replaceAll(RegExp(r'\s+'), ' ');
    final match =
        _youtubeCommand.firstMatch(text) ??
        _spokenMusicRequest.firstMatch(text);
    if (match == null) return null;
    var query = match
        .group(1)!
        .replaceFirst(
          RegExp(
            r'^(?:la|una)\s+(?:canci[oó]n|m[uú]sica)\s+',
            caseSensitive: false,
          ),
          '',
        )
        .replaceFirst(
          RegExp(r'[, ]+por favor[.!?]*$', caseSensitive: false),
          '',
        )
        .replaceFirst(RegExp(r'\s+en youtube[.!?]*$', caseSensitive: false), '')
        .replaceFirst(RegExp(r'[?!]+\s+(?=de\s+)', caseSensitive: false), ' ')
        .replaceFirst(RegExp(r'[.!?]+$'), '')
        .trim();
    if (RegExp(
      r'^(?:algo de\s+)?m[uú]sica$',
      caseSensitive: false,
    ).hasMatch(query)) {
      query = 'música para escuchar';
    }
    if (RegExp(
      r'^(?:una alarma|una cita|un recordatorio|un temporizador|un ejemplo|mi presión)\b',
      caseSensitive: false,
    ).hasMatch(query)) {
      return null;
    }
    return query.length >= 2 && query.length <= 160 ? query : null;
  }

  static const bool _d07Enabled = bool.fromEnvironment(
    'D_07',
    defaultValue: false,
  );

  @override
  bool get experimentalExtractionEnabled => _d07Enabled && !kReleaseMode;

  @override
  Future<bool> openContextualMusic(MusicTrackRequest request) async {
    if (!experimentalExtractionEnabled) return false;
    final url = _buildUrl(request);
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }

  Uri _buildUrl(MusicTrackRequest request) {
    switch (request.provider) {
      case MusicProvider.spotify:
        return Uri.parse(
          'https://open.spotify.com/search/${Uri.encodeComponent(request.query)}',
        );
      case MusicProvider.youtube:
        return Uri.parse(
          'https://www.youtube.com/results?search_query=${Uri.encodeComponent(request.query)}',
        );
    }
  }
}
