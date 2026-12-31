import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'mail_letters.dart';

/// Reads the user's own inbox, of any company that offers IMAP. (Carl, Dec 31, 2026: any email, not only Gmail.)
/// The device talks straight to that company. Nothing passes B², and nothing in the mailbox is changed, not even what counts as read.
class MailAccount {
  const MailAccount(this.address, this.password, this.server);
  factory MailAccount.fromJson(Map<String, dynamic> j) => MailAccount(j['address'], j['password'], j['server']);
  final String address, password, server;
  Map<String, dynamic> toJson() => {'address': address, 'password': password, 'server': server};
}

/// 'login' when the company refuses the address or the password, 'offline' when it can't be reached.
class MailProblem implements Exception {
  const MailProblem(this.name);
  final String name;
}

class Letter {
  const Letter({required this.uid, required this.from, required this.subject, this.date, this.seen = true});
  final int uid;
  final String from, subject;
  final DateTime? date;
  final bool seen;

  /// Only the address, for an answer.
  String get replyTo => RegExp(r'<([^<>\s]+@[^<>\s]+)>').firstMatch(from)?[1] ?? from.trim();
}

/// Microsoft lets no app in with a password any more, only through its own sign-in.
bool microsoftMail(String address) => RegExp(r'@(outlook|hotmail|live|msn)\.[a-z.]+$').hasMatch(address.trim().toLowerCase());

/// Where a company keeps the inbox. For an unknown one it is a guess that the user can change.
String mailServer(String address) {
  final home = address.trim().toLowerCase().split('@').last;
  return switch (home) {
    'gmail.com' || 'googlemail.com' => 'imap.gmail.com',
    'icloud.com' || 'me.com' || 'mac.com' => 'imap.mail.me.com',
    'aol.com' => 'imap.aol.com',
    'gmx.com' => 'imap.gmx.com',
    'gmx.net' || 'gmx.de' || 'gmx.at' || 'gmx.ch' => 'imap.gmx.net',
    _ when home.startsWith('yahoo.') || home == 'ymail.com' => 'imap.mail.yahoo.com',
    _ => 'imap.$home',
  };
}

typedef MailLine = Future<Socket> Function(String server);
Future<Socket> _secure(String server) => SecureSocket.connect(server, 993, timeout: const Duration(seconds: 15));

/// The newest emails, the newest first.
Future<List<Letter>> readInbox(MailAccount a, {MailLine line = _secure, int most = 30}) => _with(a, line, (m) async {
      final last = await m.open();
      if (last == 0) return const <Letter>[];
      final first = last > most ? last - most + 1 : 1;
      final letters = <Letter>[];
      for (final (words, block) in await m.ask('FETCH $first:$last (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE)])')) {
        final uid = RegExp(r'\bUID (\d+)').firstMatch(words)?[1];
        if (uid == null || block == null) continue;
        final head = _headers(latin1.decode(block));
        letters.add(Letter(
          uid: int.parse(uid),
          from: headerWords(head['from'] ?? ''),
          subject: headerWords(head['subject'] ?? ''),
          date: mailDate(head['date'] ?? ''),
          seen: words.contains(r'\Seen'),
        ));
      }
      return letters.reversed.toList();
    });

/// The words of one email, and the names of the files in it.
Future<({String text, List<String> files})> readLetter(MailAccount a, int uid, {MailLine line = _secure}) => _with(a, line, (m) async {
      await m.open();
      // Large files at the end are not needed to read the words.
      for (final (_, block) in await m.ask('UID FETCH $uid (BODY.PEEK[]<0.3000000>)')) {
        if (block != null) return _apart(block);
      }
      throw const MailProblem('offline');
    });

/// A long email is taken apart beside the app, so that the screen never stops.
Future<({String text, List<String> files})> _apart(Uint8List mail) => Isolate.run(() => mailWords(mail));

Future<R> _with<R>(MailAccount a, MailLine line, Future<R> Function(_Imap) work) async {
  Socket? socket;
  try {
    socket = await line(a.server);
    final m = _Imap(socket);
    await m.signIn(a.address.trim(), a.password);
    return await work(m);
  } on MailProblem {
    rethrow;
  } on Exception {
    throw const MailProblem('offline');
  } finally {
    socket?.destroy();
  }
}

/// As much of IMAP as reading needs.
class _Imap {
  _Imap(this._socket) : _in = StreamIterator(_socket);
  final Socket _socket;
  final StreamIterator<Uint8List> _in;
  Uint8List _have = Uint8List(0);
  int _at = 0, _asked = 0;

  Future<void> _more() async {
    if (!await _in.moveNext().timeout(const Duration(seconds: 30))) throw const MailProblem('offline');
    final rest = Uint8List.sublistView(_have, _at);
    _have = (BytesBuilder(copy: false)..add(rest)..add(_in.current)).takeBytes();
    _at = 0;
  }

