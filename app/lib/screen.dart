import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ai.dart';
import 'color_page.dart';
import 'colors.dart';
import 'device.dart';
import 'editor.dart';
import 'export.dart';
import 'help.dart';
import 'languages.dart';
import 'models.dart';
import 'panels.dart';
import 'safety.dart';
import 'session.dart';
import 'speech.dart';
import 'ui.dart';
import 'windows.dart';
import 'workspace.dart';

/// The main screen: chats on the left, the conversation in the middle, the AI team on the right.
/// On a narrow screen the side panels slide in, and flags and limits slide down from the top.
class MainScreen extends StatefulWidget {
  const MainScreen({super.key, required this.session, required this.workspace, required this.speech, required this.onAccount, required this.logo});
  final Session session;
  final Workspace workspace;
  final Speech speech;
  final VoidCallback onAccount;
  final Widget logo;
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final _frame = GlobalKey<ScaffoldState>();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _message = TextEditingController();
  final _messageFocus = FocusNode();
  final _scroll = ScrollController();

  /// Stay at the newest message: after sending or opening a chat, until the user scrolls up.
  bool _stick = true;
  Chat? _open;
  final _files = <Attachment>[];
  String? _to;

  /// The AI whose own conversation is open. Null shows the whole group.
  String? _window;

  /// On a small screen, the AI windows have a screen of their own. True while it is the one showing.
  bool _tableOpen = false;

  /// One screen opens and the one before it closes. Work goes on, and what was typed is kept.
  void _showTable(bool open) {
    setState(() => _tableOpen = open);
    if (!open) _follow();
  }

  void _tapWindow(String ai) {
    setState(() {
      _tableOpen = false;
      _window = _window == ai ? null : ai;
      // Inside an AI's window, what is written goes to that AI.
      _to = _window;
    });
    _stick = true;
    _follow();
  }

