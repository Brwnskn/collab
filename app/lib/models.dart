import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

final _random = Random.secure();
String newId() => List.generate(16, (_) => _random.nextInt(16).toRadixString(16)).join();

typedef Json = Map<String, dynamic>;

List<T> _list<T>(Object? value, T Function(Json) make) =>
    [for (final item in (value as List?) ?? const []) make((item as Map).cast<String, dynamic>())];

/// A change an AI suggests for the shared plan. Nothing happens until the user approves it.
class Proposal {
  Proposal({required this.by, required this.kind, required this.text, this.item = 0, this.status = 'pending'});
  factory Proposal.fromJson(Json j) =>
      Proposal(by: j['by'], kind: j['kind'], text: j['text'], item: j['item'] ?? 0, status: j['status']);
  final String by;
  final String kind; // add, change, remove
  final String text;
  int item; // counted from 1
  String status; // pending, approved, rejected
  Json toJson() => {'by': by, 'kind': kind, 'text': text, 'item': item, 'status': status};
}

class Source {
  const Source(this.title, this.url);
  factory Source.fromJson(Json j) => Source(j['title'], j['url']);
  final String title;
  final String url;
  Json toJson() => {'title': title, 'url': url};
}

/// The contents of a file on the way to being saved. A backup writes them out in full.
/// On this device they are kept apart from the chats, and then only the file's number stays with the chat.
class FileBytes {
  const FileBytes(this.file);
  final Attachment file;
  String toJson() => base64Encode(file.bytes);
}

/// A photo or a file whose contents can't be read: 'missing', 'damaged' or 'shut'. That is never the same as an empty file.
class FileLost implements Exception {
  const FileLost(this.id, this.why);
  final String id, why;
  @override
  String toString() => 'FileLost($id, $why)';
}

/// Something needs all of these files, and these ones can't be read.
class FilesLost implements Exception {
  const FilesLost(this.names);
  final List<String> names;
}

/// A file in one place: in the list of a message or of a project. The same file can be in several.
typedef FilePlace = ({List<Attachment> at, Attachment file});

class Attachment {
  Attachment({required this.name, required this.mime, required Uint8List bytes, this.text, this.made = false, this.projectSource = false, String? id})
      : id = id ?? newId(),
        _here = bytes;
  factory Attachment.fromJson(Json j) {
    final raw = j['bytes'];
    final bytes = raw is FileBytes ? raw.file.bytes : base64Decode(raw as String? ?? '');
    final file = Attachment(id: j['id'], name: j['name'], mime: j['mime'], bytes: bytes, text: j['text'], made: j['made'] ?? false, projectSource: j['projectSource'] == true);
    final size = j['size'] as int? ?? 0;
    if (bytes.isEmpty && file.text == null && size > 0) {
      file
        .._here = null
        .._size = size
        .._mark = j['mark'] as String?;
    }
    return file;
  }

  /// Its number on the shelf. The contents behind a number never change.
  final String id;
  final String name;
  final String mime;

  /// The words inside, for files the app can read by itself.
  final String? text;

  /// True for a picture an AI made.
  final bool made;

  /// Versioned source imported into a project; never automatically resent.
  final bool projectSource;

  // Photos, videos and files are kept on the device, each in a file of its own. They are in the memory only while somebody needs them.
  Uint8List? _here;
  Future<Uint8List> Function(String id, String mark)? _read;
  int _size = 0, _users = 0;
  String? _mark;

  /// The contents, or null when they are not in the memory now.
  Uint8List? get here => _here;

  /// The contents. Ask for them with [load], or inside [open]. Anywhere else they may not be in the memory.
  /// A lost one has none, and [lost] says so.
  Uint8List get bytes => _here ?? (lost ? Uint8List(0) : throw StateError('$name is not in the memory'));

  /// True when the contents could not be read the last time somebody needed them.
  bool lost = false;

  int get size => _here?.length ?? _size;

  /// A fingerprint of the contents.
  String get mark {
    final here = _here;
    // What is only in the memory can still change, so its mark is made anew each time. What is kept on the device stays as it is.
    if (here == null || _read != null) return _mark ?? '';
    return sha256.convert(here).toString();
  }

  /// True once the contents are on the device, and only the number has to be saved with the chats.
  bool get isKept => _read != null;

