import 'dart:io' show Platform;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'linux.dart';

/// Small things kept on this device: the sign-in, a device number and settings.
/// The protected storage did not answer. That is not the same as having nothing saved.
class StoreShut implements Exception {
  const StoreShut();
}

abstract class Store {
  Future<String?> read(String key);

  /// Like [read], but throws [StoreShut] when the storage can't be read, so nobody takes a hiccup for an empty shelf.
  Future<String?> readSure(String key) => read(key);
  Future<void> write(String key, String? value);
}

/// Uses the system's own protected storage. A Linux computer may have none, and then a private file stands in.
class SecureStore extends Store {
  // A Mac copy that is not signed by a paid Apple account can only use the Mac's older keychain.
  static const _storage = FlutterSecureStorage(
      // Never wipe everything because of one unreadable value: the key to the user's chats is in here.
      aOptions: AndroidOptions(resetOnError: false),
      mOptions: MacOsOptions(usesDataProtectionKeychain: false));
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
  Future<String?> readSure(String key) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _storage.read(key: key) ?? await _spare?.read(key);
      } catch (_) {
        final spare = await _spare?.read(key).catchError((_) => null);
        if (spare != null) return spare;
        if (attempt >= 3) {
          // A Linux computer without any storage of its own has only the spare, and that one answered.
          if (_spare != null) return null;
          throw const StoreShut();
        }
        await Future<void>.delayed(Duration(milliseconds: 300 << attempt));
      }
    }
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
class MemoryStore extends Store {
  final _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String? value) async =>
      value == null ? _values.remove(key) : _values[key] = value;
}

/// Keeps an automatic test's values apart from a person's, deleting included.
class NamespacedStore extends Store {
  NamespacedStore(this._delegate, this.namespace);
  final Store _delegate;
  final String namespace;

  String _key(String key) => '$namespace:$key';

  @override
  Future<String?> read(String key) => _delegate.read(_key(key));

  @override
  Future<String?> readSure(String key) => _delegate.readSure(_key(key));

  @override
  Future<void> write(String key, String? value) => _delegate.write(_key(key), value);
}
