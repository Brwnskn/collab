import 'package:flutter/material.dart';

import 'ai.dart';
import 'colors.dart';
import 'models.dart';
import 'panels.dart' show SiteLink, showKeys;
import 'ui.dart';
import 'workspace.dart';

/// The word and the color for how far a job is. The word is always there, so color is never the only sign.
(String, Color) jobWord(T t, Job? job) => switch (job?.status) {
      'waiting' => (t.jobWaiting, const Color(0xFF919295)),
      'working' => (t.jobWorking, const Color(0xFFE8B03C)),
      'ready' => (t.jobReady, const Color(0xFF08AA4F)),
      'stopped' => (t.jobStopped, const Color(0xFF76777A)),
      'failed' => (t.jobFailed, const Color(0xFFDD001E)),
      _ => (t.jobNone, const Color(0xFFC6C7C9)),
    };

/// Whose bill the work goes on.
String paidBy(T t, Workspace w, String ai) => switch (ai) {
      'ollama' => t.paysNobody,
      _ when w.isFree(aiById(ai)) || !w.hasKey(ai) => t.paysFree(aiById(ai).name),
      _ => t.paysKey(keyCompany(aiById(ai))),
    };

/// The four buttons under an AI's name. On the private screen the last one closes it.
class AiButtons extends StatelessWidget {
  const AiButtons(this.w, this.ai, {super.key, required this.onPrivate, this.private = false, this.ink});
  final Workspace w;
  final String ai;
  final VoidCallback onPrivate;
  final bool private;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final seat = w.current!.seats.where((s) => s.ai == ai).firstOrNull;
    Widget button(String key, IconData icon, String words, VoidCallback? go) => TextButton.icon(
          key: Key('$key-$ai'),
          style: TextButton.styleFrom(foregroundColor: ink, disabledForegroundColor: ink?.withValues(alpha: .6), padding: const EdgeInsets.symmetric(horizontal: 10)),
          onPressed: go,
          icon: Icon(icon, size: 18),
          label: Text(words),
        );
    return Wrap(children: [
      button('instructions', Icons.notes, t.instructionsButton, seat == null ? null : () => _instruct(context, w, seat)),
      button('add', Icons.add, t.add, () => showAddBot(context, w, ai)),
      button('delete', Icons.delete_outline, t.delete, w.botsOf(ai).isEmpty ? null : () => _delete(context, w, ai)),
      button('private', private ? Icons.lock_open : Icons.lock_outline, private ? t.closePrivate : t.privateButton, onPrivate),
    ]);
  }
}

Future<void> _instruct(BuildContext context, Workspace w, Seat seat) {
  final field = TextEditingController(text: seat.job);
  return showPanel(
    context,
    '${T.of(context).instructionsButton} · ${aiById(seat.ai).name}',
    width: 520,
    (context) {
      final t = T.of(context);
      return Gap([
        Text(t.instructionsNote),
        TextField(key: const Key('instructions'), controller: field, minLines: 3, maxLines: 8, decoration: InputDecoration(labelText: t.worksOn, alignLabelWithHint: true)),
        FilledButton(
          key: const Key('saveInstructions'),
          onPressed: () {
            seat.job = field.text.trim();
            w.changed();
            Navigator.pop(context);
          },
          child: Text(t.save),
        ),
      ]);
    },
  );
}

Future<void> _delete(BuildContext context, Workspace w, String manager) => showPanel(
      context,
      '${T.of(context).delete} · ${aiById(manager).name}',
      width: 480,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          return Gap(space: 4, [
            Text(t.deleteBotNote),
            for (final b in w.botsOf(manager))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(b.name),
                subtitle: Text(b.job, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: IconButton(key: Key('deleteBot-${b.id}'), tooltip: '${t.delete} ${b.name}', icon: const Icon(Icons.delete_outline), onPressed: () => w.removeBot(b)),
              ),
          ]);
        },
      ),
    );

/// The bots behind an AI, folded in until the user opens the list.
class BotList extends StatelessWidget {
  const BotList(this.w, this.manager, {super.key, this.open = false, this.giveJobs = false});
  final Workspace w;
  final String manager;
  final bool open;