  /// Throws [FileLost] when it had contents and they can't be read now.
  Future<Uint8List> load() async {
    if (_here case final here?) return here;
    // The app keeps only the words of a file that it could read.
    if (text != null || _size == 0) return Uint8List(0);
    try {
      final read = _read;
      if (read == null) throw FileLost(id, 'missing');
      // Whoever brings them compares the fingerprint too. That happens away from the screen.
      final bytes = await read(id, _mark ?? '');
      if (bytes.length != _size) throw FileLost(id, 'damaged');
      lost = false;
      return bytes;
    } on FileLost {
      lost = true;
      rethrow;
    }
  }

  /// Keeps the contents in the memory until [letGo].
  Future<void> hold() async {
    _users++;
    try {
      final bytes = await load();
      _here ??= bytes;
    } catch (_) {
      letGo();
      rethrow;
    }
  }

  void letGo() {
    if (_users > 0) _users--;
    if (_users == 0 && _read != null) _here = null;
  }

  /// From now on the contents are on the device, and [read] brings them back.
  void keptBy(Future<Uint8List> Function(String id, String mark) read) {
    if (_here case final bytes? when _read == null) {
      _size = bytes.length;
      _mark = mark;
    }
    _read = read;
    if (_users == 0) _here = null;
  }

  /// Gives a lost one its contents back. They stay in the memory until they are kept on the device again.
  void mend(Uint8List bytes) {
    _here = bytes;
    _read = null;
    lost = false;
  }

  /// Does something with the contents of these files. Afterwards they leave the memory again.
  /// Throws [FilesLost] when one can't be read. With [without], it goes on, and [act] has to say which are [lost].
  static Future<R> open<R>(Iterable<Attachment> files, Future<R> Function() act, {bool without = false}) async {
    final held = <Attachment>[];
    final gone = <String>[];
    try {
      for (final f in Set<Attachment>.identity()..addAll(files)) {
        try {
          await f.hold();
          held.add(f);
        } on FileLost {
          gone.add(f.name);
        }
      }
      if (gone.isNotEmpty && !without) throw FilesLost(gone);
      return await act();
    } finally {
      for (final f in held) {
        f.letGo();
      }
    }
  }

  Json toJson() => {
        'id': id,
        if (made) 'made': true,
        if (projectSource) 'projectSource': true,
        'name': name,
        'mime': mime,
        'bytes': text == null && size > 0 ? FileBytes(this) : '',
        if (text == null && size > 0) ...{'size': size, 'mark': mark},
        'text': text,
      };
}

class Message {
  Message({
    required this.who,
    required this.name,
    this.text = '',
    this.problem,
    this.color,
    DateTime? time,
    List<Source>? sources,
    List<Proposal>? proposals,
    List<Attachment>? files,
    this.bare = false,
    this.accepted = false,
    String? id,
  })  : id = id ?? newId(),
        time = time ?? DateTime.now(),
        sources = sources ?? [],
        proposals = proposals ?? [],
        files = files ?? [];
  factory Message.fromJson(Json j) => Message(
        id: j['id'],
        who: j['who'],
        name: j['name'],
        text: j['text'],
        problem: j['problem'],
        color: j['color'],
        // Messages from before times were kept have none.
        time: DateTime.fromMillisecondsSinceEpoch(j['time'] ?? 0),
        sources: _list(j['sources'], Source.fromJson),
        proposals: _list(j['proposals'], Proposal.fromJson),
        files: _list(j['files'], Attachment.fromJson),
        bare: j['bare'] ?? false,
        accepted: j['accepted'] ?? false,
      );
  final String id;

  /// An answer from the AI's memory, with no source. The screen says so.
  bool bare;

  /// The user chose this answer. The AIs are told, and build on it.
  bool accepted;

  /// 'user', an AI's id, or one of: watchdog, combined, review, notice, dispatcher, filter.
  final String who;
  final String name;
  String text;

  /// A short name for what went wrong, turned into words by the screen.
  String? problem;

  /// The AI's color when it wrote this, by its place in the palette.
  final int? color;

