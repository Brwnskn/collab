import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'mail_east.dart';
import 'mail_letters.dart';
import 'mail_microsoft.dart';

/// Reads the user's own inbox, of any company that offers IMAP. (Carl, Dec 31, 2026: any email, not only Gmail.)
/// The device talks straight to that company. Nothing passes B², and nothing in the mailbox is changed, not even what counts as read.
class MailAccount {
  const MailAccount(this.address, this._password, this.server) : keys = null;

  /// Outlook and Hotmail have no password here, only keys.
  const MailAccount.microsoft(this.address, MicrosoftKeys this.keys)
      : _password = '',
        server = microsoftServer;
  factory MailAccount.fromJson(Map<String, dynamic> j) =>
      j['microsoft'] == true ? MailAccount.microsoft(j['address'], MicrosoftKeys(j['password'])) : MailAccount(j['address'], j['password'], j['server']);
  final String address, server, _password;

  /// They belong to this account alone, so another workspace never meets them, and they go when the account goes.
  final MicrosoftKeys? keys;
  String get password => keys?.long ?? _password;
  Map<String, dynamic> toJson() => {'address': address, 'password': password, 'server': server, if (keys != null) 'microsoft': true};
}

/// 'login' when the company refuses the address or the password, 'offline' when it can't be reached.
/// 'microsoft-off' when Microsoft lets the user in but not into the inbox, 'microsoft-again' when it wants a new sign-in, and
/// 'microsoft-no' when nobody signed in there.
class MailProblem implements Exception {
  const MailProblem(this.name);
  final String name;
}

class Letter {
  const Letter({required this.uid, this.place = 0, required this.from, required this.subject, this.date, this.seen = true, this.answerTo = ''});
  final int uid;

  /// Where it stands in the inbox. The oldest email is 1.
  final int place;
  final String from, subject;

  /// Where the sender wants the answers, if it is another address.
  final String answerTo;
  final DateTime? date;
  final bool seen;

  /// Only the address, for an answer.
  String get replyTo => RegExp(r'<([^<>\s]+@[^<>\s]+)>').firstMatch(answerTo.isEmpty ? from : answerTo)?[1] ?? (answerTo.isEmpty ? from : answerTo).trim();
}

/// A file that came with an email.
typedef MailFile = ({String name, Uint8List bytes});

/// What is in one email. [cut] when only its beginning was fetched, so a file at the end may be missing or broken.
typedef MailWords = ({String text, List<MailFile> files, bool cut});

/// Where Microsoft keeps every inbox, its own addresses and those of companies.
const microsoftServer = 'outlook.office365.com';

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

/// The newest emails, the newest first. With [before], the ones older than that place.
Future<List<Letter>> readInbox(MailAccount a, {MailLine line = _secure, int most = 30, int? before}) => _with(a, line, (m) async {
      final all = await m.open();
      final last = before != null && before <= all ? before - 1 : all;
      if (last < 1) return const <Letter>[];
      final first = last > most ? last - most + 1 : 1;
      final letters = <Letter>[];
      for (final (words, block) in await m.ask('FETCH $first:$last (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM REPLY-TO SUBJECT DATE)])')) {
        final uid = RegExp(r'\bUID (\d+)').firstMatch(words)?[1];
        if (uid == null || block == null) continue;
        final head = _headers(latin1.decode(block));
        letters.add(Letter(
          uid: int.parse(uid),
          place: int.parse(RegExp(r'^\* (\d+)').firstMatch(words)?[1] ?? '0'),
          from: headerWords(head['from'] ?? ''),
          answerTo: headerWords(head['reply-to'] ?? ''),
          subject: headerWords(head['subject'] ?? ''),
          date: mailDate(head['date'] ?? ''),
          seen: words.contains(r'\Seen'),
        ));
      }
      return letters.reversed.toList();
    });

const _firstPart = 3000000, _mostMail = 48000000;