  /// On the private screen, each bot can be given a job.
  final bool giveJobs;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final c = w.current!;
    final mine = w.botsOf(manager);
    if (mine.isEmpty) return giveJobs ? Text(t.noBots, style: soft(context)) : const SizedBox();
    final working = mine.where((b) => w.jobOf(c, b.id)?.going ?? false).length;
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: PageStorageKey('bots-$manager'),
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 8),
        childrenPadding: EdgeInsets.zero,
        shape: const Border(),
        initiallyExpanded: open,
        title: Text('${t.bots} · ${mine.length}'),
        subtitle: working == 0 ? null : Text('$working ${t.jobWorking}'),
        children: [
          for (final b in mine)
            _row(context, t, c, b, w.jobOf(c, b.id)),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, T t, Chat c, Bot b, Job? job) {
    final (word, color) = jobWord(t, job);
    return ListTile(
      key: Key('bot-${b.id}'),
      dense: true,
      contentPadding: const EdgeInsetsDirectional.only(start: 8),
      minLeadingWidth: 14,
      horizontalTitleGap: 8,
      leading: Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.outline))),
      title: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('$word · ${aiById(b.ai).name}', maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => _show(context, t, b, job),
      trailing: giveJobs
          ? IconButton(
              key: Key('giveJob-${b.id}'),
              tooltip: t.giveJob,
              icon: const Icon(Icons.assignment_outlined),
              onPressed: (job?.going ?? false)
                  ? null
                  : () async {
                      final task = await askText(context, '${t.giveJob} · ${b.name}', button: t.send);
                      if (task != null) await w.giveJob(manager, task, bot: b);
                    },
            )
          : null,
    );
  }

  void _show(BuildContext context, T t, Bot b, Job? job) => showPanel(
        context,
        b.name,
        (context) => Gap([
          Text('${t.botJob}: ${b.job}'),
          Text(paidBy(t, w, b.ai)),
          if (job != null) ...[
            const Divider(),
            Text('${jobWord(t, job).$1}: ${job.task}', style: const TextStyle(fontWeight: FontWeight.bold)),
            if (job.problem case final p?) Text(problemWords(t, p, aiById(job.ai).name)),
            if (job.result.isNotEmpty) ...[RichWords(job.result), Align(alignment: AlignmentDirectional.centerStart, child: CopyButton(job.result))],
          ],
        ]),
      );
}

// --- Adding bots ---

Future<void> showAddBot(BuildContext context, Workspace w, String manager) async {
  final t = T.of(context);
  if (!w.settings.botNoticeSeen) {
    if (!await confirm(context, t.botNotice, t.agree)) return;
    w.settings.botNoticeSeen = true;
    w.changed();
    if (!context.mounted) return;
  }
  await showPanel(context, '${t.addBot} · ${aiById(manager).name}', width: 520, (_) => _AddBot(w, manager));
}

class _AddBot extends StatefulWidget {
  const _AddBot(this.w, this.manager);
  final Workspace w;
  final String manager;
  @override
  State<_AddBot> createState() => _AddBotState();
}

class _AddBotState extends State<_AddBot> {
  final _name = TextEditingController();
  final _job = TextEditingController();
  late String _ai = _able.any((a) => a.id == widget.manager) || _able.isEmpty ? widget.manager : _able.first.id;
  String _model = '';
  int _count = 1;

