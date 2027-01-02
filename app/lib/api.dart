import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'device.dart';
import 'store.dart';

/// A refusal with a short name. The screens turn it into the user's language.
class ApiError implements Exception {
  ApiError(this.name, {this.retryAfter = 60});
  final String name;
  final int retryAfter;
}

class Birth {
  const Birth(this.year, this.month);
  final int year;
  final int month;
}

class SignInResult {
  const SignInResult(this.status, this.token, {this.ticket, this.byPerson = false});

  /// 'active', 'waiting', 'review' or 'blocked'. Only 'active' comes with a token.
  final String status;
  final String? token;

  /// Shows that a blocked person has confirmed their email.
  final String? ticket;

  /// A person blocked the account. Then paying does not open it.
  final bool byPerson;
}

class Account {
  const Account(this.email, {required this.paid, this.country = 'US', this.region = 'us', this.cents = 500, this.usage, this.selling = true, this.store, this.renews = false, this.until, this.problem, this.unresolved});
  final String email;
  final bool paid;

  /// False as long as Carl gives everything away for testing.
  final bool selling;
  final String country;
  final String region;

  /// The monthly price where the user is, before tax.
  final int cents;

  /// What the server has counted so far.
  final Map<String, dynamic>? usage;

  /// Who takes the money for the paid plan: google, apple, microsoft, or stripe for our website. Null on the free plan.
  final String? store;
  final bool renews;

  /// The day the plan renews, or ends when it was canceled.
  final DateTime? until;

  /// A renewal that was not paid: through which store, and until when the last payment counted. Null when all is well.
  final ({String store, int since})? problem;

  /// The store with a subscription that is unpaid or paused but not over. Nothing else is sold until it is settled.
  final String? unresolved;
}

/// One line of the billing history.
class Payment {
  const Payment(this.store, this.at, {this.failed = false, this.millis, this.currency});
  final String store;
  final DateTime at;
  final bool failed;

  /// A thousandth of the money's main unit, so \$5.00 is 5000. Null when the store does not say.
  final int? millis;
  final String? currency;
}

class SignedInDevice {
  const SignedInDevice(this.name, {required this.thisDevice});
  final String name;
  final bool thisDevice;
}

/// Everything the sign-in screens need. One real version, one practice version.
abstract class Api {
  /// Returns the version of the safety notice the user must accept.
  Future<String> start();
  Future<void> checkAge(String deviceId, Birth birth);
  Future<void> sendCode(String deviceId, String email, String language, {Birth? birth, String? notice});
  Future<SignInResult> verify(String email, String code, String deviceName);
  Future<Account> me(String token);

  /// Keeps on the server that this account agreed to this version of the terms.
  Future<void> agree(String token, String version);
  Future<List<SignedInDevice>> devices(String token);
  Future<void> signOut(String token, {bool everywhere = false});

  /// Returns true if an app store may still be charging the user.
  Future<bool> deleteAccount(String token);

  /// Deletes an account that is still waiting or being looked at.
  Future<void> leave(String ticket) async => throw ApiError('confirm_email');

  Future<void> report(String? token, String who);
  Future<void> blockForAge(String token);

  /// Checks the $2 card charge. Returns the payment page to open, or null once the account is unblocked.
  Future<String?> unblock(String? ticket);

  /// Before the app store's payment window opens. Returns the number that ties the purchase to this account, and for
  /// Microsoft also a ticket, with which Windows makes the proof of purchase.
  Future<({String owner, String ticket})> storeStart(String token, String store) async => throw ApiError('store_not_connected');

  /// The store's window was closed without buying, so another device or store may open one.
  Future<void> storeRelease(String token) async {}

  /// Hands the store's proof to our server, which asks the store itself. True when the paid plan is open now.
  Future<bool> storeBuy(String token, String store, String proof) async => throw ApiError('store_not_connected');

  /// The payment page on the website, for Windows and Linux.
  Future<String> checkout(String token) async => throw ApiError('payment_not_connected');

  /// The store's own page to cancel, change the card or see receipts.
  Future<String> manage(String token) async => throw ApiError('payment_not_connected');

  /// What this account has paid, newest first.
  Future<List<Payment>> payments(String token) async => const [];

  /// Where video calls are introduced. Null as long as there is no server.
  Uri? get callServer => null;

  /// An invitation to a new video call.
  Future<String> newCall(String token) async => throw ApiError('server_error');

  /// The code to show on screen. Always null outside the practice version.
  String? get practiceCode => null;
}

