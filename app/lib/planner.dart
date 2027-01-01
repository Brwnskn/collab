import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import 'ai.dart' show aiById;
import 'device.dart' show askNotices;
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
  String _every = '', _ai = '';

  /// The one that is being changed, or nothing while a new one is written.
  Scheduled? _old;
  Workspace get w => widget.w;

  @override
  void dispose() {
    _what.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final today = w.today;
    final day = await showDatePicker(context: context, initialDate: _at.isBefore(today) ? today : _at, firstDate: DateTime(today.year, today.month, today.day), lastDate: DateTime(today.year + 2));
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (time == null || !mounted) return;
    setState(() => _at = DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  void _change(Scheduled x) => setState(() {
        _old = x;
        _what.text = x.text;
        _at = x.at;
        _every = x.every;
        _ai = x.ai;
      });

  void _keep() {
    final words = _what.text.trim();
    if (_old case final x? when w.scheduled.contains(x)) {
      x
        ..text = words
        ..at = _at
        ..day = _at.day
        ..every = _every
        ..ai = _ai
        ..tries = 0;
      w.schedule(x);
    } else {
      w.schedule(Scheduled(text: words, at: _at, every: _every, ai: _ai));
    }
    unawaited(askNotices());
    setState(() {
      _old = null;
      _what.clear();
      _ai = '';
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          final when = DateFormat.yMMMEd(Localizations.localeOf(context).toString()).add_jm();
          final every = {'': t.schedOnce, 'day': t.schedDaily, 'workday': t.schedWorkdays, 'week': t.schedWeekly, 'month': t.schedMonthly};
          final ready = {for (final a in [...w.builtIn, ...w.freeKey, ...w.ownKey, ...w.joined]) if (w.usable(a.id) && !w.isGone(a.id)) a.id: a.name};
          return Gap([
            Text(t.schedNote),
            for (final x in w.scheduled) _item(context, t, x, when, every),
            TextField(key: const Key('schedWhat'), controller: _what, minLines: 1, maxLines: 5, decoration: InputDecoration(labelText: t.schedWhat), onChanged: (_) => setState(() {})),
            OutlinedButton.icon(key: const Key('schedWhen'), onPressed: _pick, icon: const Icon(Icons.schedule), label: Text('${t.schedWhen}: ${when.format(_at)}', textAlign: TextAlign.center)),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final e in every.entries) ChoiceChip(key: Key('every-${e.key}'), label: Text(e.value), selected: _every == e.key, onSelected: (_) => setState(() => _every = e.key)),
            ]),
            DropdownButtonFormField<String>(
              key: ValueKey('schedWho-${_old?.id}-$_ai'),
              isExpanded: true,
              decoration: InputDecoration(labelText: t.schedWho),
              initialValue: _ai,
              items: [
                DropdownMenuItem(value: '', child: Text(t.roundTable)),
                for (final a in ready.entries) DropdownMenuItem(value: a.key, child: Text(a.value, overflow: TextOverflow.ellipsis)),
                // The one that was chosen is still named while it has no key. It does not turn into the whole table.
                if (_ai.isNotEmpty && !ready.containsKey(_ai)) DropdownMenuItem(value: _ai, child: Text(aiById(_ai).name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _ai = v ?? ''),
            ),
            FilledButton(key: const Key('schedAdd'), onPressed: _what.text.trim().isEmpty ? null : _keep, child: Text(_old == null ? t.add : t.save)),
          ]);
        },
      );

  Widget _item(BuildContext context, T t, Scheduled x, DateFormat when, Map<String, String> every) {
    final chat = w.chats.where((c) => c.id == x.chat).firstOrNull;
    return Card.outlined(
      key: Key('scheduled-${x.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(x.text, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
            Semantics(
              label: x.text,
              child: Switch(
                key: Key('schedOn-${x.id}'),
                value: x.on,
                onChanged: (on) {
                  x.on = on;
                  // What was missed while it was off is not done afterwards.
                  if (on && !x.at.isAfter(w.today)) {
                    if (x.after(w.today) case final next?) x.at = next;
                  }
                  w.schedule(x);
                },
              ),
            ),
          ]),
          Text('${when.format(x.at)} · ${every[x.every]} · ${x.ai.isEmpty ? t.roundTable : aiById(x.ai).name}'),
          if (x.last case final last?) Text('${x.ok ? t.schedReady : x.noAi ? t.schedNoAi(aiById(x.ai).name) : t.schedFailed} · ${when.format(last)}', key: Key('schedLast-${x.id}'), style: soft(context)),
          Wrap(children: [
            if (chat != null)
              TextButton(
                key: Key('schedOpen-${x.id}'),
                onPressed: () {
                  w.select(chat);
                  Navigator.of(context).popUntil((r) => r.isFirst);
                },
                child: Text(t.open),
              ),
            TextButton(
              key: Key('schedNow-${x.id}'),
              onPressed: w.busy
                  ? null
                  : () {
                      unawaited(w.runDue(only: x));
                      Navigator.of(context).popUntil((r) => r.isFirst);
                    },
              child: Text(t.schedNow),
            ),
            TextButton(key: Key('schedEdit-${x.id}'), onPressed: () => _change(x), child: Text(t.edit)),
            TextButton(key: Key('schedDelete-${x.id}'), onPressed: () => w.unschedule(x), child: Text(t.delete)),
          ]),
        ]),
      ),
    );
  }
}

/// What the phone hears after the work: how it ended, when the next one is due, and the words for the notice.
/// ChatGPT's check, Jan 1, 2027: an answer that could not be saved is never called ready. It is done again later.
Map<String, Object?> awayReport(T t, Workspace w, List<Scheduled> done, {required bool saved}) {
  final state = w.wasCut ? 'stopped' : saved ? 'saved' : 'unsaved';
  return {
    'state': state,
    'next': w.nextPlanned?.millisecondsSinceEpoch,
    'group': t.scheduled,
    if (done.isNotEmpty && state != 'stopped') ...{
      'title': saved && done.every((x) => x.ok) ? t.schedReady : t.schedFailed,
      'text': done.map((x) => x.text).join(' · '),
    },
  };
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
