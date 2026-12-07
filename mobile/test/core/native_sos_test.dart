import 'package:auramind_mobile/core/native_sos.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemorySosStorage implements SosStorage {
  List<SosContact> contacts = [];
  SosLocation? lastLocation;

  @override
  Future<List<SosContact>> readContacts() async => contacts;

  @override
  Future<void> saveContacts(List<SosContact> updated) async {
    contacts = List.of(updated);
  }

  @override
  Future<SosLocation?> readLastLocation() async => lastLocation;

  @override
  Future<void> saveLastLocation(SosLocation location) async {
    lastLocation = location;
  }
}

class _FakeLocationProvider implements SosLocationProvider {
  _FakeLocationProvider({this.hardwareLast, this.throwOnLive = false});

  final SosLocation? hardwareLast;
  final bool throwOnLive;

  @override
  Future<SosLocation?> getCurrentLocation(Duration timeout) async {
    if (throwOnLive) throw StateError('GPS timeout');
    return null;
  }

  @override
  Future<SosLocation?> getLastHardwareLocation() async => hardwareLast;
}

class _FakeLauncher implements SosIntentLauncher {
  final launchedUris = <Uri>[];
  bool shouldSucceed = true;

  @override
  Future<bool> launch(Uri uri) async {
    launchedUris.add(uri);
    return shouldSucceed;
  }
}

void main() {
  test('falls back to cached storage location when live GPS times out', () async {
    final storage = _MemorySosStorage()
      ..lastLocation = SosLocation(
        lat: -2.1894,
        lng: -79.8891,
        capturedAt: DateTime.utc(2026, 12, 6),
      );
    final launcher = _FakeLauncher();
    final service = NativeSosService(
      storage: storage,
      locationProvider: _FakeLocationProvider(throwOnLive: true),
      launcher: launcher,
    );

    final result = await service.triggerEmergencyAlert(
      contacts: ['+593 99-123-4567'],
      userMessage: 'Ayuda urgente',
    );

    expect(result.smsLaunched, isTrue);
    expect(result.locationIncluded, isTrue);
    expect(launcher.launchedUris.single.scheme, 'sms');
    expect(launcher.launchedUris.single.path, '+593991234567');
    expect(
      launcher.launchedUris.single.queryParameters['body'],
      contains('https://maps.google.com/?q=-2.1894,-79.8891'),
    );
  });

  test('still launches SMS without coordinates when no GPS is available', () async {
    final storage = _MemorySosStorage();
    final launcher = _FakeLauncher();
    final service = NativeSosService(
      storage: storage,
      locationProvider: _FakeLocationProvider(),
      launcher: launcher,
    );

    final result = await service.triggerEmergencyAlert(
      contacts: ['0991234567'],
      userMessage: '',
    );

    expect(result.smsLaunched, isTrue);
    expect(result.locationIncluded, isFalse);
    expect(
      launcher.launchedUris.single.queryParameters['body'],
      contains('Ubicación GPS no disponible'),
    );
  });

  test('fails safely when no emergency contacts are provided', () async {
    final launcher = _FakeLauncher();
    final service = NativeSosService(
      storage: _MemorySosStorage(),
      locationProvider: _FakeLocationProvider(),
      launcher: launcher,
    );

    final result = await service.triggerEmergencyAlert(
      contacts: const [],
      userMessage: 'SOS',
    );

    expect(result.smsLaunched, isFalse);
    expect(result.error, isNotNull);
    expect(launcher.launchedUris, isEmpty);
  });

  test('launches tel URI for ECU 911', () async {
    final launcher = _FakeLauncher();
    final service = NativeSosService(
      storage: _MemorySosStorage(),
      locationProvider: _FakeLocationProvider(),
      launcher: launcher,
    );

    final launched = await service.callEmergencyLine();

    expect(launched, isTrue);
    expect(launcher.launchedUris.single.toString(), 'tel:911');
  });

  test('saves hardware last known location to storage when live GPS is null', () async {
    final storage = _MemorySosStorage();
    final hwLocation = SosLocation(
      lat: -0.1807,
      lng: -78.4678,
      capturedAt: DateTime.utc(2026, 12, 6),
    );
    final service = NativeSosService(
      storage: storage,
      locationProvider: _FakeLocationProvider(hardwareLast: hwLocation),
      launcher: _FakeLauncher(),
    );

    final resolved = await service.resolveLocation();

    expect(resolved?.lat, -0.1807);
    expect(storage.lastLocation?.lng, -78.4678);
  });
}
