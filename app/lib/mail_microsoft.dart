import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'mail.dart';

/// The number that B² gets when it registers CollabRater with Microsoft. It is no secret, and it goes between the last quotes here.
/// Without it there is no such button.
const microsoftApp = String.fromEnvironment('MICROSOFT_MAIL_APP', defaultValue: '');

const _place = 'https://login.microsoftonline.com/common/oauth2/v2.0';
const _wanted = 'https://outlook.office.com/IMAP.AccessAsUser.All offline_access';

/// What the user types on Microsoft's own page. The app never sees the password.
class MicrosoftCode {
  const MicrosoftCode({required this.code, required this.page, required this.device, required this.every, required this.lasts});
  final String code, page, device;
  final Duration every, lasts;
}

/// A key for about an hour, and the long one that brings the next key.
class _Key {
  const _Key(this.short, this.long, this.until);
  final String short, long;
  final DateTime until;
}

/// The keys of now, by address. They are only in memory.
final _keys = <String, _Key>{};

Future<Map<String, dynamic>> _ask(String what, Map<String, String> words, http.Client client) async {
  final http.Response answer;
  try {
    answer = await client.post(Uri.parse('$_place/$what'), body: words).timeout(const Duration(seconds: 20));
  } on Exception {
    throw const MailProblem('offline');
  }
  try {
    return (jsonDecode(answer.body) as Map).cast<String, dynamic>();
  } catch (_) {
    throw const MailProblem('offline');
  }
}

Future<T> _with<T>(http.Client? client, Future<T> Function(http.Client) work) async {
  final own = client ?? http.Client();
  try {
    return await work(own);
  } finally {
    if (client == null) own.close();
  }
}

/// Keeps the keys of an answer. Null if there are none in it.
_Key? _keep(String address, Map<String, dynamic> answer, {String long = ''}) {
  final short = answer['access_token'], next = answer['refresh_token'] ?? long;
  if (short is! String || next is! String || next.isEmpty) return null;
  final seconds = int.tryParse('${answer['expires_in']}') ?? 3600;
  // A minute early, so that no key ends on the way.
  return _keys[address.toLowerCase()] = _Key(short, next, DateTime.now().add(Duration(seconds: seconds - 60)));
}

/// The first step: a code for the user.
Future<MicrosoftCode> askMicrosoft({String app = microsoftApp, http.Client? client}) => _with(client, (c) async {
      final a = await _ask('devicecode', {'client_id': app, 'scope': _wanted}, c);
      final code = a['user_code'], page = a['verification_uri'], device = a['device_code'];
      if (code is! String || page is! String || device is! String || !page.startsWith('https://')) throw const MailProblem('microsoft-no');
      return MicrosoftCode(
        code: code,
        page: page,
        device: device,
        every: Duration(seconds: int.tryParse('${a['interval']}') ?? 5),
        lasts: Duration(seconds: int.tryParse('${a['expires_in']}') ?? 900),
      );
    });

/// The second step: waits until the user has signed in on Microsoft's page. Null when [stopped] says so.
Future<MailAccount?> waitForMicrosoft(String address, MicrosoftCode code, {required bool Function() stopped, String app = microsoftApp, http.Client? client}) =>
    _with(client, (c) async {
      final end = DateTime.now().add(code.lasts);
      var every = code.every;
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(every);
        if (stopped()) return null;
        final Map<String, dynamic> a;
        try {
          a = await _ask('token', {'grant_type': 'urn:ietf:params:oauth:grant-type:device_code', 'client_id': app, 'device_code': code.device}, c);
        } on MailProblem {
          // A phone often has no line while the user is on the other page.
          continue;
        }
        if (stopped()) return null;
        if (_keep(address, a) case final key?) return MailAccount(address, key.long, microsoftServer, microsoft: true);
        if (a['error'] == 'slow_down') {
          every += const Duration(seconds: 5);
        } else if (a['error'] != 'authorization_pending') {
          break;
        }
      }
      throw const MailProblem('microsoft-no');
    });

/// The key for the mail server. The long key brings a new one when the last has ended.
Future<String> microsoftKey(MailAccount a, {String app = microsoftApp, http.Client? client}) async {
  final here = _keys[a.address.toLowerCase()];
  if (here != null && DateTime.now().isBefore(here.until)) return here.short;
  return _with(client, (c) async {
    final long = here?.long ?? a.password;
    final answer = await _ask('token', {'grant_type': 'refresh_token', 'client_id': app, 'refresh_token': long, 'scope': _wanted}, c);
    if (_keep(a.address, answer, long: long) case final key?) return key.short;
    // Microsoft wants the user to sign in again, for example after a new password.
    throw MailProblem(const {'invalid_grant', 'interaction_required', 'consent_required'}.contains(answer['error']) ? 'microsoft-again' : 'offline');
  });
}

/// The account with its newest long key, or the same account when nothing changed.
MailAccount microsoftRenewed(MailAccount a) {
  final long = _keys[a.address.toLowerCase()]?.long;
  return !a.microsoft || long == null || long == a.password ? a : MailAccount(a.address, long, a.server, microsoft: true);
}

void forgetMicrosoft(String address) => _keys.remove(address.toLowerCase());
