import 'api_client.dart';

class VitalRecord {
  const VitalRecord({
    required this.id,
    required this.type,
    required this.value,
    required this.unit,
    required this.recordedAt,
    this.notes,
  });

  final String id;
  final String type;
  final String value;
  final String unit;
  final DateTime recordedAt;
  final String? notes;

  factory VitalRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final type = json['type'];
    final value = json['value'];
    final unit = json['unit'];
    final rawDate = json['recorded_at'];
    final notes = json['notes'];
    if (id is! String ||
        type is! String ||
        value is! String ||
        unit is! String ||
        rawDate is! String) {
      throw const ApiException('El servidor devolvió un signo vital inválido.');
    }
    final parsedDate = DateTime.tryParse(rawDate);
    if (parsedDate == null) {
      throw const ApiException('Fecha de signo vital inválida.');
    }
    return VitalRecord(
      id: id,
      type: type,
      value: value,
      unit: unit,
      recordedAt: parsedDate,
      notes: notes is String ? notes : null,
    );
  }
}

class VitalsRepository {
  const VitalsRepository({required this.api});

  final ApiClient api;

  static final _bloodPressurePattern = RegExp(r'^\d{2,3}/\d{2,3}$');

  static String? validateInput({required String type, required String value}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Ingresa un valor.';
    if (type == 'blood_pressure' && !_bloodPressurePattern.hasMatch(trimmed)) {
      return 'Usa el formato sistólica/diastólica (ej. 120/80).';
    }
    if (const {
      'glucose',
      'heart_rate',
      'weight',
      'temperature',
    }.contains(type)) {
      if (double.tryParse(trimmed.replaceAll(',', '.'))?.isFinite != true) {
        return 'El valor debe ser numérico.';
      }
    }
    return null;
  }

  Future<List<VitalRecord>> fetchVitals({
    required String token,
    String? type,
    int limit = 50,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (type != null && type.isNotEmpty) 'type': type,
    };
    final response = await api.get(
      '/api/v1/vitals',
      token: token,
      query: query,
    );
    final rawList = response['vitals'];
    if (rawList is! List) {
      throw const ApiException(
        'El servidor devolvió signos vitales inválidos.',
      );
    }
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(VitalRecord.fromJson)
        .toList(growable: false);
  }

  Future<VitalRecord> createVital({
    required String token,
    required String type,
    required String value,
    required String unit,
    String? notes,
  }) async {
    final validationError = validateInput(type: type, value: value);
    if (validationError != null) {
      throw FormatException(validationError);
    }
    final response = await api.post('/api/v1/vitals', {
      'type': type,
      'value': type == 'symptom'
          ? value.trim()
          : value.trim().replaceAll(',', '.'),
      'unit': unit.trim(),
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    }, token: token);
    return VitalRecord.fromJson(response);
  }
}
