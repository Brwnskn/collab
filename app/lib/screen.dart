import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show max;
import 'dart:typed_data' show Uint8List;

import 'package:calls/calls.dart' show OwnCall;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;

import 'ai.dart';
import 'board.dart';
import 'bots.dart';
import 'color_page.dart';
import 'colors.dart';
import 'connections.dart';
import 'device.dart';
import 'duplex.dart';
import 'editor.dart';
import 'export.dart';
import 'gallery.dart';
import 'files.dart';
import 'help.dart';
import 'languages.dart';
import 'media.dart';
import 'models.dart';
import 'panels.dart';
import 'picture.dart';
import 'project_archive.dart';
import 'project_voice.dart';
import 'help_find.dart' show dangerTopic, projectWorkspaceIndex, safetySection;
import 'package:flutter/foundation.dart' show listEquals;
import 'pay.dart' show PayNews;
import 'safety.dart';
import 'session.dart';
import 'speech.dart';
import 'tester.dart';
import 'ui.dart';
import 'voice.dart';
import 'windows.dart';
import 'planner.dart';
import 'teach.dart';
import 'local_tutor.dart';
import 'workspace.dart';

/// The main screen: chats on the left, the conversation in the middle, the AI team on the right.
/// On a narrow screen the side panels slide in, and flags and limits slide down from the top.
/// What an AI says in a talk when nobody could answer. Null when there is nothing to say.
Message? whyNoAnswer(T t, Iterable<Message> said) {
  final m = said.where((m) => m.isAi && m.text.isEmpty && m.problem != null && !const {'watchdog', 'combined', 'review', 'filter'}.contains(m.who)).lastOrNull;
  return m == null ? null : Message(who: m.who, name: m.name, text: problemWords(t, m.problem!, m.name));
}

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

  /// True while the newest message is well out of sight.
  bool _far = false;
  Chat? _open;
  final _files = <Attachment>[];

  /// Project files that are too many for one message. They go out in several, once the question is written.
  List<ProjectPick>? _review;

  /// Which ticked project file each part in the message came from, by name. So it isn't lost when more files are ticked than one message holds.
  final _pickedParts = <String, ProjectPick>{};
  String? _to;

  /// The AI whose answer the user is questioning. The next message goes to it alone.
  String? _asked;

  void _askBack(String ai) {
    setState(() => _asked = ai);
    _messageFocus.requestFocus();
  }

  /// The AI whose own conversation is open. Null shows the whole group.
  String? _window;

  /// On a small screen, the AI windows have a screen of their own. True while it is the one showing.
  bool _tableOpen = false;

  /// The AI the user is alone with. Its screen takes the place of the home screen.
  String? _private;

  /// What was typed on the other screens, so private words never end up in the group's message box.
  final _drafts = <String, (String, List<Attachment>)>{};

  void _openPrivate(String? ai) {
    if (w.busy || ai == _private) return;
    setState(() {
      _drafts[_private ?? ''] = (_message.text, [..._files]);
      final (words, files) = _drafts.remove(ai ?? '') ?? ('', const <Attachment>[]);
      _message.text = words;
      _review = null;
      _files
        ..clear()
        ..addAll(files);
      _private = ai;
      _tableOpen = false;
      if (!_wide) _board = null;
    });
    _stick = true;
    _follow();
  }

  // --- The board on the right ---

  /// What is on the board: the finished work, a document, or one of the attachments.
  ({String kind, Doc? doc, String? insert, bool list})? _onBoard;
  ({String kind, Doc? doc, String? insert, bool list})? get _board => _onBoard;

  /// A call ends when its window goes, however it goes. So a camera is never on where the user can't see it.
  set _board(({String kind, Doc? doc, String? insert, bool list})? b) {
    if (_onBoard?.kind == 'call' && b?.kind != 'call') unawaited(_call.hangUp());
    _onBoard = b;
  }

  late final _call = OwnCall(
    server: () => widget.session.api.callServer,
    token: () => widget.session.token,
    invite: () => widget.session.api.newCall(widget.session.token!),
    keepAwake: keepAwake,
  );
  bool _wide = true;

  /// Only a window the app opened closes by itself.
  bool _byApp = false;
  int _quiet = 0;
  bool _closing = false;
  Timer? _closer;

  /// The email that the user answers.
  ({String to, String subject})? _answering;

  void _openBoard(String kind, {Doc? doc, String? insert, bool byApp = false, bool list = false}) {
    _closer?.cancel();
    // With room beside the table, the list has a place of its own there.
    if (kind == 'work' && _side && _private == null) {
      return setState(() {
        _board = null;
        _workShut = false;
      });
    }
    setState(() {
      _board = (kind: kind, doc: doc, insert: insert, list: list);
      _tableOpen = false;
      _byApp = byApp;
      _quiet = 0;
      _closing = false;
    });
    if (byApp) _closer = Timer.periodic(const Duration(seconds: 1), (_) => _countQuiet());
  }

  /// On a wide screen the finished work and the sources sit on the right, as on the approved home page, until the user closes them.
  bool _workShut = false;

  void _closeBoard() {
    _answering = null;
    _closer?.cancel();
    if (_board != null) setState(() => _board = null);
  }

  /// The user is reading or writing there.
  void _touchBoard() {
    _quiet = 0;
    if (_closing) setState(() => _closing = false);
  }

  void _countQuiet() {
    if (speech.speaking.value != null) return _touchBoard();
    _quiet++;
    final after = w.settings.closeAfter;
    if (_quiet >= after) return _closeBoard();
    // The user is asked for the last ten seconds.
    if (!_closing && after - _quiet <= (after < 20 ? after ~/ 2 : 10)) setState(() => _closing = true);
  }

  void _keepBoard() {
    _closer?.cancel();
    setState(() {
      _byApp = false;
      _closing = false;
    });
  }

  /// One screen opens and the one before it closes. Work goes on, and what was typed is kept.
  void _showTable(bool open) {
    setState(() {
      _tableOpen = open;
      if (open) _board = null;
    });
    if (!open) _follow();
  }

  void _tapWindow(String ai) {
    if (_private != null) _openPrivate(null);
    setState(() {
      _tableOpen = false;
      if (!_wide) _board = null;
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
    speech.hearsHere = () => _inside && insideVoice.hears(_voiceOf);
    // Only a copy that was built with the voice in it has one. Then no other company speaks, on any system.
    unawaited(insideVoice.here.then((here) {
      if (!mounted || !here) return;
      setState(() => _inside = true);
      unawaited(_getVoice());
    }));
    _life = AppLifecycleListener(
      onInactive: () => _away = DateTime.now(),
      onResume: () {
        // Back from the payment page on the website, or from being offline.
        unawaited(widget.session.refresh(always: w.pay?.news == PayNews.waiting || (w.pay?.wentOut ?? false)));
        w.pay?.wentOut = false;
        // Coming back from the camera or a file window is not a new visit.
        if (_away != null && DateTime.now().difference(_away!) > const Duration(minutes: 5)) _remind();
      },
      onHide: () {
        if (w.ready) unawaited(w.save());
        // Nothing goes on listening while the app is out of sight.
        if (_talking) _endTalk();
        if (!_talking) unawaited(_conversationOver());
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _remind());
    w.addListener(_follow);
    _follow();
    // Finished work opens by itself, unless the user has something else on the board.
    w.onWork = (c, doc) {
      if (mounted && c == w.current && _private == null && (_board == null || _byApp || _board!.kind == 'work')) _openBoard('editor', doc: doc, byApp: true, list: true);
    };
    w.onPrepare = (m, words) {
      if (!_talking || _cut || w.settings.voices[m.who] != null) return;
      _ownVoice();
      speech.prepare(_shown(words), _placeOf(m.who));
    };
    w.onFirst = (m, first) {
      if (!_talking || _cut) return;
      talkTimes.gotAnswer();
      _began[m.id] = first;
      _sayNext(m.who, first, first: true);
    };
    w.onFinished = (m) {
      if (w.settings.doneSound) unawaited(finishedSound());
      if (_talking) {
        // The user already speaks again, so this answer is only written.
        if (_cut) return;
        talkTimes.gotAnswer();
        // The first sentence was already read, so only the rest is left.
        final first = _began.remove(m.id);
        final rest = first != null && m.text.startsWith(first) ? m.text.substring(first.length).trim() : m.text;
        if (rest.isNotEmpty) _sayNext(m.who, rest);
      } else if (w.settings.readAloud) {
        _read([m]);
      }
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    speech.use(Localizations.localeOf(context));
    w
      ..helpLanguage = languageOf(context)
      ..helpSigns = T.of(context).helpSigns.split(';');
    // Also when the user picks another language. Then its voice can come too.
    final language = Localizations.localeOf(context).languageCode, before = _voiceOf;
    _voiceOf = language;
    if (_inside && language != before) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_getVoice(ask: before.isNotEmpty)));
  }

  String _voiceOf = '';
  final _saidNo = <String>{};

  /// A voice comes only after the user has said yes to its size, from Google Play and from everywhere else.
  Future<void> _getVoice({bool ask = false}) async {
    if (!mounted || !(insideVoice.getting.value?.failed ?? true)) return;
    final language = Localizations.localeOf(context).languageCode;
    final mb = await insideVoice.toFetch(language);
    if (mb > 0 && !await insideVoice.begun(language)) {
      if (!ask || !mounted) return;
      final t = T.of(context);
      if (!await confirm(context, t.askVoice(appLanguages[codeOf(Localizations.localeOf(context))] ?? '', '$mb'), t.download)) {
        _saidNo.add(language);
        return;
      }
    }
    unawaited(insideVoice.get(language));
  }

  /// True, with a note, while the ear for this language still has to come. Without the voice, the device's own reads.
  Future<bool> _voiceComing() async {
    final language = Localizations.localeOf(context).languageCode;
    if (!_inside || insideVoice.ready(language)) return false;
    final deaf = !insideVoice.canHear(language);
    if (insideVoice.getting.value case final now? when !now.failed) {
      if (deaf) tell(context, _gettingWords(T.of(context), now));
    } else if (deaf || !_saidNo.contains(language)) {
      await _getVoice(ask: true);
    }
    return deaf;
  }

  String _gettingWords(T t, ({int got, int all, bool failed})? now) {
    final language = appLanguages[codeOf(Localizations.localeOf(context))] ?? '';
    return now?.failed ?? false ? t.voiceFailed(language) : t.gettingVoice(language, '${now?.got ?? 0}', '${now?.all ?? 0}');
  }

  Widget _getting(T t, ({int got, int all, bool failed}) now) => Note(_gettingWords(t, now),
      key: const Key('gettingVoice'), icon: Icons.download, action: now.failed ? TextButton(onPressed: () => unawaited(_getVoice(ask: true)), child: Text(t.tryAgain)) : null);

  /// Phones may close an app in the background at any moment, so save as soon as it leaves the screen.
  late final AppLifecycleListener _life;
  DateTime? _away;

  /// A conversation ends when the user goes to another one or leaves the app.
  Future<void> _conversationOver() async {
    if (await w.backUpItself(replaceBackup) || !mounted) return;
    final t = T.of(context);
    tell(context, '${t.autoBackup}: ${t.saveFailed} ${w.notBackedUp.isEmpty ? '' : t.filesLost(w.notBackedUp.join(', '))}'.trim());
  }

  /// The daily word about backups. It never comes in between: not while talking, writing, waiting or in a crisis.
  void _remind() {
    if (!mounted || _talking || w.busy || _message.text.isNotEmpty || (w.current?.crisis ?? false)) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    if (w.remindOfBackup()) unawaited(askForBackup(context, w));
  }

  @override
  void dispose() {
    _life.dispose();
    _call.dispose();
    if (_talking) unawaited(stopListening());
    _quietTurns();
    unawaited(_turns.dispose());
    _closer?.cancel();
    _backToAis?.cancel();
    w.onWork = null;
    w.removeListener(_follow);
    w.onFinished = null;
    w.onPrepare = null;
    w.onFirst = null;
    for (final c in [_search, _message]) {
      c.dispose();
    }
    _searchFocus.dispose();
    _messageFocus.dispose();
    _scroll.dispose();
    _menuScroll.dispose();
    super.dispose();
  }

  /// Keeps up with new words, unless the user has scrolled up to read.
  bool _telling = false;

  /// On the day payment starts, everyone hears it before anything else. Nobody is charged by this.
  Future<void> _tellSelling() async {
    if (!w.sellNews || _telling || !mounted) return;
    _telling = true;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final t = T.of(context);
    final look = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        key: const Key('sellNews'),
        scrollable: true,
        title: Text(t.sellTitle),
        content: Text(t.sellNote(priceWords(context, w.cents))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(t.viewPlans)),
          FilledButton(key: const Key('sellNewsOk'), onPressed: () => Navigator.pop(context, false), child: Text(t.close)),
        ],
      ),
    );
    _telling = false;
    w
      ..sellNews = false
      ..changed(now: true);
    if (look == true && mounted) unawaited(showUpgrade(context, w));
  }

  /// A renewal was not paid. It is told once, and never in the middle of a talk, an answer or something else that is open.
  Future<void> _tellPayProblem() async {
    if (_telling || _talking || w.busy || _message.text.isNotEmpty || !w.ready || (w.current?.crisis ?? false)) return;
    _telling = true;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    if (!w.payNews || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      _telling = false;
      return;
    }
    final t = T.of(context), shown = w.payTrouble!, visit = w.visit;
    final look = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('payProblemNews'),
        scrollable: true,
        content: Text(t.payProblem),
        actions: [
          TextButton(key: const Key('payProblemPlans'), onPressed: () => Navigator.pop(context, true), child: Text(t.viewPlans)),
          FilledButton(key: const Key('payProblemOk'), onPressed: () => Navigator.pop(context, false), child: Text(t.close)),
        ],
      ),
    );
    _telling = false;
    w.payNewsSeen(shown, visit);
    if (look == true && mounted && visit == w.visit) unawaited(showUpgrade(context, w));
  }

  void _follow() {
    if (w.sellNews) {
      unawaited(_tellSelling());
    } else if (w.payNews) {
      unawaited(_tellPayProblem());
    }
    if (!w.ready || _open != w.current) {
      // Never carry a project-source draft into a different account or chat.
      _files.removeWhere((f) => f.projectSource);
      _review = null;
    }
    if (_open != w.current) {
      if (_open != null) unawaited(_conversationOver());
      _open = w.current;
      _window = null;
      _tableOpen = false;
      _private = null;
      _drafts.clear();
      _to = null;
      _asked = null;
      _stick = true;
      _far = false;
      _most = _step;
    }
    if (w.current?.messages.isEmpty ?? true) {
      if (_private == null) return;
    }
    if (_scroll.hasClients && !_stick && _scroll.position.maxScrollExtent - _scroll.offset > 160) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  /// A very long chat stays fast, because only its newest messages are drawn. The older ones come as the user scrolls up.
  static const _step = 60;
  int _most = _step;
  bool _hasOlder = false;

  List<Message> _recent(List<Message> all) {
    _hasOlder = all.length > _most;
    return _hasOlder ? all.sublist(all.length - _most) : all;
  }

  void _showOlder(ScrollMetrics now) {
    if (!_hasOlder) return;
    _hasOlder = false;
    final below = now.maxScrollExtent - now.pixels;
    setState(() => _most += _step);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The words the user was reading stay where they were.
      if (_scroll.hasClients) _scroll.jumpTo(max(0, _scroll.position.maxScrollExtent - below));
    });
  }

  /// Each AI keeps its color in a chat that is copied or downloaded. The user stays black on white.
  int? _fillOf(Message m) => aiColors.containsKey(m.who) || m.who.startsWith('my-') ? palette[w.placeOfMessage(m)] & 0xFFFFFF : null;

  String _shown(String text) => w.settings.languageBlock ? hideSwearing(text) : text;

  /// On Android, answers are spoken with the user's Mistral key where it knows the language, so Google's voice stays out of it.
  void _ownVoice() => useOwnVoice(speech, w, Localizations.localeOf(context).languageCode, inside: _inside);

  /// The Help, and in it the lesson that CollabRater reads aloud. From its last step the user goes on and asks the AIs.
  void _openHelp(BuildContext home) {
    if (_talking) _endTalk();
    unawaited(showHelp(home, w: w, speech: speech, onAsk: () {
      Navigator.of(home).popUntil((r) => r.isFirst);
      if (mounted) _pickWay('help');
    }));
  }

  /// True when this copy of the app has its own voice in it, and on Android and Linux its own ear too.
  bool _inside = false;

  /// True when the app listens by itself. On Android always, there with the user's own key where the ear is missing.
  bool _listensItself(String code) => Platform.isAndroid || (Platform.isLinux && _inside && insideVoice.hears(code));

  Future<void> _read(List<Message> messages) {
    _ownVoice();
    return _readNow(messages);
  }

  Future<void> _readNow(List<Message> messages) => _readWords([for (final m in messages) if (m.isAi && m.text.isNotEmpty) (ai: m.who, text: _shown(m.text))]);

  int _placeOf(String ai) => max(0, w.current!.seats.indexWhere((s) => s.ai == ai));

  /// In a talk: answers of which the first sentence has been handed over, and that sentence once it was heard to its end.
  final _began = <String, String>{};
  String _heard = '';

  /// In a talk, one thing is read after the other. When the user has cut in, or the talk is over, the rest is not.
  void _sayNext(String ai, String text, {bool first = false}) {
    final talk = _talks, turn = _turns.state.turnEpoch;
    bool still() => _talking && !_cut && talk == _talks && turn == _turns.state.turnEpoch;
    _saying = _saying.then((_) async {
      if (!still()) return;
      _ownVoice();
      await _readWords([(ai: ai, text: _shown(text))]);
      _heard = first && still() ? text : '';
    });
  }

  /// True when the user can only mean the tutor on the device.
  bool get _onlyTutor => _private == localTutorId || (_private == null && w.current != null && w.current!.seats.isNotEmpty && w.talkers(w.current!).isEmpty);

  Future<void> _readWords(List<({String ai, String text})> lines) async {
    if (!lines.any((line) => line.ai == localTutorId)) {
      await speech.read(lines, team: [for (final s in w.current!.seats) s.ai],
        chosen: w.settings.voices, speed: w.settings.speechSpeed);
      return;
    }
    for (final line in lines) {
      if (line.ai == localTutorId) {
        final locale = Localizations.localeOf(context);
        await speech.readHelp(localTutorId, line.text, locale,
          speed: w.settings.speechSpeed,
          localVoice: helpVoice(w, locale.languageCode, inside: _inside));
      } else {
        _ownVoice();
        await speech.read([line], team: [for (final s in w.current!.seats) s.ai],
          chosen: w.settings.voices, speed: w.settings.speechSpeed);
      }
      if (!mounted) return;
    }
  }

  bool _projectConfirmOpen = false, _projectCommandOpen = false;

  /// Sends many project files in several messages. The number is shown first, because each one counts and may cost money.
  Future<void> _sendReview(List<ProjectPick> picks) async {
    final t = T.of(context), chat = w.current!, alone = _private, visit = w.visit, words = _message.text.trim();
    if (w.busy || w.review != null) return;
    if (words.isEmpty) return tell(context, t.projectAsk);
    final one = _asked ?? _to, to = alone == null && chat.seats.any((s) => s.ai == one) ? one : null;
    final batches = batchesOf(picks, w.projectRoom(chat, only: alone ?? to));
    bool current() => mounted && w.visit == visit && identical(w.current, chat) && _private == alone;
    final letters = picks.fold<int>(0, (sum, p) => sum + p.cost);
    // A spoken word in a talk never sends files.
    if (_talking) return tell(context, projectVoiceWords(languageOf(context)).instructions);
    final rounds = w.settings.rounds, seats = [for (final s in chat.seats) s.ai];
    final recipients = [if (alone != null) alone else if (to != null) to else ...seats.where((a) => a != localTutorId)];
    _projectConfirmOpen = true;
    bool approved;
    try {
      approved = await confirm(context, [
        t.projectMany('$letters', '${batches.length + 1}'),
        t.payKeys,
        if (alone == null && to == null) '${t.rounds}: $rounds',
        ...recipients.map((ai) => aiById(ai).name),
      ].join('\n'), t.send);
    } finally {
      _projectConfirmOpen = false;
    }
    if (!approved || !current() || w.busy || w.settings.rounds != rounds || (_asked ?? _to) != one ||
        !listEquals(seats, [for (final s in chat.seats) s.ai]) || _message.text.trim() != words || !identical(_review, picks)) {
      return;
    }
    _stick = true;
    _message.clear();
    if (onPhone) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _review = null;
      _asked = null;
    });
    var done = 0;
    try {
      done = await w.reviewProject(chat, words, batches, to: to, alone: alone, last: t.projectLast);
      if (current() && done <= batches.length) tell(context, t.projectPartly('$done', '${batches.length}'));
    } catch (_) {
      if (current()) tell(context, t.projectBroken);
    }
    // Nothing went out, so give the question and the files back.
    if (done == 0 && current() && _message.text.isEmpty) {
      _message.text = words;
      setState(() {
        _review = picks;
      });
    }
  }

  Future<void> _send() async {
    if (_projectConfirmOpen || _projectCommandOpen || !w.ready || w.busy || w.current == null) return;
    if (_private == null && w.current!.seats.isEmpty) {
      return showPicker(context, w);
    }
    if (_review case final picks?) return _sendReview(picks);
    final words = _message.text;
    final files = [..._files];
    final way = _way;
    if (words.trim().isEmpty && (files.isEmpty || way == 'picture')) return;
    final chat = w.current!, sendingVisit = w.visit;
    final alone = _private;
    final said = alone == null ? chat.messages : (chat.privates[alone] ?? const <Message>[]);
    final one = _asked ?? _to;
    final to = chat.seats.any((s) => s.ai == one) ? one : null;
    if (files.any((f) => f.projectSource)) {
      final t = T.of(context), visit = w.visit, rounds = w.settings.rounds;
      final seats = [for (final s in chat.seats) s.ai];
      final project = chat.project;
      final recipients = [if (alone != null) alone else if (to != null) to else ...seats.where((a) => a != localTutorId)];
      if (!w.projectSourcesAllowed(chat, files)) return;
      // Refuse continuous-talk sends: a spoken response never approves a send.
      if (_talking) {
        tell(context, projectVoiceWords(languageOf(context)).instructions);
        return;
      }
      _projectConfirmOpen = true;
      bool approved;
      try {
        approved = await confirm(context, [
          t.projectCost, t.payKeys,
          if (alone == null && to == null) '${t.rounds}: $rounds',
          ...recipients.map((ai) => aiById(ai).name),
          ...files.map((f) => f.name),
        ].join('\n'), t.send);
      } finally {
        _projectConfirmOpen = false;
      }
      if (!approved || !mounted || w.visit != visit || !w.ready || w.busy ||
          !identical(w.current, chat) || chat.project != project || _private != alone ||
          (_asked ?? _to) != one || w.settings.rounds != rounds ||
          !listEquals(seats, [for (final s in chat.seats) s.ai]) ||
          _message.text != words || _way != way || !listEquals(files, _files) ||
          !w.projectSourcesAllowed(chat, files)) return;
    }
    _stick = true;
    final sending = alone == null ? w.send(words, to: to, files: files, way: way) : w.sendPrivate(alone, words, files: files, way: way == 'picture' ? '' : way);
    if (!w.busy) return; // A limit stopped it, so keep what was written.
    _message.clear();
    // The keyboard covers half a phone, so it gets out of the way of the answers.
    if (onPhone) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _files.clear();
      _way = '';
      _asked = null;
    });
    final sent = await sending;
    if (sent) {
      for (final f in files) {
        f.letGo();
      }
    }
    if (!mounted || sent || w.visit != sendingVisit || !identical(w.current, chat)) return;
    // Nothing was sent, so give the words back.
    if (_message.text.isEmpty && _private == alone && !said.any((m) => m.who == 'user' && m.text == words.trim())) {
      _message.text = words;
      setState(() {
        _files.addAll(files);
        _way = way;
      });
    }
  }

  Future<void> _projectVoiceCommand() async {
    if (_projectCommandOpen || _projectConfirmOpen || _talking || w.busy ||
        !w.ready || speech.speaking.value == 'user') return;
    final chat = w.current, visit = w.visit, alone = _private;
    if (chat == null) return;
    final project = w.projects.where((p) => p.id == chat.project).firstOrNull;
    final projectId = chat.project;
    final t = T.of(context);
    final language = speechTag(Localizations.localeOf(context), View.of(context).platformDispatcher.locale);
    final code = language.split(RegExp('[-_]')).first;
    bool current() => mounted && w.ready && !w.busy && w.visit == visit &&
        identical(w.current, chat) && _private == alone && chat.project == projectId &&
        (project == null || w.projects.contains(project));
    Future<String?> hearCommand() async {
      if (!current()) return null;
      await speech.stop();
      if (!current() || !_projectCommandOpen) return null;
      speech.speaking.value = 'user';
      try {
        final wav = await hearHere();
        if (wav == null || !current() || !_projectCommandOpen) return null;
        final words = await insideVoice.wordsLocal(wav, language: language);
        return current() && _projectCommandOpen ? words : null;
      } finally {
        if (speech.speaking.value == 'user') speech.speaking.value = null;
      }
    }
    _projectCommandOpen = true;
    ProjectVoiceAction? action;
    try {
      action = await showProjectVoiceDialog(context,
        listen: InsideVoice.listens && _inside && insideVoice.hears(code) && insideVoice.canHear(code) ? hearCommand : null,
        stop: stopListening);
    } finally {
      _projectCommandOpen = false;
    }
    if (action == null || !current()) return;
    if (action == ProjectVoiceAction.help) {
      await showPanel(context, projectVoiceWords(languageOf(context)).title,
          (_) => HelpMenu(w: w, speech: speech, onlySection: projectWorkspaceIndex));
      return;
    }
    if (action == ProjectVoiceAction.projects) {
      await showProjects(context, w, openDoc: _openEditor);
      return;
    }
    if (project == null) {
      tell(context, t.noProject);
      return;
    }
    switch (action) {
      case ProjectVoiceAction.current:
        await showProjects(context, w, openDoc: _openEditor, only: project.id);
        return;
      case ProjectVoiceAction.importZip:
        await importProjectZip(context, w, project);
        return;
      case ProjectVoiceAction.choose:
      case ProjectVoiceAction.review:
        // No version yet, so name the button that brings one in.
        if (!project.files.any((f) => f.projectSource)) {
          tell(context, t.projectZip);
          return;
        }
        final room = w.projectRoom(chat, only: alone);
        final picks = await chooseProjectSources(context, project, projectPromptSize(_files), room);
        if (picks == null || !current()) return;
        await _usePicks(project, picks, room, current);
        if (mounted) _messageFocus.requestFocus();
        return;
      case ProjectVoiceAction.send:
        if (_review == null && !_files.any((f) => f.projectSource)) {
          tell(context, t.projectPick);
          return;
        }
        if (_way == 'picture') return;
        await _send();
        return;
      case ProjectVoiceAction.saveAnswer:
        final answer = chat.messages.where((m) => m.isAi && m.problem == null && m.text.isNotEmpty).lastOrNull;
        if (alone == null && answer != null) await _saveProjectAnswer(chat, answer);
        return;
      case ProjectVoiceAction.removeVersion:
        final version = await showDialog<Attachment>(context: context, builder: (context) => SimpleDialog(
          title: Text(t.remove), children: [
            for (final f in project.files.where((f) => f.projectSource))
              SimpleDialogOption(onPressed: () => Navigator.pop(context, f), child: Text(f.name)),
            SimpleDialogOption(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
          ]));
        if (version == null || !current() || !project.files.contains(version)) return;
        if (!await confirm(context, '${t.projectRemove}\n${version.name}', t.remove) || !current()) return;
        final saved = await w.removeProjectVersion(project, version, visit);
        if (current()) tell(context, saved ? t.saved : t.saveFailed);
        return;
      case ProjectVoiceAction.projects:
      case ProjectVoiceAction.help:
        return;
    }
  }

  /// True while the user and the AIs talk back and forth.
  bool _talking = false;
  int _talks = 0;

  /// The answers are read one after another, each as soon as it is there. The next AI writes while the first one speaks.
  Future<void> _saying = Future.value();

  /// Who has the word in a talk.
  late final _turns = DuplexVoiceCoordinator(
    stopAiTts: speech.stop,
    // The AIs' own tiles follow [Speech.speaking] already.
    onSpeakerChanged: (who, on) {
      if (who == 'user') speech.speaking.value = on ? 'user' : null;
    },
  );

  /// The listening that goes on while an AI speaks, and whether the user has cut in.
  Future<String?>? _over;
  bool _cut = false;

  /// From here on the user can cut in by voice. On Android only: there the microphone leaves out what the device itself plays.
  /// On the other devices, Linux too, the user taps.
  void _watchTurns(String language) {
    speech.onStart = (ai) {
      _turns.onAiSpeechStarted(aiAgentPeerId: ai);
      if (Platform.isAndroid && _talking && !_cut) _over ??= _hear(language, over: true).catchError((Object _) => null);
    };
    speech.onPlayed = _turns.recordPlayedAiText;
    speech.onQuiet = _turns.onAiSpeechFinished;
    if (Platform.isAndroid) whenCutIn(_cutIn);
  }

  void _quietTurns() {
    speech.onStart = null;
    speech.onPlayed = null;
    speech.onQuiet = null;
    if (Platform.isAndroid) whenCutIn(null);
    _turns.onAiSpeechFinished();
    _over = null;
    _cut = false;
  }

  /// The user has the right to cut in, on every device: by voice where the app can hear it, and with a tap on the microphone everywhere.
  bool get _canTapIn => _talking && !_cut && speech.speaking.value != 'user' && (w.busy || speech.speaking.value != null);

  void _cutIn({bool tapped = false}) {
    if (!mounted || !_talking || _cut || (!tapped && _over == null)) return;
    _cut = true;
    // After a tap the listening starts afresh, as soon as the voice is quiet.
    if (tapped && _over != null) unawaited(stopListening());
    final now = _turns.state;
    if (now.aiSpeaking) w.cutOff = (ai: now.aiAgentPeerId!, heard: '$_heard ${now.lastSpokenPrefix}'.trim());
    // Ear.kt has waited for a quarter of a second of clear voice by now.
    unawaited(_turns.onHumanVoiceActivity(humanPeerId: 'user', isActive: true, speechDuration: DuplexVoiceCoordinator.backchannel));
    // Also between two voices, when the next one is only being made.
    unawaited(speech.stop());
    if (w.busy) w.stopAnswers();
  }

  /// Listens to one thing, without any window of Google's. On Android and Linux the app's own ear turns the sound into words,
  /// on Android the user's own AI key where the ear can't. Google's listener is not in the app. Other devices use their own.
  Future<String?> _hear(String language, {bool over = false}) async {
    final code = language.split('-').first;
    if (!_listensItself(code)) return listenHere(language);
    final alone = _inside && insideVoice.hears(code);
    // With nobody but the tutor here, no company may be asked to listen.
    if (!alone && _onlyTutor) {
      if (mounted) tell(context, T.of(context).cannotListen);
      return null;
    }
    if (!alone && w.hearing(code) == null) return null;
    if (_inside) insideVoice.wake(code, voice: _talking);
    final sound = await hearHere(over: over, talk: _talking);
    if (sound == null) return null;
    // Ear.kt and linux.dart wait for that much quiet before they hand over the sound.
    talkTimes.stopped(Duration(milliseconds: _talking ? 500 : 900));
    if (alone) {
      final words = await insideVoice.words(sound, language: language);
      if (words != null) {
        talkTimes.gotWords();
        return words;
      }
      // The user was told that the sound stays on the device. So it never goes to a company instead, even with a key.
      if (mounted) tell(context, T.of(context).cannotListen);
      return null;
    }
    try {
      final words = await w.wordsOf(sound, code);
      talkTimes.gotWords();
      return words;
    } on AiProblem catch (e) {
      if (mounted) tell(context, problemWords(T.of(context), e.name, aiById(w.hearing(code) ?? '').name));
      return null;
    }
  }

  /// Said once, before the first time.
  Future<bool> _voiceNotice() async {
    final t = T.of(context);
    final code = Localizations.localeOf(context).languageCode;
    final hears = InsideVoice.listens && _inside && insideVoice.hears(code), speaks = _inside && insideVoice.speaks(code);
    if (_onlyTutor && !hears) {
      tell(context, t.cannotListen);
      return false;
    }
    final ear = Platform.isAndroid && !hears ? w.hearing(code) : null;
    if (Platform.isAndroid && !hears && ear == null) {
      if (await confirm(context, t.voiceKey, t.chooseAis) && mounted) await showPicker(context, w);
      return false;
    }
    if (w.settings.voiceNoticeSeen) return true;
    final notice = [
      if (hears) t.hearInside else if (ear != null) t.voiceNoticeKey(keyCompany(aiById(ear))) else if (Platform.isWindows) t.voiceNotice else t.voiceNoticePhone,
      if (speaks) t.speakInside else if (Platform.isAndroid && w.voiceFor(code) != null) t.speakNoticeKey,
    ];
    if (!await confirm(context, notice.join(' '), t.next)) return false;
    w.settings.voiceNoticeSeen = true;
    w.changed();
    return true;
  }

  void _endTalk() {
    if (!_talking) return;
    setState(() => _talking = false);
    _quietTurns();
    speech.stop();
    unawaited(stopListening());
  }

  /// "Hmm" and "One moment", in the voice of the AI that answers first. They are made when the talk starts, so one can play at once.
  /// Never "Okay": it comes before the safety check, and some things must not be answered with that.
  var _fillers = <Uint8List>[];
  String _fillerOf = '';
  int _nextFiller = 0;

  Future<void> _makeFillers(T t, String? alone) async {
    _fillers = [];
    final talk = _talks;
    final ai = alone ?? _to ?? w.current?.inOrder.firstOrNull?.ai;
    if (ai == null) return;
    _fillerOf = ai;
    if (w.settings.voices[ai] != null) return;
    _ownVoice();
    final voice = speech.own;
    if (voice == null) return;
    try {
      for (final words in t.talkFillers.split(';')) {
        final sound = await voice.make(words.trim(), _placeOf(ai));
        if (!mounted || talk != _talks || sound == null) return;
        _fillers = [..._fillers, sound];
      }
    } catch (_) {
      // Then the talk goes on without them.
    }
  }

  void _fill() {
    if (_fillers.isEmpty || _cut || !_talking) return;
    unawaited(speech.fill(_fillerOf, _fillers[_nextFiller++ % _fillers.length], w.settings.speechSpeed));
  }

  Future<void> _talk() async {
    final t = T.of(context);
    if (_talking) return _endTalk();
    if (_projectCommandOpen || _projectConfirmOpen) return;
    if (_private == null && (w.current?.seats.isEmpty ?? true)) {
      await showPicker(context, w);
      return;
    }
    if (w.busy || await _voiceComing() || !mounted || !await _voiceNotice() || !mounted) return;
    final language = speechTag(Localizations.localeOf(context), View.of(context).platformDispatcher.locale);
    final chat = w.current!;
    final alone = _private;
    if (alone == null && chat.seats.isEmpty) return;
    // A talk that was ended may still be finishing. Only the newest one goes on.
    final mine = ++_talks;
    setState(() => _talking = true);
    w.spoken = true;
    w.cutOff = null;
    await speech.stop();
    _began.clear();
    _heard = '';
    unawaited(_makeFillers(t, alone));
    _watchTurns(language);
    try {
      await converse<Message>(
        // Help comes first in a crisis, and a voice never talks over it.
        going: () => mounted && _talking && mine == _talks && w.current == chat && _private == alone && !chat.crisis && (alone != null || chat.seats.isNotEmpty),
        cutIn: () => _cut,
        listen: () async {
          final over = _over;
          _over = null;
          if (_cut) {
            final words = await over;
            _cut = false;
            await _turns.onHumanVoiceActivity(humanPeerId: 'user', isActive: false);
            // A cough or a door is no reason to end the talk. Then it simply is the user's turn.
            if (words != null && words.trim().isNotEmpty) return words;
            w.cutOff = null;
          } else if (over != null) {
            await stopListening();
          }
          if (!_talking || mine != _talks) return null;
          speech.speaking.value = 'user';
          try {
            return await _hear(language);
          } finally {
            speech.speaking.value = null;
          }
        },
        ask: (words) async {
          List<Message> said() => alone == null ? chat.messages : (chat.privates[alone] ?? const []);
          final before = said().length;
          _saying = Future.value();
          _heard = '';
          _fill();
          _message.text = words;
          try {
            await _send();
          } finally {
            // Cutting in on this answer has already set the next one.
            if (!_cut) w.cutOff = null;
          }
          final answers = [for (final m in said().skip(before)) if (m.isAi && m.text.isNotEmpty) m];
          if (answers.isNotEmpty || _cut || !mounted || !_talking || chat.crisis) return answers;
          // Nobody could answer. An AI says why, so a talk never ends without a word, and then it is the user's turn again.
          final why = whyNoAnswer(T.of(context), said().skip(before));
          if (why == null) return answers;
          _saying = _read([why]);
          return [why];
        },
        read: (_) => _saying,
      );
    } on PlatformException catch (e) {
      if (mounted && mine == _talks) tell(context, e.code == 'none' ? t.useKeyboardMic : t.cannotListen);
    } finally {
      if (mine == _talks) {
        w.spoken = false;
        w.cutOff = null;
        _quietTurns();
      }
      if (mounted && mine == _talks) setState(() => _talking = false);
    }
  }

  Future<void> _mic() async {
    if (_projectCommandOpen || _projectConfirmOpen) return;
    final t = T.of(context);
    // A second tap means: I have finished. What was said still counts.
    if (speech.speaking.value == 'user') return finishListening();
    if (await _voiceComing() || !mounted || !await _voiceNotice()) return;
    // The microphone would hear the AIs.
    await speech.stop();
    // Windows has a typing window of its own, which writes straight into the box.
    if (!Platform.isWindows && (!Platform.isLinux || speech.canTalk)) {
      if (!mounted) return;
      final language = speechTag(Localizations.localeOf(context), View.of(context).platformDispatcher.locale);
      try {
        // The user's own box grows while the phone listens.
        speech.speaking.value = 'user';
        final String? words;
        try {
          words = await _hear(language);
        } finally {
          speech.speaking.value = null;
        }
        if (words == null || words.isEmpty) return;
        final gap = _message.text.isEmpty || _message.text.endsWith(' ') ? '' : ' ';
        _message.text = '${_message.text}$gap$words';
        _message.selection = TextSelection.collapsed(offset: _message.text.length);
        return;
      } on PlatformException catch (e) {
        if (!onPhone) {
          if (mounted) tell(context, t.cannotListen);
          return;
        }
        // This device has no voice window, or may not listen. The keyboard may have its own microphone.
        if (e.code == 'not_allowed' && mounted) return tell(context, t.cannotListen);
      }
    }
    _messageFocus.requestFocus();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!openVoiceTyping() && mounted) tell(context, t.useKeyboardMic);
  }

  /// Camera and photos, through the phone's own windows. The app needs no access to the other pictures.
  Future<void> _picture(ImageSource from) async {
    final t = T.of(context);
    try {
      final found = await ImagePicker().pickImage(source: from, maxWidth: 2048, maxHeight: 2048, imageQuality: 85);
      if (found == null) return;
      final file = readFile(found.name.contains('.') ? found.name : '${found.name}.jpg', await found.readAsBytes());
      if (mounted) setState(() => _files.add(file));
    } on FileProblem catch (e) {
      if (mounted) tell(context, e.name == 'too_big' ? t.fileTooBig : t.fileUnknown);
    } on PlatformException {
      if (mounted) tell(context, t.fileDamaged);
    }
  }

  Future<void> _film() async {
    final t = T.of(context);
    try {
      final found = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (found == null) return;
      final name = isVideo(found.name) ? found.name : '${found.name}.mp4';
      // Looked at first, so a long video never fills the memory.
      if (await found.length() > videoLimit) throw const FileProblem('video_too_big');
      final file = readFile(name, await found.readAsBytes());
      if (mounted) setState(() => _files.add(file));
    } on FileProblem {
      if (mounted) tell(context, t.videoTooBig);
    } on PlatformException {
      if (mounted) tell(context, t.fileDamaged);
    }
  }

  /// Every service that can be connected, from the plus button.
  Future<void> _toProject(Chat c) async {
    final t = T.of(context);
    final p = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(title: Text(t.moveToProject), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(context, ''), child: Text(t.noProject)),
        for (final p in w.projects) SimpleDialogOption(onPressed: () => Navigator.pop(context, p.id), child: Text(p.name)),
      ]),
    );
    if (p == null) return;
    c.project = p.isEmpty ? null : p;
    w.changed();
  }

  /// A tool that goes with the next message: picture, research, think or study from the plus button, or help from the lesson.
  String _way = '';

  (IconData, String) _wayName(T t, String way) => switch (way) {
        'picture' => (Icons.brush_outlined, t.makePicture),
        'research' => (Icons.travel_explore, t.deepResearch),
        'think' => (Icons.lightbulb_outline, t.thinkLonger),
        'help' => (Icons.help_outline, t.teachAsk),
        _ => (Icons.school_outlined, t.studyLearn),
      };

  void _pickWay(String way) {
    setState(() => _way = way);
    _messageFocus.requestFocus();
  }

  /// How the AIs write from now on. Short, normal and long are the same setting as in Settings.
  Future<void> _style() async {
    final t = T.of(context), s = w.settings;
    final now = s.style.isEmpty ? s.length : s.style;
    final to = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(title: Text(t.writingStyle), children: [
        for (final (id, words) in [('medium', t.normal), ('short', t.short), ('long', t.long), ('formal', t.styleFormal), ('friendly', t.styleFriendly), ('simple', t.styleSimple)])
          SimpleDialogOption(
            key: Key('style-$id'),
            onPressed: () => Navigator.pop(context, id),
            child: Row(children: [Expanded(child: Text(words)), if (id == now) const Icon(Icons.check)]),
          ),
      ]),
    );
    if (to == null) return;
    if (const {'short', 'medium', 'long'}.contains(to)) {
      s
        ..length = to
        ..style = '';
    } else {
      s.style = to;
    }
    w.changed();
  }

  Future<void> _connect() async {
    final kind = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(title: Text(T.of(context).connectionsTitle), children: [
        for (final (id, icon, name) in [
          ('email', Icons.mail_outline, T.of(context).email),
          for (final s in connections) (s.id, s.icon, s.name),
          ('call', Icons.video_call_outlined, T.of(context).ownCall),
          for (final s in callServices) (s.id, Icons.video_call_outlined, s.name),
        ])
          SimpleDialogOption(key: Key('connect-$id'), onPressed: () => Navigator.pop(context, id), child: Row(children: [Icon(icon), const SizedBox(width: 12), Flexible(child: Text(name))])),
      ]),
    );
    if (kind != null && mounted) _openBoard(kind);
  }

  Future<void> _use(Attachment file) async {
    // It stays in the memory until it is sent, also when its old chat is deleted meanwhile.
    try {
      await file.hold();
    } on FileLost {
      if (mounted) tell(context, T.of(context).filesLost(file.name));
      return;
    }
    if (!mounted) return file.letGo();
    setState(() => _files.add(file));
  }

  Future<void> _boardChats() async {
    if (w.busy || _private != null) return;
    final current = w.current;
    final picked = await showPanel<Chat>(context, T.of(context).recentChats, (panel) {
      final t = T.of(panel);
      return Column(mainAxisSize: MainAxisSize.min, children: [
        for (final chat in w.chats.where((c) => !c.temporary))
          ListTile(
            key: Key('boardChat-${chat.id}'),
            selected: chat == current,
            title: Text(chat.title.isEmpty ? t.newChat : _shown(chat.title)),
            onTap: () => Navigator.pop(panel, chat),
          ),
      ]);
    });
    if (!mounted || picked == null || w.busy || picked == current || w.current != current) return;
    // Words that are not sent yet are never lost without a question, and never land in another chat.
    if (_message.text.isNotEmpty || _files.isNotEmpty) {
      final t = T.of(context);
      if (!await confirm(context, '${t.delete}: ${t.yourMessage}?', t.delete)) return;
      if (!mounted || w.busy || w.current != current) return;
    }
    _endTalk();
    _message.clear();
    _files.clear();
    _way = '';
    _closeBoard();
    w.select(picked);
  }

  Future<void> _gif() async {
    final chat = w.current, alone = _private;
    final gif = await showGifPicker(context, w, privateAi: alone);
    if (gif != null && mounted && !w.busy && chat == w.current && alone == _private) _use(gif);
  }

  /// Puts the ticked project files into the message, or keeps them for several messages when they are too many for one.
  /// Nothing is sent by this.
  Future<void> _usePicks(Project project, List<ProjectPick> chosen, int room, bool Function() current) async {
    final t = T.of(context), chat = w.current;
    bool here(String name) => _files.any((f) => f.projectSource && f.name == name);
    final waiting = _review ?? const <ProjectPick>[];
    final picks = {for (final p in [...waiting, ...chosen]) if (!here(p.name)) p.name: p}.values.toList();
    if (chat == null || picks.isEmpty) return;
    if (projectPromptSize(_files) + picks.fold<int>(0, (sum, p) => sum + p.cost) > room) {
      // What is in the message already goes along with the rest.
      setState(() {
        _review = [for (final p in _pickedParts.values) if (here(p.name)) p, ...picks];
        _files.removeWhere((f) => f.projectSource && _pickedParts.containsKey(f.name));
      });
      return;
    }
    try {
      final parts = await w.projectParts(project, picks);
      if (!current() || !w.projectSourcesAllowed(chat, parts)) return;
      setState(() {
        _review = null;
        _pickedParts.addAll({for (final p in picks) p.name: p});
        _files.addAll(parts);
      });
    } catch (_) {
      if (current()) tell(context, t.projectBroken);
    }
  }

  Future<void> _attach() async {
    final t = T.of(context), visit = w.visit, chat = w.current, alone = _private;
    if (chat == null || w.busy || !w.ready) return;
    final project = w.projects.where((p) => p.id == chat.project).firstOrNull;
    bool current() => mounted && w.ready && !w.busy && w.visit == visit &&
        identical(w.current, chat) && _private == alone &&
        (project == null || (w.projects.contains(project) && chat.project == project.id));
    final room = w.projectRoom(chat, only: alone), used = projectPromptSize(_files);
    List<Attachment>? picked;
    if (project != null && project.files.isNotEmpty) {
      final chosen = await showDialog<(List<Attachment>, List<ProjectPick>)>(
        context: context,
        builder: (context) => SimpleDialog(title: Text(t.addFile), children: [
          if (project.files.any((f) => f.projectSource))
            SimpleDialogOption(
              onPressed: () async {
                final sources = await chooseProjectSources(context, project, used, room);
                if (context.mounted && sources != null) Navigator.pop(context, (const <Attachment>[], sources));
              },
              child: Text(t.projectPick),
            ),
          for (final f in project.files.where((f) => !f.projectSource))
            SimpleDialogOption(onPressed: () => Navigator.pop(context, ([f], const <ProjectPick>[])), child: Text(f.name)),
          SimpleDialogOption(
            onPressed: () async {
              final f = await chooseFile(context);
              if (context.mounted && f != null) Navigator.pop(context, ([f], const <ProjectPick>[]));
            },
            child: Text(onPhone ? t.fromPhone : t.fromComputer),
          ),
        ]),
      );
      if (chosen == null || !current()) return;
      if (chosen.$2.isNotEmpty) return _usePicks(project, chosen.$2, room, current);
      picked = chosen.$1;
    } else {
      final file = await chooseFile(context);
      if (file != null) picked = [file];
    }
    if (picked == null || !current()) return;
    final additions = picked.where((f) => !_files.any((a) => a.id == f.id || (f.projectSource && a.name == f.name))).toList();
    if (!w.projectSourcesAllowed(chat, additions)) return;
    final now = projectPromptSize([..._files, ...additions]);
    if (now > room) return tell(context, t.projectRoom('$now', '$room'));
    setState(() => _files.addAll(additions));
    if (additions.any((f) => f.size > 1024 * 1024) && chat.seats.any((s) => aiById(s.ai).own)) tell(context, t.bigFile);
  }

  Future<void> _saveProjectAnswer(Chat chat, Message answer) async {
    final visit = w.visit, t = T.of(context);
    final project = w.projects.where((p) => p.id == chat.project).firstOrNull;
    bool current() => mounted && w.ready && !w.busy && w.visit == visit &&
        identical(w.current, chat) && _private == null && chat.messages.contains(answer) &&
        answer.isAi && answer.problem == null && project != null &&
        w.projects.contains(project) && chat.project == project.id;
    if (!current() || project == null) return;
    final text = answer.text;
    final name = await askText(context, t.projectSave, start: 'answer.md', note: t.projectName, button: t.save);
    if (name == null || !current() || answer.text != text) return;
    try {
      final saved = await w.addProjectVersion(project, packProject(projectAnswer(name.trim(), text)), visit);
      if (current()) tell(context, saved ? t.saved : t.saveFailed);
    } catch (_) {
      if (current()) tell(context, t.projectName);
    }
  }

  void _openEditor([Doc? doc]) => _openBoard('editor', doc: doc);

  /// Puts an answer with the finished work and opens it there.
  void _toEditor(String text) => _openBoard('editor', doc: w.keepAnswer(w.current!, text), list: true);

  Widget _boardView(T t) {
    final b = _board!;
    final view = switch (b.kind) {
      'work' => WorkList(w, onOpen: (d) => _openBoard('editor', doc: d, list: true), onEmail: (d) => _openBoard('email', doc: d), onClose: _closeBoard, onFile: _use, onChats: _boardChats, onPictures: () => showGallery(context, w, includePrivate: false), onAdditions: () => showPlan(context, w)),
      'mixer' => MixerTool(onClose: _closeBoard),
      'audio' => SoundTool(onClose: _closeBoard),
      'video' => VideoTool(onClose: _closeBoard),
      'call' => OwnCallTool(_call, onClose: _closeBoard),
      'email' => EmailTool(
          key: ValueKey('email-${b.doc?.id}-${_answering?.to}-${_answering?.subject}'),
          onClose: _closeBoard,
          onRead: () => _openBoard('inbox'),
          to: b.doc == null ? _answering?.to ?? '' : '',
          subject: b.doc?.title ?? _answering?.subject ?? '',
          words: b.doc == null ? '' : docWords(b.doc!).trim(),
        ),
      'inbox' => InboxTool(
          account: w.mail,
          onAccount: (a) => w.mail = a,
          onRenewed: (a) {
            // Not after the user disconnected it or deleted the account.
            if (identical(w.mail, a)) w.mail = a;
          },
          onUse: _use,
          onReply: (to, subject) {
            _answering = (to: to, subject: RegExp(r'^re:', caseSensitive: false).hasMatch(subject) ? subject : 'Re: $subject');
            _openBoard('email');
          },
          onClose: _closeBoard,
        ),
      final kind when connections.any((s) => s.id == kind) => ConnectionTool(connections.firstWhere((s) => s.id == kind), key: ValueKey(kind), onClose: _closeBoard, onFile: _use),
      final kind when callServices.any((s) => s.id == kind) => CallTool(callServices.firstWhere((s) => s.id == kind), key: ValueKey(kind), onClose: _closeBoard),
      _ => EditorScreen(
          w,
          key: ValueKey('editor-${b.doc?.id}'),
          doc: b.doc,
          onTouch: _byApp ? _touchBoard : null,
          onClose: _closeBoard,
          onEmail: (d) => _openBoard('email', doc: d),
          onBack: b.list ? () => _openBoard('work') : null,
          toChat: (text) {
            _message.text = '${_message.text}${_message.text.isEmpty ? '' : '\n'}$text';
            _messageFocus.requestFocus();
          },
        ),
    };
    return Listener(
      key: const Key('board'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: _byApp ? (_) => _touchBoard() : null,
      onPointerMove: _byApp ? (_) => _touchBoard() : null,
      onPointerSignal: _byApp ? (_) => _touchBoard() : null,
      child: Column(children: [
        Expanded(child: view),
        if (_closing)
          Material(
            color: warmColor(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                Semantics(liveRegion: true, child: Text(t.closingSoon)),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  FilledButton(key: const Key('keepOpen'), onPressed: _keepBoard, child: Text(t.keepOpen)),
                  TextButton(key: const Key('closeNow'), onPressed: _closeBoard, child: Text(t.close)),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([w, speech.speaking]),
        builder: (context, _) {
          final t = T.of(context);
          if (!w.ready) return Scaffold(body: Center(child: Text(t.loading)));
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(1) * w.settings.textSize),
            ),
            child: LayoutBuilder(builder: (context, box) {
              // Three sections, as on the approved home page, on computers and on tablets held sideways.
              final wide = box.maxWidth >= 1080 || (box.maxWidth >= 900 && box.maxHeight >= 500);
              // With the keyboard open on a phone, what is left goes to the chat.
              final left = box.maxHeight - MediaQuery.viewInsetsOf(context).bottom;
              final tight = left < 420;
              // Too small to show everything, so one screen shows at a time.
              final one = !wide && (box.maxHeight < 700 || box.maxWidth < 380);
              final table = one && _tableOpen;
              _wide = wide;
              final board = _board != null;
              final leftWidth = box.maxWidth >= 1240 ? 280.0 : (box.maxWidth * .22).clamp(200.0, 280.0);
              final rightWidth = box.maxWidth >= 1240 ? 300.0 : (box.maxWidth * .22).clamp(200.0, 300.0);
              // An open board needs the room of the menu on a tablet.
              final menu = wide && !(board && box.maxWidth < 1080);
              final beside = menu ? leftWidth + 1 : 0.0;
              final boardWidth = ((box.maxWidth - beside) * .46).clamp(380.0, 760.0);
              _side = wide;
              final work = _side && !board && !_workShut && _private == null;
              return PopScope(
                // The phone's own Back button closes the open screen before it leaves the app.
                canPop: !((board && !wide) || _private != null || (one && (_tableOpen || _window != null))),
                onPopInvokedWithResult: (left, _) {
                  if (left) return;
                  if (_board != null && !wide) {
                    _closeBoard();
                  } else if (_private != null) {
                    _openPrivate(null);
                  } else if (_tableOpen) {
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
                    setState(() => _finding = true);
                    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
                  },
                  const SingleActivator(LogicalKeyboardKey.escape): () => w.busy ? w.stop() : speech.stop(),
                },
                child: Scaffold(
                  key: _frame,
                  appBar: wide || left < 260 ? null : _bar(t, one, tight && box.maxWidth >= 560, box.maxWidth),
                  drawer: wide ? null : Drawer(child: SafeArea(child: _left(context, t, drawer: true))),
                  body: SafeArea(top: wide || left < 260, bottom: false, child: Column(children: [
                    if (w.damaged) Padding(padding: const EdgeInsets.all(8), child: Note(t.damaged, icon: Icons.warning_amber)),
                    Expanded(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (menu) ...[
                          SizedBox(width: leftWidth, child: Material(color: Theme.of(context).colorScheme.surface, child: _left(context, t))),
                          const VerticalDivider(width: 1),
                        ],
                        if (wide || !board)
                          Expanded(
                            child: table
                                ? _tableScreen(context, t, box.biggest)
                                : _private != null
                                    ? _privateScreen(context, t, _private!, left)
                                    : _middle(context, t, wide, left, one, wide ? box.maxWidth - beside - (board ? boardWidth + 1 : work ? rightWidth + 1 : 0) : box.maxWidth),
                          ),
                        if (work) ...[
                          const VerticalDivider(width: 1),
                          SizedBox(width: rightWidth, child: WorkList(w, onOpen: (d) => _openBoard('editor', doc: d, list: true), onEmail: (d) => _openBoard('email', doc: d), onClose: () => setState(() => _workShut = true), onFile: _use, onChats: _boardChats, onPictures: () => showGallery(context, w, includePrivate: false), onAdditions: () => showPlan(context, w))),
                        ],
                        if (board && wide) ...[const VerticalDivider(width: 1), SizedBox(width: boardWidth, child: _boardView(t))],
                        if (board && !wide) Expanded(child: _boardView(t)),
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
  Widget _account(T t) => IconButton(key: const Key('account'), tooltip: t.accountTitle, icon: const Icon(Icons.person_outline), onPressed: widget.onAccount);

  PreferredSizeWidget _bar(T t, bool one, bool sideways, double width) => AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        // On the narrowest phones the account is at the top of the menu, so the name keeps its room.
        leadingWidth: width >= 400 ? 96 : null,
        leading: Row(children: [
          if (width >= 400) _account(t),
          IconButton(tooltip: t.yourChats, icon: const Icon(Icons.menu), onPressed: () => _frame.currentState?.openDrawer()),
        ]),
        titleSpacing: 0,
        title: _name,
        actions: [
          // Sideways there is no room for the line under this bar, so its buttons move up here.
          if (one && sideways) ...[
            IconButton(tooltip: t.discussion, icon: const Icon(Icons.tune), onPressed: _options),
            IconButton(tooltip: t.sharedPlan, icon: const Icon(Icons.checklist), onPressed: () => showPlan(context, w)),
            _workButton(t),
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
          ConstrainedBox(constraints: BoxConstraints(maxWidth: width * .36), child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: _faces())),
          const SizedBox(width: 8),
        ],
      );

  /// True when there is room for the finished work beside the table.
  bool _side = false;

  Widget _workButton(T t) => IconButton(
        key: const Key('work'),
        tooltip: t.finishedWork,
        icon: const Icon(Icons.inventory_2_outlined),
        onPressed: () {
          if (_side && _board == null) return setState(() => _workShut = !_workShut);
          _board?.kind == 'work' ? _closeBoard() : _openBoard('work');
        },
      );

  /// A small face for each AI at the table, on its own color. Tapping one opens that AI's conversation.
  Widget _faces() => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final seat in w.current!.inOrder)
          Tooltip(
            message: aiById(seat.ai).name,
            child: Semantics(
              button: true,
              label: aiById(seat.ai).name,
              child: InkWell(
                key: Key('face-${seat.ai}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => _tapWindow(seat.ai),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7), child: AiFace(seat.ai, Color(palette[w.placeOf(seat.ai)]))),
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
              speaking: speech.speaking.value,
              onYou: () {
                _showTable(false);
                WidgetsBinding.instance.addPostFrameCallback((_) => _messageFocus.requestFocus());
              },
              seating: Seating.screen),
        ],
      );

  // --- Left: the menu, the Round Table and the chats ---

  /// True while the user looks for a chat.
  bool _finding = false;

  /// Carl's folders, Dec 29, 2026: closed they show only their titles, and one at a time is open. The AIs come first.
  /// A folder takes their place, and when it is closed or left alone for a while, the AIs are back.
  String _folder = 'table';
  Timer? _backToAis;
  final _menuScroll = ScrollController();

  void _openFolder(String key) {
    setState(() => _folder = _folder != key
        ? key
        : key == 'table'
            ? ''
            : 'table');
    _touchFolder();
  }

  /// The user is busy in the menu, so the wait starts again. It is as long as the one for the windows the app opens.
  void _touchFolder() {
    _backToAis?.cancel();
    if (_folder == 'table') return;
    _backToAis = Timer(Duration(seconds: w.settings.closeAfter), () {
      if (!mounted) return;
      // Someone who had scrolled down in a long folder would not see that the AIs are back, so the menu goes back up too.
      for (final p in _menuScroll.positions) {
        p.jumpTo(p.minScrollExtent);
      }
      setState(() => _folder = 'table');
    });
  }

  /// The AIs whose buttons are showing.
  final _unfolded = <String>{};

  Widget _left(BuildContext context, T t, {bool drawer = false}) {
    final c = w.current!;
    final dark = Theme.of(context).brightness == Brightness.dark;
    void leave() {
      if (drawer) _frame.currentState?.closeDrawer();
    }

    // Windows open over the main screen, because the sliding menu is gone by then.
    // Close together on a computer, as on the approved home page. Fingers get more room.
    final near = drawer || onPhone ? VisualDensity.standard : const VisualDensity(vertical: -3);
    Widget item(IconData icon, String words, VoidCallback? go, {String? key, double indent = 0}) => ListTile(
          key: key == null ? null : Key(key),
          dense: true,
          visualDensity: near,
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
    Widget fold(String key, IconData icon, Widget title) => ListTile(
          key: Key(key),
          dense: true,
          visualDensity: near,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          horizontalTitleGap: 12,
          leading: Icon(icon, size: 22),
          title: title,
          trailing: Icon(_folder == key ? Icons.expand_less : Icons.expand_more),
          onTap: () => _openFolder(key),
        );
    final home = this.context;
    Widget chatRow(Chat c) => ListTile(
          selected: c == w.current,
          dense: true,
          visualDensity: near,
          contentPadding: const EdgeInsetsDirectional.only(start: 24, end: 4),
          selectedColor: Theme.of(context).colorScheme.onSurface,
          selectedTileColor: dark ? Theme.of(context).colorScheme.surfaceContainerHighest : const Color(0xFFEBE6E2),
          leading: c.pinned ? const Icon(Icons.push_pin_outlined, size: 18) : null,
          title: Text(c.title.isEmpty ? t.newChat : _shown(c.title), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: c.temporary ? Text(t.temporary) : null,
          onTap: () {
            w.select(c);
            leave();
          },
          trailing: _chatMenu(context, t, c),
        );

    return Listener(onPointerDown: (_) => _touchFolder(), onPointerMove: (_) => _touchFolder(), onPointerSignal: (_) => _touchFolder(), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(controller: _menuScroll, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 14, 0),
              child: Row(children: [_account(t), const SizedBox(width: 4), if (!drawer) Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: _name))]),
            ),
            item(Icons.add, t.newChat, w.busy ? null : w.newChat, key: 'newChat'),
            item(Icons.visibility_off_outlined, t.temporaryChat, w.busy ? null : () => w.newChat(temporary: true)),
            item(Icons.folder_outlined, t.projects, () => showProjects(home, w, openDoc: _openEditor)),
            // Carl, Jan 1, 2027: each project has a line of its own, one tap away.
            for (final p in w.projects) item(Icons.folder_open, p.name, () => showProjects(home, w, openDoc: _openEditor, only: p.id), key: 'project-${p.id}', indent: 14),
            item(Icons.local_library_outlined, t.gallery, () => showGallery(home, w, onDoc: (d) => _openBoard('editor', doc: d, list: true)), key: 'gallery'),
            item(Icons.event_repeat_outlined, t.scheduled, () => showScheduled(home, w), key: 'scheduled'),
            item(Icons.inventory_2_outlined, t.finishedWork, () => _side && _board == null ? setState(() => _workShut = false) : _openBoard('work'), key: 'workMenu'),
            fold('attachments', Icons.extension_outlined, Text(t.attachments, style: const TextStyle(fontSize: 15))),
            if (_folder == 'attachments')
              for (final (icon, words, kind) in [
                (Icons.edit_outlined, t.writingEditor, 'editor'),
                (Icons.tune, t.mixer, 'mixer'),
                (Icons.graphic_eq, t.audioEditor, 'audio'),
                (Icons.movie_outlined, t.videoEditor, 'video'),
                (Icons.mail_outline, t.email, 'email'),
                for (final s in connections) (s.icon, s.name, s.id),
                (Icons.video_call_outlined, t.ownCall, 'call'),
                for (final s in callServices) (Icons.video_call_outlined, s.name, s.id),
              ])
                item(icon, words, () => _openBoard(kind), key: 'tool-$kind', indent: 14),
            fold('more', Icons.more_horiz, Text(t.more, style: const TextStyle(fontSize: 15))),
            if (_folder == 'more') ...[
              item(Icons.smart_toy_outlined, t.ais, () => showPicker(home, w, showPaid: true), key: 'ais', indent: 14),
              item(Icons.palette_outlined, t.colorsTitle, () => showColorPage(home, w), key: 'colorPage', indent: 14),
              item(Icons.savings_outlined, t.finances, () => showFinances(home, w), key: 'finances', indent: 14),
              item(Icons.code, t.devTools, () => showDeveloperTools(home), key: 'devTools', indent: 14),
              item(dark ? Icons.light_mode : Icons.dark_mode, t.lightDark, () => widget.session.setTheme(dark ? ThemeMode.light : ThemeMode.dark), indent: 14),
              item(Icons.settings_outlined, t.settings, () => showSettings(home, w, widget.session, speech, onAccount: widget.onAccount), key: 'settings', indent: 14),
              item(Icons.workspace_premium_outlined, t.viewPlans, () => showUpgrade(home, w), key: 'plans', indent: 14),
              item(Icons.help_outline, t.help, () => _openHelp(home), key: 'help', indent: 14),
              if (w.practice) item(Icons.science_outlined, t.testTools, () => showTestTools(home, w), key: 'testTools', indent: 14),
              if (madeOn.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 4, 14, 8),
                  child: Text(madeOn, key: const Key('madeOn'), textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
            const Divider(height: 12),
            fold('table', Icons.person_outline, Text('${t.roundTable} · ${c.seats.length} / ${w.seatLimit}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
            if (_folder == 'table')
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Gap(space: 8, [
                  _person(context, t),
                  for (final seat in c.inOrder) _seat(context, t, c, seat, leave),
                  // An AI that left keeps its private conversation.
                  for (final ai in c.privates.keys.where((a) => c.privates[a]!.isNotEmpty && !c.seats.any((s) => s.ai == a)))
                    OutlinedButton.icon(
                      onPressed: () {
                        leave();
                        _openPrivate(ai);
                      },
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: Text(t.privateWith(aiById(ai).name), textAlign: TextAlign.center),
                    ),
                  FilledButton.tonal(
                      key: const Key('teamJobMenu'),
                      onPressed: w.busy || (c.team?.going ?? false)
                          ? null
                          : () {
                              leave();
                              _openPrivate(null);
                              w.startTeam();
                            },
                      child: Text(t.teamJob, textAlign: TextAlign.center)),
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
                Row(children: [
                  Expanded(child: heading(context, t.recentChats)),
                  IconButton(key: const Key('findChat'), tooltip: t.searchChats, visualDensity: near, icon: const Icon(Icons.search, size: 20), onPressed: () => setState(() {
                    _finding = !_finding;
                    if (!_finding) _search.clear();
                  })),
                ]),
                if (_finding) TextField(
                  key: const Key('search'),
                  controller: _search,
                  focusNode: _searchFocus,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: t.searchChats, isDense: true, prefixIcon: const Icon(Icons.search)),
                ),
              ]),
            ),
          ]),
          ..._chats(t, chatRow),
          if (_search.text.trim().isEmpty && w.chats.length > _newest)
            item(Icons.unfold_more, t.showAll, () => showGallery(home, w, part: 'chats', onDoc: (d) => _openBoard('editor', doc: d, list: true)), key: 'allChats'),
        ]),
      ),
    ]));
  }

  /// The menu shows this many chats. All of them are in the Library.
  static const _newest = 10;

  /// The pinned chats, the user's own sections, the newest ones, and the temporary ones, which the Library does not have. A search looks through all of them.
  List<Widget> _chats(T t, Widget Function(Chat) row) {
    final found = w.search(_search.text);
    if (_search.text.trim().isNotEmpty) return [for (final c in found) row(c)];
    final sections = {for (final c in found) if (!c.pinned && c.section.isNotEmpty) c.section}.toList()..sort();
    final rest = [for (final c in found) if (!c.pinned && c.section.isEmpty) c];
    return [
      for (final c in found) if (c.pinned) row(c),
      for (final name in sections) ...[
        Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 2), child: Text(name, style: soft(context)?.copyWith(fontWeight: FontWeight.bold))),
        for (final c in found) if (!c.pinned && c.section == name) row(c),
      ],
      if (sections.isNotEmpty) const Divider(height: 12),
      // The open chat always shows, also when it is an old one.
      for (final (i, c) in rest.indexed) if (i < _newest || c == w.current || c.temporary) row(c),
    ];
  }

  BoxDecoration _box(BuildContext context, Color fill) =>
      BoxDecoration(color: fill, borderRadius: BorderRadius.circular(14), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant));

  /// The user is the host and cannot be removed.
  Widget _person(BuildContext context, T t) => Container(
        key: const Key('host'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: _box(context, Colors.white),
        child: Text('${t.you} · ${t.host}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
      );

  /// Tapping an AI's name shows its four buttons, its bots, and what else can be changed about it.
  Widget _seat(BuildContext context, T t, Chat c, Seat seat, VoidCallback leave) {
    final fill = Color(palette[w.placeOf(seat.ai)]);
    final ink = onColor(fill);
    final name = aiById(seat.ai).name;
    final open = _unfolded.contains(seat.ai);
    return Material(
      color: fill,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: InkWell(
              key: Key('seat-${seat.ai}'),
              onTap: () => setState(() => open ? _unfolded.remove(seat.ai) : _unfolded.add(seat.ai)),
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, c.seats.length > 3 ? 6 : 10, 4, c.seats.length > 3 ? 6 : 10),
                child: Row(children: [
                  Expanded(
                    child: Text('$name', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: seatFont(14, c.seats.length))),
                  ),
                ]),
              ),
            ),
          ),
          SiteLink(aiById(seat.ai), key: Key('site-${seat.ai}'), ink: ink),
          IconButton(
              key: Key('remove-${seat.ai}'),
              tooltip: '${t.remove} $name',
              icon: Icon(Icons.close, color: ink),
              onPressed: w.busy ? null : () => w.toggleAi(c, seat.ai),
            ),
        ]),
        if (open)
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AiButtons(w, seat.ai, onPrivate: () {
                  leave();
                  _openPrivate(seat.ai);
                }),
                if (seat.job.trim().isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Text(seat.job.trim(), maxLines: 3, overflow: TextOverflow.ellipsis, style: soft(context))),
                BotList(w, seat.ai),
                const Divider(height: 12),
                Wrap(children: [
                  TextButton(key: Key('replace-${seat.ai}'), onPressed: w.busy ? null : () => showReplace(this.context, w, seat.ai), child: Text(t.replace)),
                  TextButton(key: Key('color-${seat.ai}'), onPressed: () => showColors(this.context, w, seat.ai), child: Text(t.color)),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }

  /// Only the words, only the pictures, or everything in one file. The space the file takes up shows before anything is saved.
  Future<void> _copyChat(Chat c) async {
    final t = T.of(context);
    final title = c.title.isEmpty ? 'CollabRater' : c.title;
    final blocks = blocksFromMessages(title, c.messages, t.you, (m) => _title(t, m), fillOf: _fillOf);
    final cover = legalCover(context);
    final files = [for (final m in c.messages) ...m.files], mine = w.visit;
    final (all, pictures) = await Attachment.open(
        files,
        without: true,
        () async => (
              zipChat(title, blocks, c.messages, [for (final d in w.docs) if (d.chat == c.id) d], untitled: t.untitled, cover: cover),
              zipPictures(c.messages, untitled: t.untitled),
            ));
    if (!mounted || w.visit != mine) return;
    final lost = lostWords(t, files);
    Widget choice(BuildContext context, String id, String words) =>
        SimpleDialogOption(key: Key('copy-$id'), onPressed: () => Navigator.pop(context, id), child: Text(words));
    final pick = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(title: Text(t.copyChat), children: [
        choice(context, 'words', t.copyWords),
        if (pictures.isNotEmpty) choice(context, 'pictures', '${t.copyPictures} (${sizeWords(pictures.length)})'),
        choice(context, 'all', t.copyAll),
        Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(t.copySpace(sizeWords(all.length)), key: const Key('copySpace'))),
        if (lost.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(lost, key: const Key('copyLost'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
      ]),
    );
    if (pick == null || !mounted || w.visit != mine) return;
    var words = '';
    if (pick != 'words') {
      try {
        if (!await saveFile('$title.zip', pick == 'all' ? all : pictures)) return;
        words = savedWords(t);
      } catch (_) {
        words = t.saveFailed;
      }
    } else {
      final text = blocksToText(blocks);
      words = t.chatTooLong;
      if (text.length <= mostToCopy) {
        try {
          await copyText(text);
          words = t.chatCopied;
        } on PlatformException {
          // The device would not take it.
        }
      }
    }
    if (mounted) tell(context, words);
  }

  Widget _chatMenu(BuildContext context, T t, Chat c) => PopupMenuButton<String>(
        tooltip: t.chatOptions,
        onSelected: (v) async {
          switch (v) {
            case 'pin':
              c.pinned = !c.pinned;
              w.changed(now: true);
            case 'rename':
              final name = await askText(context, t.rename, start: c.title);
              if (name != null) w.renameChat(c, name);
            case 'move':
              await _toProject(c);
            case 'section':
              final name = await askText(context, t.toSection, start: c.section, note: t.sectionName);
              if (name != null) {
                c.section = name.trim();
                w.changed(now: true);
              }
            case 'word' || 'pdf':
              await exportBlocks(context, c.title.isEmpty ? 'CollabRater' : c.title,
                  blocksFromMessages(c.title, c.messages, t.you, (m) => _title(t, m), fillOf: _fillOf), pdf: v == 'pdf');
            case 'copy':
              await _copyChat(c);
            case 'delete':
              if (await confirm(context, t.deleteChatQuestion, t.delete)) w.deleteChat(c);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(key: const Key('pin'), value: 'pin', child: Text(c.pinned ? t.unpin : t.pin)),
          PopupMenuItem(value: 'rename', child: Text(t.rename)),
          PopupMenuItem(value: 'move', child: Text(t.moveToProject)),
          PopupMenuItem(key: const Key('toSection'), value: 'section', child: Text(t.toSection)),
          PopupMenuItem(key: const Key('copyChat'), value: 'copy', child: Text(t.copyChat)),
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

  /// A screen for the user and one AI. The other AIs never receive what is said here.
  Widget _privateScreen(BuildContext context, T t, String ai, double left) {
    final c = w.current!;
    final fill = Color(palette[w.placeOf(ai)]);
    final ink = onColor(fill);
    final name = aiById(ai).name;
    final tight = left < 420;
    // On a short phone the buttons scroll with the conversation. In some languages they need three rows.
    final pinned = left >= 560;
    final said = c.privates[ai] ?? const <Message>[];
    return Column(key: const Key('privateScreen'), children: [
      Material(
        color: fill,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.lock, color: ink, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(t.privateWith(name), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontWeight: FontWeight.bold, fontSize: 17))),
              if (!pinned) IconButton(tooltip: t.closePrivate, icon: Icon(Icons.lock_open, color: ink), onPressed: w.busy ? null : () => _openPrivate(null)),
            ]),
            if (pinned) AiButtons(w, ai, private: true, ink: ink, onPrivate: () => _openPrivate(null)),
          ]),
        ),
      ),
      Expanded(
        child: ListView(
          key: PageStorageKey('private-$ai'),
          controller: _scroll,
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Gap(space: 14, [
                  if (!pinned) AiButtons(w, ai, private: true, onPrivate: () => _openPrivate(null)),
                  Note(t.privateNote(name), icon: Icons.lock_outline),
                  Card.outlined(margin: EdgeInsets.zero, child: Padding(padding: const EdgeInsets.all(8), child: BotList(w, ai, open: true, giveJobs: true))),
                  for (final m in said) _bubble(context, t, c, m, alone: true),
                  if (w.live case final m? when w.alone == ai && m.text.isNotEmpty) _bubble(context, t, c, m, done: false, alone: true),
                  if (w.busy) _Thinking(w.thinking == null || w.checking ? t.checking : t.isThinking(aiById(w.thinking!).name), w.cents),
                  ValueListenableBuilder(valueListenable: insideVoice.getting, builder: (context, now, _) => now == null ? const SizedBox() : _getting(t, now)),
                  if (w.blockedBy case final why?) _blocked(context, t, why),
                  if (c.crisis) CrisisCard(w.country),
                ]),
              ),
            ),
          ],
        ),
      ),
      Material(color: Theme.of(context).colorScheme.surface, child: SafeArea(top: false, child: Padding(padding: EdgeInsets.all(tight ? 6 : 12), child: _composer(context, t, c, tight)))),
    ]);
  }

  Widget _middle(BuildContext context, T t, bool wide, double left, bool one, double width) {
    // Beside an open board there may be less room than the screen has.
    final roomy = wide && width >= 480;
    final tight = left < 420;
    // On a small phone the ad scrolls with the chat, so the chat keeps its room.
    final small = left < 820;
    final c = w.current!;
    final seat = c.seats.indexWhere((s) => s.ai == _window);
    final window = seat < 0 ? null : _window;
    bool here(Message m) => window == null || m.who == window || m.who == 'user';
    final waiting = c.messages.expand((m) => m.proposals).where((p) => p.status == 'pending').length;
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
          IconButton(
            key: const Key('plan'),
            tooltip: t.sharedPlan,
            icon: Badge(isLabelVisible: waiting > 0, label: Text('$waiting'), child: const Icon(Icons.checklist)),
            onPressed: () => showPlan(context, w),
          ),
          _workButton(t),
          if (roomy) ...[const SizedBox(width: 12), _faces()],
        ]),
      ),
      // With a keyboard open, or a crisis line on a small screen, the room goes to the chat.
      // A small screen has another screen for the windows.
      if (!one && !tight && !(c.crisis && small))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AiWindows(w, open: window, room: left, shown: _shown, left: _left24(t), onTap: _tapWindow, onYou: _messageFocus.requestFocus, speaking: speech.speaking.value,
              // Tablets have room for the table too, upright and sideways, not only computers.
              seating: width >= (wide ? 440 : 640) && left >= (wide ? 500 : 640) ? Seating.table : Seating.row),
        ),
      if (window != null) _windowTop(context, t, c, window, room: left >= 560),
      Expanded(
        child: SelectionContainer.disabled(
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) {
              if (n.metrics.axis != Axis.vertical || n.depth != 0) return false;
              if ((n.scrollDelta ?? 0) < 0) _stick = false;
              if (n.metrics.pixels < 300 && (n.scrollDelta ?? 0) < 0) _showOlder(n.metrics);
              final far = n.metrics.maxScrollExtent - n.metrics.pixels > 400;
              if (far != _far) setState(() => _far = far);
              return false;
            },
            child: Stack(children: [
            LayoutBuilder(builder: (context, room) => ListView(
            // Remembers its place while another screen is showing.
            key: const PageStorageKey('conversation'),
            controller: _scroll,
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: Container(
                  // A short conversation stands right above the message box, as on the approved home page.
                  constraints: BoxConstraints(maxWidth: wide ? 640 : 820, minHeight: c.messages.isEmpty ? 0 : max(0, room.maxHeight - 32)),
                  alignment: c.messages.isEmpty ? null : Alignment.bottomCenter,
                  child: Gap(space: 12, [
                    if (c.temporary) Note(t.temporaryNote, icon: Icons.visibility_off_outlined),
                    // The app asks by itself when too many colors look alike.
                    if (w.alikeAis case final alike when alike.isNotEmpty)
                      Note(t.colorsAlike, key: const Key('colorsAlike'), icon: Icons.palette_outlined, action: Wrap(spacing: 8, children: [
                        for (final ai in alike)
                          TextButton(key: Key('forNow-$ai'), onPressed: () => showColors(this.context, w, ai, forNow: true), child: Text(aiById(ai).name)),
                      ])),
                    if (window != null && !c.messages.any((m) => m.who == window))
                      Text(t.goodFor(aiById(window).good.map((g) => goodWord(t, g)).join(', '))),
                    if (c.messages.isEmpty && window == null) ...[
                      Text(t.whatShouldTheyWorkOn, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                      if (one && onPhone && MediaQuery.orientationOf(context) == Orientation.landscape) Note(t.holdUpright, icon: Icons.stay_current_portrait),
                      if (!w.paid) Note('${_left24(t)}\n${t.freeTip}', icon: Icons.schedule),
                      Text(t.howTo, style: const TextStyle(fontSize: 16, height: 1.6)),
                      Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(key: const Key('openField'), icon: const Icon(Icons.groups_outlined), onPressed: w.busy ? null : () => showPicker(this.context, w), label: Text(t.chooseAis))),
                    ],
                    for (final m in _recent(c.messages.where(here).toList())) _bubble(context, t, c, m),
                    if (w.live case final m? when w.alone == null && m.text.isNotEmpty && here(m)) _bubble(context, t, c, m, done: false),
                    if (w.busy && w.alone == null) _Thinking(w.thinking == null || w.checking ? t.checking : t.isThinking(aiById(w.thinking!).name), w.cents),
                    if (window == null && c.team != null && !c.team!.asking && c.team!.step != 'ready') TeamCard(w, c),
                    ValueListenableBuilder(valueListenable: insideVoice.getting, builder: (context, now, _) => now == null ? const SizedBox() : _getting(t, now)),
                    if (w.blockedBy case final why?) _blocked(context, t, why),
                    // With a phone's keyboard open there is no room below, so the help line moves into the chat.
                    if (c.crisis && tight) CrisisCard(w.country),
                  ]),
                ),
              ),
            ],
          )),
            if (_far && c.messages.isNotEmpty)
              PositionedDirectional(
                end: 16,
                bottom: 10,
                child: IconButton.filledTonal(key: const Key('toNewest'), tooltip: t.toNewest, icon: const Icon(Icons.arrow_downward), onPressed: () {
                  _stick = true;
                  _follow();
                }),
              ),
            ]),
          ),
        ),
      ),
      if (c.crisis && !tight) Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: CrisisCard(w.country)),
      // The same ground as the conversation, as on the approved home page.
      SafeArea(top: false, child: Padding(padding: tight ? const EdgeInsets.all(6) : const EdgeInsets.fromLTRB(16, 4, 16, 12), child: _composer(context, t, c, tight))),
    ]);
  }

  /// The top of an open window. Tapping it closes the window again.
  Widget _windowTop(BuildContext context, T t, Chat c, String ai, {required bool room}) {
    final fill = Color(palette[w.placeOf(ai)]);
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
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              SeatMark(aiById(ai).name, color, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${aiById(ai).name}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              IconButton(key: const Key('closeWindow'), tooltip: t.close, icon: Icon(Icons.close_fullscreen, color: color), onPressed: () => _tapWindow(ai)),
            ]),
            if (room) AiButtons(w, ai, ink: color, onPrivate: () => _openPrivate(ai)),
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
        'dispatcher' => t.dispatcherShort,
        'filter' => '${t.filter} · ${m.name}',
        _ => m.name,
      };

  /// The user's own message that shows its buttons. Tapping it shows them, tapping again hides them.
  Message? _tapped;

  /// The small words under a message. They start where the message starts.
  Widget _under(BuildContext context, Color ink, List<Widget> buttons) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: ink,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            minimumSize: Size(44, onPhone ? 44 : 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: theme.textTheme.labelLarge?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      child: Transform.translate(offset: Offset(Directionality.of(context) == TextDirection.rtl ? 9 : -9, 0), child: Wrap(children: buttons)),
    );
  }

  Widget _bubble(BuildContext context, T t, Chat c, Message m, {bool done = true, bool alone = false}) {
    final colors = Theme.of(context).colorScheme;
    final when = whenWords(context, m.time);
    Future<void> share() async {
      if (!await confirm(this.context, t.shareQuestion, t.share)) return;
      w.share(c, m);
      if (mounted) tell(this.context, t.shared);
    }

    if (m.who == 'notice') {
      return switch (m.problem) {
        'joined' => Text(t.joinedTable(m.name), textAlign: TextAlign.center, style: soft(context)),
        'left' => Text(t.leftTable(m.name), textAlign: TextAlign.center, style: soft(context)),
        'partial' => Text(t.partial(m.name), textAlign: TextAlign.center, style: soft(context)),
        _ => Note(t.switched(m.name, m.text), icon: Icons.swap_horiz),
      };
    }
    if (m.who == 'user') {
      void flip() => setState(() => _tapped = _tapped == m ? null : m);
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: GestureDetector(onTap: flip, child: Container(
          key: Key('mine-${c.messages.indexOf(m)}'),
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.fromLTRB(15, 11, 15, 11),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: colors.outlineVariant)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(t.you, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16)),
              if (when.isNotEmpty) Text(when, style: const TextStyle(color: Colors.black87, fontSize: 12)),
            ]),
            const SizedBox(height: 4),
            if (m.text.isNotEmpty) SelectableText(_shown(m.text), onTap: flip, style: const TextStyle(color: Colors.black, height: 1.45)),
            for (final f in m.files) Text('📎 ${f.name}', style: const TextStyle(color: Colors.black)),
            if (alone || _tapped == m) _under(context, Colors.black, [
              if (alone) TextButton(onPressed: share, child: Text(t.share)),
              if (m.text.isNotEmpty) CopyButton(m.text),
              if (!alone && m.text.isNotEmpty)
                TextButton(
                  key: Key('askAgain-${c.messages.indexOf(m)}'),
                  onPressed: () {
                    _message.text = m.text;
                    _messageFocus.requestFocus();
                  },
                  child: Text(t.askAgain),
                ),
            ]),
          ]),
        )),
      );
    }
    // The watchdog, the combined answer and the code review speak for the whole team, so they have no color of their own.
    final own = !const {'watchdog', 'combined', 'review', 'dispatcher', 'filter'}.contains(m.who);
    if (m.who == 'dispatcher') {
      final doc = m.problem == 'ready' ? w.docs.where((d) => d.id == m.text).firstOrNull : null;
      return Note('${t.dispatcherShort}\n${dispatcherWords(t, w, m)}',
          icon: m.problem == 'ready' ? Icons.inventory_2_outlined : Icons.assignment_ind_outlined,
          color: colors.surface,
          action: doc == null ? null : FilledButton(key: Key('openWork-${doc.id}'), onPressed: () => _openBoard('editor', doc: doc, list: true), child: Text(t.open)));
    }
    final fill = Color(palette[w.placeOfMessage(m)]);
    final color = own ? onColor(fill) : colors.primary;
    return Container(
      margin: MediaQuery.sizeOf(context).width >= 640 ? const EdgeInsetsDirectional.only(end: 72) : null,
      decoration: BoxDecoration(
        color: own ? fill : const {'watchdog', 'filter'}.contains(m.who) ? warmColor(context) : colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!own) Container(width: 4, color: color),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 11, 15, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(
                    _title(t, m),
                    style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 16),
                  ),
                  // The Watchdog is a job, so its box says which AI did it.
                  if (m.who == 'watchdog' && m.name.isNotEmpty) Text(t.checkedBy(m.name), style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
                  if (when.isNotEmpty) Text(when, style: TextStyle(color: own ? color : colors.onSurfaceVariant, fontSize: 12)),
                ]),
                const SizedBox(height: 4),
                if (m.problem case final p?) ...[
                  Text(p == 'clear' ? t.filterClear : problemWords(t, p, m.name), style: own ? TextStyle(color: color) : null),
                  // Nobody could check this answer, so it is hidden until someone can.
                  if (w.canCheck(m))
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: inked(context, color, TextButton(key: const Key('checkAgain'), onPressed: w.busy ? null : () => w.checkAgain(c, m), child: Text(t.checkAgain))),
                    ),
                  // Another AI takes over only when the user says so.
                  if (!alone && c.seats.any((s) => s.ai == m.who) && const {'limit', 'offline', 'failed', 'no_credit', 'bad_key', 'needs_key', 'not_open', 'gone', 'unclear'}.contains(p))
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: inked(context, color, TextButton(key: Key('offerReplace-${m.who}'), onPressed: w.busy ? null : () => showReplace(this.context, w, m.who), child: Text(t.replace))),
                    ),
                  if (p == 'limit' && !w.hasKey(m.who) && !aiById(m.who).own)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: inked(context, color, TextButton(onPressed: () => showKeys(context, w), child: Text(t.addOwnKey))),
                    ),
                ],
                for (final f in m.files.where((f) => f.made)) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 420),
                      child: PictureOf(f, fit: BoxFit.contain, damaged: Text(t.fileDamaged, style: TextStyle(color: color))),
                    ),
                  ),
                  inked(context, color, Wrap(children: [
                    TextButton.icon(
                      key: const Key('savePicture'),
                      onPressed: () => savePicture(context, f),
                      icon: const Icon(Icons.download, size: 18),
                      label: Text(t.download),
                    ),
                    TextButton(onPressed: () => _use(f), child: Text(t.useFile)),
                  ])),
                ],
                if (m.text.isNotEmpty) RichWords(_shown(m.text), color: own ? color : null),
                for (final s in m.sources)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: inked(context, color, TextButton.icon(
                      onPressed: () => openSite(context, s.url),
                      icon: const Icon(Icons.link, size: 18),
                      label: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    )),
                  ),
                if (done && m.bare) Text(t.noSource, key: Key('noSource-${m.who}'), style: soft(context)?.copyWith(color: color, fontStyle: FontStyle.italic)),
                for (final p in m.proposals) ProposalCard(w, c, p),
                if (done && m.text.isNotEmpty)
                  _under(context, color, [
                    if (!alone && m.problem == null && c.seats.any((s) => s.ai == m.who)) ...[
                      TextButton(key: Key('askBack-${m.who}'), onPressed: w.busy ? null : () => _askBack(m.who), child: Text(t.askBack(m.name))),
                      m.accepted
                          ? TextButton.icon(key: Key('accept-${m.who}'), onPressed: () => w.accept(c, m), icon: const Icon(Icons.check_circle, size: 18), label: Text(t.acceptedIt))
                          : TextButton(key: Key('accept-${m.who}'), onPressed: () => w.accept(c, m), child: Text(t.acceptIt)),
                    ],
                    if (speech.works) TextButton(onPressed: () => _read([m]), child: Text(t.listen)),
                    TextButton(onPressed: () => _toEditor(m.text), child: Text(t.toEditor)),
                    if (!alone && m.isAi && m.problem == null && c.project != null && w.projects.any((p) => p.id == c.project))
                      TextButton(key: Key('project-save-answer-${m.id}'), onPressed: w.busy ? null : () => _saveProjectAnswer(c, m),
                          child: Text(t.projectSave)),
                    CopyButton(m.text),
                    if (alone) TextButton(onPressed: share, child: Text(t.share)),
                    if (m.text.contains('```') && m.who != 'review' && !alone)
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
    // No key helps here, because every message and every hour counts, with the user's own key too.
    final buttons = Wrap(spacing: 8, children: [
      TextButton(onPressed: () => showUpgrade(context, w), child: Text(t.viewPlans)),
    ]);
    return switch (why) {
      'hours' => Note(t.hoursUsed(day), icon: Icons.schedule, action: buttons),
      'messages' => Note(t.messagesUsed, icon: Icons.schedule, action: buttons),
      'safety_hate' => Note(t.stoppedHate, icon: Icons.block),
      'safety_failed' => Note(t.safetyFailed, icon: Icons.info_outline),
      'limit' when w.needsKeys => Note(t.keyLimit, icon: Icons.schedule),
      'key_failed' || 'needs_key' => Note(why == 'needs_key' ? t.needKeyFirst : t.keyFailed,
          icon: Icons.key, action: TextButton(onPressed: () => showKeys(context, w), child: Text(t.addKey))),
      'picture_key' => Note(t.pictureKey, icon: Icons.brush_outlined, action: TextButton(onPressed: () => showKeys(context, w), child: Text(t.addKey))),
      // Somebody in danger must find help here too, although no AI has read the words.
      'tutor_no_answer' => Note(t.helpNothing, icon: Icons.info_outline, action: Wrap(spacing: 8, children: [
          TextButton(onPressed: () => showPicker(context, w), child: Text(t.chooseAis)),
          TextButton(
            key: const Key('tutorDanger'),
            onPressed: () => showPanel(context, t.help, (_) => HelpMenu(w: w, speech: speech, onlySection: safetySection)),
            child: Text(dangerTopic(languageOf(context)).title),
          ),
        ])),
      'no_ai' => Note(t.chooseAis, icon: Icons.groups_outlined, action: TextButton(onPressed: () => showPicker(context, w), child: Text(t.chooseAis))),
      'offline' => Note(t.errOffline, icon: Icons.wifi_off),
      'gone' => Note(t.problemGone(aiById(w.goneAi).name), icon: Icons.search_off, action: TextButton(onPressed: () => showPicker(context, w), child: Text(t.chooseAis))),
      'limit' || 'not_open' => Note(
          why == 'limit' ? t.builtInUsedUp : t.builtInNotOpen,
          icon: Icons.schedule,
          action: TextButton(onPressed: () => showKeys(context, w), child: Text(t.addOwnKey)),
        ),
      _ => Note('${t.stoppedHarm}\n\n${crisisFor(w.country) == null ? t.emergencyOther : t.emergency(crisisFor(w.country)!.emergency)}', icon: Icons.block),
    };
  }

  PopupMenuItem<String> _plusItem(String value, IconData icon, String words, {bool on = false}) => PopupMenuItem(
        key: Key('plus-$value'),
        value: value,
        child: Row(children: [Icon(icon), const SizedBox(width: 12), Expanded(child: Text(words)), if (on) const Icon(Icons.check)]),
      );

  void _flipWeb(Chat c) {
    c.web = !c.web;
    w.changed();
  }

  static final _pill = FilledButton.styleFrom(minimumSize: const Size(48, 40), padding: const EdgeInsets.symmetric(horizontal: 14));

  Widget _composer(BuildContext context, T t, Chat c, bool tight) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_files.isNotEmpty || _way.isNotEmpty || _review != null)
          Wrap(spacing: 6, children: [
            if (_review case final picks?)
              InputChip(
                key: const Key('projectReview'),
                avatar: const Icon(Icons.folder_zip_outlined, size: 18),
                label: Text('${t.files}: ${picks.length}'),
                onDeleted: () => setState(() {
                  _review = null;
                }),
              ),
            if (_way.isNotEmpty) InputChip(key: const Key('way'), avatar: Icon(_wayName(t, _way).$1, size: 18), label: Text(_wayName(t, _way).$2), onDeleted: () => setState(() => _way = '')),
            for (final f in _files) InputChip(label: Text(f.name), onDeleted: () {
              f.letGo();
              setState(() => _files.remove(f));
            }),
          ]),
        Container(
          padding: tight ? EdgeInsets.zero : const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            border: tight ? null : Border.all(color: Theme.of(context).colorScheme.outline),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          PopupMenuButton<String>(
            key: const Key('plus'),
            tooltip: t.addToMessage,
            enabled: !w.busy,
            iconColor: Colors.black,
            icon: const Icon(Icons.add_circle_outline, size: 28),
            onSelected: (v) => switch (v) {
              'camera' => _picture(ImageSource.camera),
              'photos' => _picture(ImageSource.gallery),
              'gif' => _gif(),
              'film' => _film(),
              'sources' => showSources(context, w, _use),
              'connect' => _connect(),
              'project' => _toProject(c),
              'projectVoice' => _projectVoiceCommand(),
              'picture' || 'research' || 'think' || 'study' => _pickWay(v),
              'web' => _flipWeb(c),
              'editor' => _openBoard('editor'),
              'style' => _style(),
              _ => _attach(),
            },
            itemBuilder: (_) => [
              // A computer has no camera window of its own to open.
              if (onPhone) _plusItem('camera', Icons.photo_camera_outlined, t.camera),
              _plusItem('photos', Icons.photo_library_outlined, t.photos),
              _plusItem('gif', Icons.gif, 'GIF'),
              _plusItem('film', Icons.video_library_outlined, t.videoFile),
              _plusItem('files', Icons.attach_file, t.files),
              _plusItem('sources', Icons.folder_open, t.sources),
              _plusItem('connect', Icons.add_link, t.connectionsTitle),
              _plusItem('project', Icons.create_new_folder_outlined, t.moveToProject),
              _plusItem('projectVoice', Icons.record_voice_over_outlined, projectVoiceWords(languageOf(context)).title),
              const PopupMenuDivider(),
              if (_private == null) _plusItem('picture', Icons.brush_outlined, t.makePicture),
              _plusItem('web', Icons.language, t.webSearch, on: c.web),
              for (final way in const ['research', 'think', 'study']) _plusItem(way, _wayName(t, way).$1, _wayName(t, way).$2),
              _plusItem('editor', Icons.edit_outlined, t.writingEditor),
              _plusItem('style', Icons.format_quote, t.writingStyle),
            ],
          ),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                // Enter sends. Shift and Enter starts a new line.
                const SingleActivator(LogicalKeyboardKey.enter): _send,
              },
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (_asked != null && _private == null)
                  InputChip(
                    key: const Key('asked'),
                    label: Text(t.askBack(aiById(_asked!).name)),
                    deleteButtonTooltipMessage: t.close,
                    onDeleted: () => setState(() => _asked = null),
                  ),
                TextField(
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
              )]),
            ),
          ),
          // Linux has no voice typing of its own to open, so there it takes the app's own ear.
          // One tap, and what the user says is written in the box.
          if (speech.canTalk || !Platform.isLinux)
            IconButton(key: const Key('mic'), tooltip: t.typeWhatISay, color: Colors.black, icon: Icon(!_talking && speech.speaking.value == 'user' ? Icons.mic : Icons.mic_none), onPressed: _canTapIn ? () => _cutIn(tapped: true) : _talking ? null : _mic),
          if (w.busy || w.teamGoing)
            IconButton.filled(key: const Key('stop'), tooltip: t.stop, constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: const Icon(Icons.stop), onPressed: () {
              _endTalk();
              w.stop();
            }),
          // While a team works in the background, the user can keep talking.
          if (!w.busy)
            IconButton.filled(key: const Key('send'), tooltip: t.send, constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: const Icon(Icons.arrow_upward), onPressed: _send),
        ]),
        ),
        const SizedBox(height: 6),
        // Close together, so the box, the team job and the speaker fit in one row on a phone.
        Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          // Messages go to everyone. Tapping an AI's window talks to that one alone.
          if (_private != null) Text(t.privateWith(aiById(_private!).name), style: soft(context)),
          // Only there while a talk is going on, so it can always be ended.
          if (_talking) ...[
            FilledButton.icon(key: const Key('talkEnd'), style: _pill, icon: const Icon(Icons.call_end, size: 18), label: Text(t.talkEnd), onPressed: _endTalk),
            if (speech.speaking.value == 'user') Semantics(liveRegion: true, child: Text(t.talkListen, style: const TextStyle(fontWeight: FontWeight.bold))),
          ] else if (speech.canTalk && !tight)
            // Its own button: one tap, and the table listens and answers aloud.
            FilledButton.icon(key: const Key('talk'), style: _pill, icon: const Icon(Icons.record_voice_over_outlined, size: 18), label: Text(t.talk), onPressed: w.busy ? null : _talk),
          // With the keyboard open or the phone sideways, this is under the conversation controls.
          if (!tight) _leftBox(context, t),
          // On a short screen the team job is in the menu, so the chat keeps its room.
          if (_private == null && MediaQuery.sizeOf(context).height >= 700 && !tight)
            OutlinedButton.icon(
              key: const Key('teamJob'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 40), padding: const EdgeInsets.symmetric(horizontal: 14)),
              icon: const Icon(Icons.person_outline, size: 18),
              label: Text(t.teamJob),
              onPressed: w.busy || (c.team?.going ?? false) || (c.team?.asking ?? false) ? null : w.startTeam,
            ),
          if (!tight && speech.works && MediaQuery.sizeOf(context).height >= 700)
            IconButton(
              key: const Key('speaker'),
              tooltip: w.settings.readAloud ? t.answersAloud : t.answersSilent,
              icon: Icon(w.settings.readAloud ? Icons.volume_up : Icons.volume_off),
              onPressed: () {
                w.settings.readAloud = !w.settings.readAloud;
                if (!w.settings.readAloud) speech.stop();
                w.changed();
              },
            ),
        ]),
      ]);

  String _left24(T t) {
    if (!w.selling) return t.freeNow;
    if (w.paid) return t.paidShort;
    final m = (w.usage.secondsLeft / 60).ceil();
    // Messages and time each get their own line.
    return t.leftNow('${w.usage.messagesLeft}', '${m ~/ 60}', '${m % 60}').replaceFirst(' / ', '\n');
  }

  // --- The conversation's own controls ---

  Widget _controls(BuildContext context, T t) {
    final c = w.current!;
    final s = w.settings;
    final talked = c.messages.where((m) => m.isAi && m.text.isNotEmpty).toList();
    void go(VoidCallback job) {
      Navigator.of(context).maybePop();
      job();
    }

    return Gap([
      if (!w.busy && talked.isNotEmpty && (c.team == null || c.team!.step == 'ready'))
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (talked.where((m) => aiById(m.who).maker.isNotEmpty).length > 1) OutlinedButton(onPressed: () => go(w.combine), child: Text(t.combine)),
          OutlinedButton(onPressed: () => go(w.checkClaims), child: Text(t.checkClaims)),
          if (speech.works) ...[
            OutlinedButton(onPressed: () => go(() => _read(talked)), child: Text(t.hearAll)),
            OutlinedButton(onPressed: speech.stop, child: Text(t.stopVoices)),
          ],
        ]),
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
        subtitle: Text(t.webWho),
        value: c.web,
        onChanged: (v) {
          c.web = v;
          w.changed();
        },
      ),
      const Divider(),
      DropdownButtonFormField<String>(
        isExpanded: true,
        decoration: InputDecoration(labelText: t.dispatcher, helperText: t.dispatcherNote, helperMaxLines: 4),
        initialValue: w.canRunBots(s.dispatcher) ? s.dispatcher : '',
        items: [
          DropdownMenuItem(value: '', child: Text(t.automatic, overflow: TextOverflow.ellipsis)),
          for (final a in w.botAis)
            DropdownMenuItem(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) {
          s.dispatcher = v!;
          w.changed();
        },
      ),
      DropdownButtonFormField<int>(
        isExpanded: true,
        decoration: InputDecoration(labelText: t.botRounds),
        initialValue: s.botRounds,
        items: [for (final n in [0, 1, 2, 3]) DropdownMenuItem(value: n, child: Text('$n'))],
        onChanged: (v) {
          s.botRounds = v!;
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
        heading(context, !w.selling ? t.free : w.paid ? t.paidShort : t.freeAllowance),
        if (!w.paid) ...[
          LinearProgressIndicator(value: w.usage.messagesLeft / Usage.messagesPerDay, semanticsLabel: t.rowMessages),
          LinearProgressIndicator(value: w.usage.secondsLeft / Usage.secondsPerWeek, semanticsLabel: t.rowTime),
        ],
        _leftBox(context, t),
      ]);

  /// Says which of the two is nearly gone, or which one ended the free use.
  List<String> _runningOut(T t) => w.paid
      ? const []
      : [
          if (w.usage.messagesLeft == 0) t.noMessages else if (w.usage.messagesLeft <= 5) t.fewMessages,
          if (w.usage.secondsLeft == 0) t.noTime else if (w.usage.secondsLeft <= 3600) t.littleTime,
        ];

  /// What is left, in one box: the messages on one line and the time on the next.
  Widget _leftBox(BuildContext context, T t) => Container(
        key: const Key('left'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(_left24(t), style: soft(context)),
          for (final notice in _runningOut(t))
            Text(notice, style: soft(context)?.copyWith(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.error)),
        ]),
      );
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