class HttpApi extends Api {
  HttpApi(this.server, {http.Client? client}) : _client = client ?? http.Client();
  final Uri server;
  final http.Client _client;

  Future<Map<String, dynamic>> _call(String method, String path, {Object? body, String? token}) async {
    final http.Response response;
    try {
      final request = http.Request(method, server.resolve(path));
      if (body != null) {
        request.headers['content-type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      if (token != null) request.headers['authorization'] = 'Bearer $token';
      // The limit covers the first answer too, so a server that never answers can't hold up the app.
      response = await _client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiError('offline');
    }
    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ApiError('server_error');
    }
    if (response.statusCode == 200) return data;
    throw ApiError(data['error'] as String? ?? 'server_error', retryAfter: (data['retryAfter'] as num?)?.toInt() ?? 60);
  }

  @override
  Uri? get callServer => server;

  @override
  Future<String> newCall(String token) async => (await _call('POST', '/v1/calls', body: {}, token: token))['call'] as String;

  @override
  Future<String> start() async => (await _call('GET', '/v1/start'))['noticeVersion'] as String;

  @override
  Future<void> checkAge(String deviceId, Birth birth) =>
      _call('POST', '/v1/age', body: {'deviceId': deviceId, 'birthYear': birth.year, 'birthMonth': birth.month});

  @override
  Future<void> sendCode(String deviceId, String email, String language, {Birth? birth, String? notice}) =>
      _call('POST', '/v1/code', body: {
        'deviceId': deviceId,
        'email': email,
        'language': language,
        if (birth != null)
          'signup': {'birthYear': birth.year, 'birthMonth': birth.month, 'acceptedNotice': notice},
      });

  @override
  Future<SignInResult> verify(String email, String code, String deviceName) async {
    final data = await _call('POST', '/v1/verify', body: {'email': email, 'code': code, 'deviceName': deviceName});
    return SignInResult(data['status'] as String, data['token'] as String?, ticket: data['ticket'] as String?, byPerson: data['person'] == true);
  }

  @override
  Future<Account> me(String token) async {
    final data = await _call('GET', '/v1/me?offset=${DateTime.now().timeZoneOffset.inMinutes}', token: token);
    return Account(
      data['email'] as String,
      paid: data['plan'] == 'paid',
      selling: data['selling'] as bool? ?? true,
      country: data['country'] as String? ?? 'US',
      region: data['region'] as String? ?? 'us',
      cents: ((data['price'] as Map?)?['cents'] as num?)?.toInt() ?? 500,
      usage: (data['usage'] as Map?)?.cast<String, dynamic>(),
      store: data['paidThrough'] as String?,
      renews: data['renews'] == true,
      until: switch (data['until']) { final num ms => DateTime.fromMillisecondsSinceEpoch(ms.toInt()), _ => null },
      problem: switch (data['problem']) { {'store': final String store, 'since': final num since} => (store: store, since: since.toInt()), _ => null },
      unresolved: data['unresolved'] as String?,
    );
  }

  @override
  Future<void> agree(String token, String version) => _call('POST', '/v1/agree', body: {'version': version}, token: token);

  @override
  Future<List<SignedInDevice>> devices(String token) async {
    final data = await _call('GET', '/v1/devices', token: token);
    return [
      for (final d in data['devices'] as List)
        SignedInDevice((d as Map)['name'] as String, thisDevice: d['thisDevice'] as bool),
    ];
  }

  @override
  Future<void> signOut(String token, {bool everywhere = false}) =>
      _call('POST', everywhere ? '/v1/sign-out-everywhere' : '/v1/sign-out', body: const {}, token: token);

  @override
  Future<bool> deleteAccount(String token) async {
    final data = await _call('DELETE', '/v1/account', token: token);
    return (data['cancelInStore'] as List?)?.isNotEmpty ?? false;
  }

  @override
  Future<void> report(String? token, String who) => _call('POST', '/v1/report', body: {'who': who}, token: token);

  @override
  Future<void> blockForAge(String token) => _call('POST', '/v1/block-for-age', body: const {}, token: token);

  @override
  Future<({String owner, String ticket})> storeStart(String token, String store) async {
    final j = await _call('POST', '/v1/billing/store-start', body: {'store': store}, token: token);
    return (owner: j['owner'] as String, ticket: j['ticket'] as String? ?? '');
  }

  @override
  Future<void> storeRelease(String token) => _call('POST', '/v1/billing/release', body: const {}, token: token);

  @override
  Future<bool> storeBuy(String token, String store, String proof) async =>
      (await _call('POST', '/v1/billing/store', body: {'store': store, 'proof': proof}, token: token))['plan'] == 'paid';

  @override
  Future<String> checkout(String token) async => (await _call('POST', '/v1/billing/checkout', body: const {}, token: token))['url'] as String;

  @override
  Future<String> manage(String token) async => (await _call('POST', '/v1/billing/manage', body: const {}, token: token))['url'] as String;

  @override
  Future<List<Payment>> payments(String token) async => [
        for (final p in ((await _call('GET', '/v1/billing/history', token: token))['payments'] as List).cast<Map>())
          Payment(p['store'] as String, DateTime.fromMillisecondsSinceEpoch((p['at'] as num).toInt()),
              failed: p['failed'] == true, millis: (p['millis'] as num?)?.toInt(), currency: p['currency'] as String?),
      ];

  @override
  Future<void> leave(String ticket) => _call('POST', '/v1/leave', body: {'ticket': ticket});

  @override
  Future<String?> unblock(String? ticket) async =>
      (await _call('POST', '/v1/unblock', body: {'ticket': ticket}))['url'] as String?;
}

/// Lets the screens be tried with nothing online. It follows the same rules as
/// the real thing, keeps practice accounts on this device only, and sends nothing.
class PracticeApi extends Api {
  PracticeApi(this._store, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final Store _store;
  final DateTime Function() _clock;
  Set<String> _accounts = {};
  String? _code;
  String? _codeFor;
  bool _refused = false;
  int _tries = 0;
  String? _signedIn;

  @override
  String? get practiceCode => _code;

  Future<void> _load() async {
    _accounts = {...?(await _store.read('practiceAccounts'))?.split(' ').where((a) => a.isNotEmpty)};
    _signedIn ??= await _store.read('practiceSignedIn');
  }

  Future<void> _keep() async {
    await _store.write('practiceAccounts', _accounts.join(' '));
    await _store.write('practiceSignedIn', _signedIn);
  }

  @override
  Future<String> start() async => 'draft-1';

  @override
  Future<void> checkAge(String deviceId, Birth birth) async {
    final now = _clock();
    if (birth.month < 1 || birth.month > 12 || birth.year < now.year - 120 || birth.year > now.year) {
      throw ApiError('bad_birth');
    }
    // Month and year only, so the 18th birthday month itself must be over.
    if ((now.year - birth.year) * 12 + now.month - birth.month <= 216) _refused = true;
    if (_refused) throw ApiError('adults_only');
  }

  @override
  Future<void> sendCode(String deviceId, String email, String language, {Birth? birth, String? notice}) async {
    final address = email.trim().toLowerCase();
    await _load();
    if (birth != null) await checkAge(deviceId, birth);
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) throw ApiError('bad_email');
    _codeFor = address;
    _tries = 0;
    // The real server answers an unknown email with an email that says so. No emails are sent here, and after a new install
    // every email is unknown, so everyone gets a code.
    _code = Random.secure().nextInt(1000000).toString().padLeft(6, '0');
  }

