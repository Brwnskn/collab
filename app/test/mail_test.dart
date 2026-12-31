import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collabrater/mail.dart';
import 'package:collabrater/mail_microsoft.dart';
import 'package:collabrater/media.dart' show InboxTool;
import 'package:collabrater/ui.dart' show T;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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
      } else if (l.isEmpty) {
        socket.write('c1 NO AUTHENTICATE failed.\r\n');
      } else if (!l.contains(' ')) {
        final words = utf8.decode(base64.decode(l));
        if (words.startsWith('user=')) {
          // With a key that is wrong, a server first says why and waits for an empty line.
          socket.write(words == 'user=me@outlook.com\u0001auth=Bearer short-1\u0001\u0001' ? 'c1 OK in\r\n' : '+ eyJzdGF0dXMiOiI0MDAifQ==\r\n');
        } else {
          socket.write(words == '\u0000me@example.com\u0000abcdefghijklmnop' ? 'c1 OK in\r\n' : 'c1 NO wrong\r\n');
        }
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
    expect(const Letter(uid: 1, from: 'A <a@x.org>', subject: '', answerTo: 'Team <team@x.org>').replyTo, 'team@x.org');
    expect(asked, contains(contains('REPLY-TO')));
    expect(letters.first.subject, 'Grüße aus Köln');
    expect(letters.first.date, DateTime.utc(2026, 12, 31, 20));
    expect((await readLetter(me, 900, line: line)).text, 'Hello, 你好');
    // The next older ones are asked by their place.
    await readInbox(me, line: line, before: 39);
    expect(asked, contains(contains(' FETCH 9:38 ')));
    asked.clear();
    await readInbox(me, line: line, before: 1);
    expect(asked, isNot(contains(contains('FETCH'))));
    await readLetter(me, 900, line: line);
    // EXAMINE and PEEK leave everything as it was. Nothing else may be asked.
    expect(asked.where((l) => l.contains('SELECT') || l.contains('STORE') || l.contains('DELETE')), isEmpty);
    expect(asked.where((l) => l.contains('FETCH')), everyElement(contains('PEEK')));
    await expectLater(readInbox(const MailAccount('me@example.com', 'wrong', 'imap.example.com'), line: line), throwsA(isA<MailProblem>().having((e) => e.name, 'name', 'login')));
    await expectLater(readInbox(me, line: (_) => throw const SocketException('no')), throwsA(isA<MailProblem>().having((e) => e.name, 'name', 'offline')));
  });

  test('Outlook: the user signs in at Microsoft, and the app gets only a key', () async {
    final (server, asked) = await company(mail: letter(['Content-Type: text/plain', '', 'Hi']));
    Future<Socket> line(String name) {
      expect(name, 'outlook.office365.com');
      return Socket.connect(server.address, server.port);
    }

    final sent = <Map<String, String>>[];
    final answers = <Object>[
      {'user_code': 'ABCD-EFGH', 'device_code': 'device', 'verification_uri': 'https://www.microsoft.com/link', 'expires_in': 900, 'interval': 0},
      {'error': 'authorization_pending'},
      const SocketException('the phone is on the other page'),
      {'access_token': 'short-1', 'refresh_token': 'long-1', 'expires_in': 3599},
      {'access_token': 'short-2', 'refresh_token': 'long-2', 'expires_in': 3599},
      {'error': 'invalid_grant'},
    ];
    final microsoft = MockClient((r) async {
      expect(r.url.toString(), startsWith('https://login.microsoftonline.com/common/oauth2/v2.0/'));
      sent.add(r.bodyFields);
      final a = answers.removeAt(0);
      if (a is Exception) throw a;
      return http.Response(jsonEncode(a), a is Map && a.containsKey('error') ? 400 : 200);
    });
    final code = await askMicrosoft(app: 'app-number', client: microsoft);
    expect((code.code, code.page), ('ABCD-EFGH', 'https://www.microsoft.com/link'));
    final me = (await waitForMicrosoft('me@outlook.com', code, stopped: () => false, app: 'app-number', client: microsoft))!;
    expect((me.password, me.server, me.keys!.renewed), ('long-1', 'outlook.office365.com', false));
    expect(await readInbox(me, line: line), hasLength(2));
    expect(asked.where((l) => l.contains('PLAIN')), isEmpty);

    // After a new start the long key brings the next one, and the newest long key is kept.
    final again = MailAccount.fromJson((jsonDecode(jsonEncode(me.toJson())) as Map).cast());
    expect(again.keys!.good, isFalse, reason: 'the short key is never saved');
    expect(await microsoftKey(again.keys!, app: 'app-number', client: microsoft), 'short-2');
    expect(sent.last['refresh_token'], 'long-1');
    expect((again.password, again.keys!.renewed), ('long-2', true));
    expect(again.toJson()['password'], 'long-2');
    expect(await microsoftKey(again.keys!, app: 'app-number', client: microsoft), 'short-2', reason: 'it is still good, so Microsoft is not asked');
    // The same address in another workspace has keys of its own.
    expect((me.password, me.keys!.short), ('long-1', 'short-1'));
    // The test company only knows the first key, like a mailbox where IMAP is off.
    await expectLater(readInbox(again, line: line), throwsA(isA<MailProblem>().having((e) => e.name, 'name', 'microsoft-off')));
    expect(again.keys!.good, isFalse, reason: 'the next try begins with a new key');
    await expectLater(microsoftKey(again.keys!, app: 'app-number', client: microsoft), throwsA(isA<MailProblem>().having((e) => e.name, 'name', 'microsoft-again')));
  });

  testWidgets('Outlook: a new key is saved once after any piece of work, also when that work fails', (tester) async {
    final keys = MicrosoftKeys('old')..take({'access_token': 'short', 'refresh_token': 'new', 'expires_in': 3599});
    final me = MailAccount.microsoft('me@outlook.com', keys);
    final saved = <String>[], other = <MailAccount?>[];
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: T.localizationsDelegates,
      supportedLocales: T.supportedLocales,
      home: Scaffold(
        body: InboxTool(
          account: me,
          onAccount: other.add,
          onRenewed: (a) => saved.add(a.password),
          onUse: (_) {},
          onReply: (_, _) {},
          onClose: () {},
          line: (_) async => throw const SocketException('no internet'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(saved, ['new']);
    await tester.tap(find.byKey(const Key('mailAgain')));
    await tester.pumpAndSettle();
    expect(saved, ['new'], reason: 'nothing is new the second time');
    expect(other, isEmpty);
  });

  test('Outlook: closing the page or saying no ends the wait', () async {
    const code = MicrosoftCode(code: 'A', page: 'https://microsoft.com/link', device: 'd', every: Duration.zero, lasts: Duration(minutes: 1));
    final no = MockClient((_) async => http.Response('{"error":"authorization_declined"}', 400));
    await expectLater(waitForMicrosoft('a@outlook.com', code, stopped: () => false, client: no), throwsA(isA<MailProblem>().having((e) => e.name, 'name', 'microsoft-no')));
    expect(await waitForMicrosoft('a@outlook.com', code, stopped: () => true, client: no), isNull);
  });

  test('plain words come before a web page, and files are named', () {
    final (:text, :files, cut: _) = mailWords(letter([
      'Content-Type: multipart/mixed; boundary="A"', '',
      '--A', 'Content-Type: multipart/alternative; boundary=B', '',
      '--B', 'Content-Type: text/plain; charset=utf-8', 'Content-Transfer-Encoding: quoted-printable', '', 'Price: 5=E2=82=AC, one long =', 'line', '--B',
      'Content-Type: text/html', '', '<p>no</p>', '--B--',
      '--A', 'Content-Type: application/pdf; name="bill.pdf"', 'Content-Disposition: attachment; filename="bill.pdf"', 'Content-Transfer-Encoding: base64', '', 'AAAA', '--A--', '',
    ]));
    expect(text, 'Price: 5€, one long line');
    expect(files.single.name, 'bill.pdf');
    expect(files.single.bytes, [0, 0, 0]);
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

  test('older Japanese, Chinese, Korean, Hebrew and Thai emails', () {
    for (final (alphabet, words, bytes) in [
      ('shift_jis', '日本語のメール ﾃｽﾄ ①', [147, 250, 150, 123, 140, 234, 130, 204, 131, 129, 129, 91, 131, 139, 32, 195, 189, 196, 32, 135, 64]),
      ('euc-jp', '日本語のメール、確認', [198, 252, 203, 220, 184, 236, 164, 206, 165, 225, 161, 188, 165, 235, 161, 162, 179, 206, 199, 167]),
      ('iso-2022-jp', '件名 ABC 日本語 test', [27, 36, 66, 55, 111, 76, 62, 27, 40, 66, 32, 65, 66, 67, 32, 27, 36, 66, 70, 124, 75, 92, 56, 108, 27, 40, 66, 32, 116, 101, 115, 116]),
      ('gb2312', '你好，中文邮件', [196, 227, 186, 195, 163, 172, 214, 208, 206, 196, 211, 202, 188, 254]),
      ('gb18030', '繁體與简体', [183, 177, 243, 119, 197, 99, 188, 242, 204, 229]),
      ('big5', '中文郵件，您好 100%', [164, 164, 164, 229, 182, 108, 165, 243, 161, 65, 177, 122, 166, 110, 32, 49, 48, 48, 37]),
      ('euc-kr', '안녕하세요 메일', [190, 200, 179, 231, 199, 207, 188, 188, 191, 228, 32, 184, 222, 192, 207]),
      ('ks_c_5601-1987', '똠방각하 뷁', [140, 99, 185, 230, 176, 162, 199, 207, 32, 148, 238]),
      ('windows-1255', 'שלום', [249, 236, 229, 237]),
      ('tis-620', 'สวัสดี', [202, 199, 209, 202, 180, 213]),
    ]) {
      expect(mailWords([...latin1.encode('Content-Type: text/plain; charset="$alphabet"\r\n\r\n'), ...bytes]).text, words, reason: alphabet);
      expect(headerWords('=?$alphabet?B?${base64Encode(bytes)}?='), words, reason: alphabet);
    }
  });

  test('files keep their name and every byte, also a long name in pieces', () {
    final bytes = List.generate(256, (i) => i);
    final (:text, :files, :cut) = mailWords(letter([
      'Content-Type: multipart/mixed; boundary=A', '',
      '--A', 'Content-Type: text/plain', '', 'See the files.',
      '--A', 'Content-Type: application/pdf', "Content-Disposition: attachment; filename*=UTF-8''Gr%C3%BC%C3%9Fe%20=1.pdf", 'Content-Transfer-Encoding: base64', '', base64Encode(bytes),
      '--A', 'Content-Type: image/png', "Content-Disposition: attachment; filename*0*=utf-8''a%20long; filename*1=\" name\"; filename*2=.png", 'Content-Transfer-Encoding: base64', '', base64Encode(bytes),
      '--A', 'Content-Type: text/csv; name="../../x.csv"', 'Content-Disposition: attachment', '', 'a,b',
      '--A--', '',
    ]));
    expect(text, 'See the files.');
    expect([for (final f in files) f.name], ['Grüße =1.pdf', 'a long name.png', 'x.csv']);
    expect(files[0].bytes, bytes);
    expect(files[1].bytes, bytes);
    expect(utf8.decode(files[2].bytes), 'a,b');
    expect(cut, isFalse);
  });

  test('knows where each company keeps the inbox', () {
    expect([for (final a in ['a@gmail.com', 'a@yahoo.de', 'a@icloud.com', 'a@firm.org']) mailServer(a)],
        ['imap.gmail.com', 'imap.mail.yahoo.com', 'imap.mail.me.com', 'imap.firm.org']);
    expect([for (final a in ['a@hotmail.com', 'a@outlook.co.uk', 'a@gmail.com']) microsoftMail(a)], [true, true, false]);
  });
}