  /// What the test of the key found, or null while it runs.
  String? _found;
  Workspace get w => widget.w;
  List<AiInfo> get _able => w.botAis;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _name.dispose();
    _job.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final ai = _ai;
    setState(() => _found = null);
    final found = await w.checkKey(ai);
    if (mounted && ai == _ai) setState(() => _found = found);
  }

  void _add() {
    final name = _name.text.trim();
    for (var i = 1; i <= _count; i++) {
      w.addBot(Bot(name: _count == 1 ? name : '$name $i', job: _job.text.trim(), ai: _ai, model: _model, manager: widget.manager));
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final name = aiById(_ai).name;
    return Gap([
      TextField(key: const Key('botName'), controller: _name, decoration: InputDecoration(labelText: t.botName), onChanged: (_) => setState(() {})),
      TextField(key: const Key('botJob'), controller: _job, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: t.botJob, alignLabelWithHint: true), onChanged: (_) => setState(() {})),
      if (_able.isNotEmpty)
        DropdownButtonFormField<String>(
          key: const Key('botAi'),
          isExpanded: true,
          decoration: InputDecoration(labelText: t.botAi),
          initialValue: _able.any((a) => a.id == _ai) ? _ai : null,
          items: [for (final a in _able) DropdownMenuItem(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            _ai = v!;
            _model = '';
            _check();
          },
        ),
      if ((w.keyModels[_ai] ?? const []).length > 1)
        DropdownButtonFormField<String>(
          key: ValueKey('botModel-$_ai'),
          isExpanded: true,
          decoration: InputDecoration(labelText: t.model),
          initialValue: _model,
          items: [
            DropdownMenuItem(value: '', child: Text(t.lowCost, overflow: TextOverflow.ellipsis)),
            for (final m in w.keyModels[_ai]!) DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => _model = v!,
        ),
      DropdownButtonFormField<int>(
        isExpanded: true,
        decoration: InputDecoration(labelText: t.howMany),
        initialValue: _count,
        items: [for (var i = 1; i <= 20; i++) DropdownMenuItem(value: i, child: Text('$i'))],
        onChanged: (v) => _count = v!,
      ),
      Semantics(
        liveRegion: true,
        child: Note(
          switch (_found) {
            null => t.testing,
            'paid' => t.keyBotsPaid(name),
            'free' => t.keyBotsFree(name),
            'own' => t.keyBotsOwn,
            _ => t.keyBotsNone(name),
          },
          icon: _found == 'none' ? Icons.warning_amber : Icons.key,
          action: _found == 'none' ? TextButton(onPressed: () => showKeys(context, w, only: _ai).then((_) => _check()), child: Text(t.addKey)) : null,
        ),
      ),
      if (_found == 'paid' && keyPages[_ai] != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(onPressed: () => openLink(limitPages[_ai] ?? keyPages[_ai]!), icon: const Icon(Icons.open_in_new, size: 18), label: Text(t.setLimit(keyCompany(aiById(_ai))))),
        ),
      FilledButton(
        key: const Key('saveBot'),
        onPressed: _name.text.trim().isEmpty || _job.text.trim().isEmpty || _found == null || _found == 'none' ? null : _add,
        child: Text(t.addBot),
      ),
    ]);
  }
}

/// Where a user sets a spending limit with the AI company.
const limitPages = {
  'chatgpt': 'https://platform.openai.com/settings/organization/limits',
  'claude': 'https://platform.claude.com/settings/limits',
  'gemini': 'https://aistudio.google.com/spend',
};

// --- The team's job ---

/// The list of jobs. Nothing starts before the user says so, and stopped work can go on from here.
class TeamCard extends StatelessWidget {
  const TeamCard(this.w, this.c, {super.key});
  final Workspace w;
  final Chat c;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final run = c.team!;
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const Key('teamCard'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: colors.outlineVariant)),
      child: Gap(space: 8, [
        heading(context, t.teamJobs),
        if (run.going) ...[
          const LinearProgressIndicator(),
          Text(switch (run.step) { 'planning' => t.teamPlanning, 'report' => t.teamReporting, 'filter' => t.teamFiltering, _ => t.teamWorking }, style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(t.keepTalking, style: soft(context)),
        ],
        for (final j in run.jobs)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(width: 12, height: 12, decoration: BoxDecoration(color: jobWord(t, j).$2, shape: BoxShape.circle, border: Border.all(color: colors.outline))),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${j.name}${j.status == 'planned' ? '' : ' · ${jobWord(t, j).$1}'}', style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(j.task),
                if (j.done.isNotEmpty) Text('${t.doneWhen}: ${j.done}', style: soft(context)),
                Text(j.problem == null ? paidBy(t, w, j.ai) : problemWords(t, j.problem!, aiById(j.ai).name), style: soft(context)),
              ]),
            ),
            if (run.step == 'plan' && run.jobs.length > 1)
              IconButton(
                tooltip: '${t.remove} ${j.name}',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  run.jobs.remove(j);
                  w.changed();
                },
              ),
          ]),
        if (!run.going)
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilledButton(key: const Key('runTeam'), onPressed: () => w.runTeam(c), child: Text(run.step == 'plan' ? t.startTeam : t.carryOn)),
            OutlinedButton(key: const Key('dropTeam'), onPressed: () => w.dropTeam(c), child: Text(t.cancel)),
          ]),
      ]),
    );
  }
}

/// What the dispatcher says in the conversation.
String dispatcherWords(T t, Workspace w, Message m) => switch (m.problem) {
      'create' => t.askCreate,
      'goal' => t.askGoal,
      'plan' => t.teamPlanReady,
      'dropped' => t.teamDropped,
      'stopped' => t.teamStopped,
      'nofilter' => t.noFilter,
      'ready' => t.workReady(w.docs.where((d) => d.id == m.text).firstOrNull?.title ?? t.untitled),
      _ => problemWords(t, m.text, m.name),
    };

/// A person's choice of another AI for one that is at the table.
Future<void> showReplace(BuildContext context, Workspace w, String old) => showPanel(
      context,
      '${T.of(context).replace} · ${aiById(old).name}',
      width: 480,
      (context) {
        final t = T.of(context);
        final c = w.current!;
        bool free(AiInfo a) => !a.own || a.id == 'ollama' || w.isFree(a);
        final ready = [for (final a in allAis.followedBy(w.joined)) if (w.usable(a.id) && !c.seats.any((s) => s.ai == a.id)) a];
        // Free ones come first.
        final here = ready.where((a) => !w.isGone(a.id));
        // One that can't be found any more is not offered instead.
        final others = [...here.where(free), ...here.where((a) => !free(a))];
        return Gap(space: 4, [
          Text(t.replaceNote),
          Text(t.priceCovers, style: soft(context)),
          if (others.isEmpty) Note(t.replaceNone, icon: Icons.key, action: TextButton(onPressed: () => showKeys(context, w), child: Text(t.addKey))),
          for (final a in others)
            ListTile(
              key: Key('replaceWith-${a.id}'),
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(radius: 12, backgroundColor: aiColor(a.id, w.settings.colors)),
              title: Text(a.name),
              subtitle: Text('${a.maker} · ${free(a) ? t.free : t.paidKeys}'),
              trailing: SiteLink(a, key: Key('link-${a.id}')),
              onTap: () async {
                if (!await confirm(context, '${aiById(old).name} → ${a.name}\n\n${t.replaceNote}', t.replace) || !context.mounted) return;
                w.replaceAi(c, old, a.id);
                Navigator.pop(context);
              },
            ),
        ]);
      },
    );