/// One email. First only its beginning, because that is enough for the words and most files. [whole] brings everything.
Future<MailWords> readLetter(MailAccount a, int uid, {MailLine line = _secure, bool whole = false}) => _with(a, line, (m) async {
      await m.open();
      final most = whole ? _mostMail : _firstPart;
      for (final (_, block) in await m.ask('UID FETCH $uid (BODY.PEEK[]<0.$most>)')) {
        if (block != null) return _apart(block, block.length >= most);
      }
      throw const MailProblem('offline');
    });

/// A long email is taken apart beside the app, so that the screen never stops.
Future<MailWords> _apart(Uint8List mail, bool cut) => Isolate.run(() => mailWords(mail, cut: cut));

Future<R> _with<R>(MailAccount a, MailLine line, Future<R> Function(_Imap) work) async {
  final key = a.keys == null ? null : await microsoftKey(a.keys!);
  Socket? socket;
  try {
    socket = await line(a.server);
    final m = _Imap(socket);
    if (key != null) {
      await m.signInWithKey(a.address.trim(), key);
    } else {
      await m.signIn(a.address.trim(), a.password);
    }
    return await work(m);
  } on MailProblem catch (e) {
    // The next try begins with a new key.
    if (e.name == 'microsoft-off') a.keys?.short = '';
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
    if (size > _mostMail) throw const MailProblem('offline');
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
      } else if (answer.$1.startsWith('+')) {
        // The server says why it refuses, and waits for an empty line.
        _socket.add(utf8.encode('\r\n'));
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

  /// With the key from Microsoft. The two signs between the parts are part of its rule.
  Future<void> signInWithKey(String address, String key) async {
    await _line();
    try {
      await ask('AUTHENTICATE XOAUTH2', then: base64Encode(utf8.encode('user=$address\u0001auth=Bearer $key\u0001\u0001')));
    } on MailProblem catch (e) {
      throw MailProblem(e.name == 'login' ? 'microsoft-off' : e.name);
    }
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
  if (_east[name] case final kind?) return _eastern(bytes, kind);
  final upper = mailLetters[const {'iso-8859-1', 'latin1', 'cp1252'}.contains(name) ? 'windows-1252' : name];
  if (upper == null) return utf8.decode(bytes, allowMalformed: true);
  return String.fromCharCodes([for (final b in bytes) b < 128 ? b : upper.codeUnitAt(b - 128)]);
}

const _east = {
  'gb2312': 'gbk', 'gbk': 'gbk', 'gb18030': 'gbk', 'x-gbk': 'gbk', 'cp936': 'gbk', 'big5': 'big5', 'big5-hkscs': 'big5', 'cp950': 'big5',
  'euc-kr': 'korean', 'ks_c_5601-1987': 'korean', 'ks_c_5601': 'korean', 'cp949': 'korean', 'windows-949': 'korean', 'uhc': 'korean',
  'shift_jis': 'shift', 'shift-jis': 'shift', 'x-sjis': 'shift', 'sjis': 'shift', 'cp932': 'shift', 'windows-31j': 'shift',
  'euc-jp': 'euc', 'x-euc-jp': 'euc', 'iso-2022-jp': 'iso',
};

/// Older Japanese, Chinese and Korean emails write most letters with two bytes.
String _eastern(List<int> b, String kind) {
  final japanese = const {'shift', 'euc', 'iso'}.contains(kind);
  final rows = eastLetters[japanese ? 'japanese' : kind]!.split('\n');
  final out = StringBuffer();
  void two(int row, int cell) => out.write(row >= 0 && row < rows.length && cell >= 0 && cell < rows[row].length ? rows[row][cell] : '\ufffd');
  var now = 'B';
  for (var i = 0; i < b.length; i++) {
    final a = b[i], c = i + 1 < b.length ? b[i + 1] : 0;
    if (kind == 'iso') {
      // A few bytes that begin with 27 switch between the letters.
      if (a == 27 && i + 2 < b.length) {
        now = c == 0x24 ? r'$' : String.fromCharCode(b[i + 2]);
        i += c == 0x24 && b[i + 2] == 0x28 ? 3 : 2;
      } else if (a < 0x21 || a > 0x7e || now != r'$' && now != 'I') {
        out.writeCharCode(a);
      } else if (now == 'I') {
        out.writeCharCode(0xff40 + a);
      } else {
        two(a - 0x21, c - 0x21);
        i++;
      }
    } else if (a < 0x80) {
      out.writeCharCode(a);
    } else if (kind == 'shift' && a >= 0xa1 && a <= 0xdf) {
      out.writeCharCode(0xfec0 + a);
    } else if (kind == 'shift') {
      final row = (a - (a < 0xa0 ? 0x81 : 0xc1)) * 2;
      if (c >= 0x9f) {
        two(row + 1, c - 0x9f);
      } else {
        two(row, c - (c < 0x7f ? 0x40 : 0x41));
      }
      i++;
    } else if (kind == 'euc' && a == 0x8e) {
      out.writeCharCode(0xfec0 + c);
      i++;
    } else if (kind == 'euc' && a == 0x8f) {
      out.write('\ufffd');
      i += 2;
    } else if (kind == 'euc') {
      two(a - 0xa1, c - 0xa1);
      i++;
    } else if (kind == 'gbk' && c >= 0x30 && c <= 0x39) {
      out.write('\ufffd');
      i += 3;
    } else if (c < 0x40) {
      out.write('\ufffd');
    } else {
      two(a - 0x81, c - 0x40);
      i++;
    }
  }
  return '$out';
}

/// The name of a file. Emails cut long names in pieces, and mark letters with % signs.
String? _fileName(String line, String key) {
  final found = RegExp('\\b$key(?:\\*(\\d+))?(\\*)?=(?:"([^"]*)"|([^;\\s]+))', caseSensitive: false).allMatches(line).toList();
  if (found.isEmpty) return null;
  final pieces = found.any((m) => m[1] != null) ? (found.where((m) => m[1] != null).toList()..sort((x, y) => int.parse(x[1]!) - int.parse(y[1]!))) : [found.last];
  String words(RegExpMatch m) => m[3] ?? m[4] ?? '';
  if (pieces.every((m) => m[2] == null)) return headerWords(pieces.map(words).join());
  var alphabet = 'utf-8';
  final bytes = <int>[];
  for (final (i, m) in pieces.indexed) {
    var text = words(m);
    if (m[2] == null) {
      bytes.addAll(latin1.encode(text));
      continue;
    }
    if (i == 0) {
      final start = RegExp(r"^([^']*)'[^']*'").firstMatch(text);
      if (start != null) {
        if (start[1]!.isNotEmpty) alphabet = start[1]!;
        text = text.substring(start.end);
      }
    }
    bytes.addAll(_quoted(text.replaceAll('=', '=3D').replaceAll('%', '=')));
  }
  return _letters(bytes, alphabet);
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
MailWords mailWords(List<int> mail, {bool cut = false}) {
  final plain = <String>[], pages = <String>[], files = <MailFile>[];
  void part(String all, int deep) {
    // A part without any lines at its top begins with an empty line.
    final gap = RegExp(r'^\r?\n|\r?\n\r?\n').firstMatch(all);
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
    final place = head['content-disposition'] ?? '', name = _fileName(place, 'filename') ?? _fileName(type, 'name');
    // An email that somebody passed on inside another one.
    if (kind == 'message/rfc822' && deep < 10) return part(body, deep + 1);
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
    if (!kind.startsWith('text/') || place.toLowerCase().startsWith('attachment')) {
      final safe = (name ?? '').split(RegExp(r'[/\\]')).last.replaceAll(RegExp(r'[\u0000-\u001f\u202a-\u202e\u2066-\u2069]'), '').trim();
      files.add((name: safe.isEmpty ? 'file.${kind.split('/').last}' : safe, bytes: Uint8List.fromList(bytes)));
      return;
    }
    final words = _letters(bytes, of(type, 'charset') ?? 'utf-8').replaceAll('\r\n', '\n').trim();
    if (words.isNotEmpty) kind == 'text/html' ? pages.add(pageWords(words)) : plain.add(words);
  }

  part(latin1.decode(mail), 0);
  return (text: (plain.isNotEmpty ? plain : pages).join('\n\n'), files: files, cut: cut);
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