  /// When it was written. The year 1970 means it is not known.
  final DateTime time;
  List<Source> sources;
  List<Proposal> proposals;
  List<Attachment> files;
  bool get isAi => !const {'user', 'notice', 'dispatcher'}.contains(who);
  Json toJson() => {
        'id': id,
        'who': who,
        'name': name,
        'text': text,
        'problem': problem,
        if (color != null) 'color': color,
        'time': time.millisecondsSinceEpoch,
        'sources': [for (final s in sources) s.toJson()],
        'proposals': [for (final p in proposals) p.toJson()],
        if (bare) 'bare': true,
        if (accepted) 'accepted': true,
        'files': [for (final f in files) f.toJson()],
      };
}

/// One AI's place in a chat, and the work the user gave it.
class Seat {
  Seat(this.ai, {this.job = '', this.cutTold = false});
  factory Seat.fromJson(Json j) => Seat(j['ai'], job: j['job'] ?? '', cutTold: j['cutTold'] ?? false);
  final String ai;

  /// What the user told this AI to do in this chat.
  String job;

  /// True once the user was told that this AI did not get the whole conversation.
  bool cutTold;
  Json toJson() => {'ai': ai, 'job': job, 'cutTold': cutTold};
}

/// A helper the user made. It works behind the AI that manages it, in every chat.
class Bot {
  Bot({required this.name, required this.job, required this.ai, required this.manager, this.model = '', String? id}) : id = id ?? newId();
  factory Bot.fromJson(Json j) => Bot(id: j['id'], name: j['name'], job: j['job'], ai: j['ai'], manager: j['manager'], model: j['model'] ?? '');
  final String id;
  String name;
  String job;

  /// The AI that runs it. It is always one the user has a key for.
  String ai;

  /// Which of that AI's models. Empty means the low-cost one.
  String model;
  final String manager;
  Json toJson() => {'id': id, 'name': name, 'job': job, 'ai': ai, 'model': model, 'manager': manager};
}

/// One piece of work, given to a bot or to a manager itself.
class Job {
  Job({
    required this.who,
    required this.name,
    required this.ai,
    required this.manager,
    required this.task,
    this.done = '',
    this.model = '',
    this.status = 'planned',
    this.result = '',
    this.problem,
    this.quick = false,
    String? id,
  }) : id = id ?? newId();
  factory Job.fromJson(Json j) => Job(
        id: j['id'],
        who: j['who'],
        name: j['name'],
        ai: j['ai'],
        manager: j['manager'],
        task: j['task'],
        done: j['done'] ?? '',
        model: j['model'] ?? '',
        // Nothing runs while the app is closed, so work that was going on has stopped.
        status: const {'waiting', 'working'}.contains(j['status']) ? 'stopped' : j['status'],
        result: j['result'] ?? '',
        problem: j['problem'],
        quick: j['quick'] ?? false,
      );
  final String id;

  /// The bot's id, or the manager's when it does the work itself.
  final String who;
  final String name;
  final String ai;
  final String manager;
  final String model;
  String task;

  /// What finished looks like. Work stops there.
  String done;
  String status; // planned, waiting, working, ready, stopped, failed
  String result;
  String? problem;

  /// Given on the private screen. Its result stays there.
  final bool quick;
  bool get going => status == 'waiting' || status == 'working';
  Json toJson() => {
        'id': id,
        'who': who,
        'name': name,
        'ai': ai,
        'manager': manager,
        'model': model,
        'task': task,
        'done': done,
        'status': status,
        'result': result,
        'problem': problem,
        'quick': quick,
      };
}

/// A job for the whole team, from the first question to the finished work.
class TeamRun {
  TeamRun({this.step = 'create', this.create = '', this.goal = '', List<Job>? jobs}) : jobs = jobs ?? [];
  factory TeamRun.fromJson(Json j) => TeamRun(
        // Half-done work waits for the user to carry on.
        step: const {'planning', 'working', 'report', 'filter'}.contains(j['step']) ? 'stopped' : j['step'],
        create: j['create'] ?? '',
        goal: j['goal'] ?? '',
        jobs: _list(j['jobs'], Job.fromJson),
      );
  String step; // create, goal, planning, plan, working, report, filter, stopped, ready, failed

  /// The answer to "What do we create?"
  String create;

