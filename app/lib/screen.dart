import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ai.dart';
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

  void _tapWindow(String ai) {
    setState(() {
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
              return CallbackShortcuts(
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
                  appBar: left < 260 ? null : _bar(context, t, wide),
                  drawer: wide ? null : Drawer(child: SafeArea(child: _left(context, t, drawer: true))),
                  endDrawer: wide ? null : Drawer(child: SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _right(context, t)))),
                  body: SafeArea(top: left < 260, bottom: false, child: Column(children: [
                    if (w.practice && !tight)
                      Material(
                        color: const Color(0xFFFFF4D9),
                        child: InkWell(
                          onTap: () => showTestTools(context, w),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: SizedBox(
                              width: double.infinity,
                              child: Text('${w.needsKeys ? t.testCopyKeys : t.testCopy} ${t.openTestTools}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF3B3018), fontSize: 13)),
                            ),
                          ),
                        ),
                      ),
                    if (w.damaged) Padding(padding: const EdgeInsets.all(8), child: Note(t.damaged, icon: Icons.warning_amber)),
                    Expanded(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (wide) ...[
                          SizedBox(width: 250, child: Material(color: Theme.of(context).colorScheme.surface, child: _left(context, t))),
                          const VerticalDivider(width: 1),
                        ],
                        Expanded(child: _middle(context, t, wide, left)),
                        if (wide) ...[
                          const VerticalDivider(width: 1),
                          SizedBox(
                            width: 320,
                            child: Material(
                              color: Theme.of(context).colorScheme.surface,
                              child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _right(context, t)),
                            ),
                          ),
                        ],
                      ]),
                    ),
                  ])),
                ),
              );
            }),
          );
        },
      );

  PreferredSizeWidget _bar(BuildContext context, T t, bool wide) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    void settings() => showSettings(context, w, widget.session, speech, onAccount: widget.onAccount);
    return AppBar(
      backgroundColor: Theme.of(context).colorScheme.surface,
      automaticallyImplyLeading: false,
      leading: wide ? null : IconButton(tooltip: t.yourChats, icon: const Icon(Icons.menu), onPressed: () => _frame.currentState?.openDrawer()),
      titleSpacing: wide ? 20 : 0,
      title: Row(mainAxisSize: MainAxisSize.min, children: [
        widget.logo,
        const SizedBox(width: 10),
        const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('CollabRater', style: TextStyle(fontWeight: FontWeight.bold)))),
      ]),
      actions: wide
          ? [
              TextButton(key: const Key('ais'), onPressed: () => showPicker(context, w, showPaid: true), child: Text(t.ais)),
              TextButton(onPressed: () => showProjects(context, w, openDoc: _openEditor), child: Text(t.projects)),
              TextButton(onPressed: _openEditor, child: Text(t.writingEditor)),
              IconButton(
                tooltip: t.lightDark,
                icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
                onPressed: () => widget.session.setTheme(dark ? ThemeMode.light : ThemeMode.dark),
              ),
              TextButton(key: const Key('settings'), onPressed: settings, child: Text(t.settings)),
              IconButton(key: const Key('help'), tooltip: t.help, icon: const Icon(Icons.help_outline), onPressed: () => showHelp(context)),
              const SizedBox(width: 12),
            ]
          : [
              IconButton(tooltip: t.flagsAndLimits, icon: const Icon(Icons.expand_circle_down_outlined), onPressed: () => _top(context)),
              IconButton(tooltip: t.aiTeam, icon: const Icon(Icons.groups_outlined), onPressed: () => _frame.currentState?.openEndDrawer()),
              PopupMenuButton<int>(
                onSelected: (i) => [
                  () => showPicker(context, w, showPaid: true),
                  () => showProjects(context, w, openDoc: _openEditor),
                  _openEditor,
                  settings,
                  () => showHelp(context),
                ][i](),
                itemBuilder: (_) => [
                  PopupMenuItem(key: const Key('ais'), value: 0, child: Text(t.ais)),
                  PopupMenuItem(value: 1, child: Text(t.projects)),
                  PopupMenuItem(value: 2, child: Text(t.writingEditor)),
                  PopupMenuItem(value: 3, child: Text(t.settings)),
                  PopupMenuItem(key: const Key('help'), value: 4, child: Text(t.help)),
                ],
              ),
            ],
    );
  }

  /// Slides down from the top on small screens.
  Future<void> _top(BuildContext context) => showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: T.of(context).close,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, _, __) => Align(
          alignment: Alignment.topCenter,
          child: Material(
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Gap([
                  ListenableBuilder(listenable: w, builder: (context, _) => Gap([_flag(context, T.of(context)), _limits(context, T.of(context))])),
                  OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(T.of(context).close)),
                ]),
              ),
            ),
          ),
        ),
        transitionBuilder: (_, motion, __, child) =>
            SlideTransition(position: Tween(begin: const Offset(0, -1), end: Offset.zero).animate(CurvedAnimation(parent: motion, curve: Curves.easeOut)), child: child),
      );

  // --- Left: chats ---

  Widget _left(BuildContext context, T t, {bool drawer = false}) {
    void leave() {
      if (drawer) _frame.currentState?.closeDrawer();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: Gap([
          FilledButton(key: const Key('newChat'), onPressed: w.busy ? null : () { w.newChat(); leave(); }, child: Text(t.newChat)),
          OutlinedButton(onPressed: w.busy ? null : () { w.newChat(temporary: true); leave(); }, child: Text(t.temporaryChat)),
          TextField(
            key: const Key('search'),
            controller: _search,
            focusNode: _searchFocus,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: t.searchChats, isDense: true, prefixIcon: const Icon(Icons.search)),
          ),
        ]),
      ),
      Expanded(
        child: ListView(children: [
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

  // --- Middle: the conversation ---

  Widget _middle(BuildContext context, T t, bool wide, double left) {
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
          Badge(
            isLabelVisible: waiting > 0,
            label: Text('$waiting'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: OutlinedButton(
                  key: const Key('plan'), onPressed: () => showPlan(context, w), child: Text(t.sharedPlan, textAlign: TextAlign.center)),
            ),
          ),
        ]),
      ),
      // With a keyboard open, or a crisis line on a small screen, the room goes to the chat.
      if (left >= 600 && !(c.crisis && small))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AiWindows(w, open: window, room: left, shown: _shown, left: _left24(t), onTap: _tapWindow, onYou: _messageFocus.requestFocus),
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
    final color = aiInk(context, ai, w.settings.colors);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        key: const Key('openWindow'),
        color: Color.alphaBlend(color.withValues(alpha: .08), Theme.of(context).colorScheme.surface),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _tapWindow(ai),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
            child: Row(children: [
              SeatMark(aiById(ai).name, aiColor(ai, w.settings.colors), size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${aiById(ai).name}${ai == c.lead ? ' · ${t.lead}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              IconButton(key: const Key('closeWindow'), tooltip: t.close, icon: const Icon(Icons.close_fullscreen), onPressed: () => _tapWindow(ai)),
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
    if (m.who == 'notice') return Note(t.switched(m.name, m.text), icon: Icons.swap_horiz);
    if (m.who == 'user') {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 640),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: colors.inverseSurface, borderRadius: BorderRadius.circular(20)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (m.text.isNotEmpty) SelectableText(_shown(m.text), style: TextStyle(color: colors.onInverseSurface, height: 1.45)),
            for (final f in m.files) Text('📎 ${f.name}', style: TextStyle(color: colors.onInverseSurface)),
          ]),
        ),
      );
    }
    // The watchdog, the combined answer and the code review speak for the whole team, so they have no color of their own.
    final own = !const {'watchdog', 'combined', 'review'}.contains(m.who);
    final color = own ? aiInk(context, m.who, w.settings.colors) : colors.primary;
    return Container(
      decoration: BoxDecoration(
        color: m.who == 'watchdog' ? warmColor(context) : colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(width: 4, color: own ? aiColor(m.who, w.settings.colors) : color),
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
                  Text(problemWords(t, p, m.name)),
                  if (p == 'limit' && !w.hasKey(m.who) && !aiById(m.who).own)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(onPressed: () => showKeys(context, w), child: Text(t.addOwnKey)),
                    ),
                ],
                if (m.text.isNotEmpty) RichWords(_shown(m.text), color: own ? color : null),
                for (final s in m.sources)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => openLink(s.url),
                      icon: const Icon(Icons.link, size: 18),
                      label: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                for (final p in m.proposals) ProposalCard(w, c, p),
                if (done && m.text.isNotEmpty)
                  Wrap(children: [
                    if (speech.works) TextButton(onPressed: () => _read([m]), child: Text(t.listen)),
                    TextButton(onPressed: () => _toEditor(m.text), child: Text(t.toEditor)),
                    CopyButton(m.text),
                    if (m.text.contains('```') && m.who != 'review')
                      TextButton(onPressed: w.busy ? null : () => w.reviewCode(m), child: Text(t.reviewCode)),
                  ]),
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
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(30),
            border: tight ? null : Border.all(color: Theme.of(context).colorScheme.outline),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          IconButton(tooltip: t.addFileLimit, icon: const Icon(Icons.add_circle_outline, size: 28), onPressed: w.busy ? null : _attach),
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
                decoration: InputDecoration(
                  hintText: t.yourMessage,
                  hintMaxLines: 1,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: tight ? 10 : 14),
                ),
              ),
            ),
          ),
          // Linux has no voice typing of its own to open.
          if (!Platform.isLinux) IconButton(tooltip: t.speak, icon: const Icon(Icons.mic_none), onPressed: _mic),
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
          Text(_left24(t), style: soft(context)),
          if (c.cost > 0) Text(t.chatCost('\$${c.cost.toStringAsFixed(3)}'), style: soft(context)),
        ]),
      ]);

  String _left24(T t) {
    if (w.paid) return t.paidShort;
    final m = (w.usage.secondsLeft / 60).ceil();
    return t.leftNow('${w.usage.messagesLeft}', '${m ~/ 60}', '${m % 60}');
  }

  // --- Right: the AI team ---

  Widget _right(BuildContext context, T t) {
    final c = w.current!;
    final s = w.settings;
    return Gap([
      Row(children: [
        Expanded(child: Text(t.aiTeam, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))),
        Text('${c.seats.length} / 3'),
      ]),
      for (final seat in c.seats)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
          child: Gap(space: 6, [
            Row(children: [
              IconButton(
                key: Key('color-${seat.ai}'),
                tooltip: t.color,
                padding: EdgeInsets.zero,
                icon: SeatMark(aiById(seat.ai).name, aiColor(seat.ai, w.settings.colors)),
                onPressed: () => showColors(context, w, seat.ai),
              ),
              const SizedBox(width: 4),
              // The button moves under the name when a language needs more room.
              Expanded(
                child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                  Text(aiById(seat.ai).name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (seat.ai == c.lead)
                    Text(t.lead, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold))
                  else
                    TextButton(key: Key('lead-${seat.ai}'), onPressed: w.busy ? null : () => w.setLead(c, seat.ai), child: Text(t.makeLead)),
                ]),
              ),
            ]),
            Text(t.goodFor(aiById(seat.ai).good.map((g) => goodWord(t, g)).join(', ')), style: soft(context)),
            TextFormField(
              key: ValueKey('job-${c.id}-${seat.ai}'),
              initialValue: seat.job,
              decoration: InputDecoration(labelText: t.worksOn, isDense: true),
              onChanged: (v) {
                seat.job = v;
                w.changed();
              },
            ),
          ]),
        ),
      OutlinedButton(key: const Key('chooseAis'), onPressed: w.busy ? null : () => showPicker(context, w), child: Text(t.chooseAis)),
      const Divider(),
      heading(context, t.discussion),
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
