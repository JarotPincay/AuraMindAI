import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../data/api_client.dart';

class MusicAlternatives {
  final _blocked = <String>{};
  bool _searched = false;

  bool block(String id) => _blocked.add(id);
  bool blocked(String id) => _blocked.contains(id);
  bool get firstFailure => _blocked.length == 1;

  String? next(Iterable<Map<String, dynamic>> tracks) {
    for (final track in tracks) {
      final id = track['video_id'] as String;
      if (!blocked(id)) return id;
    }
    return null;
  }

  String? searchOnce(String query) {
    final alternative = '$query audio oficial';
    if (_searched ||
        alternative.length > 160 ||
        YoutubePlayerController.convertUrlToId(query) != null) {
      return null;
    }
    _searched = true;
    return alternative;
  }
}

class MusicScreen extends StatefulWidget {
  const MusicScreen({
    super.key,
    required this.api,
    required this.token,
    required this.query,
    required this.onClose,
    required this.volumePercent,
    this.onAlternative,
  });

  final ApiClient api;
  final String token;
  final String query;
  final VoidCallback onClose;
  final int volumePercent;
  final VoidCallback? onAlternative;

  @override
  State<MusicScreen> createState() => MusicScreenState();
}

class MusicScreenState extends State<MusicScreen> {
  late Future<List<Map<String, dynamic>>> _results;
  List<Map<String, dynamic>> _queue = const [];
  YoutubePlayerController? _player;
  String? _selectedId;
  int? _volumeBeforeListening;
  StreamSubscription<YoutubePlayerValue>? _playerSubscription;
  int _appliedVolumePercent = 100;
  int _loadGeneration = 0;
  var _alternatives = MusicAlternatives();
  String? _originalId;
  String? _notice;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  @override
  void didUpdateWidget(MusicScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query) _loadQueue();
    if (widget.volumePercent != oldWidget.volumePercent) _applyVolume();
  }

  void _loadQueue() {
    final generation = ++_loadGeneration;
    _releasePlayer();
    _alternatives = MusicAlternatives();
    _paused = false;
    _originalId = _notice = _selectedId = null;
    _queue = const [];
    _results = _load(widget.query).then((results) {
      if (mounted && generation == _loadGeneration && results.isNotEmpty) {
        _queue = results;
        if (!_paused) _play(results.first['video_id'] as String);
      }
      return results;
    });
  }

  Future<List<Map<String, dynamic>>> _load(String query) async {
    final linkId = YoutubePlayerController.convertUrlToId(query);
    if (linkId != null && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(linkId)) {
      return [
        {'video_id': linkId, 'title': 'Vídeo de YouTube', 'channel': ''},
      ];
    }
    final response = await widget.api.get(
      '/api/v1/music/search',
      token: widget.token,
      query: {'q': query},
    );
    return (response['results'] as List).cast<Map<String, dynamic>>();
  }

  void _releasePlayer() {
    unawaited(_playerSubscription?.cancel());
    _playerSubscription = null;
    _player?.close();
    _player = null;
    _volumeBeforeListening = null;
    _appliedVolumePercent = 100;
  }

  Future<void> _unavailable(String id) async {
    if (!_alternatives.block(id)) return;
    _releasePlayer();
    final generation = _loadGeneration;
    _originalId ??= id;
    final direct = YoutubePlayerController.convertUrlToId(widget.query) != null;
    if (_alternatives.firstFailure && !direct && !_paused) {
      widget.onAlternative?.call();
    }
    setState(() => _notice = 'YouTube no permite reproducir este vídeo aquí.');
    if (_paused || direct) return;
    if (_tryAlternative()) return;
    if (_alternatives.searchOnce(widget.query) case final query?) {
      setState(() => _notice = 'Buscando otra versión…');
      try {
        final extra = await _load(query);
        if (!mounted || generation != _loadGeneration || _paused) return;
        final ids = _queue.map((track) => track['video_id']).toSet();
        _queue = [
          ..._queue,
          ...extra.where((track) => ids.add(track['video_id'])),
        ];
        if (_tryAlternative()) return;
      } on ApiException {
        // The original video can still be opened on YouTube.
      }
    }
    if (mounted && generation == _loadGeneration && !_paused) {
      setState(() => _notice = 'No encontré otra versión disponible aquí.');
    }
  }

  bool _tryAlternative() {
    final id = _alternatives.next(_queue);
    if (id == null) return false;
    _play(id, alternative: true);
    return true;
  }

  Future<void> _openYoutube(String id) async {
    try {
      if (await launchUrl(
        Uri.https('www.youtube.com', '/watch', {'v': id}),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on Exception {
      // Show a local message instead of a platform exception.
    }
    if (mounted) setState(() => _notice = 'No se pudo abrir YouTube.');
  }

  void _play(String id, {bool alternative = false}) {
    if (_alternatives.blocked(id)) {
      unawaited(_openYoutube(id));
      return;
    }
    if (!alternative) {
      _originalId = null;
      _notice = null;
    } else {
      _notice = 'El vídeo original está bloqueado aquí. Probando otra versión.';
    }
    _paused = false;
    ++_loadGeneration;
    if (_selectedId == id) {
      _player?.playVideo();
      return;
    }
    _releasePlayer();
    final controller = YoutubePlayerController.fromVideoId(
      videoId: id,
      autoPlay: true,
    );
    _player = controller;
    _playerSubscription = controller.listen((state) {
      if (!mounted || controller != _player) return;
      if (state.error == YoutubeError.notEmbeddable ||
          state.error == YoutubeError.videoNotFound) {
        unawaited(_unavailable(id));
        return;
      }
      if (state.isReady) _applyVolume();
    });
    setState(() => _selectedId = id);
  }

  bool next() {
    final index = _queue.indexWhere(
      (track) => track['video_id'] == _selectedId,
    );
    if (index < 0) return false;
    final id = _alternatives.next(_queue.skip(index + 1));
    if (id == null) return false;
    _play(id);
    return true;
  }

  bool pause() {
    _paused = true;
    if (_player == null && _originalId != null && mounted) {
      ++_loadGeneration;
      setState(() => _notice = 'Puedes abrir el vídeo original en YouTube.');
    }
    final player = _player;
    if (player == null) return false;
    player.pauseVideo();
    return true;
  }

  bool resume() {
    _paused = false;
    final player = _player;
    if (player == null) {
      final id = _alternatives.next(_queue);
      if (id == null) return false;
      _play(id);
      return true;
    }
    player.playVideo();
    return true;
  }

  void _applyVolume() {
    final player = _player;
    final percent = widget.volumePercent;
    if (player == null ||
        !player.value.isReady ||
        !player.supportsVolume ||
        _appliedVolumePercent == percent) {
      return;
    }
    final originalVolume = _volumeBeforeListening ?? player.volume;
    _volumeBeforeListening = percent == 100 ? null : originalVolume;
    _appliedVolumePercent = percent;
    player.setVolume(originalVolume * percent ~/ 100);
  }

  @override
  void dispose() {
    _releasePlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: 16),
                  child: Text('Música'),
                ),
              ),
              IconButton(
                tooltip: 'Reanudar música',
                onPressed: _player == null ? null : resume,
                icon: const Icon(Icons.play_arrow),
              ),
              IconButton(
                tooltip: 'Siguiente canción',
                onPressed: () {
                  if (!next()) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('No hay otra canción en la cola.'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.skip_next),
              ),
              IconButton(
                tooltip: 'Cerrar reproductor',
                onPressed: widget.onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _results,
              builder: (context, snapshot) {
                final error = snapshot.error;
                final loading =
                    snapshot.connectionState != ConnectionState.done;
                final results = _queue;
                return ListView(
                  children: [
                    if (_player case final player?)
                      YoutubePlayer(key: ObjectKey(player), controller: player),
                    if (_notice != null)
                      Text(_notice!, textAlign: TextAlign.center),
                    if (_originalId case final id?)
                      TextButton.icon(
                        onPressed: () => _openYoutube(id),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Abrir original en YouTube'),
                      ),
                    if (loading) const LinearProgressIndicator(),
                    if (snapshot.hasError)
                      Text(
                        error is ApiException
                            ? error.message
                            : 'No se pudo cargar la búsqueda.',
                        textAlign: TextAlign.center,
                      )
                    else if (!loading && results.isEmpty)
                      const Text(
                        'No se encontraron vídeos disponibles.',
                        textAlign: TextAlign.center,
                      ),
                    for (final result in results)
                      ListTile(
                        leading: Icon(
                          _alternatives.blocked(result['video_id'] as String)
                              ? Icons.open_in_new
                              : Icons.play_circle_outline,
                        ),
                        title: Text(result['title'] as String),
                        subtitle: Text(result['channel'] as String),
                        selected: _selectedId == result['video_id'],
                        onTap: () => _play(result['video_id'] as String),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
