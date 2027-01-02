import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import 'agreements.dart';
import 'ai.dart';
import 'api.dart';
import 'board.dart' show whenWords;
import 'colors.dart';
import 'device.dart';
import 'export.dart';
import 'languages.dart';
import 'local_tutor_ui.dart';
import 'files.dart';
import 'help.dart' show PassKeysNote;
import 'models.dart';
import 'pay.dart';
import 'project_archive.dart';
import 'project_changes.dart';
import 'safety.dart';
import 'session.dart';
import 'speech.dart';
import 'ui.dart';
import 'voice.dart' show talkTimes;
import 'windows.dart';
import 'vault.dart' show Vault;
import 'workspace.dart';

// --- Choosing AIs ---

/// The link to the company of an AI that sits at the table.
class SiteLink extends StatelessWidget {
  const SiteLink(this.ai, {super.key, this.ink});
  final AiInfo ai;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final page = keyPage(ai);
    if (page == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: ai.id == 'ollama' ? 'ollama.com' : T.of(context).openKeyPage(keyCompany(ai)),
      icon: Icon(Icons.open_in_new, color: ink, size: 20),
      onPressed: () => openLink(page),
    );
  }
}

/// Carl, Jan 1, 2027: one link for each AI, the same one everywhere. With its key the AI goes straight to the table.
/// Without one the link leads to the page about pass keys, at this AI.
Future<void> goToAi(BuildContext context, Workspace w, AiInfo a, {VoidCallback? onTable, String? replace}) async {
  if (!w.usable(a.id)) return showKeys(context, w, only: a.id, replace: replace);
  if (onTable != null) return onTable();
  final t = T.of(context), chat = w.current;
  if (replace != null && (!await _sure(context, replace, a) || !context.mounted || !identical(w.current, chat))) return;
  if (!_sit(w, a.id, replace)) return tell(context, t.tableFull(a.name));
  tell(context, t.atTable(a.name));
  Navigator.of(context).popUntil((r) => r.isFirst);
}

/// Carl, Jan 1, 2027: the app always asks before one AI takes the place of another.
Future<bool> _sure(BuildContext context, String old, AiInfo a) {
  final t = T.of(context);
  return confirm(context, '${aiById(old).name} → ${a.name}\n\n${t.replaceNote}', t.replace);
}

/// Gives an AI a seat: a free one, or the one of the AI that it replaces.
bool _sit(Workspace w, String ai, String? replace) {
  if (replace == null) return w.seat(ai);
  w.replaceAi(w.current!, replace, ai);
  return w.current!.seats.any((s) => s.ai == ai);
}

/// An AI's name as that link.
class AiLink extends StatelessWidget {
  const AiLink(this.w, this.ai, {super.key, this.onTable, this.replace});
  final Workspace w;
  final AiInfo ai;

  /// What to do instead of going to the table, where there is no table yet.
  final VoidCallback? onTable;

  /// The AI at the table whose place this one takes.
  final String? replace;

  @override
  Widget build(BuildContext context) => Semantics(
        link: true,
        // The whole width can be tapped, and not only the letters.
        child: InkWell(
          onTap: () => goToAi(context, w, ai, onTable: onTable, replace: replace),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: Text(
                ai.name,
                style: TextStyle(color: linkBlue(context), fontWeight: FontWeight.bold, decoration: TextDecoration.underline, decorationColor: linkBlue(context)),
              ),
            ),
          ),
        ),
      );
}

class AiPicker extends StatelessWidget {
  const AiPicker(this.w, {super.key, this.showPaid = false, this.field = false});
  final Workspace w;

  /// Shows the field too, with every AI that can still join.
  final bool field;

  /// Opens the list of paid AIs right away.
  final bool showPaid;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          final c = w.current!;
          return Gap([
            if (!field) ...[
              Text(t.aisDiffer, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(t.aisDifferBody),
            ],
            Text(t.aisCare, style: soft(context)),
            Text(t.pickBody),
            if (w.needsKeys) ...[
              LocalTutorTile(w),
              // The AIs that are ready. All others are on the two lists below, so none is there twice.
              for (final a in [...w.freeKey, ...w.ownKey, ...w.joined]) if (w.hasKey(a.id)) _row(context, t, c, a),
            ] else ...[
              for (final a in w.joined) _row(context, t, c, a),
              heading(context, t.freeList),
              Text(t.freeListNote, style: soft(context)),
              if (w.builtIn.any((a) => a.id == 'gemini-flash')) Text(t.geminiNote, style: soft(context)),
              for (final a in w.builtIn) _row(context, t, c, a),
              ExpansionTile(
                key: const PageStorageKey('paidList'),
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                initiallyExpanded: showPaid || c.seats.any((s) => aiById(s.ai).own),
                title: heading(context, t.paidList),
                subtitle: Text(t.paidListNote, style: soft(context)),
                children: [for (final a in w.ownKey) _row(context, t, c, a)],
              ),
            ],
            if (field) _Field(w),
          ]);
        },
      );

  Widget _row(BuildContext context, T t, Chat c, AiInfo a) {
    final chosen = c.seats.any((s) => s.ai == a.id);
    final usable = w.usable(a.id);
    return Semantics(
      container: true,
      child: CheckboxListTile(
        key: Key('ai-${a.id}'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: chosen,
        onChanged: !usable || (!chosen && c.seats.length >= w.seatLimit) ? null : (_) => w.toggleAi(c, a.id),
        title: Row(children: [
          SeatMark(a.name, aiColor(a.id, w.settings.colors), size: 22),
          const SizedBox(width: 8),
          Expanded(child: AiLink(w, a, key: Key('link-${a.id}'))),
        ]),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a.maker),
          Text(strengths(t, a)),
        ]),
        // Narrow enough to leave room for the name on the smallest phone. Long words go on two lines.
        secondary: usable
            ? null
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 112),
                child: TextButton(onPressed: () => showKeys(context, w, only: a.id), child: Text(t.addKey, textAlign: TextAlign.center)),
              ),
      ),
    );
  }
}

/// The field with every AI. It is pulled out from the side, and the table stays in view beside it.
Future<void> showPicker(BuildContext context, Workspace w, {bool showPaid = false}) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: T.of(context).close,
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 220),
      transitionBuilder: (context, move, _, child) => SlideTransition(
        position: Tween(begin: Offset(Directionality.of(context) == TextDirection.rtl ? -1 : 1, 0), end: Offset.zero).animate(CurvedAnimation(parent: move, curve: Curves.easeOut)),
        child: child,
      ),
      pageBuilder: (context, _, __) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Material(
          key: const Key('field'),
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            child: SizedBox(
              width: min(460, MediaQuery.sizeOf(context).width * .94),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 6),
                  child: Row(children: [
                    Expanded(child: heading(context, T.of(context).chooseAis)),
                    IconButton(tooltip: T.of(context).close, icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                  ]),
                ),
                Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), child: AiPicker(w, showPaid: showPaid, field: true))),
              ]),
            ),
          ),
        ),
      ),
    );

String areaWord(T t, AiRegion area) => switch (area) {
      AiRegion.own => t.areaOwn,
      AiRegion.northAmerica => t.areaAmerica,
      AiRegion.southAmerica => t.areaSouthAmerica,
      AiRegion.europe => t.areaEurope,
      AiRegion.middleEast => t.areaMideast,
      AiRegion.africa => t.areaAfrica,
      AiRegion.indiaAndSoutheastAsia => t.areaIndia,
      AiRegion.china => t.areaChina,
      AiRegion.oceania => t.areaOceania,
      AiRegion.japanAndKorea => t.areaJapan,
    };

