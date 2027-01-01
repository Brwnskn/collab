import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'ai.dart' show AiProblem;
import 'device.dart';
import 'l10n/app_localizations.dart';
import 'store.dart';

/// Set only when a copy for testers is built. Empty means there is no lock.
const testerKey = String.fromEnvironment('TESTER_KEY');

/// The last day a test copy works, as 2027-03-01. Carl, Dec 31, 2026: 60 days. The build sets it, and a finished app has none.
const testEnds = String.fromEnvironment('TEST_ENDS');

/// When this copy was made, and from which code. Carl had an old copy open and nobody could see that it was old.
const madeOn = String.fromEnvironment('MADE_ON');

enum TesterStep { loading, locked, ended, open }

/// Ties a test copy to one phone or computer, until a set day. The owner makes a code for that phone's number.
/// The code is signed, and the app only holds the half of the key that checks it, so nobody can make
/// a code from the app itself. Passed on to another phone, the copy shows another number and stays shut.
class TesterLock extends ChangeNotifier {
  TesterLock(this._store, {this.publicKey = testerKey, this.ends = '', Future<String> Function()? deviceId, DateTime Function()? clock, Duration Function()? elapsed})
      : _deviceId = deviceId ?? phoneId,
        _clock = clock ?? DateTime.now,
        _elapsed = elapsed ?? (() { final watch = Stopwatch()..start(); return () => watch.elapsed; })();
  final Store _store;
  final String publicKey;

  /// With a last day, the copy opens on any device without a code, and stops everywhere after that day.
  final String ends;
  bool get byDay => ends.isNotEmpty;
  final Future<String> Function() _deviceId;
  final DateTime Function() _clock;

  /// How long the app has been running. Nobody can turn this one back. On Android it stands still while the device sleeps, so after that the internet is asked again.
  final Duration Function() _elapsed;
  Duration? _realAt, _verifiedAt;
  static const _refreshAfter = Duration(minutes: 10);

  /// Two clocks that are this near to each other say the same time.
  static const _apart = Duration(minutes: 5);

  /// The time from the internet, and it goes on by itself whatever the device's clock says.
  DateTime? get _advancedReal => _real?.add(_elapsed() - _realAt!);

  /// How far the time may be off. Nothing when two addresses agreed.
  Duration _slack = Duration.zero;

  /// True while the internet has said the time in the last ten minutes.
  bool get _fresh => _verifiedAt != null && _elapsed() - _verifiedAt! < _refreshAfter;

  TesterStep step = TesterStep.loading;
  String number = '';
  DateTime? lastDay;
  Timer? _timer;
  Timer? _last;
  bool _gone = false;

  /// The latest time this copy has seen on this device, and the time the internet said.
  DateTime? _seen, _real;

  /// The first moment after the last day.
  DateTime? get _stops => lastDay == null ? null : DateTime(lastDay!.year, lastDay!.month, lastDay!.day + 1);

  /// Turning the device's clock back does not win more days. A time that only one address has said may be a little fast, so that much is taken off here.
  DateTime get _now => [_clock(), for (final t in [_seen, _advancedReal?.subtract(_slack)]) if (t != null) t].reduce((a, b) => a.isAfter(b) ? a : b);

  /// An address that the user typed in. Its clock may be wrong, and that must not end a copy. main.dart knows them.
  bool Function(String host) ownHost = (_) => false;

  /// Writes down the latest time known, so that it is still known after the app was closed.
  Future<void> _keep() async {
    final now = _now;
    final there = int.tryParse(await _store.read('testerSeen') ?? '') ?? 0;
    if (now.millisecondsSinceEpoch > there) await _store.write('testerSeen', '${now.millisecondsSinceEpoch}');
  }

  /// Asked right before everything that goes to an AI. It looks at the time itself and does not wait for the next check.
  bool get mayAsk {
    if (step == TesterStep.open && !(_stops?.isAfter(_now) ?? false)) {
      unawaited(_keep());
      _go(TesterStep.ended);
    }
    return step == TesterStep.open;
  }

  static bool _near(DateTime a, DateTime b) => a.difference(b).abs() <= _apart;

  static DateTime? _read(String? date) {
    try {
      return date == null ? null : HttpDate.parse(date).toLocal();
    } catch (_) {
      return null; // Not a date.
    }
  }

  /// The two addresses that are asked for the time. They belong to two different companies, and the app knows both already.
  static const clocks = ['family.cloudflare-dns.com', 'github.com'];