  /// The answer to "What do you want to do?"
  String goal;
  List<Job> jobs;
  bool get asking => step == 'create' || step == 'goal';
  bool get going => const {'planning', 'working', 'report', 'filter'}.contains(step);
  Json toJson() => {'step': step, 'create': create, 'goal': goal, 'jobs': [for (final j in jobs) j.toJson()]};
}

class Chat {
  Chat({
    required this.title,
    required this.seats,
    required this.lead,
    List<Message>? messages,
    List<String>? plan,
    Map<String, List<Message>>? privates,
    List<Job>? quick,
    this.team,
    this.web = false,
    this.temporary = false,
    this.crisis = false,
    this.pinned = false,
    this.project,
    String? id,
  })  : id = id ?? newId(),
        messages = messages ?? [],
        plan = plan ?? [],
        privates = privates ?? {},
        quick = quick ?? [];
  factory Chat.fromJson(Json j) => Chat(
        id: j['id'],
        title: j['title'],
        seats: _list(j['seats'], Seat.fromJson),
        lead: j['lead'],
        messages: _list(j['messages'], Message.fromJson),
        plan: (j['plan'] as List).cast<String>(),
        web: j['web'] ?? false,
        crisis: j['crisis'] ?? false,
        pinned: j['pinned'] ?? false,
        project: j['project'],
        privates: {
          for (final e in ((j['privates'] as Map?) ?? {}).entries) e.key as String: _list(e.value, Message.fromJson),
        },
        quick: _list(j['quick'], Job.fromJson),
        team: j['team'] == null ? null : TeamRun.fromJson((j['team'] as Map).cast()),
      )
        ..section = j['section'] ?? ''
        ..byApp = (j['byApp'] as List?)?.cast<String>();
  final String id;
  String title;
  /// In the order they sit: the one across from the user first. No one leads.
  List<Seat> get inOrder => [for (final s in seats) if (s.ai == lead) s, for (final s in seats) if (s.ai != lead) s];
  List<Seat> seats;
  String lead;
  List<Message> messages;
  List<String> plan;

  /// What the user and one AI said alone. No other AI ever receives it.
  Map<String, List<Message>> privates;

  /// Jobs given to a bot on the private screen.
  List<Job> quick;

  /// The team's job, while there is one.
  TeamRun? team;
  bool web;
  bool temporary;

  /// Keeps crisis help in view and ads away.
  bool crisis;

  /// Stays at the top of the recent chats.
  bool pinned;
  String? project;

  /// The user's own heading in the menu that it stands under, or nothing.
  String section = '';

  /// Which AIs the app itself put at this table when it was new. Kept with the chat, so the app still knows it after a restart.
  List<String>? byApp;
  Json toJson() => {
        'id': id,
        'title': title,
        'seats': [for (final s in seats) s.toJson()],
        'lead': lead,
        'messages': [for (final m in messages) m.toJson()],
        'plan': plan,
        'web': web,
        'crisis': crisis,
        'pinned': pinned,
        if (section.isNotEmpty) 'section': section,
        if (byApp != null) 'byApp': byApp,
        'project': project,
        'privates': {for (final e in privates.entries) e.key: [for (final m in e.value) m.toJson()]},
        'quick': [for (final q in quick) q.toJson()],
        'team': team?.toJson(),
      };
}

class Doc {
  Doc({required this.title, required this.content, this.project, this.chat, this.by = '', DateTime? made, String? id})
      : id = id ?? newId(),
        made = made ?? DateTime.now();
  factory Doc.fromJson(Json j) => Doc(
      id: j['id'],
      title: j['title'],
      content: j['content'],
      project: j['project'],
      chat: j['chat'],
      by: j['by'] ?? '',
      made: DateTime.fromMillisecondsSinceEpoch(j['made'] ?? 0));
  final String id;
  String title;
  List<dynamic> content; // formatted text, as the editor saves it
  String? project;

  /// The chat that made it. Finished work has one, and the user's own documents have none.
  final String? chat;

  /// The AI that wrote it, or nothing when that is not known.
  final String by;
  final DateTime made;
  Json toJson() => {'id': id, 'title': title, 'content': content, 'project': project, 'chat': chat, 'by': by, 'made': made.millisecondsSinceEpoch};
}