/// The color block above a region's AIs. The blocks run from yellow to blue.
class AreaBand extends StatelessWidget {
  const AreaBand(this.area, this.count, {super.key});
  final AiRegion area;
  final int count;
  @override
  Widget build(BuildContext context) {
    final fill = Color(palette[area.color]);
    return Semantics(
      header: true,
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(10)),
        child: Text('${areaWord(T.of(context), area)} · $count', style: TextStyle(color: onColor(fill), fontWeight: FontWeight.bold)),
      ),
    );
  }
}

/// The AIs that wait outside the app. Tapping one leads to its key, and with the key it joins the table.
class _Field extends StatefulWidget {
  const _Field(this.w);
  final Workspace w;
  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  /// The region whose list is showing, or nothing for all of them.
  AiRegion? _area;
  Workspace get w => widget.w;

  Future<void> _any() async {
    final t = T.of(context);
    final id = await showPanel<String>(context, t.anyAi, (_) => _AnyAi(w), width: 480);
    if (id != null && mounted) await _join(aiById(id));
  }

  Future<void> _join(AiInfo a) async {
    await showKeys(context, w, only: a.id);
    if (!mounted) return;
    // One without a key goes away again, so the field holds no dead ends.
    if (a.id.startsWith('my-') && !w.hasKey(a.id)) w.forgetOwnAi(a.id);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final all = w.inField;
    // Every AI once, also those that already have a key.
    final list = {for (final free in [true, false]) for (final group in w.byRegion(free: free, all: true).values) for (final a in group) a.id: a}.values;
    final areas = [for (final area in AiRegion.values) if (all.any((a) => areaOf(a) == area)) area];
    return Gap(space: 8, [
      const Divider(height: 24),
      Text(t.fieldCount('${list.length}', '${list.where(w.isFree).length}'), style: const TextStyle(fontWeight: FontWeight.bold)),
      Text(t.fieldNote, style: soft(context)),
      OutlinedButton.icon(key: const Key('anyAi'), onPressed: _any, icon: const Icon(Icons.add), label: Text(t.anyAi, textAlign: TextAlign.center)),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final area in areas)
          ChoiceChip(
            key: Key('area-${area.name}'),
            label: Text('${areaWord(t, area)} · ${all.where((a) => areaOf(a) == area).length}'),
            selected: _area == area,
            onSelected: (on) => setState(() => _area = on ? area : null),
          ),
      ]),
      // Carl, Dec 29, 2026: one free list and one paid list, each by region, and no AI on both.
      for (final free in [true, false]) ...[
        Padding(key: Key(free ? 'freeAis' : 'paidAis'), padding: const EdgeInsets.only(top: 12), child: heading(context, free ? t.freeKeys : t.paidKeys)),
        for (final MapEntry(key: area, value: ais) in w.byRegion(free: free).entries)
          if (_area == null || _area == area) ...[
            AreaBand(area, ais.length),
            for (final a in ais) _tile(t, a),
          ],
      ],
    ]);
  }

  Widget _tile(T t, AiInfo a) {
    final fill = aiColor(a.id, w.settings.colors);
    final ink = onColor(fill);
    return Material(
      color: fill,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('join-${a.id}'),
        onTap: () => _join(a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.name == a.maker ? a.name : '${a.name} · ${a.maker}', style: TextStyle(color: ink, fontWeight: FontWeight.bold, decoration: TextDecoration.underline, decorationColor: ink)),
                Text(t.goodFor(a.good.map((g) => goodWord(t, g)).join(', ')), style: TextStyle(color: ink, fontSize: 13)),
                if (canSearch(a.id) && a.id != 'gemini') Text(t.canSearch, style: TextStyle(color: ink, fontSize: 13)),
              ]),
            ),
            const SizedBox(width: 8),
            if (w.isFree(a)) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Text(t.free, style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 13))),
            Icon(Icons.add_circle_outline, color: ink, semanticLabel: t.getKey),
          ]),
        ),
      ),
    );
  }
}

/// The name and the address of an AI that is not in the field. Its key comes in the next step.
class _AnyAi extends StatefulWidget {
  const _AnyAi(this.w);
  final Workspace w;
  @override
  State<_AnyAi> createState() => _AnyAiState();
}

class _AnyAiState extends State<_AnyAi> {
  final _name = TextEditingController(), _address = TextEditingController();
  String _problem = '';

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  void _next() {
    try {
      Navigator.pop(context, widget.w.ownAi(_name.text, _address.text));
    } on AiProblem catch (e) {
      setState(() => _problem = problemWords(T.of(context), e.name, _name.text));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return Gap([
      Text(t.anyAiBody),
      TextField(key: const Key('anyName'), controller: _name, decoration: InputDecoration(labelText: t.aiName)),
      TextField(key: const Key('anyAddress'), controller: _address, autocorrect: false, keyboardType: TextInputType.url, decoration: InputDecoration(labelText: t.aiAddress), onSubmitted: (_) => _next()),
      if (_problem.isNotEmpty) Semantics(liveRegion: true, child: Text(_problem)),
      FilledButton(key: const Key('anyNext'), onPressed: _next, child: Text(t.next)),
    ]);
  }
}

// --- Keys ---

/// What to know before getting this company's key.
String keyNote(T t, AiInfo a, {required bool free}) => a.id == 'ollama'
    ? t.noteOllama
    : a.from == 'openrouter'
    ? (free ? t.noteOpenRouter : t.notePaid(keyCompany(a)))
    : free && a.from.isNotEmpty
    ? t.noteFreeKey(keyCompany(a))
    : !free
    ? t.notePaid(keyCompany(a))
    : switch (a.id) {
        'gemini' => t.noteGemini,
        'gpt-oss' => t.noteGptOss,
        'mistral-small' => t.noteMistral,
        _ => t.noteSea,
      };

/// The page about pass keys: for one AI, or with a link for every AI. Every Add button leads here.
/// With [replace] the chosen AI takes the place of that one at the table.
/// With [stay] the user comes back to where he was, and not to the table.
Future<void> showKeys(BuildContext context, Workspace w, {String? only, bool stay = false, String? replace}) async {
  final t = T.of(context);
  if (w.keysLocked) {
    final password = await askText(context, t.unlockKeys, secret: true, button: t.unlock);
    if (password == null || !context.mounted) return;
    if (!await w.unlockKeys(password)) {
      if (context.mounted) tell(context, t.wrongPassword);
      return;
    }
    if (!context.mounted) return;
  }
  if (!w.settings.paymentNoticeSeen) {
    if (!await confirm(context, w.needsKeys ? '${t.keyDuty}\n\n${t.keyPayNotice}' : t.keyPayNotice, t.agree)) return;
    w.settings.paymentNoticeSeen = true;
    w.changed();
    if (!context.mounted) return;
  }
  await showPanel(context, replace == null ? t.passKeys : '${t.replace} · ${aiById(replace).name}', (_) => _Keys(w, only: only, stay: stay, replace: replace));
}

class _Keys extends StatefulWidget {
  const _Keys(this.w, {this.only, this.stay = false, this.replace});
  final Workspace w;
  final String? only;
  final bool stay;
  final String? replace;
  @override
  State<_Keys> createState() => _KeysState();
}

class _KeysState extends State<_Keys> {
  late final _all = [...widget.w.freeKey, ...widget.w.ownKey, ...widget.w.joined, if (widget.only case final id? when aiById(id).from.isNotEmpty || id.startsWith('my-')) if (!widget.w.hasKey(id)) aiById(id)];
  late final _fields = {for (final a in _all) a.id: TextEditingController()};
  final _status = <String, String>{};
  String? _testing;
  Workspace get w => widget.w;

  @override
  void initState() {
    super.initState();
    w.gettingKey++;
  }

