import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../data/api_client.dart';

class MusicScreen extends StatefulWidget {
  const MusicScreen({
    super.key,
    required this.api,
    required this.token,
    required this.query,
    required this.onClose,
    required this.volumePercent,
  });

  final ApiClient api;
  final String token;
  final String query;
  final VoidCallback onClose;
  final int volumePercent;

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
    _queue = const [];
    _results = _load(widget.query).then((results) {
      if (mounted && generation == _loadGeneration && results.isNotEmpty) {
        _queue = results;
        _play(results.first['video_id'] as String);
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

  void _play(String id) {
    if (_selectedId == id) {
      _player?.playVideo();
      return;
    }
    final player = _player;
    if (player == null) {
      final controller = YoutubePlayerController.fromVideoId(
        videoId: id,
        autoPlay: true,
      );
      _player = controller;
      _playerSubscription = controller.listen((state) {
        if (state.isReady) _applyVolume();
      });
    } else {
      player.loadVideoById(videoId: id);
    }
    setState(() => _selectedId = id);
  }

  bool next() {
    final index = _queue.indexWhere(
      (track) => track['video_id'] == _selectedId,
    );
    if (index < 0 || index + 1 >= _queue.length) return false;
    _play(_queue[index + 1]['video_id'] as String);
    return true;
  }

  bool pause() {
    final player = _player;
    if (player == null) return false;
    player.pauseVideo();
    return true;
  }

  bool resume() {
    final player = _player;
    if (player == null) return false;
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
    unawaited(_playerSubscription?.cancel());
    _player?.close();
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
                final results = loading ? _queue : snapshot.data ?? const [];
                return ListView(
                  children: [
                    if (_player case final player?)
                      YoutubePlayer(controller: player),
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
                        leading: const Icon(Icons.play_circle_outline),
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