  Future<String> _line() async {
    var from = _at;
    while (true) {
      final end = _have.indexOf(10, from);
      if (end >= 0) {
        final text = latin1.decode(Uint8List.sublistView(_have, _at, end)).trimRight();
        _at = end + 1;
        return text;
      }
      from = _have.length - _at;
      if (from > 1000000) throw const MailProblem('offline');
      await _more();
    }
  }

  Future<Uint8List> _block(int size) async {
    if (size > 20000000) throw const MailProblem('offline');
    final all = BytesBuilder();
    while (true) {
      final take = size - all.length < _have.length - _at ? size - all.length : _have.length - _at;
      all.add(Uint8List.sublistView(_have, _at, _at + take));
      _at += take;
      if (all.length == size) return all.takeBytes();
      await _more();
    }
  }

  /// One answer: its words, and the block of bytes that came with it.
  Future<(String, Uint8List?)> _answer() async {
    var words = await _line();
    Uint8List? block;
    while (true) {
      final size = RegExp(r'\{(\d+)\}$').firstMatch(words);
      if (size == null) return (words, block);
      block = await _block(int.parse(size[1]!));
      words = '${words.substring(0, size.start)} ${await _line()}';
    }
  }

  Future<List<(String, Uint8List?)>> ask(String command, {String? then}) async {
    final tag = 'c${++_asked}';
    _socket.add(utf8.encode('$tag $command\r\n'));
    final answers = <(String, Uint8List?)>[];
    while (true) {
      final answer = await _answer();
      if (answer.$1.startsWith('$tag ')) {
        if (!answer.$1.startsWith('$tag OK')) throw MailProblem(_asked == 1 ? 'login' : 'offline');
        return answers;
      }
      if (answer.$1.startsWith('+') && then != null) {
        _socket.add(utf8.encode('$then\r\n'));
        then = null;
      } else {
        answers.add(answer);
      }
    }
  }

  Future<void> signIn(String address, String password) async {
    await _line();
    // Google and Apple show an app password in groups. The spaces and lines between them are not part of it.
    final groups = RegExp(r'^[a-z]{4}([ -][a-z]{4}){3}$').hasMatch(password.trim());
    final word = groups ? password.trim().replaceAll(' ', '') : password;
    await ask('AUTHENTICATE PLAIN', then: base64Encode(utf8.encode('\u0000$address\u0000$word')));
  }

  /// Opens the inbox only for reading. Returns how many emails are in it.
  Future<int> open() async {
    for (final (words, _) in await ask('EXAMINE INBOX')) {
      final many = RegExp(r'^\* (\d+) EXISTS').firstMatch(words);
      if (many != null) return int.parse(many[1]!);
    }
    return 0;
  }
}

Map<String, String> _headers(String text) => {
      for (final l in text.replaceAll(RegExp(r'\r?\n[ \t]+'), ' ').split(RegExp(r'\r?\n')).reversed)
        if (l.indexOf(':') case final i when i > 0) l.substring(0, i).trim().toLowerCase(): l.substring(i + 1).trim(),
    };

String _letters(List<int> bytes, String alphabet) {
  final name = alphabet.trim().toLowerCase();
  final upper = mailLetters[const {'iso-8859-1', 'latin1', 'cp1252'}.contains(name) ? 'windows-1252' : name];
  if (upper == null) return utf8.decode(bytes, allowMalformed: true);
  return String.fromCharCodes([for (final b in bytes) b < 128 ? b : upper.codeUnitAt(b - 128)]);
}

List<int> _quoted(String text, {bool header = false}) {
  final out = <int>[];
  final t = header ? text.replaceAll('_', ' ') : text.replaceAll(RegExp(r'=[ \t]*\r?\n'), '');
  for (var i = 0; i < t.length; i++) {
    final code = t[i] == '=' && i + 2 < t.length ? int.tryParse(t.substring(i + 1, i + 3), radix: 16) : null;
    out.add(code ?? t.codeUnitAt(i) & 0xff);
    if (code != null) i += 2;
  }
  return out;
}

List<int> _base64(String text) {
  final clean = text.replaceAll(RegExp('[^A-Za-z0-9+/]'), '');
  return base64.decode(clean.substring(0, clean.length ~/ 4 * 4) + switch (clean.length % 4) {
    2 => '${clean.substring(clean.length - 2)}==',
    3 => '${clean.substring(clean.length - 3)}=',
    _ => '',
  });
}

