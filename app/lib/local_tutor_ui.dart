import 'dart:async';

import 'package:flutter/material.dart';

import 'local_tutor.dart';
import 'ui.dart';
import 'workspace.dart';

/// The tutor that runs on this device. Nothing is downloaded before the user has read what it is and said yes.
class LocalTutorTile extends StatelessWidget {
  const LocalTutorTile(this.w, {super.key});
  final Workspace w;

  Future<void> _get(BuildContext context, DeviceTutor tutor) async {
    final t = T.of(context);
    if (!await confirm(context, t.tutorNotice, t.download)) return;
    final ok = await tutor.install();
    if (ok) {
      w.tutorArrived();
    } else if (context.mounted) {
      tell(context, t.errOffline);
    }
  }

  Future<void> _remove(BuildContext context, DeviceTutor tutor) async {
    final t = T.of(context);
    if (!await confirm(context, '${t.remove} $localTutorName?', t.remove)) return;
    await tutor.remove();
    w.tutorGone();
  }

  @override
  Widget build(BuildContext context) {
    final tutor = w.starterTutor;
    if (tutor is! DeviceTutor) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([tutor, w]),
      builder: (context, _) {
        final t = T.of(context), c = w.current;
        final seated = c?.seats.any((s) => s.ai == localTutorId) ?? false;
        return Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Gap(space: 8, [
              Text('$localTutorName — ${t.free}', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(t.tutorNotice),
              if (tutor.ready) ...[
                if (c != null)
                  CheckboxListTile(
                    key: const Key('seatTutor'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: seated,
                    title: const Text(localTutorName),
                    onChanged: w.busy || (!seated && c.seats.length >= w.seatLimit) ? null : (_) => w.toggleAi(c, localTutorId),
                  ),
                TextButton(key: const Key('removeTutor'), onPressed: w.busy ? null : () => unawaited(_remove(context, tutor)), child: Text('${t.remove} $localTutorName')),
              ] else if (tutor.installing) ...[
                LinearProgressIndicator(value: tutor.progress),
                TextButton(onPressed: tutor.stopDownload, child: Text(t.cancel)),
              ] else
                FilledButton.tonal(key: const Key('downloadLocalTutor'), onPressed: () => unawaited(_get(context, tutor)), child: Text(t.download)),
            ]),
          ),
        );
      },
    );
  }
}
