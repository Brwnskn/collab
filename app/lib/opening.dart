import 'dart:async';

import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';

/// Chosen by the owner: long enough to remember the name, and any longer is a nuisance.
/// It only stays longer on a device that is still loading.
const openingTime = Duration(seconds: 5);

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
    final part = (_passed.inMilliseconds / widget.least.inMilliseconds).clamp(0.0, 1.0);
    return Scaffold(
      // The same color as the picture's background, so its edges do not show.
      backgroundColor: const Color(0xFFEEF6F5),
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
                    value: widget.ready() ? part : part * .9, minHeight: 6, color: const Color(0xFF068774), backgroundColor: const Color(0xFFCFE0DC)),
              ),
            ),
            const SizedBox(height: 12),
            Text(t.openingTime((_passed.inMilliseconds / 1000).toStringAsFixed(1)), style: const TextStyle(color: Color(0xFF5B6276), fontSize: 16)),
          ]),
        ),
      ),
    );
  }
}