/// Something the AIs do at a set time.
class Scheduled {
  Scheduled({required this.text, required this.at, this.every = '', this.ai = '', this.on = true, int? day, String? id})
      : id = id ?? newId(),
        day = day ?? at.day;
  factory Scheduled.fromJson(Json j) => Scheduled(
      id: j['id'], text: j['text'], at: DateTime.parse(j['at']), every: j['every'] ?? '', ai: j['ai'] ?? '', on: j['on'] ?? true, day: j['day'])
    ..tries = j['tries'] ?? 0
    ..last = j['last'] == null ? null : DateTime.parse(j['last'])
    ..ok = j['ok'] ?? true
    ..noAi = j['noAi'] ?? false
    ..chat = j['chat'];
  final String id;
  String text;
  DateTime at;

  /// '' for once, 'day', 'workday', 'week' or 'month'.
  String every;

  /// The AI that does it, or nothing for everyone at the table.
  String ai;

  /// False while the user has switched it off.
  bool on;

  /// The day of the month it began on, so the 31st comes back after a short month.
  int day;

  /// How often it was started without coming to an end, for example because the phone was switched off.
  int tries = 0;

  /// When it was done last, whether that worked, and the chat with the answer.
  DateTime? last;
  bool ok = true;
  String? chat;

  /// True when it was not done because the chosen AI was not ready. Nobody takes its place.
  bool noAi = false;

  Json toJson() => {
        'id': id,
        'text': text,
        'at': at.toIso8601String(),
        'every': every,
        if (ai.isNotEmpty) 'ai': ai,
        if (!on) 'on': false,
        'day': day,
        if (tries > 0) 'tries': tries,
        if (last != null) ...{'last': last!.toIso8601String(), 'ok': ok, if (noAi) 'noAi': true, 'chat': chat},
      };

  /// As it is now. What the user changes afterwards does not change this one.
  Scheduled copy() => Scheduled.fromJson(toJson());

  /// True when its time has come. One that was cut off is tried once more, and never again and again.
  bool isDue(DateTime now) => on && (every.isEmpty ? tries < 2 && !at.isAfter(now) : tries == 1 || !at.isAfter(now));

  /// The next time after [now], at the same hour, or null when it was for once.
  DateTime? after(DateTime now) {
    if (every.isEmpty) return null;
    var next = at;
    while (!next.isAfter(now)) {
      next = switch (every) {
        'month' => _month(next),
        'workday' => DateTime(next.year, next.month, next.day + (next.weekday >= DateTime.friday ? 8 - next.weekday : 1), next.hour, next.minute),
        _ => DateTime(next.year, next.month, next.day + (every == 'day' ? 1 : 7), next.hour, next.minute),
      };
    }
    return next;
  }

  DateTime _month(DateTime from) {
    final last = DateTime(from.year, from.month + 2, 0).day;
    return DateTime(from.year, from.month + 1, min(day, last), from.hour, from.minute);
  }
}

/// Money in or out. Above zero is in, below is out. Whole cents, so nothing is lost by rounding.
class Entry {
  Entry({required this.cents, required this.what, required this.on, String? id}) : id = id ?? newId();
  factory Entry.fromJson(Json j) => Entry(id: j['id'], cents: j['cents'], what: j['what'], on: DateTime.parse(j['on']));
  final String id;
  final int cents;
  final String what;
  final DateTime on;
  Json toJson() => {'id': id, 'cents': cents, 'what': what, 'on': on.toIso8601String()};
}

class Project {
  Project({required this.name, List<Attachment>? files, String? id})
      : id = id ?? newId(),
        files = files ?? [];
  factory Project.fromJson(Json j) =>
      Project(id: j['id'], name: j['name'], files: _list(j['files'], Attachment.fromJson));
  final String id;
  String name;
  List<Attachment> files;
  Json toJson() => {'id': id, 'name': name, 'files': [for (final f in files) f.toJson()]};
}