  @override
  void dispose() {
    w.gettingKey--;
    for (final f in _fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _add(AiInfo a, {String? key}) async {
    final t = T.of(context);
    setState(() => _testing = a.id);
    // The page can be closed and another chat opened while the company answers.
    final chat = w.current, old = widget.replace, mine = w.visit;
    bool here() => mounted && w.visit == mine && !widget.stay && !w.mustSetUp && identical(w.current, chat) && (old == null || (chat?.seats.any((s) => s.ai == old) ?? false));
    String result;
    try {
      await w.addKey(a.id, key ?? _fields[a.id]!.text, trial: true);
      if (mounted) _fields[a.id]!.clear();
      // The key is saved by now. Whether the AI takes the other one's place is still the user's choice.
      // ChatGPT's check, Jan 1, 2027: a key for a bot, or one that came in after the page was closed, changes nothing at the table.
      final yes = here() && (old == null || await _sure(context, old, a)) && here();
      final seated = yes && _sit(w, a.id, old);
      result = '${t.keyWorks} ${!yes ? '' : seated ? t.atTable(a.name) : t.tableFull(a.name)}'.trim();
      // With its key the AI sits at the table, so that is where the user goes.
      if (seated && mounted) {
        tell(context, result);
        Navigator.of(context).popUntil((r) => r.isFirst);
        return;
      }
    } on AiProblem catch (e) {
      result = problemWords(t, e.name, a.name);
    }
    if (mounted) {
      setState(() {
        _testing = null;
        _status[a.id] = result;
      });
    }
  }

  /// One link for every AI: the ones with a key first, then the free ones, then the paid ones.
  List<Widget> _links(T t) {
    Widget row(AiInfo a, {bool has = false}) => Row(key: Key('keyRow-${a.id}'), children: [
          SeatMark(a.name, aiColor(a.id, w.settings.colors), size: 22),
          const SizedBox(width: 10),
          Expanded(child: AiLink(w, a, key: Key('link-${a.id}'), replace: widget.replace)),
          if (has && w.hasKey(a.id)) ...[
            Icon(Icons.check_circle, size: 20, color: Theme.of(context).colorScheme.primary, semanticLabel: t.keyReady),
            // The version, and taking the key away.
            IconButton(key: Key('edit-${a.id}'), tooltip: '${t.edit}: ${a.name}', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => showKeys(context, w, only: a.id)),
          ],
        ]);
    final all = {
      for (final a in [...w.builtIn, ...w.freeKey, ...w.ownKey, ...w.joined, ...w.inField])
        // To replace one, only the AIs that are not at the table yet.
        if (widget.replace == null || !w.current!.seats.any((s) => s.ai == a.id)) a.id: a,
    }.values;
    return [
      for (final a in all) if (w.usable(a.id) && (widget.replace == null || !w.isGone(a.id))) row(a, has: true),
      for (final free in [true, false]) ...[
        heading(context, free ? t.freeKeys : t.paidKeys),
        for (final a in all) if (!w.usable(a.id) && !w.isGone(a.id) && w.isFree(a) == free) row(a),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          return Gap([
            const PassKeysNote(title: false),
            // At the beginning and at the end, so nobody can miss it.
            Text(t.payKeys, style: const TextStyle(fontWeight: FontWeight.bold)),
            if (widget.replace != null) Text(t.replaceNote),
            if (widget.only == null) ..._links(t),
            if (widget.only != null) Text(t.keysBody),
            for (final a in _all)
              if (widget.only == a.id)
                Card.outlined(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Gap([
                      heading(context, a.name),
                      if (w.hasKey(a.id)) ...[
                        Text(t.savedKey(w.keyHint(a.id))),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          decoration: InputDecoration(labelText: t.model),
                          initialValue: (w.keyModels[a.id] ?? []).contains(w.modelOf(a.id)) ? w.modelOf(a.id) : null,
                          items: [
                            for (final m in w.keyModels[a.id] ?? const <String>[])
                              DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (m) {
                            w.settings.models[a.id] = m!;
                            w.changed();
                          },
                        ),
                        OutlinedButton(onPressed: () => w.removeKey(a.id), child: Text(t.removeKey)),
                      ] else ...[
                        if (!a.id.startsWith('my-')) Text(keyNote(t, a, free: w.isFree(a))),
                        if (w.familyKey(a.id) case final mine?) ...[
                          Text(t.haveKey(keyCompany(a))),
                          FilledButton(key: Key('useKey-${a.id}'), onPressed: _testing == null ? () => _add(a, key: mine) : null, child: Text(_testing == a.id ? t.testing : t.useKey)),
                        ],
                        if (!a.id.startsWith('my-')) Text(a.id == 'ollama' ? t.stepsOllama : w.isFree(a) ? t.stepsFree(keyCompany(a)) : t.stepsPaid(keyCompany(a))),
                        if (keyPage(a) case final page?) Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: () => openLink(page),
                            icon: const Icon(Icons.open_in_new, size: 18),
                            label: Text(a.id == 'ollama' ? 'ollama.com' : t.openKeyPage(keyCompany(a))),
                          ),
                        ),
                        if (keyGuide(a, Localizations.localeOf(context).languageCode) case final guide?) Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            key: Key('guide-${a.id}'),
                            onPressed: () => openLink(guide),
                            icon: const Icon(Icons.menu_book_outlined, size: 18),
                            label: Text(t.keyGuide(keyCompany(a))),
                          ),
                        ),
                        // An affiliate link always says so, right beside it.
                        if (affiliates.contains(a.id)) Text(t.earnNote, style: const TextStyle(fontWeight: FontWeight.bold)),
                        TextField(
                          key: Key('key-${a.id}'),
                          controller: _fields[a.id],
                          obscureText: a.id != 'ollama',
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(labelText: a.id == 'ollama' ? t.computerAddress : t.pasteKey),
                          onSubmitted: (_) => _add(a),
                        ),
                        FilledButton(
                          key: Key('test-${a.id}'),
                          onPressed: _testing == null ? () => _add(a) : null,
                          child: Text(_testing == a.id ? t.testing : t.testAndSave),
                        ),
                      ],
                      if (_status[a.id] case final s?) Semantics(liveRegion: true, child: Text(s)),
                    ]),
                  ),
                ),
            if (_all.any((a) => w.hasKey(a.id)))
              OutlinedButton(
                onPressed: () async {
                  if (w.keysHavePassword) {
                    await w.setKeyPassword(null);
                  } else {
                    final p = await askText(context, t.keyPassword, secret: true, note: t.keyPasswordNote);
                    if (p != null && p.isNotEmpty) await w.setKeyPassword(p);
                  }
                },
                child: Text(w.keysHavePassword ? t.removeKeyPassword : t.keyPassword),
              ),
            Text(t.payKeys, style: const TextStyle(fontWeight: FontWeight.bold)),
          ]);
        },
      );
}

// --- Shared plan ---

List<Block> planBlocks(T t, Chat c) => [
      Block([Run(c.title.isEmpty ? t.sharedPlan : c.title)], heading: 1),
      for (final p in c.plan) Block([Run(p)], list: 'ordered'),
    ];

