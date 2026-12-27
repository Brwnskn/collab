import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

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

class Attachment {
  Attachment({required this.name, required this.mime, required this.bytes, this.text});
  factory Attachment.fromJson(Json j) =>
      Attachment(name: j['name'], mime: j['mime'], bytes: base64Decode(j['bytes']), text: j['text']);
  final String name;
  final String mime;
  final Uint8List bytes;

  /// The words inside, for files the app can read by itself.
  final String? text;
  Json toJson() => {'name': name, 'mime': mime, 'bytes': text == null ? base64Encode(bytes) : '', 'text': text};
}

class Message {
  Message({
    required this.who,
    required this.name,
    this.text = '',
    this.problem,
    this.color,
    List<Source>? sources,
    List<Proposal>? proposals,
    List<Attachment>? files,
    String? id,
  })  : id = id ?? newId(),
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
        sources: _list(j['sources'], Source.fromJson),
        proposals: _list(j['proposals'], Proposal.fromJson),
        files: _list(j['files'], Attachment.fromJson),
      );
  final String id;

  /// 'user', an AI's id, or one of: watchdog, combined, review, notice.
  final String who;
  final String name;
  String text;

  /// A short name for what went wrong, turned into words by the screen.
  String? problem;

  /// The AI's color when it wrote this, by its place in the palette.
  final int? color;
  List<Source> sources;
  List<Proposal> proposals;
  List<Attachment> files;
  bool get isAi => !const {'user', 'notice'}.contains(who);
  Json toJson() => {
        'id': id,
        'who': who,
        'name': name,
        'text': text,
        'problem': problem,
        if (color != null) 'color': color,
        'sources': [for (final s in sources) s.toJson()],
        'proposals': [for (final p in proposals) p.toJson()],
        'files': [for (final f in files) f.toJson()],
      };
}

/// One AI's place in a chat, and the work the user gave it.
class Seat {
  Seat(this.ai, {this.job = ''});
  factory Seat.fromJson(Json j) => Seat(j['ai'], job: j['job'] ?? '');
  final String ai;
  String job;
  Json toJson() => {'ai': ai, 'job': job};
}

class Chat {
  Chat({
    required this.title,
    required this.seats,
    required this.lead,
    List<Message>? messages,
    List<String>? plan,
    this.web = false,
    this.temporary = false,
    this.crisis = false,
    this.project,
    this.cost = 0,
    String? id,
  })  : id = id ?? newId(),
        messages = messages ?? [],
        plan = plan ?? [];
  factory Chat.fromJson(Json j) => Chat(
        id: j['id'],
        title: j['title'],
        seats: _list(j['seats'], Seat.fromJson),
        lead: j['lead'],
        messages: _list(j['messages'], Message.fromJson),
        plan: (j['plan'] as List).cast<String>(),
        web: j['web'] ?? false,
        crisis: j['crisis'] ?? false,
        project: j['project'],
        cost: (j['cost'] as num?)?.toDouble() ?? 0,
      );
  final String id;
  String title;
  List<Seat> seats;
  String lead;
  List<Message> messages;
  List<String> plan;
  bool web;
  bool temporary;

  /// Keeps crisis help in view and ads away.
  bool crisis;
  String? project;
  double cost;
  Json toJson() => {
        'id': id,
        'title': title,
        'seats': [for (final s in seats) s.toJson()],
        'lead': lead,
        'messages': [for (final m in messages) m.toJson()],
        'plan': plan,
        'web': web,
        'crisis': crisis,
        'project': project,
        'cost': cost,
      };
}

