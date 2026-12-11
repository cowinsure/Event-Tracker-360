import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

typedef Tokens = ({String access, String refresh});

/// JWTs live in the platform keystore (Keychain / Keystore / Credential Manager).
class TokenStore {
  TokenStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _access = 'access_token';
  static const _refresh = 'refresh_token';
  static const _userName = 'user_name';

  Tokens? _cache;

  Future<Tokens?> read() async {
    if (_cache != null) return _cache;
    final access = await _storage.read(key: _access);
    final refresh = await _storage.read(key: _refresh);
    if (access == null || refresh == null) return null;
    return _cache = (access: access, refresh: refresh);
  }

  Future<void> save(Tokens tokens) async {
    _cache = tokens;
    await _storage.write(key: _access, value: tokens.access);
    await _storage.write(key: _refresh, value: tokens.refresh);
  }

  Future<String?> readUserName() => _storage.read(key: _userName);

  Future<void> saveUserName(String name) => _storage.write(key: _userName, value: name);

  Future<void> clear() async {
    _cache = null;
    await _storage.deleteAll();
  }
}

final tokenStoreProvider = Provider<TokenStore>((ref) => TokenStore());