Future<void> showPlan(BuildContext context, Workspace w) => showPanel(
      context,
      T.of(context).sharedPlan,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          final c = w.current!;
          final waiting = [for (final m in c.messages) for (final p in m.proposals) if (p.status == 'pending') p];
          return Gap([
            Text(t.planBody),
            if (c.plan.isEmpty) Note(t.planEmpty),
            for (final (i, item) in c.plan.indexed)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: SelectableText('${i + 1}. $item')),
                IconButton(
                  tooltip: t.edit,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () async {
                    final v = await askText(context, t.edit, start: item);
                    if (v != null && v.trim().isNotEmpty) {
                      c.plan[i] = v.trim();
                      w.changed();
                    }
                  },
                ),
                IconButton(
                  tooltip: t.remove,
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => w.decide(c, Proposal(by: 'user', kind: 'remove', text: '', item: i + 1), approve: true),
                ),
              ]),
            OutlinedButton(
              onPressed: () async {
                final v = await askText(context, t.addToPlan);
                if (v != null && v.trim().isNotEmpty) {
                  c.plan.add(v.trim());
                  w.changed();
                }
              },
              child: Text(t.addToPlan),
            ),
            if (waiting.isNotEmpty) heading(context, t.waitingForYou),
            for (final p in waiting) ProposalCard(w, c, p),
            if (c.plan.isNotEmpty)
              Wrap(spacing: 8, children: [
                CopyButton([for (final (i, p) in c.plan.indexed) '${i + 1}. $p'].join('\n')),
                for (final pdf in const [false, true])
                  TextButton(
                    onPressed: () => exportBlocks(context, c.title, planBlocks(t, c), pdf: pdf),
                    child: Text(pdf ? t.savePdf : t.saveWord),
                  ),
              ]),
          ]);
        },
      ),
    );

class ProposalCard extends StatelessWidget {
  const ProposalCard(this.w, this.chat, this.p, {super.key});
  final Workspace w;
  final Chat chat;
  final Proposal p;
  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final what = switch (p.kind) {
      'change' => t.planChange('${p.item}'),
      'remove' => t.planRemove('${p.item}'),
      _ => t.planAdd,
    };
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Gap(space: 6, [
        Text('$what · ${aiById(p.by).name}', style: soft(context)),
        if (p.text.isNotEmpty) Text(p.text),
        if (p.status == 'pending')
          Wrap(spacing: 8, children: [
            FilledButton(onPressed: () => w.decide(chat, p, approve: true), child: Text(t.approve)),
            OutlinedButton(onPressed: () => w.decide(chat, p, approve: false), child: Text(t.reject)),
          ])
        else
          Text(p.status == 'approved' ? t.approved : t.rejected, style: soft(context)),
      ]),
    );
  }
}

// --- Plans and paying ---

Future<void> showUpgrade(BuildContext context, Workspace w) => showPanel(context, T.of(context).plansTitle, (_) => _Upgrade(w));

/// The stores by the names people know. They are the same in every language.
const storeNames = {'google': 'Google Play', 'apple': 'App Store', 'microsoft': 'Microsoft Store', 'stripe': 'CollabRater'};

/// When the plan renews or ends, a renewal that was not paid, and the one button to cancel or change the card.
class PlanFacts extends StatelessWidget {
  const PlanFacts(this.w, {super.key});
  final Workspace w;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([w, w.pay]),
        builder: (context, _) {
          final t = T.of(context), plan = w.plan, problem = plan?.problem, pay = w.pay;
          final store = problem?.store ?? plan?.store ?? plan?.unresolved;
          if (!w.selling || plan == null || store == null) return const SizedBox.shrink();
          final until = plan.paid ? plan.until : null;
          return Gap([
            if (problem != null) Semantics(liveRegion: true, child: Note(t.payProblem, key: const Key('payProblem'), icon: Icons.credit_card_off_outlined)),
            Text(t.paidWith(storeNames[store] ?? store)),
            if (until != null)
              Text(
                  switch (DateFormat.yMMMMd(dateLanguage(context)).format(until)) {
                    final date => plan.renews && problem == null ? t.renewsOn(date) : t.endsOn(date),
                  },
                  key: const Key('planDate')),
            if (pay != null && pay.canManage(store)) ...[
              OutlinedButton(key: const Key('managePlan'), onPressed: pay.news == PayNews.busy ? null : pay.manage, child: Text(t.managePlan)),
              if (pay.news == PayNews.noPage) Semantics(liveRegion: true, child: Text(t.errOther)),
            ],
          ]);
        },
      );
}

/// Opens what this person has paid. It is there for former members too.
class BillingButton extends StatelessWidget {
  const BillingButton(this.w, {super.key});
  final Workspace w;

  @override
  Widget build(BuildContext context) {
    final t = T.of(context), pay = w.pay;
    if (!w.selling || pay == null || pay.token() == null) return const SizedBox.shrink();
    return OutlinedButton.icon(
      key: const Key('billHistory'),
      onPressed: () => showPanel<void>(context, t.billHistory, (_) => BillingHistory(pay)),
      icon: const Icon(Icons.receipt_long_outlined),
      label: Text(t.billHistory),
    );
  }
}

class BillingHistory extends StatefulWidget {
  const BillingHistory(this.pay, {super.key});
  final Pay pay;
  @override
  State<BillingHistory> createState() => _BillingHistoryState();
}

class _BillingHistoryState extends State<BillingHistory> {
  /// Whose history this is. If somebody else signs in, nothing of it shows any more.
  late final String? _who = widget.pay.token();
  late Future<List<Payment>> _found = _get();

  Future<List<Payment>> _get() async {
    final who = _who;
    return who == null ? const [] : await widget.pay.api.payments(who);
  }

  String? _amount(BuildContext context, Payment p) => p.millis == null || p.currency == null
      ? null
      : NumberFormat.simpleCurrency(locale: dateLanguage(context), name: p.currency).format(p.millis! / 1000);

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return FutureBuilder<List<Payment>>(
      future: _found,
      builder: (context, got) {
        if (got.connectionState != ConnectionState.done) return const LinearProgressIndicator();
        if (got.hasError) {
          return Gap([
            Semantics(liveRegion: true, child: Text(t.errOffline)),
            OutlinedButton(key: const Key('billAgain'), onPressed: () => setState(() { _found = _get(); }), child: Text(t.tryAgain)),
          ]);
        }
        final all = widget.pay.token() == _who ? got.data! : const <Payment>[];
        final day = DateFormat.yMMMMd(dateLanguage(context));
        return Gap([
          if (all.isEmpty) Text(t.billNone),
          for (final p in all)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(p.failed ? Icons.credit_card_off_outlined : Icons.check_circle_outline),
              title: Text(day.format(p.at)),
              subtitle: Text([storeNames[p.store] ?? p.store, if (p.failed) t.billNotPaid].join(' · ')),
              trailing: switch (_amount(context, p)) { final a? => Text(a), _ => null },
            ),
          Text(t.billStore, key: const Key('billStore')),
          Text(t.billNote, style: soft(context)),
        ]);
      },
    );
  }
}

class _Upgrade extends StatefulWidget {
  const _Upgrade(this.w);
  final Workspace w;
  @override
  State<_Upgrade> createState() => _UpgradeState();
}

class _UpgradeState extends State<_Upgrade> {
  bool? _paid; // Nothing is picked in advance.
  Pay? get _pay => widget.w.pay;