  Workspace get w => widget.workspace;
  Speech get speech => widget.speech;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: () {
      if (w.ready) unawaited(w.save());
    });
    w.addListener(_follow);
    _follow();
    w.onFinished = (m) {
      if (w.settings.doneSound) unawaited(finishedSound());
      if (w.settings.readAloud) _read([m]);
    };
  }

  /// Phones may close an app in the background at any moment, so save as soon as it leaves the screen.
  late final AppLifecycleListener _life;

  @override
  void dispose() {
    _life.dispose();
    w.removeListener(_follow);
    w.onFinished = null;
    for (final c in [_search, _message]) {
      c.dispose();
    }
    _searchFocus.dispose();
    _messageFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Keeps up with new words, unless the user has scrolled up to read.
  void _follow() {
    if (w.spendingAlert case final amount?) {
      w.spendingAlert = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) tell(context, T.of(context).spendingAlert('\$$amount'));
      });
    }
    if (_open != w.current) {
      _open = w.current;
      _window = null;
      _tableOpen = false;
      _to = null;
      _stick = true;
    }
    if (w.current?.messages.isEmpty ?? true) return;
    if (_scroll.hasClients && !_stick && _scroll.position.maxScrollExtent - _scroll.offset > 160) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  String _shown(String text) => w.settings.languageBlock ? hideSwearing(text) : text;

  Future<void> _read(List<Message> messages) => speech.read(
        [for (final m in messages) if (m.isAi && m.text.isNotEmpty) (ai: m.who, text: _shown(m.text))],
        team: [for (final s in w.current!.seats) s.ai],
        chosen: w.settings.voices,
        speed: w.settings.speechSpeed,
      );

  Future<void> _send() async {
    final words = _message.text;
    final files = [..._files];
    if (words.trim().isEmpty && files.isEmpty) return;
    final chat = w.current!;
    final to = chat.seats.any((s) => s.ai == _to) ? _to : null;
    _stick = true;
    final sending = w.send(words, to: to, files: files);
    if (!w.busy) return; // A limit stopped it, so keep what was written.
    _message.clear();
    // The keyboard covers half a phone, so it gets out of the way of the answers.
    if (onPhone) FocusManager.instance.primaryFocus?.unfocus();
    setState(_files.clear);
    final sent = await sending;
    if (!mounted || sent) return;
    // Nothing was sent, so give the words back.
    if (_message.text.isEmpty && !chat.messages.any((m) => m.who == 'user' && m.text == words.trim())) {
      _message.text = words;
      setState(() => _files.addAll(files));
    }
  }

  Future<void> _mic() async {
    final t = T.of(context);
    if (!w.settings.voiceNoticeSeen) {
      if (!await confirm(context, Platform.isWindows ? t.voiceNotice : t.voiceNoticePhone, t.next)) return;
      w.settings.voiceNoticeSeen = true;
      w.changed();
    }
    if (Platform.isAndroid) {
      if (!mounted) return;
      final language = Localizations.localeOf(context).toLanguageTag();
      try {
        final words = await listenOnAndroid(language);
        if (words == null || words.isEmpty) return;
        final gap = _message.text.isEmpty || _message.text.endsWith(' ') ? '' : ' ';
        _message.text = '${_message.text}$gap$words';
        _message.selection = TextSelection.collapsed(offset: _message.text.length);
        return;
      } on PlatformException {
        // This device has no voice window. The keyboard may have its own microphone.
      }
    }
    _messageFocus.requestFocus();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!openVoiceTyping() && mounted) tell(context, t.useKeyboardMic);
  }

  Future<void> _attach() async {
    final t = T.of(context);
    final project = w.projects.where((p) => p.id == w.current!.project).firstOrNull;
    Attachment? file;
    if (project != null && project.files.isNotEmpty) {
      file = await showDialog<Attachment>(
        context: context,
        builder: (context) => SimpleDialog(title: Text(t.addFile), children: [
          for (final f in project.files) SimpleDialogOption(onPressed: () => Navigator.pop(context, f), child: Text(f.name)),
          SimpleDialogOption(
            onPressed: () async {
              final f = await chooseFile(context);
              if (context.mounted) Navigator.pop(context, f);
            },
            child: Text(onPhone ? t.fromPhone : t.fromComputer),
          ),
        ]),
      );
    } else {
      file = await chooseFile(context);
    }
    if (file != null && mounted) {
      setState(() => _files.add(file!));
      if (file.bytes.length > 1024 * 1024 && w.current!.seats.any((s) => aiById(s.ai).own)) tell(context, t.bigFile);
    }
  }

  void _openEditor([Doc? doc, String? insert]) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => EditorScreen(w, doc: doc, insert: insert, toChat: (text) {
          _message.text = '${_message.text}${_message.text.isEmpty ? '' : '\n'}$text';
          _messageFocus.requestFocus();
        }),
      ));

  void _toEditor(String text) => _openEditor(null, text);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          if (!w.ready) return Scaffold(body: Center(child: Text(t.loading)));
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(1) * w.settings.textSize),
            ),
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= 1080;
              // With the keyboard open on a phone, what is left goes to the chat.
              final left = box.maxHeight - MediaQuery.viewInsetsOf(context).bottom;
              final tight = left < 420;
              // Too small to show everything, so one screen shows at a time.
              final one = !wide && (box.maxHeight < 700 || box.maxWidth < 380);
              final table = one && _tableOpen;
              return PopScope(
                // The phone's own Back button closes the open screen before it leaves the app.
                canPop: !(one && (_tableOpen || _window != null)),
                onPopInvokedWithResult: (left, _) {
                  if (left) return;
                  if (_tableOpen) {
                    _showTable(false);
                  } else if (_window case final ai?) {
                    _tapWindow(ai);
                  }
                },
                child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => w.busy ? null : w.newChat(),
                  const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
                    if (!wide) _frame.currentState?.openDrawer();
                    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
                  },
                  const SingleActivator(LogicalKeyboardKey.escape): () => w.busy ? w.stop() : speech.stop(),
                },
                child: Scaffold(
                  key: _frame,
                  appBar: wide || left < 260 ? null : _bar(t, one, tight && box.maxWidth >= 560),
                  drawer: wide ? null : Drawer(child: SafeArea(child: _left(context, t, drawer: true))),
                  body: SafeArea(top: wide || left < 260, bottom: false, child: Column(children: [
                    if (w.practice && !tight)
                      Material(
                        color: const Color(0xFFFFF4D9),
                        child: InkWell(
                          onTap: () => showTestTools(context, w),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: SizedBox(
                              width: double.infinity,
                              child: Text('${w.needsKeys ? t.testCopyKeys : t.testCopy} ${t.openTestTools}', textAlign: TextAlign.center,
                                  // A small phone keeps its room for the chat.
                                  maxLines: left < 600 ? 1 : null, overflow: left < 600 ? TextOverflow.ellipsis : null, style: const TextStyle(color: Color(0xFF3B3018), fontSize: 13)),
                            ),
                          ),
                        ),
                      ),
                    if (w.damaged) Padding(padding: const EdgeInsets.all(8), child: Note(t.damaged, icon: Icons.warning_amber)),
                    Expanded(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (wide) ...[
                          SizedBox(width: 280, child: Material(color: Theme.of(context).colorScheme.surface, child: _left(context, t))),
                          const VerticalDivider(width: 1),
                        ],
                        Expanded(child: table ? _tableScreen(context, t, box.biggest) : _middle(context, t, wide, left, one)),
                      ]),
                    ),
                  ])),
                ),
              ));
            }),
          );
        },
      );

  Widget get _name => Row(mainAxisSize: MainAxisSize.min, children: [
        widget.logo,
        const SizedBox(width: 10),
        const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('CollabRater', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)))),
      ]);

  /// Only on small screens. Everything is in the menu on the left.
  PreferredSizeWidget _bar(T t, bool one, bool sideways) => AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        leading: IconButton(tooltip: t.yourChats, icon: const Icon(Icons.menu), onPressed: () => _frame.currentState?.openDrawer()),
        titleSpacing: 0,
        title: _name,
        actions: [
          // Sideways there is no room for the line under this bar, so its buttons move up here.
          if (one && sideways) ...[
            IconButton(tooltip: t.discussion, icon: const Icon(Icons.tune), onPressed: _options),
            IconButton(tooltip: t.sharedPlan, icon: const Icon(Icons.checklist), onPressed: () => showPlan(context, w)),
          ],
          if (one)
            IconButton(
              key: const Key('openTable'),
              tooltip: t.roundTable,
              isSelected: _tableOpen,
              icon: const Icon(Icons.groups_outlined),
              selectedIcon: const Icon(Icons.groups),
              onPressed: () => _showTable(!_tableOpen),
            ),
          _faces(),
          const SizedBox(width: 8),
        ],
      );

  /// A small face for each AI at the table, on its own color. Tapping one opens that AI's conversation.
  Widget _faces() => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final seat in w.current!.seats)
          Tooltip(
            message: aiById(seat.ai).name,
            child: Semantics(
              button: true,
              label: aiById(seat.ai).name,
              child: InkWell(
                key: Key('face-${seat.ai}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => _tapWindow(seat.ai),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7), child: AiFace(seat.ai, aiColor(seat.ai, w.settings.colors))),
              ),
            ),
          ),
      ]);

  /// The Round Table on a screen of its own, for small screens.
  Widget _tableScreen(BuildContext context, T t, Size room) => ListView(
        key: const Key('tableScreen'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          Row(children: [
            Expanded(child: heading(context, t.roundTable)),
            IconButton(key: const Key('closeTable'), tooltip: t.close, icon: const Icon(Icons.close), onPressed: () => _showTable(false)),
          ]),
          if (w.current!.crisis) Padding(padding: const EdgeInsets.only(bottom: 10), child: CrisisCard(w.country)),
          if (onPhone && room.width > room.height) Padding(padding: const EdgeInsets.only(bottom: 10), child: Note(t.holdUpright, icon: Icons.stay_current_portrait)),
          AiWindows(w,
              open: null,
              room: room.height,
              shown: _shown,
              left: _left24(t),
              onTap: _tapWindow,
              onYou: () {
                _showTable(false);
                WidgetsBinding.instance.addPostFrameCallback((_) => _messageFocus.requestFocus());
              },
              seating: Seating.screen),
        ],
      );

  // --- Left: the menu, the Round Table and the chats ---

  bool _more = false;
  bool _table = true;

  Widget _left(BuildContext context, T t, {bool drawer = false}) {
    final c = w.current!;
    final dark = Theme.of(context).brightness == Brightness.dark;
    void leave() {
      if (drawer) _frame.currentState?.closeDrawer();
    }

    // Windows open over the main screen, because the sliding menu is gone by then.
    Widget item(IconData icon, String words, VoidCallback? go, {String? key, double indent = 0}) => ListTile(
          key: key == null ? null : Key(key),
          dense: true,
          contentPadding: EdgeInsetsDirectional.only(start: 14 + indent, end: 14),
          horizontalTitleGap: 12,
          leading: Icon(icon, size: 22),
          title: Text(words, style: const TextStyle(fontSize: 15)),
          enabled: go != null,
          onTap: go == null
              ? null
              : () {
                  leave();
                  go();
                },
        );
    Widget fold(String key, IconData icon, Widget title, bool open, VoidCallback flip) => ListTile(
          key: Key(key),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          horizontalTitleGap: 12,
          leading: Icon(icon, size: 22),
          title: title,
          trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
          onTap: () => setState(flip),
        );
    final home = this.context;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!drawer) Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 6), child: Align(alignment: AlignmentDirectional.centerStart, child: _name)),
            item(Icons.add, t.newChat, w.busy ? null : w.newChat, key: 'newChat'),
            item(Icons.visibility_off_outlined, t.temporaryChat, w.busy ? null : () => w.newChat(temporary: true)),
            item(Icons.folder_outlined, t.projects, () => showProjects(home, w, openDoc: _openEditor)),
            item(Icons.edit_outlined, t.writingEditor, _openEditor),
            fold('more', Icons.more_horiz, Text(t.more, style: const TextStyle(fontSize: 15)), _more, () => _more = !_more),
            if (_more) ...[
              item(Icons.smart_toy_outlined, t.ais, () => showPicker(home, w, showPaid: true), key: 'ais', indent: 14),
              item(Icons.palette_outlined, t.colorsTitle, () => showColorPage(home, w), key: 'colorPage', indent: 14),
              item(Icons.code, t.devTools, () => showDeveloperTools(home), key: 'devTools', indent: 14),
              item(dark ? Icons.light_mode : Icons.dark_mode, t.lightDark, () => widget.session.setTheme(dark ? ThemeMode.light : ThemeMode.dark), indent: 14),
              item(Icons.settings_outlined, t.settings, () => showSettings(home, w, widget.session, speech, onAccount: widget.onAccount), key: 'settings', indent: 14),
              item(Icons.help_outline, t.help, () => showHelp(home), key: 'help', indent: 14),
            ],
            const Divider(height: 12),
            fold('table', Icons.groups_outlined, Text('${t.roundTable} · ${c.seats.length} / 3', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)), _table, () => _table = !_table),
            if (_table)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Gap(space: 8, [
                  _person(context, t),
                  for (final seat in c.seats) _seat(context, t, c, seat),
                  OutlinedButton(
                      key: const Key('chooseAis'),
                      onPressed: w.busy
                          ? null
                          : () {
                              leave();
                              showPicker(home, w);
                            },
                      child: Text(t.chooseAis, textAlign: TextAlign.center)),
                ]),
              ),
            const Divider(height: 12),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              child: Gap(space: 8, [
                heading(context, t.recentChats),
                TextField(
                  key: const Key('search'),
                  controller: _search,
                  focusNode: _searchFocus,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: t.searchChats, isDense: true, prefixIcon: const Icon(Icons.search)),
                ),
              ]),
            ),
          ]),
          for (final c in w.search(_search.text))
            ListTile(
              selected: c == w.current,
              title: Text(c.title.isEmpty ? t.newChat : _shown(c.title), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: c.temporary ? Text(t.temporary) : null,
              onTap: () {
                w.select(c);
                leave();
              },
              trailing: _chatMenu(context, t, c),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(14),
        child: OutlinedButton(onPressed: () => showUpgrade(context, w), child: Text(t.viewPlans)),
      ),
    ]);
  }

  BoxDecoration _box(BuildContext context, Color fill) =>
      BoxDecoration(color: fill, borderRadius: BorderRadius.circular(14), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant));

  /// The user is the host and cannot be removed.
  Widget _person(BuildContext context, T t) => Container(
        key: const Key('host'),
        padding: const EdgeInsets.all(12),
        decoration: _box(context, Colors.white),
        child: Text('${t.you} · ${t.host}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
      );

  Widget _seat(BuildContext context, T t, Chat c, Seat seat) {
    final fill = aiColor(seat.ai, w.settings.colors);
    final ink = onColor(fill);
    final name = aiById(seat.ai).name;
    return Gap(space: 6, [
      Container(
        padding: const EdgeInsetsDirectional.only(end: 2),
        decoration: _box(context, fill),
        child: inked(
          context,
          ink,
          Row(children: [
            IconButton(
              key: Key('color-${seat.ai}'),
              tooltip: t.color,
              icon: Icon(Icons.palette_outlined, color: ink),
              onPressed: () => showColors(this.context, w, seat.ai),
            ),
            // The button moves under the name when a language needs more room.
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                  Text(name, style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
                  if (seat.ai == c.lead)
                    Text(t.lead, style: TextStyle(color: ink))
                  else
                    TextButton(key: Key('lead-${seat.ai}'), onPressed: w.busy ? null : () => w.setLead(c, seat.ai), child: Text(t.makeLead)),
                ]),
              ),
            ),
            if (c.seats.length > 1)
              IconButton(
                key: Key('remove-${seat.ai}'),
                tooltip: '${t.remove} $name',
                icon: Icon(Icons.close, color: ink),
                onPressed: w.busy ? null : () => w.toggleAi(c, seat.ai),
              ),
          ]),
        ),
      ),
      TextFormField(
        key: ValueKey('job-${c.id}-${seat.ai}'),
        initialValue: seat.job,
        decoration: InputDecoration(labelText: t.worksOn, isDense: true),
        onChanged: (v) {
          seat.job = v;
          w.changed();
        },
      ),
    ]);
  }

  Widget _chatMenu(BuildContext context, T t, Chat c) => PopupMenuButton<String>(
        tooltip: t.chatOptions,
        onSelected: (v) async {
          switch (v) {
            case 'rename':
              final name = await askText(context, t.rename, start: c.title);
              if (name != null) w.renameChat(c, name);
            case 'move':
              final p = await showDialog<String>(
                context: context,
                builder: (context) => SimpleDialog(title: Text(t.moveToProject), children: [
                  SimpleDialogOption(onPressed: () => Navigator.pop(context, ''), child: Text(t.noProject)),
                  for (final p in w.projects) SimpleDialogOption(onPressed: () => Navigator.pop(context, p.id), child: Text(p.name)),
                ]),
              );
              if (p != null) {
                c.project = p.isEmpty ? null : p;
                w.changed();
              }
            case 'word' || 'pdf':
              await exportBlocks(context, c.title.isEmpty ? 'CollabRater' : c.title,
                  blocksFromMessages(c.title, c.messages, t.you, (m) => _title(t, m)), pdf: v == 'pdf');
            case 'delete':
              if (await confirm(context, t.deleteChatQuestion, t.delete)) w.deleteChat(c);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'rename', child: Text(t.rename)),
          PopupMenuItem(value: 'move', child: Text(t.moveToProject)),
          PopupMenuItem(value: 'word', child: Text(t.saveWord)),
          PopupMenuItem(value: 'pdf', child: Text(t.savePdf)),
          PopupMenuItem(value: 'delete', child: Text(t.delete)),
        ],
      );

  /// Rounds, web search, the watchdog and what is left of the free plan.
  Future<void> _options() => showPanel(
        context,
        T.of(context).discussion,
        width: 480,
        (_) => ListenableBuilder(listenable: w, builder: (context, _) => _controls(context, T.of(context))),
      );

  // --- Middle: the conversation ---

  Widget _middle(BuildContext context, T t, bool wide, double left, bool one) {
    final tight = left < 420;
    // On a small phone the ad scrolls with the chat, so the chat keeps its room.
    final small = left < 820;
    final c = w.current!;
    final seat = c.seats.indexWhere((s) => s.ai == _window);
    final window = seat < 0 ? null : _window;
    bool here(Message m) => window == null || m.who == window || m.who == 'user';
    final ad = !tight && !w.paid && !c.crisis && w.blockedBy == null;
    final waiting = c.messages.expand((m) => m.proposals).where((p) => p.status == 'pending').length;
    final talked = c.messages.where((m) => m.isAi && m.text.isNotEmpty).toList();
    return Column(children: [
      if (!tight) Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(children: [
          Expanded(
            child: Text(c.title.isEmpty ? t.newChat : _shown(c.title),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ),
          IconButton(key: const Key('options'), tooltip: t.discussion, icon: const Icon(Icons.tune), onPressed: _options),
          const SizedBox(width: 4),
          Badge(
            isLabelVisible: waiting > 0,
            label: Text('$waiting'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: OutlinedButton(
                  key: const Key('plan'), onPressed: () => showPlan(context, w), child: Text(t.sharedPlan, textAlign: TextAlign.center)),
            ),
          ),
          if (wide) ...[const SizedBox(width: 12), _faces()],
        ]),
      ),
      // With a keyboard open, or a crisis line on a small screen, the room goes to the chat.
      // A small screen has another screen for the windows.
      if (!one && !tight && !(c.crisis && small))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AiWindows(w, open: window, room: left, shown: _shown, left: _left24(t), onTap: _tapWindow, onYou: _messageFocus.requestFocus,
              seating: wide && left >= 640 ? Seating.table : Seating.row),
        ),
      if (window != null) _windowTop(context, t, c, window),
      Expanded(
        child: SelectionContainer.disabled(
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) {
              if ((n.scrollDelta ?? 0) < 0) _stick = false;
              return false;
            },
            child: ListView(
            // Remembers its place while another screen is showing.
            key: const PageStorageKey('conversation'),
            controller: _scroll,
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Gap(space: 14, [
                    if (c.temporary) Note(t.temporaryNote, icon: Icons.visibility_off_outlined),
                    if (window != null && !c.messages.any((m) => m.who == window))
                      Text(t.goodFor(aiById(window).good.map((g) => goodWord(t, g)).join(', '))),
                    if (c.messages.isEmpty && window == null) ...[
                      Text(t.whatShouldTheyWorkOn, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                      if (one && onPhone && MediaQuery.orientationOf(context) == Orientation.landscape) Note(t.holdUpright, icon: Icons.stay_current_portrait),
                      if (!w.paid) Note('${_left24(t)}\n${t.freeTip}', icon: Icons.schedule),
                      Card.outlined(child: Padding(padding: const EdgeInsets.all(16), child: AiPicker(w))),
                    ],
                    for (final m in c.messages.where(here)) _bubble(context, t, c, m),
                    if (w.live case final m? when m.text.isNotEmpty && here(m)) _bubble(context, t, c, m, done: false),
                    if (w.busy) _Thinking(w.thinking == null ? t.checking : t.isThinking(aiById(w.thinking!).name), w.cents),
                    if (w.blockedBy case final why?) _blocked(context, t, why),
                    // With a phone's keyboard open there is no room below, so the help line moves into the chat.
                    if (c.crisis && tight) CrisisCard(w.country),
                    if (!w.busy && window == null && talked.isNotEmpty)
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        if (talked.where((m) => aiById(m.who).maker.isNotEmpty).length > 1)
                          OutlinedButton(onPressed: w.combine, child: Text(t.combine)),
                        OutlinedButton(onPressed: w.checkClaims, child: Text(t.checkClaims)),
                        if (speech.works) ...[
                          OutlinedButton(onPressed: () => _read(talked), child: Text(t.hearAll)),
                          OutlinedButton(onPressed: speech.stop, child: Text(t.stopVoices)),
                        ],
                      ]),
                    if (ad && small) _ad(context, t),
                  ]),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
      if (c.crisis && !tight) Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: CrisisCard(w.country)),
      if (ad && !small) _ad(context, t),
      Material(color: Theme.of(context).colorScheme.surface, child: SafeArea(top: false, child: Padding(padding: EdgeInsets.all(tight ? 6 : 12), child: _composer(context, t, c, tight)))),
    ]);
  }

  /// The top of an open window. Tapping it closes the window again.
  Widget _windowTop(BuildContext context, T t, Chat c, String ai) {
    final fill = aiColor(ai, w.settings.colors);
    final color = onColor(fill);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        key: const Key('openWindow'),
        color: fill,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _tapWindow(ai),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
            child: Row(children: [
              SeatMark(aiById(ai).name, color, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${aiById(ai).name}${ai == c.lead ? ' · ${t.lead}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              IconButton(key: const Key('closeWindow'), tooltip: t.close, icon: Icon(Icons.close_fullscreen, color: color), onPressed: () => _tapWindow(ai)),
            ]),
          ),
        ),
      ),
    );
  }

  String _title(T t, Message m) => switch (m.who) {
        'watchdog' => t.watchdog,
        'combined' => t.combined,
        'review' => t.codeReview,
        _ => m.name,
      };

  Widget _bubble(BuildContext context, T t, Chat c, Message m, {bool done = true}) {
    final colors = Theme.of(context).colorScheme;
    if (m.who == 'notice') {
      return switch (m.problem) {
        'joined' => Text(t.joinedTable(m.name), textAlign: TextAlign.center, style: soft(context)),
        'left' => Text(t.leftTable(m.name), textAlign: TextAlign.center, style: soft(context)),
        _ => Note(t.switched(m.name, m.text), icon: Icons.swap_horiz),
      };
    }
    if (m.who == 'user') {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 640),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: colors.outlineVariant)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.you, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            if (m.text.isNotEmpty) SelectableText(_shown(m.text), style: const TextStyle(color: Colors.black, height: 1.45)),
            for (final f in m.files) Text('📎 ${f.name}', style: const TextStyle(color: Colors.black)),
          ]),
        ),
      );
    }
    // The watchdog, the combined answer and the code review speak for the whole team, so they have no color of their own.
    final own = !const {'watchdog', 'combined', 'review'}.contains(m.who);
    final fill = messageColor(m);
    final color = own ? onColor(fill) : colors.primary;
    return Container(
      decoration: BoxDecoration(
        color: own ? fill : m.who == 'watchdog' ? warmColor(context) : colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!own) Container(width: 4, color: color),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                  '${_title(t, m)}${m.who == c.lead ? ' · ${t.lead}' : ''}',
                  style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 16),
                ),
                const SizedBox(height: 4),
                if (m.problem case final p?) ...[
                  Text(problemWords(t, p, m.name), style: own ? TextStyle(color: color) : null),
                  if (p == 'limit' && !w.hasKey(m.who) && !aiById(m.who).own)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: inked(context, color, TextButton(onPressed: () => showKeys(context, w), child: Text(t.addOwnKey))),
                    ),
                ],
                if (m.text.isNotEmpty) RichWords(_shown(m.text), color: own ? color : null),
                for (final s in m.sources)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: inked(context, color, TextButton.icon(
                      onPressed: () => openLink(s.url),
                      icon: const Icon(Icons.link, size: 18),
                      label: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    )),
                  ),
                for (final p in m.proposals) ProposalCard(w, c, p),
                if (done && m.text.isNotEmpty)
                  inked(context, color, Wrap(children: [
                    if (speech.works) TextButton(onPressed: () => _read([m]), child: Text(t.listen)),
                    TextButton(onPressed: () => _toEditor(m.text), child: Text(t.toEditor)),
                    CopyButton(m.text),
                    if (m.text.contains('```') && m.who != 'review')
                      TextButton(onPressed: w.busy ? null : () => w.reviewCode(m), child: Text(t.reviewCode)),
                  ])),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _blocked(BuildContext context, T t, String why) {
    final day = MaterialLocalizations.of(context).formatMediumDate(w.hoursReturn);
    final buttons = Wrap(spacing: 8, children: [
      TextButton(onPressed: () => showUpgrade(context, w), child: Text(t.viewPlans)),
      if (why == 'messages') TextButton(onPressed: () => showKeys(context, w), child: Text(t.addOwnKey)),
    ]);
    return switch (why) {
      'hours' => Note(t.hoursUsed(day), icon: Icons.schedule, action: buttons),
      'messages' => Note(t.messagesUsed, icon: Icons.schedule, action: buttons),
      'safety_hate' => Note(t.stoppedHate, icon: Icons.block),
      'safety_failed' => Note(t.safetyFailed, icon: Icons.info_outline),
      'limit' when w.needsKeys => Note(t.keyLimit, icon: Icons.schedule),
      'key_failed' || 'needs_key' => Note(why == 'needs_key' ? t.needKeyFirst : t.keyFailed,
          icon: Icons.key, action: TextButton(onPressed: () => showKeys(context, w), child: Text(t.keysTitle))),
      'offline' => Note(t.errOffline, icon: Icons.wifi_off),
      'limit' || 'not_open' => Note(
          why == 'limit' ? t.builtInUsedUp : t.builtInNotOpen,
          icon: Icons.schedule,
          action: TextButton(onPressed: () => showKeys(context, w), child: Text(t.addOwnKey)),
        ),
      _ => Note('${t.stoppedHarm}\n\n${crisisFor(w.country) == null ? t.emergencyOther : t.emergency(crisisFor(w.country)!.emergency)}', icon: Icons.block),
    };
  }

  Widget _ad(BuildContext context, T t) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Container(
          key: const Key('ad'),
          padding: const EdgeInsetsDirectional.only(start: 12),
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(10)),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            Text(t.ad, style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(t.sampleAd),
            TextButton(onPressed: () => tell(context, t.adReported), child: Text(t.reportAd)),
            TextButton(onPressed: () => showUpgrade(context, w), child: Text(t.removeAds)),
          ]),
        ),
      );

  Widget _composer(BuildContext context, T t, Chat c, bool tight) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_files.isNotEmpty)
          Wrap(spacing: 6, children: [for (final f in _files) InputChip(label: Text(f.name), onDeleted: () => setState(() => _files.remove(f)))]),
        Container(
          padding: tight ? EdgeInsets.zero : const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            border: tight ? null : Border.all(color: Theme.of(context).colorScheme.outline),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          IconButton(tooltip: t.addFileLimit, color: Colors.black, disabledColor: Colors.black38, icon: const Icon(Icons.add_circle_outline, size: 28), onPressed: w.busy ? null : _attach),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                // Enter sends. Shift and Enter starts a new line.
                const SingleActivator(LogicalKeyboardKey.enter): _send,
              },
              child: TextField(
                key: const Key('message'),
                controller: _message,
                focusNode: _messageFocus,
                minLines: 1,
                maxLines: tight ? 3 : 6,
                keyboardType: TextInputType.multiline,
                style: const TextStyle(color: Colors.black),
                cursorColor: Colors.black,
                decoration: InputDecoration(
                  hintText: t.yourMessage,
                  hintStyle: const TextStyle(color: Colors.black54),
                  hintMaxLines: 1,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: tight ? 10 : 14),
                ),
              ),
            ),
          ),
          // Linux has no voice typing of its own to open.
          if (!Platform.isLinux) IconButton(tooltip: t.speak, color: Colors.black, icon: const Icon(Icons.mic_none), onPressed: _mic),
          if (w.busy)
            IconButton.filled(key: const Key('stop'), tooltip: t.stop, constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: const Icon(Icons.stop), onPressed: w.stop)
          else
            IconButton.filled(key: const Key('send'), tooltip: t.send, constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: const Icon(Icons.arrow_upward), onPressed: _send),
        ]),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 14, crossAxisAlignment: WrapCrossAlignment.center, children: [
          DropdownButton<String?>(
            value: c.seats.any((s) => s.ai == _to) ? _to : null,
            items: [
              // Kept narrow enough for a small phone in every language.
              for (final (value, words) in [(null, t.toEveryone), for (final s in c.seats) (s.ai, t.toOne(aiById(s.ai).name))])
                DropdownMenuItem(
                  value: value,
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 230), child: Text(words, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ),
            ],
            onChanged: (v) => setState(() => _to = v),
          ),
          // On a small phone this is under the conversation controls.
          if (MediaQuery.sizeOf(context).height >= 600) Text(_left24(t), style: soft(context)),
          if (c.cost > 0) Text(t.chatCost('\$${c.cost.toStringAsFixed(3)}'), style: soft(context)),
        ]),
      ]);

  String _left24(T t) {
    if (w.paid) return t.paidShort;
    final m = (w.usage.secondsLeft / 60).ceil();
    return t.leftNow('${w.usage.messagesLeft}', '${m ~/ 60}', '${m % 60}');
  }

  // --- The conversation's own controls ---

  Widget _controls(BuildContext context, T t) {
    final c = w.current!;
    final s = w.settings;
    return Gap([
      DropdownButtonFormField<int>(
        isExpanded: true,
        decoration: InputDecoration(labelText: t.rounds),
        initialValue: s.rounds,
        items: [DropdownMenuItem(value: 0, child: Text(t.rounds0, overflow: TextOverflow.ellipsis)), for (final n in [1, 2, 3]) DropdownMenuItem(value: n, child: Text('$n'))],
        onChanged: (v) {
          s.rounds = v!;
          w.changed();
        },
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t.webSearch),
        subtitle: Text(t.webSearchNote),
        value: c.web,
        onChanged: (v) {
          c.web = v;
          w.changed();
        },
      ),
      const Divider(),
      _flag(context, t),
      const Divider(),
      _limits(context, t),
    ]);
  }

  Widget _flag(BuildContext context, T t) {
    final last = w.current!.messages.where((m) => m.who == 'watchdog' && m.text.isNotEmpty).lastOrNull;
    return Gap([
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: heading(context, t.watchdog),
        subtitle: Text(t.watchdogNote),
        value: w.settings.watchdog,
        onChanged: (v) {
          w.settings.watchdog = v;
          w.changed();
        },
      ),
      if (last != null) Note(_shown(last.text), color: warmColor(context)),
    ]);
  }

  Widget _limits(BuildContext context, T t) => Gap(space: 8, [
        heading(context, w.paid ? t.paidShort : t.freeAllowance),
        if (!w.paid) ...[
          LinearProgressIndicator(value: w.usage.messagesLeft / Usage.messagesPerDay, semanticsLabel: t.rowMessages),
          LinearProgressIndicator(value: w.usage.secondsLeft / Usage.secondsPerWeek, semanticsLabel: t.rowTime),
        ],
        Text(_left24(t)),
      ]);
}

/// Shows that work is going on, with short messages that continue from one wait to the next.
class _Thinking extends StatefulWidget {
  const _Thinking(this.what, this.cents);
  final String what;
  final int cents;
  @override
  State<_Thinking> createState() => _ThinkingState();
}

class _ThinkingState extends State<_Thinking> {
  static int _next = 0;
  late final Timer _timer = Timer.periodic(const Duration(seconds: 4), (_) => setState(() => _next++));

  @override
  void initState() {
    super.initState();
    _timer.isActive;
  }

  @override
  void dispose() {
    _next++;
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final messages = [t.loading, t.load2, t.load3(priceWords(context, widget.cents)), t.load4];
    return Gap(space: 6, [
      const LinearProgressIndicator(),
      Text(widget.what, style: const TextStyle(fontWeight: FontWeight.bold)),
      Text(messages[_next % messages.length], style: soft(context)),
    ]);
  }
}