/// A subject or a name, which emails pack as =?alphabet?B?...?=.
String headerWords(String raw) {
  final pack = RegExp(r'=\?([^?\s]+)\?([bBqQ])\?([^?]*)\?=');
  final out = StringBuffer();
  var at = 0, alphabet = '', bytes = <int>[];
  void flush() {
    out.write(_letters(bytes, alphabet));
    bytes = [];
  }

  for (final m in pack.allMatches(raw)) {
    final between = raw.substring(at, m.start);
    final name = m[1]!.split('*').first.toLowerCase();
    // One letter can be cut in two between packs, so packs of the same alphabet are joined first.
    if (between.trim().isNotEmpty || name != alphabet) flush();
    if (between.trim().isNotEmpty || at == 0) out.write(_letters(latin1.encode(between), 'utf-8'));
    alphabet = name;
    try {
      bytes.addAll(m[2]!.toLowerCase() == 'b' ? _base64(m[3]!) : _quoted(m[3]!, header: true));
    } on FormatException {
      bytes.addAll(latin1.encode(m[3]!));
    }
    at = m.end;
  }
  flush();
  out.write(_letters(latin1.encode(raw.substring(at)), 'utf-8'));
  return '$out'.replaceAll(RegExp(r'[\u0000-\u001f]+'), ' ').trim();
}

DateTime? mailDate(String text) {
  final m = RegExp(r'(\d{1,2}) ([A-Za-z]{3})[a-z]* (\d{4}) (\d{1,2}):(\d{2})(?::(\d{2}))?(?: ([+-])(\d{2})(\d{2}))?').firstMatch(text);
  if (m == null) return null;
  final month = 'janfebmaraprmayjunjulaugsepoctnovdec'.indexOf(m[2]!.toLowerCase());
  if (month < 0 || month % 3 != 0) return null;
  final time = DateTime.utc(int.parse(m[3]!), month ~/ 3 + 1, int.parse(m[1]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6] ?? '0'));
  final off = Duration(hours: int.parse(m[8] ?? '0'), minutes: int.parse(m[9] ?? '0'));
  return m[7] == '-' ? time.add(off) : time.subtract(off);
}

/// The words of an email, without its looks. Plain words come first, and a web page only where there are none.
({String text, List<String> files}) mailWords(List<int> mail) {
  final plain = <String>[], pages = <String>[], files = <String>[];
  void part(String all, int deep) {
    final gap = RegExp(r'\r?\n\r?\n').firstMatch(all);
    final head = _headers(gap == null ? all : all.substring(0, gap.start)), body = gap == null ? '' : all.substring(gap.end);
    final type = head['content-type'] ?? 'text/plain', kind = type.split(';').first.trim().toLowerCase();
    String? of(String line, String name) {
      final m = RegExp('\\b$name\\*?=(?:"([^"]*)"|([^;\\s]+))', caseSensitive: false).firstMatch(line);
      return m?[1] ?? m?[2];
    }

    final edge = of(type, 'boundary');
    if (kind.startsWith('multipart/') && edge != null && deep < 10) {
      final pieces = '\n$body'.split(RegExp('\\r?\\n--${RegExp.escape(edge)}'));
      for (final p in pieces.skip(1)) {
        if (p.startsWith('--')) break;
        part(p.replaceFirst(RegExp(r'^[ \t]*\r?\n'), ''), deep + 1);
      }
      return;
    }
    final place = head['content-disposition'] ?? '', name = of(place, 'filename') ?? of(type, 'name');
    if (!kind.startsWith('text/') || place.toLowerCase().startsWith('attachment')) {
      if (name != null) files.add(headerWords(name));
      return;
    }
    List<int> bytes;
    try {
      bytes = switch ((head['content-transfer-encoding'] ?? '').toLowerCase()) {
        'base64' => _base64(body),
        'quoted-printable' => _quoted(body),
        _ => latin1.encode(body),
      };
    } on FormatException {
      bytes = latin1.encode(body);
    }
    final words = _letters(bytes, of(type, 'charset') ?? 'utf-8').replaceAll('\r\n', '\n').trim();
    if (words.isNotEmpty) kind == 'text/html' ? pages.add(pageWords(words)) : plain.add(words);
  }

  part(latin1.decode(mail), 0);
  return (text: (plain.isNotEmpty ? plain : pages).join('\n\n'), files: files);
}

/// The words of a web page.
String pageWords(String page) {
  const names = {'nbsp': ' ', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'amp': '&'};
  return page
      .replaceAll(RegExp(r'<(head|style|script|title)\b[\s\S]*?</\1\s*>|<!--[\s\S]*?-->', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'<(br|/p|/div|/tr|/li|/h[1-6]|/table)\b[^>]*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]{1,6}|#\d{1,7}|[a-z]+);'), (m) {
        final n = m[1]!;
        if (!n.startsWith('#')) return names[n] ?? m[0]!;
        final code = n[1] == 'x' ? int.parse(n.substring(2), radix: 16) : int.parse(n.substring(1));
        return code == 0 || code > 0x10ffff || (code >= 0xd800 && code < 0xe000) ? '' : String.fromCharCode(code);
      })
      .split('\n')
      .map((l) => l.trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}