class Doc {
  Doc({required this.title, required this.content, this.project, String? id}) : id = id ?? newId();
  factory Doc.fromJson(Json j) => Doc(id: j['id'], title: j['title'], content: j['content'], project: j['project']);
  final String id;
  String title;
  List<dynamic> content; // formatted text, as the editor saves it
  String? project;
  Json toJson() => {'id': id, 'title': title, 'content': content, 'project': project};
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
    ..rounds = j['rounds'] ?? 0
    ..length = j['length'] ?? 'medium'
    ..instructions = j['instructions'] ?? ''
    ..watchdog = j['watchdog'] ?? true
    ..web = j['web'] ?? false
    ..languageBlock = j['languageBlock'] ?? false
    ..violence = j['violence'] ?? 'realistic'
    ..answerLanguage = j['answerLanguage'] ?? ''
    ..autoSwitch = j['autoSwitch'] ?? true
    ..readAloud = j['readAloud'] ?? false
    ..speechSpeed = (j['speechSpeed'] as num?)?.toDouble() ?? 1
    ..voices = ((j['voices'] as Map?) ?? {}).cast<String, String>()
    ..textSize = (j['textSize'] as num?)?.toDouble() ?? 1
    ..machineHints = j['machineHints'] ?? true
    ..doneSound = j['doneSound'] ?? false
    ..spendWarning = (j['spendWarning'] as num?)?.toDouble() ?? 5
    ..creativity = (j['creativity'] as num?)?.toDouble()
    ..maxTokens = j['maxTokens'] ?? 2000
    ..colors = {for (final e in ((j['colors'] as Map?) ?? {}).entries) e.key as String: (e.value as num).toInt()}
    ..models = ((j['models'] as Map?) ?? {}).cast<String, String>()
    ..team = ((j['team'] as List?) ?? const ['gpt-oss', 'gemini-flash', 'mistral-small']).cast<String>()
    ..paymentNoticeSeen = j['paymentNoticeSeen'] ?? false
    ..voiceNoticeSeen = j['voiceNoticeSeen'] ?? false
    ..editorFont = j['editorFont'] ?? ''
    ..setUp = j['setUp'] ?? false
    ..place = j['place'] ?? '';
  int rounds = 0;
  String length = 'medium';
  String instructions = '';
  bool watchdog = true;
  bool web = false;
  bool languageBlock = false;
  String violence = 'realistic';
  String answerLanguage = '';
  bool autoSwitch = true;
  bool readAloud = false;
  double speechSpeed = 1;
  Map<String, String> voices = {};
  double textSize = 1;
  bool machineHints = true;
  bool doneSound = false;
  double spendWarning = 5;
  double? creativity;
  int maxTokens = 2000;
  Map<String, String> models = {};

  /// The colors the user picked for AIs, by their place in the palette.
  Map<String, int> colors = {};
  List<String> team = ['gpt-oss', 'gemini-flash', 'mistral-small'];
  bool paymentNoticeSeen = false;
  bool voiceNoticeSeen = false;

  /// True once the setup is done and an AI has really answered.
  bool setUp = false;

  /// Where the user says they live: us, eu, sea or other. It decides which free keys are offered.
  String place = '';

  /// The font new documents are written in. Empty means the app's own.
  String editorFont = '';
  Json toJson() => {
        'rounds': rounds,
        'length': length,
        'instructions': instructions,
        'watchdog': watchdog,
        'web': web,
        'languageBlock': languageBlock,
        'violence': violence,
        'answerLanguage': answerLanguage,
        'autoSwitch': autoSwitch,
        'readAloud': readAloud,
        'speechSpeed': speechSpeed,
        'voices': voices,
        'textSize': textSize,
        'machineHints': machineHints,
        'doneSound': doneSound,
        'spendWarning': spendWarning,
        'creativity': creativity,
        'maxTokens': maxTokens,
        'colors': colors,
        'models': models,
        'team': team,
        'paymentNoticeSeen': paymentNoticeSeen,
        'voiceNoticeSeen': voiceNoticeSeen,
        'editorFont': editorFont,
        'setUp': setUp,
        'place': place,
      };
}

/// How much of the free plan is used, and what own-key chats cost.
class Usage {
  Usage();
  factory Usage.fromJson(Json j) => Usage()
    ..day = j['day'] ?? ''
    ..messages = j['messages'] ?? 0
    ..week = j['week'] ?? ''
    ..seconds = j['seconds'] ?? 0
    ..spend = {
      for (final e in ((j['spend'] as Map?) ?? {}).entries)
        e.key as String: {for (final f in (e.value as Map).entries) f.key as String: (f.value as num).toDouble()},
    }
    ..warned = j['warned'] ?? '';
  static const messagesPerDay = 20;
  static const secondsPerWeek = 10 * 3600;
  String day = '';
  int messages = 0;
  String week = '';
  int seconds = 0;
  Map<String, Map<String, double>> spend = {}; // month, then AI
  String warned = '';

  static String _date(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  static DateTime monday(DateTime now) => DateTime(now.year, now.month, now.day - (now.weekday - 1));

  /// Starts new counts when a new day or week begins.
  void refresh(DateTime now) {
    final today = _date(now);
    final thisWeek = _date(monday(now));
    if (day != today) {
      day = today;
      messages = 0;
    }
    if (week != thisWeek) {
      week = thisWeek;
      seconds = 0;
    }
  }

  /// Takes over the server's count, which is the one that decides.
  void take(Json count) {
    day = count['day'] as String? ?? day;
    week = count['week'] as String? ?? week;
    messages = (count['messages'] as num?)?.toInt() ?? messages;
    seconds = (count['seconds'] as num?)?.toInt() ?? seconds;
  }

  int get messagesLeft => max(0, messagesPerDay - messages);
  int get secondsLeft => max(0, secondsPerWeek - seconds);
  static String month(DateTime now) => _date(now).substring(0, 7);
  double spentIn(String month) => (spend[month] ?? const {}).values.fold(0, (a, b) => a + b);

  Json toJson() => {
        'day': day,
        'messages': messages,
        'week': week,
        'seconds': seconds,
        'spend': spend,
        'warned': warned,
      };
}
