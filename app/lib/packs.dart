import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:http/http.dart' as http;

/// One piece of a file: where it belongs in the file, and the fingerprint it must have.
typedef _Piece = ({String name, String file, int at, int size, String print});

/// Voices and ears that the app fetches by itself, in every store that has no packs of its own as Google Play has.
/// They come in small pieces from CollabRater's own address, so a broken connection only costs one piece.
/// The list of pieces is in the app, with a fingerprint for each, so nobody can hand over another file. tools/make_packs.sh makes both.
class WebPacks {
  WebPacks._(this._from, this._pieces, this._open, this._wait);

  /// Reads assets/voice/packs.txt. Null when the packs come from Google Play instead.
  static WebPacks? read(String list, {http.Client Function() client = http.Client.new, Duration wait = const Duration(seconds: 2)}) {
    final lines = [for (final l in list.split('\n')) if (l.trim().isNotEmpty) l.trim()];
    if (lines.isEmpty || !lines.first.startsWith('from https://')) return null;
    final pieces = <String, List<_Piece>>{};
    for (final l in lines.skip(1)) {
      final [path, size, print] = l.split(' ');
      final [pack, name] = path.split('/');
      final file = name.substring(0, name.lastIndexOf('.'));
      final all = pieces[pack] ??= [];
      final at = [for (final p in all) if (p.file == file) p.size].fold(0, (a, b) => a + b);
      all.add((name: name, file: file, at: at, size: int.parse(size), print: print));
    }
    return WebPacks._(lines.first.substring(5), pieces, client, wait);
  }

  final String _from;
  final Map<String, List<_Piece>> _pieces;
  final http.Client Function() _open;
  final Duration _wait;

  Set<String> get names => _pieces.keys.toSet();

  int sizeOf(String pack) => [for (final p in _pieces[pack] ?? const <_Piece>[]) p.size].fold(0, (a, b) => a + b);

  /// Fetches what is still missing into the folder [to]. False when it did not work. The next time it goes on from there.
  Future<bool> fetch(String pack, String to, void Function(int got, int all) tell) async {
    final pieces = _pieces[pack] ?? const <_Piece>[], all = sizeOf(pack);
    final client = _open();
    var got = 0;
    try {
      for (final p in pieces) {
        final file = File('$to/${p.file}');
        final has = await file.exists() ? await file.length() : 0;
        if (has < p.at + p.size) {
          final bytes = await _piece(client, pack, p, (n) => tell(got + n, all));
          if (bytes == null) return false;
          final out = await file.open(mode: FileMode.append);
          try {
            // The app may have been closed in the middle of a piece.
            await out.truncate(p.at);
            await out.setPosition(p.at);
            await out.writeFrom(bytes);
            await out.flush();
          } finally {
            await out.close();
          }
        }
        got += p.size;
        tell(got, all);
      }
      return pieces.isNotEmpty;
    } finally {
      client.close();
    }
  }

  Future<Uint8List?> _piece(http.Client client, String pack, _Piece p, void Function(int) tell) async {
    const patience = Duration(seconds: 30);
    for (var tries = 0; tries < 4; tries++) {
      if (tries > 0) await Future<void>.delayed(_wait * tries);
      try {
        final answer = await client.send(http.Request('GET', Uri.parse('$_from/$pack/${p.name}'))).timeout(patience);
        final bytes = BytesBuilder(copy: false);
        await for (final part in answer.stream.timeout(patience)) {
          bytes.add(part);
          if (answer.statusCode != 200 || bytes.length > p.size) break;
          tell(bytes.length);
        }
        final sound = bytes.takeBytes();
        if (answer.statusCode == 200 && sound.length == p.size && await _printOf(sound) == p.print) return sound;
      } on Exception {
        // The connection broke. It tries again.
      }
    }
    return null;
  }

  /// Away from the screen, so nothing stands still meanwhile.
  static Future<String> _printOf(Uint8List bytes) => Isolate.run(() async {
        final sum = await Sha256().hash(bytes);
        return [for (final b in sum.bytes) b.toRadixString(16).padLeft(2, '0')].join();
      });
}

/// The user's yes to a download, kept for one language and no other. Several languages share an ear, so a yes to one must never count for the next.
/// It lasts until that language is complete, so nobody is asked twice when the app was closed in the middle.
class VoiceYes {
  const VoiceYes(this.folder, this.language);
  final String folder;
  final String language;
  File get _file => File('$folder/yes-$language');
  bool get said => _file.existsSync();
  Future<void> say() => _file.writeAsString('1');
  Future<void> forget() async {
    if (said) await _file.delete();
  }
}
