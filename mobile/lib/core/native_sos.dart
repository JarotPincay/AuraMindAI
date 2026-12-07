import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

class SosLocation {
  const SosLocation({
    required this.lat,
    required this.lng,
    required this.capturedAt,
  });

  final double lat;
  final double lng;
  final DateTime capturedAt;

  String get googleMapsUrl => 'https://maps.google.com/?q=$lat,$lng';

  Map<String, Object?> toJson() => {
    'lat': lat,
    'lng': lng,
    'captured_at': capturedAt.toIso8601String(),
  };

  factory SosLocation.fromJson(Map<String, dynamic> json) {
    final lat = json['lat'];
    final lng = json['lng'];
    final rawDate = json['captured_at'];
    if (lat is! num || lng is! num || rawDate is! String) {
      throw const FormatException('Ubicación SOS inválida.');
    }
    final parsed = DateTime.tryParse(rawDate);
    if (parsed == null) {
      throw const FormatException('Fecha de ubicación SOS inválida.');
    }
    return SosLocation(
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      capturedAt: parsed,
    );
  }
}

class SosContact {
  const SosContact({required this.name, required this.phone});

  final String name;
  final String phone;

  Map<String, String> toJson() => {'name': name, 'phone': phone};

  factory SosContact.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final phone = json['phone'];
    if (name is! String || phone is! String || phone.trim().isEmpty) {
      throw const FormatException('Contacto de emergencia inválido.');
    }
    return SosContact(name: name.trim(), phone: phone.trim());
  }
}

class SosDispatchResult {
  const SosDispatchResult({
    required this.smsLaunched,
    required this.locationIncluded,
    this.location,
    this.error,
  });

  final bool smsLaunched;
  final bool locationIncluded;
  final SosLocation? location;
  final String? error;
}

abstract interface class SosStorage {
  Future<List<SosContact>> readContacts();
  Future<void> saveContacts(List<SosContact> contacts);
  Future<SosLocation?> readLastLocation();
  Future<void> saveLastLocation(SosLocation location);
}

class SecureSosStorage implements SosStorage {
  SecureSosStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _contactsKey = 'auramind_sos_contacts';
  static const _locationKey = 'auramind_sos_last_location';
  final FlutterSecureStorage _storage;

  @override
  Future<List<SosContact>> readContacts() async {
    final raw = await _storage.read(key: _contactsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(SosContact.fromJson)
          .toList(growable: false);
    } on FormatException {
      return const [];
    }
  }

  @override
  Future<void> saveContacts(List<SosContact> contacts) async {
    final encoded = jsonEncode(contacts.map((c) => c.toJson()).toList());
    await _storage.write(key: _contactsKey, value: encoded);
  }

  @override
  Future<SosLocation?> readLastLocation() async {
    final raw = await _storage.read(key: _locationKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return SosLocation.fromJson(decoded);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> saveLastLocation(SosLocation location) async {
    await _storage.write(key: _locationKey, value: jsonEncode(location.toJson()));
  }
}

abstract interface class SosLocationProvider {
  Future<SosLocation?> getCurrentLocation(Duration timeout);
  Future<SosLocation?> getLastHardwareLocation();
}

class GeolocatorSosProvider implements SosLocationProvider {
  @override
  Future<SosLocation?> getCurrentLocation(Duration timeout) async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeout,
      ),
    );
    return SosLocation(
      lat: position.latitude,
      lng: position.longitude,
      capturedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<SosLocation?> getLastHardwareLocation() async {
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final position = await Geolocator.getLastKnownPosition();
    if (position == null) return null;
    return SosLocation(
      lat: position.latitude,
      lng: position.longitude,
      capturedAt: (position.timestamp).toUtc(),
    );
  }
}

abstract interface class SosIntentLauncher {
  Future<bool> launch(Uri uri);
}

class UrlLauncherSosIntent implements SosIntentLauncher {
  @override
  Future<bool> launch(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);
}

abstract interface class INativeSosService {
  Future<SosLocation?> resolveLocation({
    Duration timeout = const Duration(seconds: 4),
  });

  Future<SosDispatchResult> triggerEmergencyAlert({
    required List<String> contacts,
    required String userMessage,
  });

  Future<bool> callEmergencyLine({String number = '911'});
}

class NativeSosService implements INativeSosService {
  NativeSosService({
    SosStorage? storage,
    SosLocationProvider? locationProvider,
    SosIntentLauncher? launcher,
  }) : _storage = storage ?? SecureSosStorage(),
       _locationProvider = locationProvider ?? GeolocatorSosProvider(),
       _launcher = launcher ?? UrlLauncherSosIntent();

  final SosStorage _storage;
  final SosLocationProvider _locationProvider;
  final SosIntentLauncher _launcher;

  @override
  Future<SosLocation?> resolveLocation({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    try {
      final live = await _locationProvider.getCurrentLocation(timeout);
      if (live != null) {
        await _storage.saveLastLocation(live);
        return live;
      }
    } on Object {
      // Fallback silencioso para no bloquear alerta de emergencia.
    }

    try {
      final hwLast = await _locationProvider.getLastHardwareLocation();
      if (hwLast != null) {
        await _storage.saveLastLocation(hwLast);
        return hwLast;
      }
    } on Object {
      // Continuar al caché local cifrado.
    }

    return _storage.readLastLocation();
  }

  static String buildEmergencyBody({
    required String userMessage,
    SosLocation? location,
  }) {
    final trimmed = userMessage.trim();
    final base = trimmed.isEmpty
        ? 'ALERTA SOS AuraMind: Necesito ayuda urgente.'
        : trimmed;
    if (location == null) {
      return '$base Ubicación GPS no disponible en este momento.';
    }
    return '$base Mi ubicación: ${location.googleMapsUrl}';
  }

  @override
  Future<SosDispatchResult> triggerEmergencyAlert({
    required List<String> contacts,
    required String userMessage,
  }) async {
    final sanitized = contacts
        .map((c) => c.replaceAll(RegExp(r'[\s\-()]'), ''))
        .where((c) => c.isNotEmpty)
        .toList(growable: false);
    if (sanitized.isEmpty) {
      return const SosDispatchResult(
        smsLaunched: false,
        locationIncluded: false,
        error: 'Agrega al menos un contacto de emergencia antes de enviar SMS.',
      );
    }

    final location = await resolveLocation();
    final body = buildEmergencyBody(
      userMessage: userMessage,
      location: location,
    );
    final recipients = sanitized.join(',');
    final smsUri = Uri(
      scheme: 'sms',
      path: recipients,
      queryParameters: {'body': body},
    );

    try {
      final launched = await _launcher.launch(smsUri);
      if (!launched) {
        return SosDispatchResult(
          smsLaunched: false,
          locationIncluded: location != null,
          location: location,
          error:
              'No se pudo abrir la app de mensajes del teléfono. Intenta llamar al 911.',
        );
      }
      return SosDispatchResult(
        smsLaunched: true,
        locationIncluded: location != null,
        location: location,
      );
    } on Object {
      return SosDispatchResult(
        smsLaunched: false,
        locationIncluded: location != null,
        location: location,
        error: 'Error al abrir mensajería nativa. Usa la llamada directa al 911.',
      );
    }
  }

  @override
  Future<bool> callEmergencyLine({String number = '911'}) async {
    final sanitized = number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (sanitized.isEmpty) return false;
    try {
      return await _launcher.launch(Uri(scheme: 'tel', path: sanitized));
    } on Object {
      return false;
    }
  }
}