  /// Before the first question after the app was opened, and when nobody has said the time for ten minutes, the internet is asked for it.
  /// Nothing is sent with it: no key, no question. So a copy that was put on again with the clock turned back sends nothing to an AI before it knows what day it is.
  /// A time near the one we expect is taken at once, but not near the end of the last day. There, and for any other time, a second address has to agree,
  /// and the earlier of the two counts. So one wrong clock can't end a copy, not by years and not by minutes.
  /// The normal answers of the AI companies count for nothing here. So the two addresses are really asked every ten minutes of use.
  /// The AI company's own address comes last, for places where one of the two can't be reached. Without an answer nothing goes out.
  Future<void>? _first;
  Future<void> _tellTime(Uri to, http.Client by) => _first ??= () async {
        await null; // So that the end below never comes before this is written down.
        final odd = <DateTime>[];
        try {
          for (final host in {...clocks, if (to.scheme == 'https') to.host}) {
            if (ownHost(host)) continue;
            final at = await _ask(host, by), known = _advancedReal;
            if (at == null) continue;
            // Older than what we know for certain: an old answer that somebody kept.
            if (known != null && at.isBefore(known.subtract(_apart))) continue;
            final other = odd.where((o) => _near(o, at)).firstOrNull;
            final plain = _near(at, known ?? _now) && at.isBefore(_stops!.subtract(_refreshAfter + _apart));
            if (!plain && other == null) {
              odd.add(at);
              continue;
            }
            _real = other != null && other.isBefore(at) ? other : at;
            _slack = other == null ? _apart : Duration.zero;
            _verifiedAt = _realAt = _elapsed();
            // It is kept, so closing the app and opening it again with the clock turned back wins nothing either.
            await _keep();
            return;
          }
        } finally {
          _first = null; // The next time it is asked anew.
        }
      }();

  /// The time this address says. One that only points to another address says it all the same, and the app does not go there.
  Future<DateTime?> _ask(String host, http.Client by) async {
    try {
      final request = http.Request('HEAD', Uri(scheme: 'https', host: host, path: '/'))..followRedirects = false;
      final answer = await by.send(request).timeout(const Duration(seconds: 5));
      await answer.stream.drain<void>().timeout(const Duration(seconds: 5));
      return _read(answer.headers['date']);
    } catch (_) {
      return null; // It can't be reached. Perhaps the next one can.
    }
  }

  /// What everything that goes to an AI goes through in a test copy.
  http.Client client([http.Client? inner]) => _TesterClient(this, inner ?? http.Client());

  /// Looks again, for example when the app comes back to the front.
  Future<void> look() {
    // The device may have slept, and then nobody knows for how long.
    _verifiedAt = null;
    return _check(null, same: true);
  }

  static Future<String> numberFor(String id) async {
    const letters = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ'; // none that look alike
    final hash = (await Sha256().hash(utf8.encode('CollabRater tester $id'))).bytes;
    final n = [for (var i = 0; i < 8; i++) letters[hash[i] % 32]].join();
    return '${n.substring(0, 4)}-${n.substring(4)}';
  }

  Future<void> begin() async {
    if (byDay) {
      lastDay = DateTime.tryParse(ends);
      await _check(null, same: true);
    } else {
      number = await numberFor(await _deviceId());
      await _check(await _store.read('testerCode'));
    }
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => unawaited(look()));
  }

  /// Returns true if the code belongs to this phone and has days left.
  Future<bool> enter(String code) async {
    final clean = code.replaceAll(RegExp(r'\s'), '');
    if (!await _valid(clean)) return false;
    await _store.write('testerCode', clean);
    await _check(clean);
    return step == TesterStep.open;
  }

  Future<bool> _valid(String code) async {
    final m = RegExp(r'^(\d{8})\.([A-Za-z0-9_-]{86})$').firstMatch(code);
    if (m == null) return false;
    try {
      return await Ed25519().verify(
        utf8.encode('CollabRater tester|$number|${m[1]}'),
        signature: Signature(base64Url.decode('${m[2]}=='), publicKey: SimplePublicKey(base64Decode(publicKey), type: KeyPairType.ed25519)),
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> _check(String? code, {bool same = false}) async {
    if (!same) {
      lastDay = code != null && await _valid(code)
          ? DateTime(int.parse(code.substring(0, 4)), int.parse(code.substring(4, 6)), int.parse(code.substring(6, 8)))
          : null;
    }
    if (lastDay == null) return _go(byDay ? TesterStep.ended : TesterStep.locked);
    final seen = DateTime.fromMillisecondsSinceEpoch(int.tryParse(await _store.read('testerSeen') ?? '') ?? 0), now = _now;
    _seen = seen.isAfter(now) ? seen : now;
    await _keep();
    if (_gone) return;
    final left = _stops!.difference(_now);
    _go(left > Duration.zero ? TesterStep.open : TesterStep.ended);
    // It closes when the day is over, not at the next check.
    _last?.cancel();
    if (left > Duration.zero && left < const Duration(minutes: 10)) _last = Timer(left, () => unawaited(look()));
  }

  void _go(TesterStep next) {
    if (_gone || step == next) return;
    step = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    _last?.cancel();
    super.dispose();
  }
}

/// Every time the app comes back to the front, also after the device has slept, the time has to be asked for again.
AppLifecycleListener watchTester(TesterLock lock) => AppLifecycleListener(onResume: () => unawaited(lock.look()));

/// Lets nothing out once the test has ended, and nothing before the time is known.
class _TesterClient extends http.BaseClient {
  _TesterClient(this._lock, this._inner);
  final TesterLock _lock;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!_lock.mayAsk) throw const AiProblem('test_ended');
    if (!_lock._fresh) {
      await _lock._tellTime(request.url, _inner);
      if (!_lock.mayAsk) throw const AiProblem('test_ended');
      // As long as nobody says what day it is, nothing goes out, whatever the reason.
      if (!_lock._fresh) throw const AiProblem('offline');
    }
    final answer = await _inner.send(request);
    if (!_lock.mayAsk) {
      _inner.close();
      throw const AiProblem('test_ended');
    }
    return answer;
  }

  @override
  void close() => _inner.close();
}