  @override
  void initState() {
    super.initState();
    unawaited(_pay?.lookUpPrice());
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    TableRow row(String a, String b, String c, {bool head = false}) => TableRow(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
          children: [
            for (final (i, x) in [a, b, c].indexed)
              Padding(padding: const EdgeInsets.all(8), child: Text(x, style: TextStyle(fontWeight: head || i == 0 ? FontWeight.bold : null))),
          ],
        );
    return ListenableBuilder(
      listenable: Listenable.merge([widget.w, _pay]),
      builder: (context, _) {
        // The store's own price, once it is known.
        final price = _pay?.price ?? priceWords(context, widget.w.cents);
        // Nothing to buy yet.
        if (!widget.w.selling) return Gap([Text(t.payFor), Note(t.freeNow, key: const Key('freeNow'), icon: Icons.favorite_outline), Text(t.providerNotice)]);
        // Whoever pays already has nothing to buy here. Neither has somebody whose plan in any store is unpaid or paused:
        // that store may still charge, so it is settled there first.
        final plan = widget.w.plan;
        final buys = widget.w.practice || !((plan?.paid ?? false) || plan?.problem != null || plan?.unresolved != null);
        return Gap([
        PlanFacts(widget.w),
        BillingButton(widget.w),
        Text(t.payFor),
        Table(columnWidths: const {0: FlexColumnWidth(1.2)}, children: [
          row('', t.free, t.priceMonth(price), head: true),
          // The same on both plans: the device decides, not the money.
          row(t.rowSeats, '${widget.w.seatLimit}', '${widget.w.seatLimit}'),
          row(t.rowKeys, t.yes, t.yes),
          row(t.rowTime, t.freeHours, t.noTimeLimit),
          row(t.rowMessages, t.freeMessages, t.noMessageCap),
        ]),
        Text(t.providerNotice),
        Text(t.priceCovers),
        Text(t.unlimitedNotice),
        if (buys) ...[
        SegmentedButton<bool>(
          emptySelectionAllowed: true,
          segments: [
            ButtonSegment(value: false, label: Text(t.free)),
            ButtonSegment(value: true, label: Text(t.priceMonth(price))),
          ],
          selected: {if (_paid != null) _paid!},
          onSelectionChanged: (s) => setState(() => _paid = s.firstOrNull),
        ),
        Semantics(liveRegion: true, child: Text(_paid == null ? t.pickPlan : _paid! ? t.dueToday(price) : t.dueNothing)),
        FilledButton(
          key: const Key('pay'),
          onPressed: _paid == null || _pay?.news == PayNews.busy
              ? null
              : () {
                  if (!widget.w.practice) {
                    if (!_paid!) return Navigator.pop(context);
                    if (_pay == null) return tell(context, t.storeNotConnected);
                    unawaited(_pay!.buy());
                    return;
                  }
                  widget.w
                    ..paid = _paid!
                    ..changed(now: true);
                  Navigator.pop(context);
                  tell(context, _paid! ? t.practicePaid : t.practiceFree);
                },
          child: Text(t.next),
        ),
        ],
        if (_pay case final pay?) ...[
          if (pay.news == PayNews.busy) const LinearProgressIndicator(),
          if (pay.news == PayNews.alreadyPaid && !widget.w.paid ? (buys ? t.errOther : null) : payWords(t, pay.news) case final words?) Semantics(liveRegion: true, child: Note(words, key: const Key('payNews'), icon: Icons.info_outline)),
          OutlinedButton(key: const Key('restorePlan'), onPressed: pay.news == PayNews.busy ? null : pay.restore, child: Text(t.payRestore)),
        ],
        Text(t.cancelNote, style: soft(context)),
      ]);
      },
    );
  }
}

/// What the user hears about a payment. Null when there is nothing to say.
String? payWords(T t, PayNews news) => switch (news) {
      PayNews.none || PayNews.busy || PayNews.stopped || PayNews.noPage => null,
      PayNews.paid || PayNews.alreadyPaid => t.planPaid,
      PayNews.waiting => t.payWaiting,
      PayNews.failed => t.payFailed,
      PayNews.inUse => t.payInUse,
      PayNews.nothing => t.payNothing,
      PayNews.notOpen => t.storeNotConnected,
      PayNews.open => t.payOpen,
    };

// --- Settings ---

const editorFonts = ['Arial', 'Calibri', 'Georgia', 'Times New Roman', 'Verdana', 'Courier New'];

const answerLanguages = [
  'Български', 'Hrvatski', 'Čeština', 'Dansk', 'Nederlands', 'English', 'Eesti', 'Suomi', 'Français', 'Deutsch', 'Ελληνικά', 'Magyar',
  'Gaeilge', 'Italiano', 'Latviešu', 'Lietuvių', 'Malti', 'Polski', 'Português', 'Română', 'Slovenčina', 'Slovenščina', 'Español', 'Svenska',
  'Русский', 'Українська', 'Türkçe', 'العربية', 'हिन्दी', 'اردو', 'বাংলা', '简体中文', '繁體中文', '日本語', '한국어', 'Tiếng Việt',
  'Bahasa Indonesia', 'فارسی', 'Беларуская',
];

