import 'dart:convert';

import 'package:auramind_mobile/data/api_client.dart';
import 'package:auramind_mobile/data/auth_repository.dart';
import 'package:auramind_mobile/data/expenses_repository.dart';
import 'package:auramind_mobile/data/vitals_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemoryProfileStore implements TokenStore, ProfileNameStore {
  String? token;
  String? name;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async => token = value;

  @override
  Future<void> delete() async => token = null;

  @override
  Future<String?> readName() async => name;

  @override
  Future<void> writeName(String value) async => name = value;

  @override
  Future<void> deleteName() async => name = null;
}

void main() {
  test('guarda y recupera peso decimal con coma', () async {
    late Map<String, dynamic> row;
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((request) async {
        if (request.method == 'POST') {
          row = {
            ...jsonDecode(request.body) as Map<String, dynamic>,
            'id': 'test',
            'recorded_at': '2026-12-01T00:00:00Z',
          };
          return http.Response(jsonEncode(row), 201);
        }
        return http.Response(
          jsonEncode({
            'vitals': [row],
          }),
          200,
        );
      }),
    );
    final repo = VitalsRepository(api: api);
    await repo.createVital(
      token: 'test',
      type: 'weight',
      value: '65,5',
      unit: 'kg',
    );
    expect((await repo.fetchVitals(token: 'test')).single.value, '65.5');
    api.close();
  });
  test('ApiClient GET sends query parameters and bearer token', () async {
    late http.Request captured;
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'vitals': [], 'total': 0}), 200);
      }),
    );

    final repo = VitalsRepository(api: api);
    final vitals = await repo.fetchVitals(
      token: 'jwt-123',
      type: 'blood_pressure',
      limit: 20,
    );

    expect(captured.method, 'GET');
    expect(captured.url.path, '/api/v1/vitals');
    expect(captured.url.queryParameters, {'limit': '20', 'type': 'blood_pressure'});
    expect(captured.headers['authorization'], 'Bearer jwt-123');
    expect(vitals, isEmpty);
    api.close();
  });

  test('VitalsRepository validates blood pressure format before calling API', () async {
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((_) async => fail('No debe llamar API con formato inválido')),
    );
    final repo = VitalsRepository(api: api);

    await expectLater(
      repo.createVital(
        token: 'jwt-123',
        type: 'blood_pressure',
        value: '120',
        unit: 'mmHg',
      ),
      throwsFormatException,
    );
    api.close();
  });

  test('ExpensesRepository parses decimal string amounts from FastAPI', () async {
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'expenses': [
              {
                'id': 'exp-1',
                'amount': '12.50',
                'currency': 'USD',
                'category': 'alimentos',
                'description': 'Almuerzo',
                'expense_date': '2026-12-06',
              },
            ],
            'total': 1,
          }),
          200,
        );
      }),
    );
    final repo = ExpensesRepository(api: api);
    final items = await repo.fetchExpenses(token: 'jwt-123');

    expect(items.single.amount, 12.50);
    expect(items.single.category, 'alimentos');
    api.close();
  });

  test('AuthRepository restores persisted user name and clears it on logout', () async {
    final store = _MemoryProfileStore();
    final api = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((_) async {
        return http.Response(
          jsonEncode({
            'access_token': 'jwt-abc',
            'user': {'full_name': 'María Pérez'},
          }),
          200,
        );
      }),
    );
    final auth = AuthRepository(api: api, tokenStore: store);

    await auth.login(email: 'maria@example.org', password: 'password123');
    final restored = await auth.restoreSession();
    expect(restored?.token, 'jwt-abc');
    expect(restored?.fullName, 'María Pérez');

    await auth.logout();
    expect(await auth.restoreSession(), isNull);
    expect(store.name, isNull);
    api.close();
  });

  test('pingHealth returns true on ok and false on network failure', () async {
    final okApi = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((_) async => http.Response('{"status":"ok"}', 200)),
    );
    expect(await okApi.pingHealth(), isTrue);
    okApi.close();

    final downApi = ApiClient(
      baseUrl: 'https://test.example',
      client: MockClient((_) async => http.Response('error', 503)),
    );
    expect(await downApi.pingHealth(), isFalse);
    downApi.close();
  });
}
