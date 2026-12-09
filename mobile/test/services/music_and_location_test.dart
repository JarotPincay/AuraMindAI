import 'package:auramind_mobile/services/location_sync_service.dart';
import 'package:auramind_mobile/services/music_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MusicService (D-07)', () {
    test('extrae el título o el enlace de una orden de reproducción', () {
      expect(MusicService.youtubeQuery('Victoria, ponme la canción Amárrame.'), 'Amárrame');
      expect(
        MusicService.youtubeQuery('¿Victoria, puedes reproducir la canción Amárrame, por favor?'),
        'Amárrame',
      );
      expect(MusicService.youtubeQuery('Victoria. Reproduce Amárrame'), 'Amárrame');
      expect(MusicService.youtubeQuery('Reproduce https://youtu.be/M7lc1UVf-VE'),
          'https://youtu.be/M7lc1UVf-VE');
      expect(MusicService.youtubeQuery('Anota mi presión 120/80'), isNull);
      expect(MusicService.youtubeQuery('Pon una alarma'), isNull);
    });

    test('interpreta peticiones musicales transcritas por Gemini Live', () {
      expect(
        MusicService.youtubeQuery(
          '¿Podrías reproducir la música I Want to Break Free? de Freddie Mercury.',
        ),
        'I Want to Break Free de Freddie Mercury',
      );
      expect(
        MusicService.youtubeQuery(
          'Bueno, realmente estoy hoy día un poco animado, me gustaría escuchar algo de música.',
        ),
        'música para escuchar',
      );
      expect(
        MusicService.youtubeQuery('Estoy pensando en escuchar música, ¿qué opinas?'),
        isNull,
      );
    });

    test('experimentalExtractionEnabled es false por defecto sin flag D-07', () {
      final service = MusicService();
      expect(service.experimentalExtractionEnabled, isFalse);
    });

    test('openContextualMusic retorna false si la característica no está habilitada', () async {
      final service = MusicService();
      final result = await service.openContextualMusic(
        const MusicTrackRequest(
          query: 'musica relajante',
          provider: MusicProvider.spotify,
        ),
      );
      expect(result, isFalse);
    });
  });

  group('LocationSyncService (HU6 / LOPDP)', () {
    test('captureIfAuthorized retorna null sin consentimiento (enabled=false)', () async {
      final service = LocationSyncService();
      final result = await service.captureIfAuthorized();
      expect(result, isNull);
    });

    test('readState devuelve estado deshabilitado por defecto', () async {
      final service = LocationSyncService();
      final state = await service.readState();
      expect(state.enabled, isFalse);
      expect(state.lastSyncedAt, isNull);
    });

    test('setEnabled habilita y establece lastSyncedAt', () async {
      final service = LocationSyncService();
      final state = await service.setEnabled(true);
      expect(state.enabled, isTrue);
      expect(state.lastSyncedAt, isNotNull);
    });
  });
}
