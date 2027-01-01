import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import 'api.dart';
import 'languages.dart';
import 'store.dart';

enum Step { loading, unreachable, closed, welcome, notice, email, code, waiting, review, blocked, account, deleted }

/// Where the user is in signing in, and what the app knows about them.
class Session extends ChangeNotifier {
  Session(this.api, this.store, {this.practice = false, this.openPage, this.languageFirst = false});
  final Api api;
  final Store store;
  final bool practice;

  /// Opens a web page, such as the payment page.
  final void Function(String url)? openPage;

  /// The app itself asks a new person for the language before anything else.
  final bool languageFirst;
  bool askLanguage = false;

  Step step = Step.loading;
  ApiError? error;
  bool busy = false;
  String email = '';
  Account? account;
  List<SignedInDevice> devices = const [];
  bool storeStillCharging = false;
  ThemeMode theme = ThemeMode.system;

  /// The font of the whole app: empty for the clear one, 'device' for the device's own, or a name from the list.
  String font = '';
  Locale? locale;

  String _deviceId = '';
  String _notice = '';
  Birth? _birth;
  String? _token;
  String? get token => _token;
  String? _ticket;

  /// True once a blocked person has confirmed their email.
  bool get emailConfirmed => _ticket != null;

  /// True when a person blocked the account. Then only a person opens it again, and the app asks for no money.
  bool blockedByPerson = false;

  Future<void> begin() async {
    step = Step.loading;
    error = null;
    notifyListeners();
    theme = ThemeMode.values.asNameMap()[await store.read('theme')] ?? ThemeMode.system;
    font = await store.read('font') ?? '';
    final language = await store.read('language');
    locale = language == null ? null : localeFor(language);
    askLanguage = languageFirst && language == null && await store.read('token') == null && await store.read('languageAsked') == null;
    _deviceId = await store.read('device') ?? '';
    if (_deviceId.isEmpty) {
      final random = Random.secure();
      _deviceId = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
      await store.write('device', _deviceId);
    }
    _token = await store.read('token');
    final blocked = await store.read('blocked');
    blockedByPerson = blocked == 'person';
    if (blocked != null) {
      _go(Step.blocked);
      return;
    }
    try {
      if (_token != null) {
        try {
          await _openAccount();
          return;
        } on ApiError catch (e) {
          if (e.name != 'signed_out') {
            // Nobody is locked out of their own chats because a server is down.
            if (const {'offline', 'server_error'}.contains(e.name) && await _openRemembered()) return;
            rethrow;
          }
          await _forget();
        }
      }
      _notice = await api.start();
      _go(Step.welcome);
    } on ApiError catch (e) {
      error = e;
      _go(e.name == 'country_unavailable' ? Step.closed : Step.unreachable, keepError: true);
    }
  }

  void _go(Step next, {bool keepError = false}) {
    step = next;
    if (!keepError) error = null;
    notifyListeners();
  }

  /// Runs one job at a time and keeps any problem for the screen to show.
  Future<void> _run(Future<void> Function() job) async {
    if (busy) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await job();
    } on ApiError catch (e) {
      error = e;
      if (e.name == 'country_unavailable') step = Step.closed;
      if (e.name == 'signed_out') {
        await _forget();
        step = Step.welcome;
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _forget() async {
    _token = null;
    account = null;
    devices = const [];
    await store.write('token', null);
    await store.write('account', null);
  }

  Future<void> _openAccount() async {
    final a = account = await api.me(_token!);
    devices = await api.devices(_token!);
    _remembered = false;
    await store.write('account', jsonEncode(
        {'at': DateTime.now().millisecondsSinceEpoch, 'email': a.email, 'paid': a.paid, 'selling': a.selling, 'country': a.country, 'region': a.region, 'cents': a.cents}));
    _go(Step.account);
  }

  /// How long the app opens without having reached the server.
  static const _daysAlone = 7;
  bool _remembered = false;

  /// Opens the app with what the server said last time, when it can't be reached now.
  Future<bool> _openRemembered() async {
    try {
      final j = jsonDecode(await store.read('account') ?? 'null') as Map?;
      if (j == null) return false;
      final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(j['at'] as int));
      if (age.isNegative || age.inDays >= _daysAlone) return false;
      account = Account(j['email'] as String, paid: j['paid'] as bool, selling: j['selling'] as bool? ?? true, country: j['country'] as String, region: j['region'] as String, cents: j['cents'] as int);
    } catch (_) {
      return false;
    }
    _remembered = true;
    _go(Step.account);
    return true;
  }

  /// Asks the server again after the app was opened without it.
  /// With [always], also when the app is already in touch, for example after a payment.
  Future<void> refresh({bool always = false}) async {
    if (!(_remembered || always) || busy || step != Step.account || _token == null) return;
    try {
      await _openAccount();
    } on ApiError catch (e) {
      if (e.name != 'signed_out') return;
      await _forget();
      _go(Step.welcome);
    }
  }

  /// Tells the server which terms were accepted. Returns false when it could not be reached, so it is tried again later.
  Future<bool> keepAgreement(String version) async {
    try {
      await api.agree(_token!, version);
      return true;
    } on ApiError catch (_) {
      return false;
    }
  }

  void useExistingAccount() {
    _birth = null;
    _go(Step.email);
  }

  void changeEmail() => _go(Step.email);

  void back() {
    _birth = null;
    _go(Step.welcome);
  }

  /// The first page: the birth date and the email together. The age comes first, so no address of a minor is ever sent.
  Future<void> createAccount(Birth birth, String address) => _run(() async {
        email = address.trim();
        await api.checkAge(_deviceId, birth);
        if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) throw ApiError('bad_email');
        _birth = birth;
        _go(Step.notice);
      });

