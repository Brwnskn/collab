import 'dart:io' show Platform;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'linux.dart';

/// Small things kept on this device: the sign-in, a device number and settings.
abstract class Store {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

/// Uses the system's own protected storage. A Linux computer may have none, and then a private file stands in.
class SecureStore implements Store {
  // A Mac copy that is not signed by a paid Apple account can only use the Mac's older keychain.
  static const _storage = FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));
  static final _spare = Platform.isLinux ? KeyFile() : null;

  @override
  Future<String?> read(String key) async {
    try {
      final value = await _storage.read(key: key);
      if (value != null) return value;
    } catch (_) {
      // Unreadable storage only means signing in again.
    }
    return _spare?.read(key).catchError((_) => null);
  }

  @override
  Future<void> write(String key, String? value) async {
    try {
      await (value == null ? _storage.delete(key: key) : _storage.write(key: key, value: value));
      await _spare?.write(key, null);
    } catch (_) {
      // Without the spare, the app still works; it just will not remember next time.
      await _spare?.write(key, value).catchError((_) {});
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