class Settings {
  Settings();
  factory Settings.fromJson(Json j) => Settings()
    ..autoSeats = j['autoSeats'] is int ? (j['autoSeats'] as int).clamp(0, 0x7fffffff).toInt() : 1
    ..rounds = j['rounds'] ?? 0
    ..length = j['length'] ?? 'medium'
    ..style = j['style'] ?? ''
    ..instructions = j['instructions'] ?? ''
    ..watchdog = j['watchdog'] ?? true
    // A new name, so copies from before start with web search on too.
    ..web = j['webOn'] ?? true
    ..languageBlock = j['languageBlock'] ?? false
    ..violence = j['violence'] ?? 'realistic'
    ..answerLanguage = j['answerLanguage'] ?? ''
    ..readAloud = j['readAloud'] ?? false
    ..speechSpeed = (j['speechSpeed'] as num?)?.toDouble() ?? 1
    ..voices = ((j['voices'] as Map?) ?? {}).cast<String, String>()
    ..textSize = (j['textSize'] as num?)?.toDouble() ?? 1
    ..machineHints = j['machineHints'] ?? true
    ..doneSound = j['doneSound'] ?? false
    ..closeAfter = j['closeAfter'] ?? 30
    ..botRounds = j['botRounds'] ?? 1
    ..dispatcher = j['dispatcher'] ?? ''
    ..botNoticeSeen = j['botNoticeSeen'] ?? false
    ..agreed = j['agreed'] ?? ''
    ..agreedAt = j['agreedAt'] ?? ''
    ..agreedBy = j['agreedBy'] ?? ''
    ..agreedKept = j['agreedKept'] ?? false
    ..creativity = (j['creativity'] as num?)?.toDouble()
    ..maxTokens = j['maxTokens'] ?? 2000
    ..colors = {for (final e in ((j['colors'] as Map?) ?? {}).entries) e.key as String: (e.value as num).toInt()}
    ..models = ((j['models'] as Map?) ?? {}).cast<String, String>()
    ..gone = ((j['gone'] as List?) ?? const []).cast<String>().toSet()
    ..goneAt = ((j['goneAt'] as Map?) ?? {}).cast<String, String>()
    ..team = ((j['team'] as List?) ?? const ['gpt-oss', 'gemini-flash', 'mistral-small']).cast<String>()
    ..paymentNoticeSeen = j['paymentNoticeSeen'] ?? false
    ..voiceNoticeSeen = j['voiceNoticeSeen'] ?? false
    ..editorFont = j['editorFont'] ?? ''
    ..setUp = j['setUp'] ?? false
    ..backupDay = j['backupDay'] ?? ''
    // The older numeric marks cannot prove that the saved contents match.
    ..backupFingerprint = j['backupFingerprint'] as String? ?? ''
    ..autoBackup = j['autoBackup'] ?? true
    ..lockBackups = j['lockBackups'] ?? true
    ..autoName = j['autoName'] ?? ''
    ..autoFingerprint = j['autoFingerprint'] as String? ?? ''
    ..place = j['place'] ?? ''
    ..ownAis = [for (final a in (j['ownAis'] as List?) ?? const []) (a as Map).cast<String, String>()];
  int autoSeats = 1;
  int rounds = 0;
  String length = 'medium';

  /// How the AIs write: '', formal, friendly or simple.
  String style = '';
  String instructions = '';
  bool watchdog = true;
  bool web = true;

  /// AIs the user added by their address: id, name and address.
  List<Map<String, String>> ownAis = [];
  bool languageBlock = false;
  String violence = 'realistic';
  String answerLanguage = '';
  bool readAloud = false;
  double speechSpeed = 1;
  Map<String, String> voices = {};
  double textSize = 1;
  bool machineHints = true;
  bool doneSound = false;

  /// After how many quiet seconds a window the app opened closes by itself.
  int closeAfter = 30;

  /// How often a manager may send a bot's work back.
  int botRounds = 1;

  /// The AI that hands out the team's jobs. Empty means a free one, if there is one.
  String dispatcher = '';
  bool botNoticeSeen = false;

  /// Which version of the terms the user agreed to, and when.
  String agreed = '';
  String agreedAt = '';

  /// Whose account it was, and whether the server has it too.
  String agreedBy = '';
  bool agreedKept = false;
  double? creativity;
  int maxTokens = 2000;
  Map<String, String> models = {};

  /// The colors the user picked for AIs, by their place in the palette.
  Map<String, int> colors = {};
  List<String> team = ['gpt-oss', 'gemini-flash', 'mistral-small'];
  bool paymentNoticeSeen = false;
  bool voiceNoticeSeen = false;