  @override
  Future<SignInResult> verify(String email, String code, String deviceName) async {
    final address = email.trim().toLowerCase();
    if (_code == null || _codeFor != address || ++_tries > 5 || code.replaceAll(' ', '') != _code) {
      throw ApiError('bad_code');
    }
    _code = null;
    _accounts.add(address);
    _signedIn = address;
    await _keep();
    return const SignInResult('active', 'practice');
  }

  String _who() => _signedIn ?? (throw ApiError('signed_out'));

  @override
  Future<Account> me(String token) async {
    await _load();
    return Account(_who(), paid: false);
  }

  /// What the practice server was told, by account.
  final agreed = <String, String>{};
  @override
  Future<void> agree(String token, String version) async => agreed[_who()] = version;

  @override
  Future<List<SignedInDevice>> devices(String token) async {
    _who();
    return [SignedInDevice(deviceName, thisDevice: true)];
  }

  @override
  Future<void> signOut(String token, {bool everywhere = false}) async {
    _signedIn = null;
    await _keep();
  }

  @override
  Future<void> report(String? token, String who) async {}

  @override
  Future<void> blockForAge(String token) async {}

  @override
  Future<String?> unblock(String? ticket) async => null;

  @override
  Future<bool> deleteAccount(String token) async {
    _accounts.remove(_who());
    _signedIn = null;
    await _keep();
    return false;
  }
}