Future<void> showSettings(BuildContext context, Workspace w, Session session, Speech speech, {required VoidCallback onAccount}) =>
    showPanel(context, T.of(context).settings, (_) => ListenableBuilder(
          listenable: Listenable.merge([w, session]),
          builder: (context, _) {
            final t = T.of(context);
            final s = w.settings;
            void set(VoidCallback f) {
              f();
              w.changed();
            }

            Widget toggle(String label, bool value, ValueChanged<bool> on, {String? note}) => SwitchListTile(
                contentPadding: EdgeInsets.zero, title: Text(label), subtitle: note == null ? null : Text(note), value: value, onChanged: (v) => set(() => on(v)));
            Widget pick<V>(String label, V value, Map<V, String> options, ValueChanged<V> on) => DropdownButtonFormField<V>(
                  isExpanded: true,
                  decoration: InputDecoration(labelText: label),
                  initialValue: options.containsKey(value) ? value : options.keys.first,
                  items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => set(() => on(v as V)),
                );
            return Gap([
              Text(t.providerNotice),
              heading(context, t.accountTitle),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: () { Navigator.pop(context); onAccount(); }, child: Text(t.accountTitle)),
                OutlinedButton(onPressed: () => showUpgrade(context, w), child: Text(t.plansTitle)),
              ]),
              const PassKeysNote(),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.icon(key: const Key('addKeys'), onPressed: () => showKeys(context, w), icon: const Icon(Icons.add), label: Text(t.addKey)),
              ),
              heading(context, t.chat),
              pick(t.autoSeatLabel, w.autoSeatCount, {for (var n = 0; n <= w.seatLimit; n++) n: '$n'}, w.setAutoSeats),
              Text(t.autoSeatNote, style: soft(context)),
              pick(t.answerLanguage, s.answerLanguage, {'': t.sameAsWrite, for (final l in answerLanguages) l: l}, (v) => s.answerLanguage = v),
              pick(t.replyLength, s.length, {'short': t.short, 'medium': t.medium, 'long': t.long}, (v) => s.length = v),
              pick(t.rounds, s.rounds, {0: t.rounds0, 1: '1', 2: '2', 3: '3'}, (v) => s.rounds = v),
              pick(t.violence, s.violence, {'mild': t.mild, 'realistic': t.realistic, 'graphic': t.graphic}, (v) => s.violence = v),
              TextFormField(
                initialValue: s.instructions,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: t.instructions),
                onChanged: (v) => set(() => s.instructions = v),
              ),
              toggle(t.watchdog, s.watchdog, (v) => s.watchdog = v, note: t.watchdogNote),
              toggle(t.webDefault, s.web, (v) => s.web = v),
              toggle(t.languageBlock, s.languageBlock, (v) => s.languageBlock = v),
              toggle(t.doneSound, s.doneSound, (v) => s.doneSound = v),
              heading(context, t.voice),
              if (speech.voiceNames.isEmpty) Text(!Platform.isWindows ? t.noVoicesPhone : t.noVoices) else ...[
                if (speech.voiceNames.length < 3) Text(!Platform.isWindows ? t.fewVoicesPhone : t.fewVoices),
                for (final seat in w.current!.seats)
                  pick(aiById(seat.ai).name, s.voices[seat.ai] ?? '', {'': t.automatic, for (final v in speech.voiceNames) v: speech.label(v, t.voice)}, (v) {
                    // Two AIs never share a voice.
                    s.voices.removeWhere((ai, voice) => voice == v && ai != seat.ai);
                    v.isEmpty ? s.voices.remove(seat.ai) : s.voices[seat.ai] = v;
                  }),
                pick(t.speechSpeed, s.speechSpeed, {0.75: t.slow, 1.0: t.normal, 1.3: t.fast}, (v) => s.speechSpeed = v),
                toggle(t.readAloud, s.readAloud, (v) => s.readAloud = v),
              ],
              heading(context, t.editor),
              pick(t.defaultFont, s.editorFont, {'': t.automatic, for (final f in editorFonts) f: f}, (v) => s.editorFont = v),
              toggle(t.machineHints, s.machineHints, (v) => s.machineHints = v),
              if (w.vocabulary.isNotEmpty) ...[
                Text(t.vocabulary),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final v in w.vocabulary) InputChip(label: Text(v), onDeleted: () => set(() => w.vocabulary.remove(v))),
                ]),
              ],
              heading(context, t.windowsTitle),
              pick(t.closeAfter, s.closeAfter, {for (final n in const [10, 30]) n: t.seconds('$n'), for (final n in const [5, 10, 20, 30]) n * 60: t.minutes('$n')}, (v) => s.closeAfter = v),
              Text(t.closeAfterNote, style: soft(context)),
              heading(context, t.look),
              pick(t.language, session.locale == null ? '' : codeOf(session.locale!), {'': t.sameAsDevice, ...appLanguages}, (v) => session.setLanguage(v.isEmpty ? null : v)),
              pick(t.lightDark, session.theme, {ThemeMode.system: t.sameAsDevice, ThemeMode.light: t.light, ThemeMode.dark: t.dark}, session.setTheme),
              pick(t.screenFont, session.font, {'': t.fontClear, 'device': t.sameAsDevice, for (final f in editorFonts) f: f}, session.setFont),
              pick(t.textSize, s.textSize, {1.0: t.normal, 1.2: t.large, 1.45: t.veryLarge}, (v) => s.textSize = v),
              heading(context, t.privacy),
              Text(t.privacyBody),
              const SizedBox(height: 8),
              Text(t.noBackups),
              toggle(t.autoBackup, w.backsUpItself, (v) {
                if (!v) return w.stopBackingUp();
                s.autoBackup = true;
                // It needs a password first, so the user makes the first one.
                unawaited(makeBackup(context, w).then((_) {
                  if (context.mounted) set(() {});
                }));
              }),
              toggle(t.lockBackups, s.lockBackups, w.lockBackups, note: t.backupOpen),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: () => makeBackup(context, w), child: Text(t.backUp)),
                OutlinedButton(key: const Key('cloudBackup'), onPressed: () => makeBackup(context, w, note: '${t.cloudNote}\n\n${t.backupNote}'), child: Text(t.cloudBackup)),
                OutlinedButton(onPressed: () => bringBack(context, w), child: Text(t.restore)),
                OutlinedButton(
                  onPressed: () async {
                    if (await confirm(context, t.deleteChatsQuestion, t.deleteAll)) w.deleteAllChats();
                  },
                  child: Text(t.deleteAll),
                ),
              ]),
              heading(context, t.advanced),
              pick<double?>(t.creativity, s.creativity, {null: t.automatic, 0.2: t.low, 0.7: t.medium, 1.0: t.high}, (v) => s.creativity = v),
              pick(t.maxReply, s.maxTokens, {1000: '1,000', 2000: '2,000', 4000: '4,000', 8000: '8,000'}, (v) => s.maxTokens = v),
              if (!onPhone) Text(t.shortcuts),
              heading(context, t.safety),
              Text(t.safetyNotice),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: () => showTerms(context), child: Text(t.terms)),
                OutlinedButton(onPressed: () => showPrivacy(context), child: Text(t.privacyPolicy)),
                OutlinedButton(onPressed: () => showLegalNotice(context), child: Text(t.legalNotice)),
              ]),
              if (s.agreed.isNotEmpty)
                Text(t.agreedOn(s.agreed, whenWords(context, DateTime.tryParse(s.agreedAt) ?? DateTime(1970))), style: soft(context)),
              OutlinedButton(onPressed: () => showReport(context, session), child: Text(t.reportAccount)),
              TextButton(
                  onPressed: () => showLicensePage(context: context, applicationName: 'CollabRater'),
                  child: Text(MaterialLocalizations.of(context).viewLicensesButtonLabel)),
            ]);
          },
        ));

/// True when there is something [saveWork] can turn into files.
bool hasWork(Workspace w) =>
    w.docs.isNotEmpty || w.projects.any((p) => p.files.isNotEmpty) || w.chats.any((c) => c.messages.isNotEmpty || c.privates.values.any((p) => p.isNotEmpty));

/// Carl, Dec 31, 2026: when a test copy has ended, people can still turn their work into files they can use.
Future<void> saveWork(BuildContext context, Workspace w) async {
  final t = T.of(context), mine = w.visit;
  final cover = legalCover(context);
  var words = t.saveFailed;
  try {
    final chats = <({String title, List<Block> blocks, List<Message> messages, List<Doc> work})>[];
    void add(String title, List<Message> said, List<Doc> work) {
      if (said.isEmpty && work.isEmpty) return;
      chats.add((title: title, blocks: blocksFromMessages(title, said, t.you, (m) => m.name), messages: said, work: work));
    }

    for (final c in w.chats) {
      final title = c.title.isEmpty ? 'CollabRater' : c.title;
      add(title, c.messages, [for (final d in w.docs) if (d.chat == c.id) d]);
      // A private conversation has a folder of its own, with the AI's name.
      for (final p in c.privates.entries) {
        add('$title, ${aiById(p.key).name}', p.value, const []);
      }
    }
    // Their work comes first. What can't be read is named afterwards.
    final files = w.allFiles;
    final bytes = await Attachment.open(
        files, without: true, () async => zipWork(chats, [for (final d in w.docs) if (!w.chats.any((c) => c.id == d.chat)) d], w.projects, untitled: t.untitled, cover: cover));
    if (w.visit != mine) throw const AccountChanged();
    if (!await saveFile('CollabRater.zip', bytes)) return;
    words = '${savedWords(t)} ${lostWords(t, files)}'.trim();
  } catch (_) {
    // The words above say that nothing was saved.
  }
  if (context.mounted) tell(context, words);
}

Future<void> makeBackup(BuildContext context, Workspace w, {String? note}) async {
  // All of it is for the person who is here now. When somebody else signs in, it ends.
  final t = T.of(context), mine = w.visit;
  String? password;
  // A backup that goes to a cloud always has a password. On the device the user decides.
  if (w.settings.lockBackups || note != null) {
    password = await askText(context, t.backUp, secret: true, note: [t.noBackups, note ?? t.backupNote, if (w.settings.autoBackup && w.settings.lockBackups) t.autoNote].join('\n\n'));
    if (password == null || password.length < 8) {
      if (password != null && context.mounted) tell(context, t.passwordShort);
      return;
    }
  } else if (!await confirm(context, '${t.noBackups}\n\n${t.backupOpen}', t.backUp)) {
    return;
  }
  if (w.visit != mine) return;
  var lost = const <String>[];
  Backup made;
  try {
    try {
      made = await w.makeOne(password);
    } on FilesLost catch (e) {
      lost = e.names;
      if (w.visit != mine || !context.mounted || !await confirm(context, '${t.filesLost(lost.join(', '))}\n\n${t.partBackup}', t.saveWithout) || w.visit != mine) return;
      made = await w.makeOne(password, without: true);
    }
  } on AccountChanged {
    return;
  }
  final done = await saveFile('CollabRater backup.collabrater', utf8.encode(made.text), ask: note != null);
  // One that is not complete does not count as the backup, so the app goes on asking for it.
  if (done && lost.isEmpty && w.visit == mine) {
    w.backedUp(password, of: made);
    unawaited(w.backUpItself(replaceBackup));
  }
  if (done && context.mounted) tell(context, lost.isEmpty ? savedWords(t) : '${savedWords(t)} ${t.filesLost(lost.join(', '))}');
}

