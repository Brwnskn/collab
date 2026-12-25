import 'dart:async';

import 'package:flutter/material.dart';

import 'l10n/app_localizations.dart';

/// The first thing people see: the name, a line, and how long loading is taking.
class Opening extends StatefulWidget {
  const Opening({required this.logo, required this.least, required this.ready, required this.onDone, super.key});
  final Widget logo;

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
      if (_passed >= widget.least && widget.ready()) {
        timer.cancel();
        widget.onDone();
        return;
      }
      setState(() => _passed += beat);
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
    final seen = (part * 3).clamp(0.0, 1.0);
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1B7565), Color(0xFF082B26)]),
        ),
        padding: const EdgeInsets.all(28),
        child: SafeArea(
          child: Column(children: [
            Expanded(
              child: Opacity(
                opacity: seen,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Transform.scale(scale: 2.6, child: widget.logo),
                      const SizedBox(height: 60),
                      const Text('CollabRater', style: TextStyle(color: Colors.white, fontSize: 56, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 10),
                      Text(t.openingLine, style: const TextStyle(color: Colors.white, fontSize: 24)),
                    ]),
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                // It only fills once everything is really ready.
                child: LinearProgressIndicator(value: widget.ready() ? part : part * .9, minHeight: 6, color: Colors.white, backgroundColor: Colors.white24),
              ),
            ),
            const SizedBox(height: 12),
            Text(t.openingTime((_passed.inMilliseconds / 1000).toStringAsFixed(1)), style: const TextStyle(color: Colors.white, fontSize: 15)),
          ]),
        ),
      ),
    );
  }
}
