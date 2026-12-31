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

/// What one account may use: a key for about an hour, and the long one that brings the next key.
class MicrosoftKeys {
  MicrosoftKeys(this.long, {this.short = '', this.until});
  String long;

  /// Only in memory.
  String short;
  DateTime? until;

  /// The long key is a new one and has to be saved.
  bool renewed = false;

  bool get good => short.isNotEmpty && until != null && DateTime.now().isBefore(until!);

  /// Takes the keys of an answer. False if there are none in it.
  bool take(Map<String, dynamic> answer) {
    final next = answer['access_token'], later = answer['refresh_token'] ?? long;
    if (next is! String || later is! String || later.isEmpty) return false;
    renewed |= long.isNotEmpty && later != long;
    short = next;
    long = later;
    // A minute early, so that no key ends on the way.
    until = DateTime.now().add(Duration(seconds: (int.tryParse('${answer['expires_in']}') ?? 3600) - 60));
    return true;
  }
}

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
        final keys = MicrosoftKeys('');
        if (keys.take(a)) return MailAccount.microsoft(address, keys);
        if (a['error'] == 'slow_down') {
          every += const Duration(seconds: 5);
        } else if (a['error'] != 'authorization_pending') {
          break;
        }
      }
      throw const MailProblem('microsoft-no');
    });

/// The key for the mail server. The long key brings a new one when the last has ended.
Future<String> microsoftKey(MicrosoftKeys keys, {String app = microsoftApp, http.Client? client}) async {
  if (keys.good) return keys.short;
  return _with(client, (c) async {
    final answer = await _ask('token', {'grant_type': 'refresh_token', 'client_id': app, 'refresh_token': keys.long, 'scope': _wanted}, c);
    if (keys.take(answer)) return keys.short;
    // Microsoft wants the user to sign in again, for example after a new password.
    throw MailProblem(const {'invalid_grant', 'interaction_required', 'consent_required'}.contains(answer['error']) ? 'microsoft-again' : 'offline');
  });
}
