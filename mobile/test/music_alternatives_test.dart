import 'package:auramind_mobile/screens/music_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

void main() {
  test('los bloqueos de inserción de YouTube se identifican sin leer HTML', () {
    for (final code in [101, 150]) {
      expect(YoutubeError.fromCode(code), YoutubeError.notEmbeddable);
    }
  });

  test('omite duplicados bloqueados y termina al agotar la cola', () {
    final options = MusicAlternatives();
    final queue = [
      {'video_id': 'a'},
      {'video_id': 'a'},
      {'video_id': 'b'},
    ];
    expect(options.block('a'), isTrue);
    expect(options.block('a'), isFalse);
    expect(options.next(queue), 'b');
    options.block('b');
    expect(options.next(queue), isNull);
    expect(options.searchOnce('piano'), 'piano audio oficial');
    expect(options.searchOnce('piano'), isNull);
    expect(MusicAlternatives().next(queue), 'a');
  });

  test('evita consultas adicionales para enlaces directos o textos largos', () {
    final options = MusicAlternatives();
    expect(options.searchOnce('https://youtu.be/ar3_C2HJszw'), isNull);
    expect(options.searchOnce('a' * 160), isNull);
  });
}
