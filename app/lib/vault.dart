import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'store.dart';

/// Keeps chats, documents and settings in one locked file on this device.
/// The key to it stays in the system's own protected storage.
class Vault {
  Vault(this._file, this._store);
  final File? _file; // null in tests: nothing is written
  final Store _store;
  static final _cipher = AesGcm.with256bits();
  Future<void> _saving = Future.value();

  static List<int> _bytes(int n) {
    final random = Random.secure();
    return List.generate(n, (_) => random.nextInt(256));
  }

  Future<SecretKey> _key({required bool create}) async {
    final saved = await _store.read('vaultKey');
    if (saved != null) return SecretKey(base64Decode(saved));
    if (!create) throw const FormatException('no key');
    final fresh = _bytes(32);
    await _store.write('vaultKey', base64Encode(fresh));
    return SecretKey(fresh);
  }

  /// Returns null when there is nothing saved. Throws if the file cannot be opened,
  /// so the caller never writes an empty workspace over somebody's work.
  Future<Map<String, dynamic>?> load() async {
    final file = _file;
    if (file == null || !await file.exists()) return null;
    final clear = await _open(await file.readAsBytes(), await _key(create: false));
    return (jsonDecode(utf8.decode(clear)) as Map).cast<String, dynamic>();
  }

  /// Saves one at a time, and swaps files at the end so a crash cannot leave half a file.
  Future<void> save(Map<String, dynamic> data) {
    final text = jsonEncode(data);
    return _saving = _saving.catchError((_) {}).then((_) async {
      final file = _file;
      if (file == null) return;
      await file.parent.create(recursive: true);
      final locked = await _lock(utf8.encode(text), await _key(create: true));
      final next = File('${file.path}.new');
      await next.writeAsBytes(locked, flush: true);
      await next.rename(file.path);
    });
  }

  /// Moves an unreadable file aside instead of deleting it.
  Future<void> setAside() async {
    final file = _file;
    if (file != null && await file.exists()) {
      await file.rename('${file.path}.unreadable-${DateTime.now().millisecondsSinceEpoch}');
    }
  }

  static Future<List<int>> _lock(List<int> clear, SecretKey key) async =>
      (await _cipher.encrypt(clear, secretKey: key)).concatenation();
  static Future<List<int>> _open(List<int> locked, SecretKey key) => _cipher.decrypt(
        SecretBox.fromConcatenation(locked, nonceLength: _cipher.nonceLength, macLength: 16),
        secretKey: key,
      );

  static const _rounds = 210000;
  static Future<SecretKey> _fromPassword(String password, List<int> salt) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: _rounds, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);

  /// Locks data with a password. Used for backups and for locked AI keys.
  static Future<String> lockWithPassword(Object data, String password) {
    final text = jsonEncode(data);
    return Isolate.run(() async {
      final salt = _bytes(16);
      final locked = await _lock(utf8.encode(text), await _fromPassword(password, salt));
      return jsonEncode({'app': 'CollabRater', 'v': 1, 'salt': base64Encode(salt), 'data': base64Encode(locked)});
    });
  }

  /// Throws if the password is wrong or the file was damaged.
  static Future<dynamic> openWithPassword(String text, String password) => Isolate.run(() async {
        final j = jsonDecode(text) as Map;
        if (j['app'] != 'CollabRater') throw const FormatException('not a CollabRater file');
        final key = await _fromPassword(password, base64Decode(j['salt'] as String));
        return jsonDecode(utf8.decode(await _open(base64Decode(j['data'] as String), key)));
      });
}
