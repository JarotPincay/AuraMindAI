import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_client.dart';

abstract interface class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

abstract interface class ProfileNameStore {
  Future<String?> readName();
  Future<void> writeName(String name);
  Future<void> deleteName();
}

class SecureTokenStore implements TokenStore, ProfileNameStore {
  SecureTokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _tokenKey = 'auramind_access_token';
  static const _nameKey = 'auramind_user_full_name';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _tokenKey);

  @override
  Future<void> write(String token) =>
      _storage.write(key: _tokenKey, value: token);

  @override
  Future<void> delete() => _storage.delete(key: _tokenKey);

  @override
  Future<String?> readName() => _storage.read(key: _nameKey);

  @override
  Future<void> writeName(String name) =>
      _storage.write(key: _nameKey, value: name);

  @override
  Future<void> deleteName() => _storage.delete(key: _nameKey);
}

class AuthResult {
  const AuthResult({required this.token, required this.fullName});

  final String token;
  final String fullName;
}

class AuthRepository {
  AuthRepository({
    required this.api,
    required this.tokenStore,
    ProfileNameStore? profileStore,
  }) : _profileStore =
           profileStore ??
           (tokenStore is ProfileNameStore ? tokenStore as ProfileNameStore : null);

  final ApiClient api;
  final TokenStore tokenStore;
  final ProfileNameStore? _profileStore;

  Future<AuthResult?> restoreSession() async {
    final token = await tokenStore.read();
    if (token == null || token.isEmpty) return null;
    final storedName = await _profileStore?.readName() ?? '';
    return AuthResult(token: token, fullName: storedName);
  }

  Future<AuthResult> login({
    required String email,
    required String password,
  }) async {
    final response = await api.post('/api/v1/auth/login', {
      'email': email.trim(),
      'password': password,
    });
    return _saveSession(response);
  }

  Future<AuthResult> register({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final response = await api.post('/api/v1/auth/register', {
      'email': email.trim(),
      'password': password,
      'full_name': fullName.trim(),
      'consent_health_data': true,
      'consent_professional_sharing': false,
      'consent_ai_processing': false,
    });
    return _saveSession(response);
  }

  Future<void> setAiProcessingConsent({
    required String token,
    required bool consent,
  }) async {
    final response = await api.post('/api/v1/auth/consent', {
      'consent_ai_processing': consent,
    }, token: token);
    if (response['consent_ai_processing'] != consent) {
      throw const ApiException(
        'El servidor no pudo actualizar el consentimiento de IA.',
      );
    }
  }

  Future<void> logout() async {
    await tokenStore.delete();
    await _profileStore?.deleteName();
  }

  Future<AuthResult> _saveSession(Map<String, dynamic> response) async {
    final token = response['access_token'];
    final user = response['user'];
    if (token is! String || token.isEmpty || user is! Map<String, dynamic>) {
      throw const ApiException(
        'El servidor devolvió datos de sesión inválidos.',
      );
    }
    final fullName = user['full_name'];
    if (fullName is! String) {
      throw const ApiException('El servidor devolvió un perfil inválido.');
    }
    await tokenStore.write(token);
    await _profileStore?.writeName(fullName);
    return AuthResult(token: token, fullName: fullName);
  }
}
