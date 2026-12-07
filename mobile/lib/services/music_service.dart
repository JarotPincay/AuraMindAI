import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

enum MusicProvider { spotify, youtube }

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

  static const bool _d07Enabled = bool.fromEnvironment('D_07', defaultValue: false);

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
        return Uri.parse('https://open.spotify.com/search/${Uri.encodeComponent(request.query)}');
      case MusicProvider.youtube:
        return Uri.parse('https://www.youtube.com/results?search_query=${Uri.encodeComponent(request.query)}');
    }
  }
}
