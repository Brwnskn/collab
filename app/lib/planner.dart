import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import 'models.dart';
import 'ui.dart';
import 'workspace.dart';

/// What the AIs do at a set time, and a place to add more.
Future<void> showScheduled(BuildContext context, Workspace w) => showPanel(context, T.of(context).scheduled, width: 480, (_) => _ScheduledPanel(w));

/// Money in and out, only for the user. No AI ever gets it.
Future<void> showFinances(BuildContext context, Workspace w) => showPanel(context, T.of(context).finances, width: 480, (_) => _MoneyPanel(w));

class _ScheduledPanel extends StatefulWidget {
  const _ScheduledPanel(this.w);
  final Workspace w;
  @override
  State<_ScheduledPanel> createState() => _ScheduledPanelState();
}

class _ScheduledPanelState extends State<_ScheduledPanel> {
  final _what = TextEditingController();
  late DateTime _at = widget.w.today.add(const Duration(hours: 1));
  String _every = '';

  @override
  void dispose() {
    _what.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final today = widget.w.today;
    final day = await showDatePicker(context: context, initialDate: _at.isBefore(today) ? today : _at, firstDate: DateTime(today.year, today.month, today.day), lastDate: DateTime(today.year + 2));
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (time == null || !mounted) return;
    setState(() => _at = DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.w,
        builder: (context, _) {
          final t = T.of(context);
          final when = DateFormat.yMMMEd(Localizations.localeOf(context).toString()).add_jm();
          final every = {'': t.schedOnce, 'day': t.schedDaily, 'week': t.schedWeekly};
          return Gap([
            Text(t.schedNote),
            for (final x in widget.w.scheduled)
              ListTile(
                key: Key('scheduled-${x.id}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_repeat_outlined),
                title: Text(x.text),
                subtitle: Text('${when.format(x.at)} · ${every[x.every]}'),
                trailing: IconButton(tooltip: t.delete, icon: const Icon(Icons.close), onPressed: () => widget.w.unschedule(x)),
              ),
            TextField(key: const Key('schedWhat'), controller: _what, minLines: 1, maxLines: 5, decoration: InputDecoration(labelText: t.schedWhat), onChanged: (_) => setState(() {})),
            OutlinedButton.icon(key: const Key('schedWhen'), onPressed: _pick, icon: const Icon(Icons.schedule), label: Text('${t.schedWhen}: ${when.format(_at)}', textAlign: TextAlign.center)),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final e in every.entries) ChoiceChip(key: Key('every-${e.key}'), label: Text(e.value), selected: _every == e.key, onSelected: (_) => setState(() => _every = e.key)),
            ]),
            FilledButton(
              key: const Key('schedAdd'),
              onPressed: _what.text.trim().isEmpty
                  ? null
                  : () {
                      widget.w.schedule(Scheduled(text: _what.text.trim(), at: _at, every: _every));
                      setState(_what.clear);
                    },
              child: Text(t.add),
            ),
          ]);
        },
      );
}

/// Reads an amount as people write it: 12.50, 12,50 or 1,234.50. Null when it is no amount.
int? centsFrom(String typed) {
  var words = typed.replaceAll(RegExp(r'[^0-9.,]'), '');
  final last = words.lastIndexOf(RegExp('[.,]'));
  // The last mark is the decimal one only with one or two digits behind it.
  if (last >= 0 && words.length - last <= 3) {
    words = '${words.substring(0, last).replaceAll(RegExp('[.,]'), '')}.${words.substring(last + 1)}';
  } else {
    words = words.replaceAll(RegExp('[.,]'), '');
  }
  final value = double.tryParse(words);
  return value == null || value <= 0 || value > 1e10 ? null : (value * 100).round();
}

class _MoneyPanel extends StatefulWidget {
  const _MoneyPanel(this.w);
  final Workspace w;
  @override
  State<_MoneyPanel> createState() => _MoneyPanelState();
}

class _MoneyPanelState extends State<_MoneyPanel> {
  final _amount = TextEditingController();
  final _what = TextEditingController();
  bool _in = false;

  @override
  void dispose() {
    _amount.dispose();
    _what.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.w,
        builder: (context, _) {
          final t = T.of(context);
          final language = Localizations.localeOf(context).toString();
          // No currency sign: the app doesn't know in which money the user counts.
          final number = NumberFormat.decimalPatternDigits(locale: language, decimalDigits: 2);
          final cents = centsFrom(_amount.text);
          return Gap([
            Text(t.finNote),
            Row(children: [
              Expanded(child: Text(t.finLeft, style: const TextStyle(fontWeight: FontWeight.bold))),
              Text(number.format(widget.w.leftThisMonth / 100), key: const Key('finLeft'), style: Theme.of(context).textTheme.titleLarge),
            ]),
            Wrap(spacing: 8, children: [
              ChoiceChip(key: const Key('finOut'), label: Text(t.finOut), selected: !_in, onSelected: (_) => setState(() => _in = false)),
              ChoiceChip(key: const Key('finIn'), label: Text(t.finIn), selected: _in, onSelected: (_) => setState(() => _in = true)),
            ]),
            TextField(key: const Key('finAmount'), controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: t.finAmount), onChanged: (_) => setState(() {})),
            TextField(key: const Key('finWhat'), controller: _what, decoration: InputDecoration(labelText: t.finWhat)),
            FilledButton(
              key: const Key('finAdd'),
              onPressed: cents == null
                  ? null
                  : () {
                      widget.w.addMoney(Entry(cents: _in ? cents : -cents, what: _what.text.trim(), on: widget.w.today));
                      setState(() {
                        _amount.clear();
                        _what.clear();
                      });
                    },
              child: Text(t.add),
            ),
            for (final x in widget.w.money)
              ListTile(
                key: Key('money-${x.id}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(x.cents > 0 ? Icons.south_west : Icons.north_east, semanticLabel: x.cents > 0 ? t.finIn : t.finOut),
                title: Text(x.what.isEmpty ? (x.cents > 0 ? t.finIn : t.finOut) : x.what),
                subtitle: Text(DateFormat.yMMMd(language).format(x.on)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(number.format(x.cents / 100)),
                  IconButton(tooltip: t.delete, icon: const Icon(Icons.close), onPressed: () => widget.w.dropMoney(x)),
                ]),
              ),
          ]);
        },
      );
}