  /// AIs that their company no longer offers. The list says so until one of them answers again.
  Set<String> gone = {};

  /// When each of them was last found to be gone.
  Map<String, String> goneAt = {};

  /// True once the setup is done and an AI has really answered.
  bool setUp = false;

  /// The last backup day and the fingerprint of the saved content.
  String backupDay = '';
  String backupFingerprint = '';

  /// Automatic backups: the file name and the last successfully saved fingerprint.
  bool autoBackup = true;

  /// The user decides whether a backup needs a password.
  bool lockBackups = true;
  String autoName = '';
  String autoFingerprint = '';

  /// Where the user says they live: us, eu, sea or other. It decides which free keys are offered.
  String place = '';

  /// The font new documents are written in. Empty means the app's own.
  String editorFont = '';
  Json toJson() => {
        'autoSeats': autoSeats,
        'rounds': rounds,
        'length': length,
        'style': style,
        'instructions': instructions,
        'watchdog': watchdog,
        'webOn': web,
        'languageBlock': languageBlock,
        'violence': violence,
        'answerLanguage': answerLanguage,
        'readAloud': readAloud,
        'speechSpeed': speechSpeed,
        'voices': voices,
        'textSize': textSize,
        'machineHints': machineHints,
        'doneSound': doneSound,
        'closeAfter': closeAfter,
        'botRounds': botRounds,
        'dispatcher': dispatcher,
        'botNoticeSeen': botNoticeSeen,
        'agreed': agreed,
        'agreedAt': agreedAt,
        'agreedBy': agreedBy,
        'agreedKept': agreedKept,
        'creativity': creativity,
        'maxTokens': maxTokens,
        'colors': colors,
        'models': models,
        'gone': gone.toList(),
        'goneAt': goneAt,
        'team': team,
        'paymentNoticeSeen': paymentNoticeSeen,
        'voiceNoticeSeen': voiceNoticeSeen,
        'editorFont': editorFont,
        'setUp': setUp,
        'backupDay': backupDay,
        'backupFingerprint': backupFingerprint,
        'autoBackup': autoBackup,
        'lockBackups': lockBackups,
        'autoName': autoName,
        'autoFingerprint': autoFingerprint,
        'place': place,
        'ownAis': ownAis,
      };
}

/// How much of the free plan is used. What the AI companies charge is never counted here.
class Usage {
  Usage();
  factory Usage.fromJson(Json j) => Usage()
    ..day = j['day'] ?? ''
    ..messages = j['messages'] ?? 0
    ..own = j['own'] ?? 0
    ..week = j['week'] ?? ''
    ..seconds = j['seconds'] ?? 0;
  static const messagesPerDay = 20;
  static const secondsPerWeek = 10 * 3600;
  String day = '';
  int messages = 0;

  /// How many of them went out with the user's own keys. The server never sees those, so the app adds them to its count.
  int own = 0;
  String week = '';
  int seconds = 0;

  static String _date(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  static DateTime monday(DateTime now) => DateTime(now.year, now.month, now.day - (now.weekday - 1));

  /// Starts new counts when a new day or week begins.
  void refresh(DateTime now) {
    final today = _date(now);
    final thisWeek = _date(monday(now));
    if (day != today) {
      day = today;
      messages = own = 0;
    }
    if (week != thisWeek) {
      week = thisWeek;
      seconds = 0;
    }
  }

  /// A message with the user's own key. It counts like every other.
  void sentAlone() {
    messages++;
    own++;
  }

  /// Takes over the server's count, which is the one that decides, and adds what went out with the user's own keys.
  void take(Json count) {
    final theirs = count['day'] as String? ?? day;
    if (theirs != day) own = 0;
    day = theirs;
    week = count['week'] as String? ?? week;
    if (count['messages'] case final num n) messages = n.toInt() + own;
    seconds = (count['seconds'] as num?)?.toInt() ?? seconds;
  }

  int get messagesLeft => max(0, messagesPerDay - messages);
  int get secondsLeft => max(0, secondsPerWeek - seconds);

  Json toJson() => {
        'day': day,
        'messages': messages,
        'own': own,
        'week': week,
        'seconds': seconds,
      };
}
