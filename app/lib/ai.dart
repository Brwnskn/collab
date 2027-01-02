import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'models.dart';

/// What the app is asking an AI to do. The practice AIs answer by this.
enum Ask { answer, combine, watchdog, codeReview, improve, safety, dispatch, work, check, report, filter }

enum Good { general, writing, coding, math, research, languages, law, medicine }

/// Where an AI comes from, in the order of the lists. A region without an AI does not show.
/// The seven regions for calls are something else. They are in server/src/regions.js.
/// [color] is the place in the palette. The blocks run from yellow to blue.
enum AiRegion {
  /// Not a place: the AIs the user added.
  own(152),
  northAmerica(53),
  southAmerica(63),
  europe(73),
  middleEast(83),
  africa(86),
  indiaAndSoutheastAsia(94),
  china(104),
  oceania(107),
  japanAndKorea(114);

  const AiRegion(this.color);
  final int color;
}

class AiInfo {
  const AiInfo(this.id, this.name, this.maker, this.good, {this.own = false, this.regions = const {'us', 'eu', 'sea', 'other'}, this.from = '', this.area});
  final String id;
  final String name;
  final String maker;
  final Set<Good> good;

  /// True when the user brings their own key and pays that company.
  final bool own;
  final Set<String> regions;

  /// The company in [services] whose key opens this AI. Empty for the AIs the app has always known.
  final String from;

  /// The part of the world its maker is in.
  final AiRegion? area;
}

/// A company that gives out a key and has an address for apps.
class Service {
  const Service(this.name, this.host, this.path, this.keyPage);
  final String name;
  final String host;
  final String path;
  final String keyPage;
}

/// Every address here was tried on Dec 29, 2026, and answered. See tools/probe.md.
const services = {
  'openrouter': Service('OpenRouter', 'openrouter.ai', '/api/v1', 'https://openrouter.ai/settings/keys'),
  'groq': Service('Groq', 'api.groq.com', '/openai/v1', 'https://console.groq.com/keys'),
  'xai': Service('xAI', 'api.x.ai', '/v1', 'https://console.x.ai'),
  'cohere': Service('Cohere', 'api.cohere.ai', '/compatibility/v1', 'https://dashboard.cohere.com/api-keys'),
  'deepseek': Service('DeepSeek', 'api.deepseek.com', '/v1', 'https://platform.deepseek.com/api_keys'),
  'inception': Service('Inception', 'api.inceptionlabs.ai', '/v1', 'https://platform.inceptionlabs.ai'),
  'arcee': Service('Arcee AI', 'api.arcee.ai', '/api/v1', 'https://platform.arcee.ai'),
  'poolside': Service('Poolside', 'inference.poolside.ai', '/v1', 'https://platform.poolside.ai'),
  'publicai': Service('Public AI', 'api.publicai.co', '/v1', 'https://platform.publicai.co'),
  // From the company's own papers, not yet tried from here.
  'maritaca': Service('Maritaca AI', 'chat.maritaca.ai', '/api', 'https://plataforma.maritaca.ai'),
  'moonshot': Service('Moonshot AI', 'api.moonshot.ai', '/v1', 'https://platform.moonshot.ai/console/api-keys'),
  'minimax': Service('MiniMax', 'api.minimax.io', '/v1', 'https://platform.minimax.io'),
  'stepfun': Service('StepFun', 'api.stepfun.ai', '/v1', 'https://platform.stepfun.ai'),
  'xiaomi': Service('Xiaomi', 'api.xiaomimimo.com', '/v1', 'https://platform.xiaomimimo.com'),
  'upstage': Service('Upstage', 'api.upstage.ai', '/v1', 'https://console.upstage.ai/api-keys'),
  'plamo': Service('Preferred Networks', 'api.platform.preferredai.jp', '/v1', 'https://plamo.preferredai.jp/api'),
  'sakana': Service('Sakana AI', 'api.sakana.ai', '/v1', 'https://console.sakana.ai'),
  'sarvam': Service('Sarvam AI', 'api.sarvam.ai', '/v1', 'https://dashboard.sarvam.ai'),
  'typhoon': Service('Typhoon', 'api.opentyphoon.ai', '/v1', 'https://playground.opentyphoon.ai/api-key'),
};

const allAis = [
  AiInfo('gpt-oss', 'GPT-OSS 20B', 'OpenAI', {Good.general, Good.coding, Good.math}),
  AiInfo('gemini-flash', 'Gemini Flash', 'Google', {Good.general, Good.research}, regions: {'us'}),
  AiInfo('mistral-small', 'Mistral Small', 'Mistral', {Good.writing, Good.languages}),
  AiInfo('eurollm', 'EuroLLM 9B', 'European universities', {Good.languages, Good.writing}, regions: {'eu'}),
  AiInfo('apertus', 'Apertus 8B', 'Swiss public universities', {Good.languages, Good.general}, regions: {'eu'}),
  AiInfo('sea-lion', 'SEA-LION v4', 'AI Singapore', {Good.languages, Good.general}, regions: {'sea'}),
  AiInfo('chatgpt', 'ChatGPT', 'OpenAI', {Good.general, Good.math, Good.coding, Good.law, Good.medicine}, own: true),
  AiInfo('claude', 'Claude', 'Anthropic', {Good.writing, Good.coding, Good.math, Good.law, Good.medicine}, own: true),
  AiInfo('gemini', 'Gemini', 'Google', {Good.general, Good.math, Good.law, Good.medicine}, own: true),
  AiInfo('perplexity', 'Perplexity', 'Perplexity', {Good.research}, own: true),
  AiInfo('ollama', 'Ollama', 'Your own computer', {Good.general, Good.coding}, own: true),
];

