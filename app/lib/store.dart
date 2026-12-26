import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Small things kept on this device: the sign-in, a device number and settings.
abstract class Store {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

/// Uses the system's own protected storage.
class SecureStore implements Store {
  // A Mac copy that is not signed by a paid Apple account can only use the Mac's older keychain.
  static const _storage = FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null; // Unreadable storage only means signing in again.
    }
  }

  @override
  Future<void> write(String key, String? value) async {
    try {
      await (value == null ? _storage.delete(key: key) : _storage.write(key: key, value: value));
    } catch (_) {
      // The app still works; it just will not remember next time.
    }
  }
}

/// Forgets everything when the app closes.
class MemoryStore implements Store {
  final _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String? value) async =>
      value == null ? _values.remove(key) : _values[key] = value;
}
