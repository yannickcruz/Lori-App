import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class TokenStore {
  static const String _hfTokenKey = 'lori_hf_bearer_token';
  final FlutterSecureStorage? _secureStorage;
  String? _memoryToken;

  TokenStore({FlutterSecureStorage? secureStorage, bool useMemoryOnly = false})
      : _secureStorage = useMemoryOnly
            ? null
            : (secureStorage ?? const FlutterSecureStorage());

  Future<String?> getHfToken() async {
    if (_secureStorage == null) return _memoryToken;
    try {
      return await _secureStorage.read(key: _hfTokenKey);
    } catch (_) {
      return _memoryToken;
    }
  }

  Future<void> saveHfToken(String? token) async {
    final trimmed = token?.trim();
    _memoryToken = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (_secureStorage == null) return;
    try {
      if (_memoryToken == null) {
        await _secureStorage.delete(key: _hfTokenKey);
      } else {
        await _secureStorage.write(key: _hfTokenKey, value: _memoryToken);
      }
    } catch (_) {}
  }
}
