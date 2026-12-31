import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'store.dart';

/// Keeps chats, documents and settings in one locked file on this device.
/// The key to it stays in the system's own protected storage.
class Vault {
  Vault(this._first, this._store) : _file = _first;
  final File? _first; // null in tests: nothing is written
  File? _file;
  final Store _store;
  static final _cipher = AesGcm.with256bits();

  /// Whose chats the first file holds. Only a fingerprint of the email is kept.
  Future<String?> owner() => _store.read('vaultOwner');
  static String _mark(String who) {
    // Two rounds of FNV, enough to tell the people on one device apart.
    var a = 0x811c9dc5, b = 0x01000193;
    for (final c in who.codeUnits) {
      a = ((a ^ c) * 0x01000193) & 0xffffffff;
      b = ((b + c) * 0x85ebca6b) & 0xffffffff;
    }
    return a.toRadixString(16).padLeft(8, '0') + b.toRadixString(16).padLeft(8, '0');
  }

  /// True when the open file is this person's. [before] is the owner's fingerprint, an email from an older copy, or nothing.
  bool isFor(String who, {required String before}) {
    final mark = _mark(who);
    final first = before.isEmpty || before == mark || before.toLowerCase() == who;
    return _file?.path == _first?.path ? first : _file!.path.endsWith('-$mark');
  }

  /// Remembers the first person on this device.
  Future<void> own(String who) async {
    if (_file?.path == _first?.path && await owner() == null) await _store.write('vaultOwner', _mark(who));
  }

  /// Opens the other person's file. The one that was open stays as it is.
  Future<void> moveTo(String who) async {
    await _saving.catchError((_) {});
    final first = _first;
    if (first == null) return;
    _file = await owner() == _mark(who) ? first : File('${first.path}-${_mark(who)}');
  }
  Future<void> _saving = Future.value();

  static List<int> _bytes(int n) {
    final random = Random.secure();
    return List.generate(n, (_) => random.nextInt(256));
  }

  /// Once the key could not be read, nothing is written. A new key would lock the user out of the old file for good.
  bool _shut = false;

  Future<List<int>> _key({required bool create}) async {
    final String? saved;
    try {
      saved = await _store.readSure('vaultKey');
    } on StoreShut {
      _shut = true;
      rethrow;
    }
    if (saved != null) return base64Decode(saved);
    if (!create) throw const FormatException('no key');
    final fresh = _bytes(32);
    await _store.write('vaultKey', base64Encode(fresh));
    // A key that was not really kept would make this file unreadable tomorrow.
    if (await _store.readSure('vaultKey') != base64Encode(fresh)) throw const StoreShut();
    return fresh;
  }

  /// Returns null when there is nothing saved. Throws if the file cannot be opened,
  /// so the caller never writes an empty workspace over somebody's work.
  Future<Map<String, dynamic>?> load() async {
    final file = _file;
    if (file == null || !await file.exists()) return null;
    final key = await _key(create: false);
    final locked = await file.readAsBytes();
    // Away from the screen, so a big file never freezes it.
    return _openAway(locked, key);
  }

  /// Saves one at a time, and swaps files at the end so a crash cannot leave half a file.
  Future<void> save(Map<String, dynamic> data) {
    final text = jsonEncode(data);
    return _saving = _saving.catchError((_) {}).then((_) async {
      final file = _file;
      if (file == null) return;
      if (_shut) throw const StoreShut();
      await file.parent.create(recursive: true);
      final key = await _key(create: true);
      final locked = await _lockAway(text, key);
      final next = File('${file.path}.new');
      await next.writeAsBytes(locked, flush: true);
      await next.rename(file.path);
    });
  }

  // On their own, so nothing but these values travels along.
  static Future<List<int>> _lockAway(String text, List<int> key) => Isolate.run(() => _lock(_small(text, level: 1), SecretKey(key)));
  static Future<Map<String, dynamic>> _openAway(List<int> locked, List<int> key) =>
      Isolate.run(() async => (jsonDecode(_whole(await _open(locked, SecretKey(key)))) as Map).cast<String, dynamic>());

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

  /// Packs words smaller, the way a ZIP does. Not a letter changes. (Carl, Dec 31, 2026: the app does this by itself.)
  static List<int> _small(String text, {int level = 6}) => GZipCodec(level: level).encode(utf8.encode(text));

  /// The words again, exactly as they were. Files from before were not packed.
  static String _whole(List<int> bytes) => utf8.decode(bytes.length > 1 && bytes[0] == 0x1f && bytes[1] == 0x8b ? gzip.decode(bytes) : bytes);

  static const _rounds = 210000;
  static Future<SecretKey> _fromPassword(String password, List<int> salt) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: _rounds, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);

  /// Locks data with a password. Used for backups and for locked AI keys. A backup has no lock when the user wants none.
  static Future<String> lockWithPassword(Object data, String? password) {
    final text = jsonEncode(data);
    return Isolate.run(() async {
      final small = _small(text);
      if (password == null) return jsonEncode({'app': 'CollabRater', 'v': 2, 'data': base64Encode(small)});
      final salt = _bytes(16);
      final locked = await _lock(small, await _fromPassword(password, salt));
      return jsonEncode({'app': 'CollabRater', 'v': 2, 'salt': base64Encode(salt), 'data': base64Encode(locked)});
    });
  }

  /// False for a backup that the user made without a password.
  static bool hasLock(String text) {
    try {
      return (jsonDecode(text) as Map).containsKey('salt');
    } catch (_) {
      return true;
    }
  }

  /// Throws if the password is wrong or the file was damaged.
  static Future<dynamic> openWithPassword(String text, String password) => Isolate.run(() async {
        final j = jsonDecode(text) as Map;
        // A newer app may lock its backups in another way. Guessing could bring back rubbish.
        if (j['app'] != 'CollabRater' || !const {1, 2}.contains(j['v'])) throw const FormatException('not a CollabRater file');
        final data = base64Decode(j['data'] as String), salt = j['salt'] as String?;
        return jsonDecode(_whole(salt == null ? data : await _open(data, await _fromPassword(password, base64Decode(salt)))));
      });
}
