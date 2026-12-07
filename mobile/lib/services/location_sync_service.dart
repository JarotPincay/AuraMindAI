import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../core/native_sos.dart';

final _locationSettings = LocationSettings(
  accuracy: LocationAccuracy.best,
);

class LocationSyncState {
  const LocationSyncState({required this.enabled, this.lastSyncedAt});
  final bool enabled;
  final DateTime? lastSyncedAt;
}

abstract interface class ILocationSyncService {
  Future<LocationSyncState> readState();
  Future<LocationSyncState> setEnabled(bool enabled);
  Future<SosLocation?> captureIfAuthorized();
}

class LocationSyncService implements ILocationSyncService {
  LocationSyncService();

  @override
  Future<LocationSyncState> readState() async {
    // MVP: estado local en memoria, sin persistencia hasta HU6 completa.
    // Por defecto deshabilitado (requiere consentimiento explícito).
    return const LocationSyncState(enabled: false, lastSyncedAt: null);
  }

  @override
  Future<LocationSyncState> setEnabled(bool enabled) async {
    return LocationSyncState(
      enabled: enabled,
      lastSyncedAt: enabled ? DateTime.now() : null,
    );
  }

  @override
  Future<SosLocation?> captureIfAuthorized() async {
    final state = await readState();
    if (!state.enabled) {
      // Sin consentimiento: no invocar GPS ni almacenar coordenadas.
      return null;
    }
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: _locationSettings,
      ).timeout(const Duration(seconds: 10));
      return SosLocation(
        lat: position.latitude,
        lng: position.longitude,
        capturedAt: DateTime.now(),
      );
    } on Object {
      return null;
    }
  }
}
