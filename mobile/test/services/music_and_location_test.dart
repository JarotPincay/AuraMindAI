import 'package:auramind_mobile/services/location_sync_service.dart';
import 'package:auramind_mobile/services/music_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MusicService (D-07)', () {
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
