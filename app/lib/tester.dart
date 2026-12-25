import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'device.dart';
import 'store.dart';

/// Set only when a copy for testers is built. Empty means there is no lock.
const testerKey = String.fromEnvironment('TESTER_KEY');

enum TesterStep { loading, locked, ended, open }

/// Ties a test copy to one phone, until a set day. The owner makes a code for that phone's number.
/// The code is signed, and the app only holds the half of the key that checks it, so nobody can make
/// a code from the app itself. Passed on to another phone, the copy shows another number and stays shut.
class TesterLock extends ChangeNotifier {
  TesterLock(this._store, {this.publicKey = testerKey, Future<String> Function()? deviceId, DateTime Function()? clock})
      : _deviceId = deviceId ?? phoneId,
        _clock = clock ?? DateTime.now;
  final Store _store;
  final String publicKey;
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
    number = await numberFor(await _deviceId());
    await _check(await _store.read('testerCode'));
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
    if (lastDay == null) return _go(TesterStep.locked);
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

/// Shows the app once this phone is approved, and the lock until then.
class TesterGate extends StatelessWidget {
  const TesterGate({required this.lock, required this.child, super.key});
  final TesterLock lock;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: lock,
        builder: (context, _) => lock.step == TesterStep.open
            ? child
            : MaterialApp(
                title: 'CollabRater',
                debugShowCheckedModeBanner: false,
                theme: ThemeData(colorSchemeSeed: const Color(0xFF068774), scaffoldBackgroundColor: const Color(0xFFEEF6F5)),
                home: _LockPage(lock),
              ),
      );
}

class _LockPage extends StatefulWidget {
  const _LockPage(this.lock);
  final TesterLock lock;
  @override
  State<_LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<_LockPage> {
  final _code = TextEditingController();
  bool _wrong = false;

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
    // Only testers see this, so it comes in English and German.
    final de = WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'de';
    String t(String en, String german) => de ? german : en;
    final style = Theme.of(context).textTheme;
    return Scaffold(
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
                              ? t('This test has ended', 'Dieser Test ist beendet')
                              : t('Private test copy', 'Private Testversion'),
                          style: style.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(t('This copy only opens on a phone that Carl has approved. Send him this number, and he’ll send you a code.',
                          'Diese Version öffnet sich nur auf einem Gerät, das Carl freigegeben hat. Schick ihm diese Nummer, dann bekommst du einen Code.')),
                      const SizedBox(height: 16),
                      Row(children: [
                        Expanded(child: SelectableText(lock.number, key: const Key('testerNumber'), style: style.headlineMedium?.copyWith(fontWeight: FontWeight.bold, letterSpacing: 2))),
                        OutlinedButton(
                            onPressed: () => Clipboard.setData(ClipboardData(text: lock.number)), child: Text(t('Copy', 'Kopieren'))),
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
                          labelText: t('Paste your code', 'Code einfügen'),
                          errorText: _wrong ? t('That code isn’t for this phone, or it has ended.', 'Der Code gehört nicht zu diesem Gerät oder ist abgelaufen.') : null,
                          errorMaxLines: 3,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(key: const Key('testerOpen'), onPressed: _open, child: Text(t('Open CollabRater', 'CollabRater öffnen'))),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}