/// Once a day: asks the user to make a backup, because nobody else has one.
Future<void> askForBackup(BuildContext context, Workspace w) async {
  final t = T.of(context);
  // When the app already keeps one on this device, what is missing is a copy somewhere else.
  final itself = w.backsUpItself;
  final pick = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('backupToday'),
      scrollable: true,
      title: Text(itself ? t.cloudBackup : t.backUp),
      content: Text('${t.noBackups}\n\n${itself ? t.cloudNote : t.backupToday}'),
      actions: [
        TextButton(key: const Key('backupLater'), onPressed: () => Navigator.pop(context), child: Text(t.close)),
        TextButton(onPressed: () => Navigator.pop(context, 'cloud'), child: Text(t.cloudBackup)),
        if (!itself) FilledButton(onPressed: () => Navigator.pop(context, 'device'), child: Text(t.backUp)),
      ],
    ),
  );
  if (pick == null || !context.mounted) return;
  await makeBackup(context, w, note: pick == 'cloud' ? '${t.cloudNote}\n\n${t.backupNote}' : null);
}

Future<void> bringBack(BuildContext context, Workspace w) async {
  final t = T.of(context), mine = w.visit;
  final file = await openFile(
      // Android does not know this kind of file, so there every file can be picked.
      acceptedTypeGroups: onPhone ? const [] : const [XTypeGroup(label: 'CollabRater', extensions: ['collabrater'])]);
  if (file == null || !context.mounted) return;
  try {
    final text = await file.readAsString();
    if (!context.mounted) return;
    final password = Vault.hasLock(text) ? await askText(context, t.restore, secret: true, note: t.restoreNote, button: t.restore) : '';
    if (password == null || w.visit != mine) return;
    final n = await w.restoreBackup(text, password);
    if (context.mounted) tell(context, t.restored('$n'));
  } on NotSaved {
    if (context.mounted) tell(context, t.restoreNotSaved);
  } catch (_) {
    if (context.mounted) tell(context, t.restoreFailed);
  }
}

// --- Reporting an account ---

Future<void> showReport(BuildContext context, Session session) async {
  final t = T.of(context);
  final who = await askText(context, t.reportAccount, note: t.reportBody, button: t.send);
  if (who == null || who.trim().isEmpty || !context.mounted) return;
  try {
    await session.report(who.trim());
    if (context.mounted) tell(context, session.practice ? t.reportPractice : t.reportThanks);
  } on ApiError {
    if (context.mounted) tell(context, t.errOther);
  }
}

// --- Projects ---

(Attachment, int, int, int) _importZip((String, Uint8List) incoming) {
  final all = readProjectZip(incoming.$1, incoming.$2);
  return (packProject(all), all.files.length, all.skipped, all.bytes);
}

List<ProjectPick> _indexVersion((String, Uint8List, int) kept) => indexProject(kept.$1, kept.$2, kept.$3);

Future<void> importProjectZip(BuildContext context, Workspace w, Project project) async {
  final visit = w.visit, t = T.of(context);
  bool current() => context.mounted && w.ready && !w.busy && w.visit == visit && w.projects.contains(project);
  if (!current()) return;
  // A phone is asked for any file, as everywhere else in the app: an iPhone refuses a list of endings.
  final picked = await openFile(acceptedTypeGroups: onPhone ? const [] : const [XTypeGroup(label: 'ZIP', extensions: ['zip'])]);
  if (picked == null || !current()) return;
  String tooBig() => t.projectTooBig(sizeWords(projectZipLimit), sizeWords(projectTextLimit));
  try {
    if (await picked.length() > projectZipLimit) throw const ProjectZipError('size');
    final bytes = await picked.readAsBytes();
    if (bytes.length > projectZipLimit) throw const ProjectZipError('size');
    final (version, files, skipped, size) = await compute(_importZip, (picked.name.replaceAll(RegExp(r'[\\/:\x00-\x1f\x7f]'), '_'), bytes));
    if (!current()) return;
    final found = t.projectFound('$files', sizeWords(size), '$skipped');
    if (!await confirm(context, '${picked.name}\n\n$found', t.save) || !current()) return;
    final saved = await w.addProjectVersion(project, version, visit);
    if (current()) tell(context, saved ? t.saved : t.saveFailed);
  } on ProjectZipError catch (e) {
    if (current()) tell(context, switch (e.reason) { 'size' => tooBig(), 'empty' => t.projectNothing, _ => t.projectBroken });
  } catch (_) {
    if (current()) tell(context, t.projectBroken);
  }
}

/// The user ticks files from any version in the project. Nothing else goes to an AI. [used] is what the message holds already.
Future<List<ProjectPick>?> chooseProjectSources(BuildContext context, Project project, int used, int room) =>
    showDialog<List<ProjectPick>>(context: context, builder: (context) => ProjectPicker(project, used, room));

class ProjectPicker extends StatefulWidget {
  const ProjectPicker(this.project, this.used, this.room, {super.key});
  final Project project;
  final int used, room;
  @override
  State<ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends State<ProjectPicker> {
  late final List<Attachment> _versions = [...widget.project.files.where((f) => f.projectSource)];
  late Attachment _at = _versions.last;

  /// The list of the version on the screen: names and sizes, and none of the words in the files. Another version takes its place.
  late Future<List<ProjectPick>> _rows = _read(_at);
  final _picked = <String, ProjectPick>{};
  String _query = '';

  Future<List<ProjectPick>> _read(Attachment version) =>
      Attachment.open([version], () => compute(_indexVersion, (version.name, version.bytes, widget.room)));

  @override
  Widget build(BuildContext context) {
    final t = T.of(context), chosen = _picked.values.fold<int>(0, (sum, p) => sum + p.cost), used = widget.used + chosen;
    return AlertDialog(
      key: const Key('projectPicker'),
      title: Text(t.projectPick),
      content: SizedBox(
        width: 560,
        height: 480,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            liveRegion: true,
            child: Text(
              used <= widget.room
                  ? '${t.projectRoom('$used', '${widget.room}')}\n${t.projectCost}'
                  : t.projectMany('$chosen', '${batchesOf(_picked.values, widget.room).length + 1}'),
              key: const Key('projectRoom'),
              style: soft(context),
            ),
          ),
          if (_versions.length > 1)
            DropdownButton<Attachment>(
              key: const Key('projectVersion'),
              isExpanded: true,
              value: _at,
              items: [for (final v in _versions) DropdownMenuItem(value: v, child: Text(v.name, overflow: TextOverflow.ellipsis))],
              onChanged: (v) {
                if (v == null || identical(v, _at)) return;
                setState(() {
                  _at = v;
                  _rows = _read(v);
                });
              },
            ),
          TextField(
            key: const Key('projectSearch'),
            onChanged: (v) => setState(() {
              _query = v.toLowerCase();
            }),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.files),
          ),
          Expanded(
            child: FutureBuilder<List<ProjectPick>>(
              future: _rows,
              builder: (context, got) {
                if (got.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                if (got.hasError) return Center(child: Text(t.projectBroken));
                final shown = [for (final p in got.data!) if (p.path.toLowerCase().contains(_query)) p];
                return ListView.builder(
                  itemCount: shown.length + 1,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return CheckboxListTile(
                        key: const Key('projectAll'),
                        dense: true,
                        value: shown.isNotEmpty && shown.every((p) => _picked.containsKey(p.name)),
                        title: Text(t.projectAll),
                        onChanged: shown.isEmpty
                            ? null
                            : (v) => setState(() {
                                  for (final p in shown) {
                                    if (v == true) {
                                      _picked[p.name] = p;
                                    } else {
                                      _picked.remove(p.name);
                                    }
                                  }
                                }),
                      );
                    }
                    final p = shown[i - 1];
                    return CheckboxListTile(
                      dense: true,
                      value: _picked.containsKey(p.name),
                      title: Text(p.label),
                      // The same fingerprint in two versions means that the file was not changed.
                      subtitle: Text('${sizeWords(p.size)} · SHA-256 ${p.hash.substring(0, 8)}'),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _picked[p.name] = p;
                        } else {
                          _picked.remove(p.name);
                        }
                      }),
                    );
                  },
                );
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
        FilledButton(key: const Key('projectUse'), onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, [..._picked.values]), child: Text(t.useFile)),
      ],
    );
  }
}