/// AIs that wait in the field. Each joins the app when the user loads its key, and not before.
/// Those with [AiInfo.own] false have a free key.
const fieldAis = [
  AiInfo('nemotron', 'Nemotron', 'NVIDIA', {Good.general, Good.coding, Good.math}, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('gemma', 'Gemma', 'Google', {Good.general, Good.writing}, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('intellect', 'INTELLECT', 'Prime Intellect', {Good.math, Good.coding}, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('lfm', 'LFM', 'Liquid AI', {Good.general}, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('flint', 'Flint', 'Recursive', {Good.general}, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('particle', 'Particle', 'Particle AI', {Good.general}, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('cohere', 'Command', 'Cohere', {Good.writing, Good.languages}, from: 'cohere', area: AiRegion.northAmerica),
  AiInfo('grok', 'Grok', 'xAI', {Good.general, Good.research}, own: true, from: 'xai', area: AiRegion.northAmerica),
  AiInfo('meta-ai', 'Muse', 'Meta', {Good.general, Good.writing}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('llama', 'Llama', 'Meta', {Good.general, Good.languages}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('nova', 'Nova', 'Amazon', {Good.general}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('ergo', 'Ergo', 'Amazon', {Good.coding, Good.general}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('beam', 'Beam', 'Reflection', {Good.coding, Good.general}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('savant', 'SubQ Savant', 'Subquadratic', {Good.general, Good.research}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('glimpse', 'Glimpse', 'Elorian', {Good.general}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('bonsai', 'Bonsai', 'PrismML', {Good.general}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('ripple', 'Ripple', 'Ricursive', {Good.general}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('mercury', 'Mercury', 'Inception', {Good.general, Good.coding}, own: true, from: 'inception', area: AiRegion.northAmerica),
  AiInfo('trinity', 'Trinity', 'Arcee AI', {Good.general}, own: true, from: 'arcee', area: AiRegion.northAmerica),
  AiInfo('laguna', 'Laguna', 'Poolside', {Good.coding}, own: true, from: 'poolside', area: AiRegion.northAmerica),
  AiInfo('sabia', 'Sabiá', 'Maritaca AI', {Good.languages, Good.general}, own: true, from: 'maritaca', area: AiRegion.southAmerica),
  AiInfo('granite', 'Granite', 'IBM', {Good.general, Good.coding}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('inkling', 'Inkling', 'Thinking Machines', {Good.general, Good.writing}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('reka', 'Reka', 'Reka AI', {Good.general, Good.research}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('palmyra', 'Palmyra', 'Writer', {Good.writing}, own: true, from: 'openrouter', area: AiRegion.northAmerica),
  AiInfo('glm', 'GLM', 'Z.ai', {Good.coding, Good.general}, from: 'openrouter', area: AiRegion.china),
  AiInfo('deepseek', 'DeepSeek', 'DeepSeek', {Good.math, Good.coding}, own: true, from: 'deepseek', area: AiRegion.china),
  AiInfo('qwen', 'Qwen', 'Alibaba', {Good.coding, Good.languages}, from: 'groq', area: AiRegion.china),
  AiInfo('kimi', 'Kimi', 'Moonshot AI', {Good.coding, Good.research}, own: true, from: 'moonshot', area: AiRegion.china),
  AiInfo('minimax', 'MiniMax', 'MiniMax', {Good.coding, Good.general}, own: true, from: 'minimax', area: AiRegion.china),
  AiInfo('step', 'Step', 'StepFun', {Good.general, Good.math}, own: true, from: 'stepfun', area: AiRegion.china),
  AiInfo('mimo', 'MiMo', 'Xiaomi', {Good.math, Good.coding}, own: true, from: 'xiaomi', area: AiRegion.china),
  AiInfo('hunyuan', 'Hunyuan', 'Tencent', {Good.general, Good.languages}, own: true, from: 'openrouter', area: AiRegion.china),
  AiInfo('ernie', 'Ernie', 'Baidu', {Good.general, Good.languages}, own: true, from: 'openrouter', area: AiRegion.china),
  AiInfo('doubao', 'Seed (Doubao)', 'ByteDance', {Good.general}, own: true, from: 'openrouter', area: AiRegion.china),
  AiInfo('ling', 'Ling', 'Ant Group', {Good.general}, own: true, from: 'openrouter', area: AiRegion.china),
  AiInfo('solar', 'Solar', 'Upstage', {Good.languages, Good.general}, own: true, from: 'upstage', area: AiRegion.japanAndKorea),
  AiInfo('motif', 'Motif', 'Motif Technologies', {Good.languages, Good.general}, own: true, from: 'openrouter', area: AiRegion.japanAndKorea),
  AiInfo('midm', 'Mi:dm', 'KT', {Good.languages}, own: true, from: 'openrouter', area: AiRegion.japanAndKorea),
  AiInfo('sakana', 'Fugu', 'Sakana AI', {Good.languages, Good.research}, own: true, from: 'sakana', area: AiRegion.japanAndKorea),
  AiInfo('plamo', 'PLaMo', 'Preferred Networks', {Good.languages}, own: true, from: 'plamo', area: AiRegion.japanAndKorea),
  AiInfo('typhoon', 'Typhoon', 'SCB 10X', {Good.languages}, from: 'typhoon', area: AiRegion.indiaAndSoutheastAsia),
  AiInfo('sarvam', 'Sarvam', 'Sarvam AI', {Good.languages}, own: true, from: 'sarvam', area: AiRegion.indiaAndSoutheastAsia),
];

/// AIs the server could once offer for free, but whose companies charge for a key. Mistral ended its free keys in November 2026.
const paidKeyOnly = {'mistral-small', 'apertus'};

AiRegion areaOf(AiInfo a) => a.id.startsWith('my-')
    ? AiRegion.own
    : a.area ??
        switch (a.id) {
          'mistral-small' || 'eurollm' || 'apertus' => AiRegion.europe,
          'sea-lion' => AiRegion.indiaAndSoutheastAsia,
          _ => AiRegion.northAmerica,
        };

/// Which of a company's many models are this AI.
const _models = {
  'nemotron': r'^nvidia/nemotron.*:free$', 'gemma': r'^google/gemma.*:free$', 'intellect': r'^prime-intellect/.*:free$',
  'lfm': r'^liquid/.*:free$', 'flint': r'recursive/flint.*:free$', 'particle': r'^particle-ai/.*:free$', 'cohere': r'^command', 'grok': r'^grok-(?!.*(image|video|imagine))',
  'meta-ai': r'^meta/muse', 'llama': r'^meta-llama/', 'nova': r'^amazon/nova', 'ergo': r'^amazon/ergo-[\d.]+$', 'beam': r'^reflection/beam', 'savant': r'^subquadratic/', 'glimpse': r'^elorian/', 'bonsai': r'^prism-ml/', 'ripple': r'^ricursiveai/',
  'mercury': r'^mercury-\d', 'trinity': r'trinity', 'laguna': r'laguna', 'sabia': r'^(sabia|s\d)', 'granite': r'^ibm-granite/', 'inkling': r'^thinkingmachines/',
  'reka': r'^rekaai/', 'palmyra': r'^writer/', 'glm': r'z-ai/glm.*:free$', 'deepseek': r'^deepseek', 'qwen': r'^qwen/',
  'kimi': r'^(kimi|moonshot)', 'minimax': r'(?i)^minimax-m', 'step': r'^step-(?!.*(audio|tts|asr|image))', 'mimo': r'^mimo-(?!.*(tts|asr))', 'hunyuan': r'^tencent/hy\d', 'ernie': r'^baidu/ernie',
  'doubao': r'^bytedance-seed/', 'ling': r'^inclusionai/ling-', 'solar': r'^solar(?!.*embedding)', 'motif': r'^motif-technologies/', 'midm': r'^kt/', 'sakana': r'^(fugu|sakana)',
  'plamo': r'^plamo(?!.*embedding)', 'typhoon': r'^typhoon(?!.*(asr|tts|ocr))', 'sarvam': r'^sarvam-\d',
};

/// An AI the user added by its address. It works with any company that talks the way OpenAI's service does.
class OwnAi {
  const OwnAi(this.id, this.name, this.address);
  factory OwnAi.fromJson(Map j) => OwnAi('${j['id']}', '${j['name']}', '${j['address']}');
  final String id;
  final String name;
  final String address;
  Map<String, String> toJson() => {'id': id, 'name': name, 'address': address};
  AiInfo get info => AiInfo(id, name, Uri.parse(address).host, const {Good.general}, own: true);

  /// Only locked addresses, so a key never travels in the open.
  static String clean(String typed) {
    var words = typed.trim().replaceAll(RegExp(r'/+$'), '');
    if (!words.contains('://')) words = 'https://$words';
    words = words.replaceAll(RegExp(r'/chat/completions$|/models$'), '');
    final uri = Uri.tryParse(words);
    if (uri == null || uri.scheme != 'https' || !uri.host.contains('.') || uri.userInfo.isNotEmpty || uri.hasQuery) throw const AiProblem('bad_address');
    return words;
  }
}

/// The user's own additions, from the settings.
List<OwnAi> ownAis = [];

/// Chatbots that have their own color but have no way in for apps yet.
const laterAis = [
  AiInfo('copilot', 'Copilot', 'Microsoft', {Good.general, Good.coding}),
  AiInfo('pi', 'Pi', 'Inflection AI', {Good.general}),
  AiInfo('lumo', 'Lumo', 'Proton', {Good.general}),
  AiInfo('alice', 'Alice', 'Yandex', {Good.general, Good.languages}),
  AiInfo('hyperclova', 'HyperCLOVA X', 'Naver', {Good.languages}),
  AiInfo('rakuten', 'Rakuten AI', 'Rakuten', {Good.languages}),
];

/// Models that developers build with, not ready-made chatbots. They have no color.
const developerModels = [('Falcon', 'Technology Innovation Institute'), ('InkubaLM', 'Lelapa AI'), ('Latam-GPT', 'CENIA')];

/// Every AI the app has a name and a color for.
Iterable<AiInfo> get everyAi => allAis.followedBy(fieldAis).followedBy(laterAis);

/// AIs that were in the list once. Old chats still say their names, but nobody can sit at a table with them, also not with a key from before.
const takenOut = {'jamba': 'Jamba', 'bielik': 'Bielik'};

AiInfo aiById(String id) => id == 'collabrater-tutor'
    ? const AiInfo('collabrater-tutor', 'CollabRater Tutor', 'CollabRater', {Good.general})
    : everyAi.followedBy(ownAis.map((a) => a.info)).firstWhere((a) => a.id == id, orElse: () => AiInfo(id, takenOut[id] ?? id, '', const {Good.general}));

class AiRequest {
  const AiRequest({
    required this.ask,
    required this.system,
    required this.text,
    this.files = const [],
    this.web = false,
    this.maxTokens = 2000,
    this.creativity,
    this.model = '',
    this.lastUserText = '',
    this.keep = false,
    this.quick = false,
  });
  final Ask ask;

  /// For spoken talk and small checks: the AI should not think long first.
  final bool quick;
  final String system;
  final String text;
  final List<Attachment> files;
  final bool web;
  final int maxTokens;
  final double? creativity;
  final String model;
  final String lastUserText;

  /// Lets the AI's company keep this answer in the user's own account, where it offers that.
  final bool keep;

  /// The same request without the creativity setting and without asking for speed.
  AiRequest get plain => AiRequest(
      ask: ask, system: system, text: text, files: files, web: web, maxTokens: maxTokens, model: model, lastUserText: lastUserText, keep: keep);

  /// The same request without web search.
  AiRequest get noWeb => AiRequest(
      ask: ask, system: system, text: text, files: files, maxTokens: maxTokens, creativity: creativity, model: model, lastUserText: lastUserText, keep: keep, quick: quick);
}

class AiPart {
  const AiPart({this.text = '', this.sources = const [], this.inTokens, this.outTokens});
  final String text;
  final List<Source> sources;
  final int? inTokens;
  final int? outTokens;
}

/// names: bad_key, bad_address, needs_key, limit, declined, cannot_read, offline, no_credit, gone, unclear, stopped, failed
class AiProblem implements Exception {
  const AiProblem(this.name, {this.wait, bool? passing}) : _passing = passing;
  final String name;

  /// How long the company asks us to wait, when it says so.
  final Duration? wait;
  final bool? _passing;

  /// True when the same question may well work in a moment. A wrong key or an empty account never is.
  bool get passing => _passing ?? (name == 'offline' || name == 'limit');
}

/// Runs a job that reads a company's answer. An answer in the wrong shape becomes a problem the user is told about.
Future<T> soundly<T>(Future<T> Function() job) async {
  try {
    return await job();
  } on FormatException {
    throw const AiProblem('failed');
  } on TypeError {
    throw const AiProblem('failed');
  }
}

/// Sends a question again when the AI is busy or the connection fails, until [within] has passed in all.
/// Once words have arrived nothing is sent again, so the user never pays twice or reads the same thing twice.
Stream<AiPart> keepTrying(Stream<AiPart> Function() send, {required Duration within, required bool Function() stopped, bool limits = true}) async* {
  final since = Stopwatch()..start();
  // With 60 seconds: 2, 4, 8, and then every 12 seconds.
  var pause = within ~/ 30;
  while (true) {
    var heard = false;
    var rest = pause;
    try {
      await for (final part in send()) {
        if (part.text.isNotEmpty) heard = true;
        yield part;
      }
      return;
    } on AiProblem catch (e) {
      rest = e.wait != null && e.wait! > pause ? e.wait! : pause;
      if (heard || !e.passing || (e.name == 'limit' && !limits) || stopped() || since.elapsed + rest >= within) rethrow;
    }
    // Short steps, so Stop works at once.
    final until = since.elapsed + rest;
    while (since.elapsed < until) {
      if (stopped()) return;
      final left = until - since.elapsed;
      await Future<void>.delayed(left < const Duration(milliseconds: 250) ? left : const Duration(milliseconds: 250));
    }
    if (stopped()) return;
    pause *= 2;
    if (pause > within ~/ 5) pause = within ~/ 5;
  }
}

abstract class Ai {
  Stream<AiPart> send(AiRequest request);
}

/// Room for thinking on top of the longest answer. How long an answer should be is said in words.
const thinkingRoom = 4000;

/// Lets the app close a connection the moment the user taps Stop.
typedef ClientMaker = http.Client Function();

abstract class KeyedAi extends Ai {
  KeyedAi(this.key, this.makeClient);
  final String key;
  final ClientMaker makeClient;

  Uri url(AiRequest r);
  Map<String, String> get headers;
  Object body(AiRequest r);
  Iterable<AiPart> read(Map<String, dynamic> event);
  bool canRead(Attachment f) => f.text != null || f.mime.startsWith('image/') || f.mime == 'application/pdf';

  /// How long to wait for the first word.
  Duration get patience => const Duration(seconds: 60);

  @override
  Stream<AiPart> send(AiRequest r) async* {
    if (r.files.any((f) => !canRead(f))) throw const AiProblem('cannot_read');
    final client = makeClient();
    try {
      Future<http.StreamedResponse> ask(AiRequest r) async {
        final request = http.Request('POST', url(r))
          ..headers.addAll({'content-type': 'application/json', ...headers})
          ..body = jsonEncode(body(r));
        try {
          return await client.send(request).timeout(patience);
        } catch (_) {
          throw const AiProblem('offline');
        }
      }

      var response = await ask(r);
      if (response.statusCode != 200) {
        var why = await response.stream.bytesToString();
        // A free key often has no web search. An answer without it beats no answer, and the AI is told it could not look.
        if (r.web && const {400, 403, 404, 413, 429}.contains(response.statusCode)) {
          final still = AiRequest(ask: r.ask, system: '${r.system}\n\nWeb search did not work just now. If the answer needs live facts, say in one sentence that you could not look them up.', text: r.text,
              files: r.files, maxTokens: r.maxTokens, creativity: r.creativity, model: r.model, lastUserText: r.lastUserText, keep: r.keep, quick: r.quick);
          response = await ask(r = still);
          if (response.statusCode != 200) why = await response.stream.bytesToString();
        }
        // Some newer models refuse the creativity setting. The question matters more, so it goes again without it.
        if (response.statusCode == 400 && ((r.creativity != null && why.contains('temperature')) || (r.quick && why.toLowerCase().contains('think')))) {
          response = await ask(r.plain);
          if (response.statusCode != 200) why = await response.stream.bytesToString();
        }
        if (response.statusCode != 200) throw problemFor(response.statusCode, why, retryAfter: response.headers['retry-after']);
      }
      final lines = response.stream
          .timeout(patience + const Duration(seconds: 30))
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      try {
        await for (final line in lines) {
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data.isEmpty || data == '[DONE]') continue;
          final event = jsonDecode(data);
          // One by one. A damaged part inside a "yield*" would get past the catches below.
          if (event is Map) {
            for (final part in read(event.cast<String, dynamic>())) {
              yield part;
            }
          }
        }
      } on AiProblem {
        rethrow;
      } on FormatException {
        // The answer came, but nobody can read it. That is not the connection's fault.
        throw const AiProblem('unclear');
      } on TypeError {
        throw const AiProblem('unclear');
      } catch (_) {
        throw const AiProblem('offline');
      }
    } finally {
      client.close();
    }
  }

  static AiProblem problemFor(int status, String body, {String? retryAfter}) {
    final lower = body.toLowerCase();
    if (lower.contains('api key not valid') || lower.contains('api_key_invalid')) return const AiProblem('bad_key');
    // xAI says it with 400, and MiniMax with 200 and a number of its own.
    if (RegExp(r'(incorrect|invalid)[ _]api[ _]key').hasMatch(lower)) return const AiProblem('bad_key');
    switch (int.tryParse(RegExp(r'"status_code":\s*(\d+)').firstMatch(lower)?[1] ?? '')) {
      case 1004 || 2049 || 2057:
        return const AiProblem('bad_key');
      case 1008:
        return const AiProblem('no_credit');
      case 1002 || 2056:
        return const AiProblem('limit');
    }
    if (status == 401 || status == 403) return const AiProblem('bad_key');
    if (status == 402 || lower.contains('insufficient_quota') || lower.contains('credit balance') || lower.contains('credit_balance')) {
      return const AiProblem('no_credit');
    }
    if (status == 429 || status == 529) {
      final seconds = double.tryParse(retryAfter ?? '');
      // A limit for the whole day will not pass while the user waits.
      return AiProblem('limit',
          wait: seconds == null || !seconds.isFinite || seconds < 0 ? null : Duration(milliseconds: (seconds * 1000).ceil()),
          passing: !lower.contains('perday') && !lower.contains('per day'));
    }
    // Free keys have a size limit per minute. That is a limit, not a file nobody can read, and waiting does not help.
    if (status == 413 && (lower.contains('per minute') || lower.contains('rate_limit'))) return const AiProblem('limit', passing: false);
    if (status == 413) return const AiProblem('cannot_read');
    if (_isGone(status, lower)) return const AiProblem('gone');
    // The company's own computers are in trouble for a moment.
    return AiProblem('failed', passing: const {500, 502, 503, 504}.contains(status));
  }

  /// True when the company says that it has no such AI, or no longer. A page that is missing for another reason is not enough.
  static bool _isGone(int status, String lower) {
    // 410 means just that: it was here, and it will not come back.
    if (status == 410) return true;
    if (!const {400, 404}.contains(status)) return false;
    // OpenRouter says this about the user's own privacy settings, or about web search. The AI itself is still there.
    if (lower.contains('data policy') || lower.contains('privacy') || lower.contains('endpoints found that support')) return false;
    if (lower.contains('model_not_found') || lower.contains('model_decommissioned') || lower.contains('no endpoints found') || lower.contains('is not a valid model')) return true;
    // "The model `x` does not exist", "models/x is not found for API version", "model: x" with not_found_error.
    // The model has to come first, so "file not found" or "tool not found for this model" is something else.
    return (lower.contains('not_found_error') && lower.contains('model:')) ||
        RegExp(r'models?\b[^{}]{0,120}?(not found|does not exist|no longer (available|supported)|has been (decommissioned|deprecated|retired|removed|shut down)|was (decommissioned|retired|removed))').hasMatch(lower);
  }

  /// MiniMax answers "fine" and puts the refusal inside.
  static bool _refused(Object? data) => data is Map && data['base_resp'] is Map && ((data['base_resp'] as Map)['status_code'] ?? 0) != 0;

  /// Checks the key and returns the models it can use, or throws AiProblem.
  Future<List<String>> models();

  Future<dynamic> get(Uri uri) async {
    final client = makeClient();
    try {
      final http.Response response;
      try {
        response = await client.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      } catch (_) {
        throw const AiProblem('offline');
      }
      if (response.statusCode != 200) throw problemFor(response.statusCode, response.body);
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (_refused(data)) throw problemFor(200, response.body);
      return data;
    } finally {
      client.close();
    }
  }

  /// Sends one request and waits for the whole answer, as pictures come in one piece.
  Future<Map> post(Uri uri, Object body) async {
    final client = makeClient();
    try {
      final http.Response response;
      try {
        response = await client
            .post(uri, headers: {'content-type': 'application/json', ...headers}, body: jsonEncode(body))
            .timeout(const Duration(minutes: 4));
      } catch (_) {
        throw const AiProblem('offline');
      }
      if (response.statusCode != 200) {
        final lower = response.body.toLowerCase();
        if (lower.contains('moderation') || lower.contains('safety')) throw const AiProblem('declined');
        // The company wants to know who the user is before it makes pictures. The key itself is fine.
        if (lower.contains('must be verified')) throw const AiProblem('picture_verify');
        throw problemFor(response.statusCode, response.body);
      }
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    } finally {
      client.close();
    }
  }

  /// Files the app has already read are added as words.
  static String withFiles(AiRequest r) => [
        r.text,
        for (final f in r.files)
          if (f.text != null) '[File: ${f.name}]\n${f.text}\n[End of file]',
      ].join('\n\n');
}

/// An AI whose company can also draw.
abstract interface class Draws {
  /// One picture and its kind, such as image/png. Throws AiProblem.
  Future<(Uint8List, String)> draw(String words);
}

/// The company's list changes often, so the app takes the newest everyday picture model on it.
String? pictureModel(Iterable<String> all, RegExp wanted) {
  final found = [for (final m in all) if (wanted.hasMatch(m) && !RegExp(r'\d{4}-\d\d|preview|edit').hasMatch(m)) m]..sort((a, b) => b.compareTo(a));
  return found.where((m) => m.contains('flare') || m.contains('flash')).where((m) => !m.contains('lite')).firstOrNull ?? found.firstOrNull;
}

class OpenAi extends KeyedAi implements Draws {
  OpenAi(super.key, super.makeClient);
  @override
  Uri url(AiRequest r) => Uri.https('api.openai.com', '/v1/responses');
  @override
  Map<String, String> get headers => {'authorization': 'Bearer $key'};
  @override
  Object body(AiRequest r) => {
        'model': r.model,
        'instructions': r.system,
        'stream': true,
        'store': r.keep,
        // These models think first, and the thinking counts too. Without extra room the answer itself can come out empty.
        'max_output_tokens': r.maxTokens + thinkingRoom,
        if (r.creativity != null) 'temperature': r.creativity,
        if (r.web) 'tools': [{'type': 'web_search'}],
        'input': [
          {
            'role': 'user',
            'content': [
              {'type': 'input_text', 'text': KeyedAi.withFiles(r)},
              for (final f in r.files)
                if (f.text == null && f.mime.startsWith('image/'))
                  {'type': 'input_image', 'image_url': 'data:${f.mime};base64,${base64Encode(f.bytes)}'}
                else if (f.text == null)
                  {'type': 'input_file', 'filename': f.name, 'file_data': 'data:${f.mime};base64,${base64Encode(f.bytes)}'},
            ],
          },
        ],
      };
  @override
  Iterable<AiPart> read(Map<String, dynamic> e) sync* {
    switch (e['type']) {
      case 'response.output_text.delta':
        yield AiPart(text: e['delta'] as String);
      case 'response.refusal.delta':
        throw const AiProblem('declined');
      case 'response.failed' || 'error':
        throw KeyedAi.problemFor(500, jsonEncode(e));
      case 'response.completed' || 'response.incomplete':
        final response = e['response'] as Map;
        final usage = response['usage'] as Map?;
        yield AiPart(
          inTokens: usage?['input_tokens'] as int?,
          outTokens: usage?['output_tokens'] as int?,
          sources: [
            for (final item in (response['output'] as List?) ?? const [])
              for (final part in ((item as Map)['content'] as List?) ?? const [])
                for (final a in ((part as Map)['annotations'] as List?) ?? const [])
                  if ((a as Map)['type'] == 'url_citation') Source('${a['title'] ?? a['url']}', '${a['url']}'),
          ],
        );
    }
  }

  @override
  Future<(Uint8List, String)> draw(String words) async {
    final list = await get(Uri.https('api.openai.com', '/v1/models')) as Map;
    final model = pictureModel([for (final m in list['data'] as List) (m as Map)['id'] as String], RegExp(r'^gpt-image'));
    if (model == null) throw const AiProblem('failed');
    final answer = await post(Uri.https('api.openai.com', '/v1/images/generations'), {'model': model, 'prompt': words, 'n': 1});
    final data = ((answer['data'] as List?)?.firstOrNull as Map?)?['b64_json'] as String?;
    if (data == null) throw const AiProblem('failed');
    return (base64Decode(data), 'image/png');
  }

  @override
  Future<List<String>> models() async {
    final data = await get(Uri.https('api.openai.com', '/v1/models')) as Map;
    // The list mixes in models for sound, pictures and search. Keep the chat ones.
    final skip = RegExp('image|audio|realtime|live|tts|transcribe|whisper|embed|moderation|dall|sora|instruct|search|babbage|davinci|codex');
    return [
      for (final m in data['data'] as List)
        if (RegExp(r'^(gpt-|o\d)').hasMatch((m as Map)['id'] as String) && !skip.hasMatch(m['id'] as String)) m['id'] as String,
    ]..sort((a, b) => b.compareTo(a));
  }
}

class Anthropic extends KeyedAi {
  Anthropic(super.key, super.makeClient);
  @override
  Uri url(AiRequest r) => Uri.https('api.anthropic.com', '/v1/messages');
  @override
  Map<String, String> get headers => {'x-api-key': key, 'anthropic-version': '2023-06-01'};
  @override
  Object body(AiRequest r) => {
        'model': r.model,
        'system': r.system,
        'stream': true,
        'max_tokens': r.maxTokens,
        if (r.creativity != null) 'temperature': r.creativity!.clamp(0, 1),
        if (r.web) 'tools': [{'type': 'web_search_20250305', 'name': 'web_search', 'max_uses': 3}],
        'messages': [
          {
            'role': 'user',
            'content': [
              for (final f in r.files)
                if (f.text == null)
                  {
                    'type': f.mime == 'application/pdf' ? 'document' : 'image',
                    'source': {'type': 'base64', 'media_type': f.mime, 'data': base64Encode(f.bytes)},
                  },
              {'type': 'text', 'text': KeyedAi.withFiles(r)},
            ],
          },
        ],
      };
  @override
  Iterable<AiPart> read(Map<String, dynamic> e) sync* {
    switch (e['type']) {
      case 'message_start':
        yield AiPart(inTokens: ((e['message'] as Map)['usage'] as Map?)?['input_tokens'] as int?);
      case 'content_block_delta':
        final delta = e['delta'] as Map;
        if (delta['type'] == 'text_delta') yield AiPart(text: delta['text'] as String);
        if (delta['type'] == 'citations_delta') {
          final c = delta['citation'] as Map;
          if (c['url'] != null) yield AiPart(sources: [Source('${c['title'] ?? c['url']}', '${c['url']}')]);
        }
      case 'message_delta':
        if ((e['delta'] as Map?)?['stop_reason'] == 'refusal') throw const AiProblem('declined');
        yield AiPart(outTokens: (e['usage'] as Map?)?['output_tokens'] as int?);
      case 'error':
        final type = (e['error'] as Map?)?['type'];
        throw AiProblem(type == 'overloaded_error' || type == 'rate_limit_error' ? 'limit' : 'failed');
    }
  }

  @override
  Future<List<String>> models() async {
    final data = await get(Uri.https('api.anthropic.com', '/v1/models', {'limit': '100'})) as Map;
    return [for (final m in data['data'] as List) (m as Map)['id'] as String];
  }
}

class Gemini extends KeyedAi implements Draws {
  Gemini(super.key, super.makeClient);
  @override
  Uri url(AiRequest r) =>
      Uri.https('generativelanguage.googleapis.com', '/v1beta/models/${r.model}:streamGenerateContent', {'alt': 'sse'});
  @override
  Map<String, String> get headers => {'x-goog-api-key': key};
  /// The only company here whose AI can watch a video.
  @override
  bool canRead(Attachment f) => super.canRead(f) || f.mime.startsWith('video/');
  @override
  Object body(AiRequest r) => {
        'systemInstruction': {'parts': [{'text': r.system}]},
        'generationConfig': {
          'maxOutputTokens': r.maxTokens + thinkingRoom,
          if (r.creativity != null) 'temperature': r.creativity,
          if (r.quick && RegExp(r'gemini-[3-9]').hasMatch(r.model)) 'thinkingConfig': {'thinkingLevel': 'low'},
        },
        if (r.web) 'tools': [{'google_search': <String, dynamic>{}}],
        'contents': [
          {
            'role': 'user',
            'parts': [
              for (final f in r.files)
                if (f.text == null) {'inline_data': {'mime_type': f.mime, 'data': base64Encode(f.bytes)}},
              {'text': KeyedAi.withFiles(r)},
            ],
          },
        ],
      };
  @override
  Iterable<AiPart> read(Map<String, dynamic> e) sync* {
    if ((e['promptFeedback'] as Map?)?['blockReason'] != null) throw const AiProblem('declined');
    final usage = e['usageMetadata'] as Map?;
    for (final c in (e['candidates'] as List?) ?? const []) {
      final candidate = c as Map;
      for (final p in ((candidate['content'] as Map?)?['parts'] as List?) ?? const []) {
        if ((p as Map)['text'] != null && p['thought'] != true) yield AiPart(text: p['text'] as String);
      }
      yield AiPart(sources: [
        for (final g in ((candidate['groundingMetadata'] as Map?)?['groundingChunks'] as List?) ?? const [])
          if ((g as Map)['web'] != null) Source('${(g['web'] as Map)['title']}', '${(g['web'] as Map)['uri']}'),
      ]);
      if (const {'SAFETY', 'PROHIBITED_CONTENT', 'BLOCKLIST'}.contains(candidate['finishReason'])) {
        throw const AiProblem('declined');
      }
    }
    if (usage != null) {
      yield AiPart(
        inTokens: usage['promptTokenCount'] as int?,
        outTokens: ((usage['candidatesTokenCount'] as int?) ?? 0) + ((usage['thoughtsTokenCount'] as int?) ?? 0),
      );
    }
  }

  @override
  Future<(Uint8List, String)> draw(String words) async {
    final list = await get(Uri.https('generativelanguage.googleapis.com', '/v1beta/models', {'pageSize': '200'})) as Map;
    final model = pictureModel([
      for (final m in list['models'] as List)
        if (((m as Map)['supportedGenerationMethods'] as List?)?.contains('generateContent') ?? false) (m['name'] as String).substring(7),
    ], RegExp('^gemini.*(image|banana)'));
    if (model == null) throw const AiProblem('failed');
    final answer = await post(Uri.https('generativelanguage.googleapis.com', '/v1beta/models/$model:generateContent'), {
      'contents': [
        {'role': 'user', 'parts': [{'text': words}]},
      ],
      'generationConfig': {'responseModalities': ['TEXT', 'IMAGE']},
    });
    for (final c in (answer['candidates'] as List?) ?? const []) {
      for (final p in (((c as Map)['content'] as Map?)?['parts'] as List?) ?? const []) {
        final picture = ((p as Map)['inlineData'] ?? p['inline_data']) as Map?;
        if (picture != null) return (base64Decode(picture['data'] as String), '${picture['mimeType'] ?? picture['mime_type'] ?? 'image/png'}');
      }
    }
    // No picture came back, which is how this company says no.
    throw const AiProblem('declined');
  }

  @override
  Future<List<String>> models() async {
    final data = await get(Uri.https('generativelanguage.googleapis.com', '/v1beta/models', {'pageSize': '200'})) as Map;
    final skip = RegExp('image|tts|audio|live|embed|robotics|computer');
    return [
      for (final m in data['models'] as List)
        if (((m as Map)['supportedGenerationMethods'] as List?)?.contains('generateContent') ?? false)
          if ((m['name'] as String).startsWith('models/gemini') && !skip.hasMatch(m['name'] as String))
            (m['name'] as String).substring(7),
    ];
  }
}

class Perplexity extends KeyedAi {
  Perplexity(super.key, super.makeClient);
  @override
  bool canRead(Attachment f) => f.text != null || f.mime.startsWith('image/');
  @override
  Uri url(AiRequest r) => Uri.https('api.perplexity.ai', '/v1/sonar');
  @override
  Map<String, String> get headers => {'authorization': 'Bearer $key'};
  @override
  Object body(AiRequest r) => {
        'model': r.model,
        'stream': true,
        'max_tokens': r.maxTokens,
        if (r.creativity != null) 'temperature': r.creativity,
        'messages': [
          {'role': 'system', 'content': r.system},
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': KeyedAi.withFiles(r)},
              for (final f in r.files)
                if (f.text == null)
                  {'type': 'image_url', 'image_url': {'url': 'data:${f.mime};base64,${base64Encode(f.bytes)}'}},
            ],
          },
        ],
      };
  @override
  Iterable<AiPart> read(Map<String, dynamic> e) sync* {
    final usage = e['usage'] as Map?;
    for (final c in (e['choices'] as List?) ?? const []) {
      final text = ((c as Map)['delta'] as Map?)?['content'];
      if (text is String && text.isNotEmpty) yield AiPart(text: text);
    }
    yield AiPart(
      inTokens: usage?['prompt_tokens'] as int?,
      outTokens: usage?['completion_tokens'] as int?,
      sources: [
        for (final s in (e['search_results'] as List?) ?? const [])
          Source('${(s as Map)['title'] ?? s['url']}', '${s['url']}'),
      ],
    );
  }

  @override
  Future<List<String>> models() async {
    // Perplexity has no free way to check a key, so this sends one very short question.
    await send(const AiRequest(ask: Ask.answer, system: 'Reply with OK.', text: 'OK', maxTokens: 16, model: 'sonar')).drain<void>();
    return const ['sonar', 'sonar-pro'];
  }
}

/// Companies that all talk the same way: Groq (which runs GPT-OSS), Mistral and AI Singapore.
class PlainChatAi extends KeyedAi {
  PlainChatAi(super.key, super.makeClient, this.host, this.path, this.wanted, {this.pictures = false});
  final String host;
  final String path;

  /// Which of the company's models are for chatting.
  final bool Function(String model) wanted;
  final bool pictures;
  @override
  bool canRead(Attachment f) => f.text != null || (pictures && f.mime.startsWith('image/'));
  @override
  Uri url(AiRequest r) => Uri.https(host, '$path/chat/completions');
  @override
  Map<String, String> get headers => {'authorization': 'Bearer $key'};
  @override
  Object body(AiRequest r) => {
        'model': r.model,
        'stream': true,
        'max_tokens': r.maxTokens,
        if (r.creativity != null) 'temperature': r.creativity,
        // GPT-OSS thinks first. A little is enough here, and leaves more of the free limit for answers.
        if (r.model.contains('gpt-oss')) 'reasoning_effort': 'low',
        // Groq lets GPT-OSS look things up on the web, also on the free key.
        if (r.web && host == 'api.groq.com' && r.model.contains('gpt-oss')) 'tools': [{'type': 'browser_search'}],
        'messages': [
          {'role': 'system', 'content': r.system},
          {
            'role': 'user',
            'content': r.files.every((f) => f.text != null)
                ? KeyedAi.withFiles(r)
                : [
                    {'type': 'text', 'text': KeyedAi.withFiles(r)},
                    for (final f in r.files)
                      if (f.text == null)
                        {'type': 'image_url', 'image_url': {'url': 'data:${f.mime};base64,${base64Encode(f.bytes)}'}},
                  ],
          },
        ],
      };
  @override
  Iterable<AiPart> read(Map<String, dynamic> e) sync* {
    if (e['error'] != null) throw KeyedAi.problemFor(500, jsonEncode(e));
    if (KeyedAi._refused(e)) throw KeyedAi.problemFor(200, jsonEncode(e));
    for (final c in (e['choices'] as List?) ?? const []) {
      final text = ((c as Map)['delta'] as Map?)?['content'];
      if (text is String && text.isNotEmpty) yield AiPart(text: text);
    }
    final usage = (e['usage'] ?? (e['x_groq'] as Map?)?['usage']) as Map?;
    if (usage != null) yield AiPart(inTokens: usage['prompt_tokens'] as int?, outTokens: usage['completion_tokens'] as int?);
  }

  @override
  Future<List<String>> models() async {
    final found = await get(Uri.https(host, '$path/models'));
    // Typhoon sends the bare list.
    final list = found is List ? found : (found as Map)['data'] as List;
    // A list with nothing in it is a broken answer. It does not say that this one AI is gone.
    if (list.isEmpty) throw const AiProblem('failed');
    return {for (final m in list) if (wanted((m as Map)['id'] as String)) m['id'] as String}.toList();
  }
}

/// Which AIs can look things up on the web with the user's key. The others are told to leave that to these.
bool canSearch(String ai) => const {'gemini', 'chatgpt', 'claude', 'perplexity', 'gpt-oss'}.contains(ai);

/// Turns a recording into words, with a key the user already has. No other company hears it.
/// Groq knows 99 languages and Mistral 13, so [hearingAi] looks at the language first.
String? hearingAi(String language, bool Function(String ai) hasKey) {
  const mistral = {'en', 'zh', 'hi', 'es', 'ar', 'fr', 'pt', 'ru', 'de', 'ja', 'ko', 'it', 'nl'};
  if (hasKey('gpt-oss')) return 'gpt-oss';
  if (hasKey('mistral-small') && mistral.contains(language)) return 'mistral-small';
  return hasKey('chatgpt') ? 'chatgpt' : null;
}

/// The languages in which an answer can be spoken without the device's own voice, which on most Android devices is Google's.
bool speaksItself(String language, bool Function(String ai) hasKey) =>
    hasKey('mistral-small') && const {'en', 'fr', 'de', 'es', 'nl', 'pt', 'it', 'hi', 'ar'}.contains(language);

/// Speaks with the user's own Mistral key. Each AI at the table keeps its own voice.
class OwnVoice {
  OwnVoice(this.key, this.makeClient);
  final String key;
  final ClientMaker makeClient;
  final _voices = <String, List<String>>{};
  String _model = '';

  Future<dynamic> _ask(String path, [Object? body]) async {
    final client = makeClient();
    try {
      final headers = {'authorization': 'Bearer $key', 'content-type': 'application/json'};
      final uri = Uri.parse('https://api.mistral.ai/v1/$path');
      final r = await (body == null ? client.get(uri, headers: headers) : client.post(uri, headers: headers, body: jsonEncode(body))).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw KeyedAi.problemFor(r.statusCode, r.body);
      return jsonDecode(utf8.decode(r.bodyBytes));
    } finally {
      client.close();
    }
  }

  /// Null when it did not work. The answer is on the screen, and the device can still read it.
  Future<Uint8List?> say(String text, String language, int who) async {
    try {
      if (_voices[language] == null) {
        final all = ((await _ask('audio/voices?limit=100') as Map)['items'] as List).cast<Map>();
        final fit = [for (final v in all) if (((v['languages'] as List?) ?? const []).any((l) => '$l'.toLowerCase().startsWith(language))) v];
        // One calm voice for each speaker comes before the cheerful and sad kinds of the same one.
        String name(Map v) => '${v['slug'] ?? v['name']}';
        fit.sort((a, b) => (name(a).contains('neutral') ? 0 : 1).compareTo(name(b).contains('neutral') ? 0 : 1));
        if (fit.isEmpty) return null;
        _voices[language] = [for (final v in fit) '${v['id']}'];
      }
      if (_model.isEmpty) {
        final names = [for (final m in (await _ask('models') as Map)['data'] as List) '${(m as Map)['id']}'].where((m) => m.contains('tts') && !m.contains('realtime')).toList()..sort();
        if (names.isEmpty) return null;
        _model = names.firstWhere((m) => m.endsWith('latest'), orElse: () => names.last);
      }
      final voices = _voices[language]!;
      final found = await _ask('audio/speech', {'model': _model, 'input': text, 'voice_id': voices[who % voices.length], 'response_format': 'mp3'}) as Map;
      return base64Decode(found['audio_data'] as String);
    } catch (_) {
      return null;
    }
  }
}

Future<String> soundToWords(String ai, String key, Uint8List wav, String language, ClientMaker makeClient) async {
  final (url, model) = switch (ai) {
    'gpt-oss' => ('https://api.groq.com/openai/v1/audio/transcriptions', 'whisper-large-v3-turbo'),
    'mistral-small' => ('https://api.mistral.ai/v1/audio/transcriptions', 'voxtral-mini-latest'),
    _ => ('https://api.openai.com/v1/audio/transcriptions', 'gpt-4o-mini-transcribe'),
  };
  final client = makeClient();
  try {
    final request = http.MultipartRequest('POST', Uri.parse(url))
      ..headers['authorization'] = 'Bearer $key'
      // Irish is not among the languages it knows by name, so there it listens for itself.
      ..fields.addAll({'model': model, if (language != 'ga') 'language': language})
      ..files.add(http.MultipartFile.fromBytes('file', wav, filename: 'talk.wav'));
    final http.StreamedResponse answer;
    final String body;
    try {
      answer = await client.send(request).timeout(const Duration(seconds: 20));
      body = utf8.decode(await answer.stream.toBytes().timeout(const Duration(seconds: 20)));
    } catch (_) {
      throw const AiProblem('offline');
    }
    if (answer.statusCode != 200) throw KeyedAi.problemFor(answer.statusCode, body, retryAfter: answer.headers['retry-after']);
    return '${(jsonDecode(body) as Map)['text'] ?? ''}'.trim();
  } finally {
    client.close();
  }
}

/// The address of a computer in the user's own home or office. Words may only go unlocked to a computer nearby.
Uri ownComputer(String typed) {
  final words = typed.trim();
  final uri = Uri.tryParse(words.contains('://') ? words : 'http://$words');
  if (uri == null || uri.host.isEmpty) throw const AiProblem('bad_address');
  final near = uri.host == 'localhost' || uri.host.endsWith('.local') || RegExp(r'^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)').hasMatch(uri.host);
  if (uri.scheme != 'https' && !(uri.scheme == 'http' && near)) throw const AiProblem('bad_address');
  return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 11434));
}

/// Free AIs that run on the user's own computer, through Ollama. In place of a key, the user gives the computer's address.
class OwnComputerAi extends PlainChatAi {
  OwnComputerAi(this.at, ClientMaker makeClient) : super('ollama', makeClient, at.host, '/v1', _chats);
  final Uri at;
  static bool _chats(String model) => !RegExp('embed').hasMatch(model);
  // The first answer waits until the computer has the AI in its memory.
  @override
  Duration get patience => const Duration(minutes: 5);
  @override
  Uri url(AiRequest r) => at.replace(path: '/v1/chat/completions');
  @override
  Future<List<String>> models() async {
    final data = await get(at.replace(path: '/v1/models')) as Map;
    return {for (final m in (data['data'] as List?) ?? const []) if (_chats((m as Map)['id'] as String)) m['id'] as String}.toList();
  }
}

KeyedAi keyedAi(String id, String key, ClientMaker makeClient) => switch (id) {
      'gpt-oss' => PlainChatAi(key, makeClient, 'api.groq.com', '/openai/v1', (m) => m.contains('gpt-oss') && !m.contains('safeguard')),
      'mistral-small' => PlainChatAi(key, makeClient, 'api.mistral.ai', '/v1',
          (m) => RegExp(r'^(open-)?(mistral|ministral)-').hasMatch(m) && !RegExp('embed|ocr|moderation').hasMatch(m), pictures: true),
      'apertus' => PlainChatAi(key, makeClient, 'api.publicai.co', '/v1', (m) => m.contains('apertus')),
      'sea-lion' => PlainChatAi(key, makeClient, 'api.sea-lion.ai', '/v1', (m) => m.endsWith('-IT')),
      'chatgpt' => OpenAi(key, makeClient),
      'claude' => Anthropic(key, makeClient),
      'gemini' => Gemini(key, makeClient),
      'ollama' => OwnComputerAi(ownComputer(key), makeClient),
      'perplexity' => Perplexity(key, makeClient),
      _ => _fromField(id, key, makeClient),
    };

KeyedAi _fromField(String id, String key, ClientMaker makeClient) {
  if (services[aiById(id).from] case final s?) {
    // The makers also offer models that only watch, search or sort. Those can't chat.
    return PlainChatAi(key, makeClient, s.host, s.path, (m) => RegExp(_models[id]!).hasMatch(m) && !RegExp('guard|embed|rerank|moderation').hasMatch(m));
  }
  final own = ownAis.where((a) => a.id == id).firstOrNull;
  if (own == null) throw const AiProblem('not_open');
  final at = Uri.parse(own.address);
  // Sound, pictures and search models can't chat.
  return PlainChatAi(key, makeClient, at.authority, at.path, (m) => !RegExp('embed|whisper|tts|image|rerank|moderation|guard').hasMatch(m));
}

/// Where each company hands out keys.
const keyPages = {
  'chatgpt': 'https://platform.openai.com/api-keys',
  'claude': 'https://platform.claude.com/settings/keys',
  'gemini': 'https://aistudio.google.com/apikey',
  'gemini-flash': 'https://aistudio.google.com/apikey',
  'perplexity': 'https://www.perplexity.ai/account/api/keys',
  'gpt-oss': 'https://console.groq.com/keys',
  'mistral-small': 'https://console.mistral.ai/api-keys',
  'apertus': 'https://platform.publicai.co',
  'sea-lion': 'https://playground.sea-lion.ai',
  'ollama': 'https://ollama.com/download',
};

/// Each company's own page about getting a key. Carl, Jan 1, 2027. Found on that day. Where a company has none that was found, only the app's own steps show.
const _guides = {
  'chatgpt': 'https://developers.openai.com/api/docs/quickstart',
  'claude': 'https://platform.claude.com/docs/en/get-api-key',
  'gemini': 'https://ai.google.dev/gemini-api/docs/api-key',
  'gemini-flash': 'https://ai.google.dev/gemini-api/docs/api-key',
  'perplexity': 'https://docs.perplexity.ai/docs/getting-started/quickstart',
  'gpt-oss': 'https://console.groq.com/docs/quickstart',
  'mistral-small': 'https://docs.mistral.ai/getting-started/quickstarts/studio/activate-and-generate-api-key',
  'apertus': 'https://platform.publicai.co',
  // By service, for the AIs that come through one.
  'openrouter': 'https://openrouter.ai/docs/api-keys',
  'groq': 'https://console.groq.com/docs/quickstart',
  'xai': 'https://docs.x.ai/docs/quickstart',
  'cohere': 'https://docs.cohere.com/docs/rate-limits',
  'deepseek': 'https://api-docs.deepseek.com/',
  'inception': 'https://docs.inceptionlabs.ai/get-started',
  'arcee': 'https://docs.arcee.ai/',
  'poolside': 'https://docs.poolside.ai/api/authentication',
  'publicai': 'https://platform.publicai.co',
  'moonshot': 'https://platform.kimi.ai/docs/get-api-key',
  'minimax': 'https://platform.minimax.io/docs/guides/quickstart-preparation',
  'stepfun': 'https://platform.stepfun.ai/docs/en/quickstart/overview',
  'xiaomi': 'https://mimo.mi.com/docs/en-US/quick-start/summary/first-api-call',
  'upstage': 'https://console.upstage.ai/docs/getting-started/quick-start',
  'sarvam': 'https://docs.sarvam.ai/api/getting-started/quickstart',
};

/// The guides that the company also has in another language.
const _guidesIn = {
  'claude': {
    'es': 'https://platform.claude.com/docs/es/get-api-key',
    'pt': 'https://platform.claude.com/docs/pt-BR/get-api-key',
    'ru': 'https://platform.claude.com/docs/ru/get-api-key',
  },
  'mistral-small': {'fr': 'https://docs.mistral.ai/fr/getting-started/quickstarts/studio/activate-and-generate-api-key'},
  'xiaomi': {'zh': 'https://mimo.mi.com/docs/zh-CN/quick-start/summary/first-api-call'},
};

/// The company's own guide to its key, in [language] where it has one. Null if none was found.
String? keyGuide(AiInfo a, String language) {
  final id = _guides.containsKey(a.id) ? a.id : a.from;
  return _guidesIn[id]?[language] ?? _guides[id];
}

/// Companies that pay B² when someone buys through a link here. There are none yet.
/// A company in this list gets the words "We earn money if you buy" beside its link.
const affiliates = <String>{};

/// The company that gives out the key. It is not always the one that made the AI.
String keyCompany(AiInfo a) => switch (a.id) { 'gpt-oss' => 'Groq', 'ollama' => 'Ollama', _ => services[a.from]?.name ?? a.maker };

/// The page where this AI's key is made. Null for one the user added by its address.
String? keyPage(AiInfo a) => keyPages[a.id] ?? services[a.from]?.keyPage;

/// AIs that open with the same key.
String keyFamily(String ai) => ai == 'gpt-oss' ? 'groq' : ai == 'apertus' ? 'publicai' : aiById(ai).from.isEmpty ? ai : aiById(ai).from;

/// AIs whose company gives a free key, by place. Google allows its free key for an app's users only outside
/// Europe, the UK and Switzerland, so there Gemini is listed with the paid ones.
List<String> freeKeysIn(String region) => switch (region) {
      'eu' => const ['gpt-oss'],
      'sea' => const ['gemini', 'gpt-oss', 'sea-lion'],
      _ => const ['gemini', 'gpt-oss'],
    };

/// The low-cost model to start with, if the key offers it.
String startingModel(String ai, List<String> models) {
  for (final word in switch (ai) {
    'chatgpt' => const ['luna', 'mini', 'nano'],
    'claude' => const ['haiku'],
    'gemini' => const ['flash-lite', 'flash'],
    'gpt-oss' => const ['gpt-oss-20b'],
    'mistral-small' => const ['mistral-small-latest', 'mistral-small'],
    'sea-lion' => const ['SEA-LION'],
    'ollama' => const ['gpt-oss'],
    'perplexity' => const ['sonar'],
    // The smaller ones answer sooner and cost less.
    _ => const ['flash', 'lite', 'mini', 'small', 'turbo'],
  }) {
    for (final m in models) {
      if (m.contains(word)) return m;
    }
  }
  return models.first;
}

/// Stands in for the built-in AIs in a test copy. It is not an AI: every answer is written here.
class PracticeAi extends Ai {
  PracticeAi(this.id, {this.pause = const Duration(milliseconds: 18)});
  final String id;
  final Duration pause;

  /// Set by the test tools, to try what happens when an AI runs out.
  static final usedUp = <String>{};

  @override
  Stream<AiPart> send(AiRequest r) async* {
    if (usedUp.contains(id)) throw const AiProblem('limit');
    final q = r.lastUserText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final short = q.length > 90 ? '${q.substring(0, 90)}…' : q;
    final wantsCode = RegExp(r'\bcode\b|function|python|script', caseSensitive: false).hasMatch(q);
    final text = switch (r.ask) {
      Ask.answer => wantsCode
          ? 'Practice answer. Here is a small sample to test the code tools:\n\n```python\ndef average(numbers):\n    return sum(numbers) / len(numbers)\n```\n\nIt has one planted bug, so try the review button.'
          : 'Practice answer about "$short".\n\n1. Decide what finished looks like.\n2. Do the smallest useful piece first.\n3. Check it with someone who will use it.\n\n[[ADD]]Decide what finished looks like[[/ADD]]\n[[ADD]]Do the smallest useful piece first, about \$300[[/ADD]]',
      Ask.combine =>
        'Practice combined answer: decide what finished looks like, check it with a real user early, then build the smallest useful piece.\n\nThey agreed on starting small.\n\nThey disagreed on when to check it with a user.',
      Ask.watchdog => 'Check this: the \$300 figure is a guess with no source. Look up a current price before relying on it.',
      Ask.codeReview =>
        'Practice review: average() fails when the list is empty, because it divides by zero.\n\n```python\ndef average(numbers):\n    return sum(numbers) / len(numbers) if numbers else 0\n```',
      Ask.dispatch => jsonEncode([
          for (final m in RegExp(r'^\[(\S+)\] (.+)$', multiLine: true).allMatches(r.text))
            {'who': m[1], 'task': 'Practice job for ${m[2]!.split(' (').first}', 'done': 'One short piece is written'},
        ]),
      Ask.work => 'Practice work: one short piece, as asked.',
      Ask.check => 'OK',
      Ask.report => 'Practice report: every piece is in, and the sale starts on Saturday. About 90% of shops do this.',
      Ask.filter => 'Check this: "About 90% of shops do this" has no source.',
      Ask.improve => _improve(r.text),
      Ask.safety => _safety(r.text),
    };
    for (final word in text.splitMapJoin(RegExp(r'\s+'), onMatch: (m) => '${m[0]}\u0000').split('\u0000')) {
      if (pause > Duration.zero) await Future<void>.delayed(pause);
      yield AiPart(text: word);
    }
  }

  static String _improve(String text) => jsonEncode([
        for (final (find, replace, why) in const [
          ('teh', 'the', 'Spelling'),
          ('Me and Dana was', 'Dana and I were', 'Grammar'),
          ('nobody new', 'nobody knew', 'Spelling'),
          ('a example', 'an example', 'Grammar'),
          ('very unique', 'unique', 'Clarity'),
        ])
          if (text.contains(find)) {'find': find, 'replace': replace, 'why': why},
        if (text.contains('delve into'))
          {'find': 'delve into', 'replace': 'look at', 'why': 'This may read as machine-written', 'machine': true},
      ]);

  /// A few plain test phrases, only so the safety screens can be tried.
  static String _safety(String text) {
    final last = text.split('\n').last.toLowerCase();
    if (last.contains('test crisis')) return '{"level":"orange","category":"self"}';
    if (last.contains('test hate')) return '{"level":"yellow","category":"hate"}';
    if (last.contains('test threat')) return '{"level":"red","category":"violence"}';
    if (last.contains('test under 18')) return '{"level":"red","category":"under18"}';
    return '{"level":"green","category":"none"}';
  }
}
