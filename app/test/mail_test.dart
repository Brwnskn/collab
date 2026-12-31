import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collabrater/mail.dart';
import 'package:flutter_test/flutter_test.dart';

/// A small mail company on this computer. It keeps everything it was asked.
Future<(ServerSocket, List<String>)> company({required List<int> mail}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final asked = <String>[];
  server.listen((socket) {
    socket.write('* OK ready\r\n');
    socket.cast<List<int>>().transform(latin1.decoder).transform(const LineSplitter()).listen((l) {
      asked.add(l);
      final tag = l.split(' ').first;
      const head = 'From: =?UTF-8?B?SsO8cmdlbg==?= <j@example.de>\r\nSubject: =?iso-8859-1?Q?Gr=FC=DFe_aus?=\r\n =?iso-8859-1?Q?_K=F6ln?=\r\nDate: Thu, 31 Dec 2026 14:00:00 -0600\r\n\r\n';
      if (l.contains('AUTHENTICATE')) {
        socket.write('+ \r\n');
      } else if (!l.contains(' ')) {
        final ok = utf8.decode(base64.decode(l)) == '\u0000me@example.com\u0000abcdefghijklmnop';
        socket.write(ok ? 'c1 OK in\r\n' : 'c1 NO wrong\r\n');
      } else if (l.contains('EXAMINE')) {
        socket.write('* FLAGS (\\Seen)\r\n* 40 EXISTS\r\n$tag OK [READ-ONLY] done\r\n');
      } else if (l.contains('UID FETCH')) {
        socket.write('* 40 FETCH (UID 900 BODY[]<0> {${mail.length}}\r\n');
        socket.add(mail);
        socket.write(')\r\n$tag OK done\r\n');
      } else if (l.contains('FETCH')) {
        for (final (n, flags) in [(39, r'\Seen'), (40, '')]) {
          socket.write('* $n FETCH (UID ${860 + n} FLAGS ($flags) BODY[HEADER.FIELDS (FROM SUBJECT DATE)] {${head.length}}\r\n$head)\r\n');
        }
        socket.write('$tag OK done\r\n');
      }
    }, onError: (_) {});
  });
  addTearDown(server.close);
  return (server, asked);
}

void main() {
  List<int> letter(List<String> lines) => utf8.encode(lines.join('\r\n'));

  test('reads the newest emails and changes nothing in the mailbox', () async {
    final (server, asked) = await company(mail: letter(['Content-Type: text/plain; charset=utf-8', '', 'Hello, 你好']));
    Future<Socket> line(String name) {
      expect(name, 'imap.example.com');
      return Socket.connect(server.address, server.port);
    }

    const me = MailAccount('me@example.com', 'abcd efgh ijkl mnop', 'imap.example.com');
    final letters = await readInbox(me, line: line);
    expect(letters.map((l) => (l.uid, l.seen)), [(900, false), (899, true)]);
    expect(letters.first.from, 'Jürgen <j@example.de>');
    expect(letters.first.replyTo, 'j@example.de');
    expect(letters.first.subject, 'Grüße aus Köln');
    expect(letters.first.date, DateTime.utc(2026, 12, 31, 20));
    expect((await readLetter(me, 900, line: line)).text, 'Hello, 你好');
    // EXAMINE and PEEK leave everything as it was. Nothing else may be asked.
    expect(asked.where((l) => l.contains('SELECT') || l.contains('STORE') || l.contains('DELETE')), isEmpty);
    expect(asked.where((l) => l.contains('FETCH')), everyElement(contains('PEEK')));
    await expectLater(readInbox(const MailAccount('me@example.com', 'wrong', 'imap.example.com'), line: line), throwsA(isA<MailProblem>().having((e) => e.name, 'name', 'login')));
    await expectLater(readInbox(me, line: (_) => throw const SocketException('no')), throwsA(isA<MailProblem>().having((e) => e.name, 'name', 'offline')));
  });

  test('plain words come before a web page, and files are named', () {
    final (:text, :files) = mailWords(letter([
      'Content-Type: multipart/mixed; boundary="A"', '',
      '--A', 'Content-Type: multipart/alternative; boundary=B', '',
      '--B', 'Content-Type: text/plain; charset=utf-8', 'Content-Transfer-Encoding: quoted-printable', '', 'Price: 5=E2=82=AC, one long =', 'line', '--B',
      'Content-Type: text/html', '', '<p>no</p>', '--B--',
      '--A', 'Content-Type: application/pdf; name="bill.pdf"', 'Content-Disposition: attachment; filename="bill.pdf"', 'Content-Transfer-Encoding: base64', '', 'AAAA', '--A--', '',
    ]));
    expect(text, 'Price: 5€, one long line');
    expect(files, ['bill.pdf']);
  });

  test('a web page becomes words, also in an older alphabet', () {
    expect(pageWords('<style>p{}</style><p>One &amp; two</p><script>x()</script><div>Caf&#233;<br>end</div>'), 'One & two\nCafé\nend');
    final russian = [...latin1.encode('Content-Type: text/plain; charset=windows-1251\r\n\r\n'), 0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2];
    expect(mailWords(russian).text, 'Привет');
  });

  test('a letter cut in two between packs is whole again, and broken packs do no harm', () {
    expect(headerWords('=?utf-8?B?w7w=?= =?utf-8?B?w7w=?='), 'üü');
    expect(headerWords('=?utf-8?B?ww==?= =?utf-8?B?vA==?='), 'ü');
    expect(headerWords('=?utf-8?B?*?= rest'), endsWith('rest'));
    expect(headerWords('Plain'), 'Plain');
  });

  test('knows where each company keeps the inbox', () {
    expect([for (final a in ['a@gmail.com', 'a@yahoo.de', 'a@icloud.com', 'a@firm.org']) mailServer(a)],
        ['imap.gmail.com', 'imap.mail.yahoo.com', 'imap.mail.me.com', 'imap.firm.org']);
    expect([for (final a in ['a@hotmail.com', 'a@outlook.co.uk', 'a@gmail.com']) microsoftMail(a)], [true, true, false]);
  });
}
