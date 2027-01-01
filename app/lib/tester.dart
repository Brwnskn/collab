import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  TesterLock(this._store, {this.publicKey = testerKey, this.ends = '', Future<String> Function()? deviceId, DateTime Function()? clock})
      : _deviceId = deviceId ?? phoneId,
        _clock = clock ?? DateTime.now;
  final Store _store;
  final String publicKey;

  /// With a last day, the copy opens on any device without a code, and stops everywhere after that day.
  final String ends;
  bool get byDay => ends.isNotEmpty;
  final Future<String> Function() _deviceId;
  final DateTime Function() _clock;

  TesterStep step = TesterStep.loading;
  String number = '';
  DateTime? lastDay;
  Timer? _timer;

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
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => unawaited(_check(null, same: true)));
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
    // Turning the phone's clock back does not win more days.
    var now = _clock();
    final seen = int.tryParse(await _store.read('testerSeen') ?? '') ?? 0;
    if (seen > now.millisecondsSinceEpoch) now = DateTime.fromMillisecondsSinceEpoch(seen);
    await _store.write('testerSeen', '${now.millisecondsSinceEpoch}');
    _go(now.isBefore(DateTime(lastDay!.year, lastDay!.month, lastDay!.day + 1)) ? TesterStep.open : TesterStep.ended);
  }

  void _go(TesterStep next) {
    if (step == next) return;
    step = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// What a phone that is not approved shows, after the opening screen.
class LockPage extends StatefulWidget {
  const LockPage(this.lock, {super.key, this.onSave});
  final TesterLock lock;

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
                        if (widget.onSave != null) ...[
                          const SizedBox(height: 12),
                          Text(t.endedTwo),
                          const SizedBox(height: 16),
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