/// What a phone that is not approved shows, after the opening screen.
class LockPage extends StatefulWidget {
  const LockPage(this.lock, {super.key, this.onSave, this.onSignIn});
  final TesterLock lock;

  /// Somebody who is signed out signs in first, because the work is theirs alone.
  final VoidCallback? onSignIn;

  /// Turns the person's work into files they can use. Nothing when there is no work.
  final Future<void> Function(BuildContext context)? onSave;
  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> {
  final _code = TextEditingController();
  bool _wrong = false;
  bool _saving = false;

  Future<void> _save(BuildContext context) async {
    setState(() => _saving = true);
    await widget.onSave!(context);
    if (mounted) setState(() => _saving = false);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final ok = await widget.lock.enter(_code.text);
    if (mounted) setState(() => _wrong = !ok);
  }

  @override
  Widget build(BuildContext context) {
    final lock = widget.lock;
    final t = AppLocalizations.of(context);
    // Always light, because the picture has a light background.
    final theme = ThemeData(colorSchemeSeed: const Color(0xFF3B2A9E), scaffoldBackgroundColor: const Color(0xFFF1F0F8));
    final style = theme.textTheme;
    return Theme(
      data: theme,
      child: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: lock.step == TesterStep.loading
                  ? const CircularProgressIndicator()
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Image.asset('assets/opening.png', height: 150, semanticLabel: 'CollabRater'),
                      const SizedBox(height: 16),
                      Text(
                          lock.step == TesterStep.ended
                              ? t.testerEnded
                              : t.testerTitle,
                          style: style.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                      if (lock.byDay) ...[
                        const SizedBox(height: 12),
                        Text(t.endedOne),
                        if (widget.onSave != null || widget.onSignIn != null) ...[
                          const SizedBox(height: 12),
                          Text(t.endedTwo),
                          const SizedBox(height: 16),
                          if (widget.onSave == null)
                            FilledButton(key: const Key('signInToSave'), onPressed: widget.onSignIn, child: Text(t.signIn))
                          else
                            Builder(builder: (context) => FilledButton(key: const Key('saveWork'), onPressed: _saving ? null : () => _save(context), child: Text(t.endedSave, textAlign: TextAlign.center))),
                        ],
                      ] else ...[
                        const SizedBox(height: 8),
                        Text(t.testerBody),
                        const SizedBox(height: 16),
                        Row(children: [
                          Expanded(child: SelectableText(lock.number, key: const Key('testerNumber'), style: style.headlineMedium?.copyWith(fontWeight: FontWeight.bold, letterSpacing: 2))),
                          OutlinedButton(
                              onPressed: () => Clipboard.setData(ClipboardData(text: lock.number)), child: Text(t.copy)),
                        ]),
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('testerCode'),
                          controller: _code,
                          minLines: 1,
                          maxLines: 4,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            border: const OutlineInputBorder(),
                            labelText: t.testerPaste,
                            errorText: _wrong ? t.testerWrong : null,
                            errorMaxLines: 3,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(key: const Key('testerOpen'), onPressed: _open, child: Text(t.testerOpen)),
                      ],
                    ]),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
