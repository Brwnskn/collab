import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'help_words.dart';
import 'languages.dart';
import 'l10n/app_localizations.dart';

/// Chosen by the owner: long enough to remember the name, and any longer is a nuisance.
/// It only stays longer on a device that is still loading.
const openingTime = Duration(seconds: 5);

/// A new tip comes after this long, for as long as the app is still loading.
const tipTime = Duration(seconds: 6);

/// The first thing people see: the owner's picture, and how long loading is taking.
class Opening extends StatefulWidget {
  const Opening({required this.least, required this.ready, required this.onDone, super.key});

  /// Shown at least this long, so it never just flashes by.
  final Duration least;
  final bool Function() ready;
  final VoidCallback onDone;

  @override
  State<Opening> createState() => _OpeningState();
}

class _OpeningState extends State<Opening> {
  late final Timer _timer;
  var _passed = Duration.zero;
  final _firstTip = Random().nextInt(100);

  @override
  void initState() {
    super.initState();
    const beat = Duration(milliseconds: 50);
    _timer = Timer.periodic(beat, (timer) {
      // Counts real time, also on a slow device that misses beats.
      _passed = beat * timer.tick;
      // The moment the bar is full, the page goes.
      if (_passed >= widget.least && widget.ready()) {
        timer.cancel();
        widget.onDone();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final tips = tipWords[languageOf(context)];
    final part = (_passed.inMilliseconds / widget.least.inMilliseconds).clamp(0.0, 1.0);
    return Scaffold(
      // The same color as the picture's background, so its edges do not show.
      backgroundColor: const Color(0xFFF1F0F8),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Image.asset('assets/opening.png', semanticLabel: 'CollabRater. ${t.openingLine}', filterQuality: FilterQuality.medium),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                // It only fills once everything is really ready.
                child: LinearProgressIndicator(
                    value: widget.ready() ? part : part * .9, minHeight: 6, color: const Color(0xFF3B2A9E), backgroundColor: const Color(0xFFD9D5EE)),
              ),
            ),
            const SizedBox(height: 12),
            const Text('CollabRater Team™', style: TextStyle(color: Color(0xFF3B2A9E), fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(t.openingTime((_passed.inMilliseconds / 1000).toStringAsFixed(1)), style: const TextStyle(color: Color(0xFF5B6276), fontSize: 16)),
            if (tips != null)
              Container(
                key: const Key('tip'),
                // Room for three lines, so the picture does not move when the tip changes.
                constraints: const BoxConstraints(maxWidth: 520, minHeight: 84),
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  t.tip(tips[(_firstTip + _passed.inMilliseconds ~/ tipTime.inMilliseconds) % tips.length]),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF202C35), fontSize: 16, height: 1.4),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