  /// Agreeing sends the code. Nobody needs a card to sign up. Only the paid plan, and unblocking an account, cost money.
  Future<void> acceptNotice(String language) => _run(() async {
        try {
          await api.sendCode(_deviceId, email, language, birth: _birth, notice: _notice);
        } on ApiError catch (e) {
          // The user corrects the address there, and the age and the notice stay as they are.
          if (e.name == 'bad_email') step = Step.email;
          rethrow;
        }
        _go(Step.code);
      });

  Future<void> sendCode(String address, String language) => _run(() async {
        email = address.trim();
        await api.sendCode(_deviceId, email, language, birth: _birth, notice: _birth == null ? null : _notice);
        _go(Step.code);
      });

  Future<void> submitCode(String code, String deviceName) => _run(() async {
        final result = await api.verify(email, code, deviceName);
        _birth = null;
        if (result.status == 'blocked') {
          _ticket = result.ticket;
          blockedByPerson = result.byPerson;
          await store.write('blocked', blockedByPerson ? 'person' : 'yes');
          _go(Step.blocked);
          return;
        }
        if (result.token == null) {
          _leaveTicket = result.ticket;
          _go(result.status == 'waiting' ? Step.waiting : Step.review);
          return;
        }
        _token = result.token;
        // Someone may have unblocked the account in the meantime.
        await store.write('blocked', null);
        await store.write('token', _token);
        await _openAccount();
      });

  Future<void> signOut({bool everywhere = false}) => _run(() async {
        await api.signOut(_token!, everywhere: everywhere);
        await _forget();
        _go(Step.welcome);
      });

  /// Lets someone who is waiting take the sign-up back.
  String? _leaveTicket;
  bool get canLeave => _leaveTicket != null;
  Future<void> leave() => _run(() async {
        await api.leave(_leaveTicket!);
        _leaveTicket = null;
        storeStillCharging = false;
        _go(Step.deleted);
      });

  Future<void> deleteAccount() => _run(() async {
        storeStillCharging = await api.deleteAccount(_token!);
        await _forget();
        _go(Step.deleted);
      });

  /// An account that seems to belong to someone under 18 is blocked, not closed.
  Future<void> blockForAge() async {
    if (_token != null) {
      try {
        await api.blockForAge(_token!);
      } on ApiError catch (_) {
        // Block on this device even if the message did not get through.
      }
    }
    blockedByPerson = false;
    await store.write('blocked', 'yes');
    _go(Step.blocked);
  }

  /// First the email is confirmed by signing in, then the card charge is made and checked.
  /// Where a person blocked the account, signing in again shows whether a person has opened it.
  Future<void> unblock() async {
    if (!practice && _ticket == null) {
      _birth = null;
      _go(Step.email);
      return;
    }
    await _run(() async {
      final String? page;
      try {
        page = await api.unblock(_ticket);
      } on ApiError catch (e) {
        if (e.name == 'confirm_email') _ticket = null;
        rethrow;
      }
      if (page != null) {
        openPage?.call(page);
        return;
      }
      _ticket = null;
      await store.write('blocked', null);
      await begin();
    });
  }

  Future<void> report(String who) => api.report(_token, who);

  void setTheme(ThemeMode mode) {
    theme = mode;
    notifyListeners();
    store.write('theme', mode.name);
  }

  void setFont(String name) {
    font = name;
    notifyListeners();
    store.write('font', name);
  }

  void languageChosen() {
    askLanguage = false;
    notifyListeners();
    store.write('languageAsked', '1');
  }

  void setLanguage(String? code) {
    locale = code == null ? null : localeFor(code);
    notifyListeners();
    store.write('language', code);
  }
}