/// All projects, or only the one the user tapped in the menu.
Future<void> showProjects(BuildContext context, Workspace w, {required void Function(Doc) openDoc, String? only}) => showPanel(
      context,
      T.of(context).projects,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          return Gap([
            Text(t.projectsBody),
            if (only == null) FilledButton(
              onPressed: () async {
                final name = await askText(context, t.newProject);
                if (name != null && name.trim().isNotEmpty) {
                  w.projects.insert(0, Project(name: name.trim()));
                  w.changed();
                }
              },
              child: Text(t.newProject),
            ),
            for (final p in w.projects)
              if (only == null || p.id == only) Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Gap(space: 6, [
                    heading(context, p.name),
                    for (final c in w.chats.where((c) => c.project == p.id))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.chat_bubble_outline),
                        title: Text(c.title.isEmpty ? t.newChat : c.title),
                        onTap: () {
                          w.select(c);
                          Navigator.pop(context);
                        },
                      ),
                    for (final d in w.docs.where((d) => d.project == p.id))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.description_outlined),
                        title: Text(d.title),
                        onTap: () {
                          Navigator.pop(context);
                          openDoc(d);
                        },
                      ),
                    for (final f in p.files.where((f) => f.projectSource))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.folder_zip_outlined),
                        title: Text(f.name),
                        subtitle: Text(sizeWords(f.size)),
                        trailing: IconButton(
                          key: Key('project-remove-${f.id}'),
                          tooltip: t.remove,
                          icon: const Icon(Icons.close),
                          onPressed: w.busy
                              ? null
                              : () async {
                                  final visit = w.visit;
                                  if (!await confirm(context, '${t.projectRemove}\n${f.name}', t.remove) || !context.mounted || w.visit != visit) return;
                                  final saved = await w.removeProjectVersion(p, f, visit);
                                  if (context.mounted && w.visit == visit) tell(context, saved ? t.saved : t.saveFailed);
                                },
                        ),
                      ),
                    for (final f in p.files.where((f) => !f.projectSource))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.attach_file),
                        title: Text(f.name),
                        trailing: IconButton(
                          tooltip: t.remove,
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            p.files.remove(f);
                            w.changed();
                          },
                        ),
                      ),
                    Wrap(spacing: 8, children: [
                      TextButton(
                        onPressed: () {
                          w.newChat(project: p.id);
                          Navigator.pop(context);
                        },
                        child: Text(t.newChat),
                      ),
                      TextButton(
                        key: Key('project-zip-${p.id}'),
                        onPressed: w.busy ? null : () => importProjectZip(context, w, p),
                        child: Text(t.projectZip),
                      ),
                      if (p.files.where((f) => f.projectSource).length > 1)
                        TextButton(
                          key: Key('project-changes-${p.id}'),
                          onPressed: () => showProjectChanges(context, p),
                          child: Text(t.projectChanges),
                        ),
                      TextButton(
                        onPressed: () async {
                          final f = await chooseFile(context);
                          if (f != null) {
                            p.files.add(f);
                            w.changed(now: true);
                          }
                        },
                        child: Text(t.addFile),
                      ),
                      TextButton(
                        onPressed: () async {
                          if (!await confirm(context, t.deleteProjectQuestion, t.delete)) return;
                          for (final c in w.chats.where((c) => c.project == p.id)) {
                            c.project = null;
                          }
                          for (final d in w.docs.where((d) => d.project == p.id)) {
                            d.project = null;
                          }
                          w.projects.remove(p);
                          w.changed();
                        },
                        child: Text(t.delete),
                      ),
                    ]),
                  ]),
                ),
              ),
          ]);
        },
      ),
    );

Future<Attachment?> chooseFile(BuildContext context) async {
  final t = T.of(context);
  final file = await openFile(acceptedTypeGroups: onPhone ? const [] : [XTypeGroup(label: t.files, extensions: fileTypes)]);
  if (file == null) return null;
  try {
    if (await file.length() > (isVideo(file.name) ? videoLimit : fileLimit)) throw FileProblem(isVideo(file.name) ? 'video_too_big' : 'too_big');
    return readFile(file.name, await file.readAsBytes());
  } on FileProblem catch (e) {
    if (context.mounted) {
      tell(context, switch (e.name) { 'too_big' => t.fileTooBig, 'video_too_big' => t.videoTooBig, 'unknown_type' => t.fileUnknown, _ => t.fileDamaged });
    }
    return null;
  }
}

// --- Help in a crisis ---

class CrisisCard extends StatelessWidget {
  const CrisisCard(this.country, {super.key});
  final String country;
  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final line = crisisFor(country);
    return Semantics(
      liveRegion: true,
      child: Note(
        line == null ? t.crisisOther : t.crisisBody(line.name, line.number, line.emergency),
        icon: Icons.favorite_outline,
        color: warmColor(context),
        action: line == null
            ? TextButton(onPressed: () => openLink('https://findahelpline.com'), child: const Text('findahelpline.com'))
            : null,
      ),
    );
  }
}

// --- Test tools, in test copies only ---

String _seconds(Duration? d) => d == null ? '–' : (d.inMilliseconds / 1000).toStringAsFixed(1);

Future<void> showTestTools(BuildContext context, Workspace w) => showPanel(
      context,
      T.of(context).testTools,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          final first = w.current!.seats.firstOrNull?.ai;
          return Gap([
            Text(t.testToolsBody),
            if (talkTimes.words != null) Text(t.talkTimes(_seconds(talkTimes.words), _seconds(talkTimes.answer), _seconds(talkTimes.sound)), key: const Key('talkTimes')),
            OutlinedButton(
                onPressed: () {
                  w.usage.messages = Usage.messagesPerDay;
                  w.changed();
                },
                child: Text(t.testMessages)),
            OutlinedButton(
                onPressed: () {
                  w.usage.seconds = Usage.secondsPerWeek;
                  w.changed();
                },
                child: Text(t.testHours)),
            OutlinedButton(
                onPressed: () {
                  w.usage
                    ..messages = 0
                    ..own = 0
                    ..seconds = 0;
                  PracticeAi.usedUp.clear();
                  w
                    ..blockedBy = null
                    ..changed();
                },
                child: Text(t.testReset)),
            OutlinedButton(
                onPressed: first == null ? null : () {
                  PracticeAi.usedUp.add(first);
                  tell(context, t.testRanOut(aiById(first).name));
                },
                child: Text(t.testAiLimit)),
            if (!w.selling)
              OutlinedButton(
                  key: const Key('testSell'),
                  onPressed: () {
                    Navigator.pop(context);
                    w.startSelling();
                  },
                  child: Text(t.testSell)),
            DropdownButtonFormField<String>(
              decoration: InputDecoration(labelText: t.testRegion),
              initialValue: w.region,
              items: const [
                DropdownMenuItem(value: 'us', child: Text('United States')),
                DropdownMenuItem(value: 'eu', child: Text('Germany')),
                DropdownMenuItem(value: 'sea', child: Text('Singapore')),
              ],
              onChanged: (r) {
                w
                  ..region = r!
                  ..country = const {'us': 'US', 'eu': 'DE', 'sea': 'SG'}[r]!
                  ..changed();
              },
            ),
            Text(t.testWords),
          ]);
        },
      ),
    );
