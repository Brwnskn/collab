// A tutor for the app's own Help that runs on the device. What the model writes is only ever read as the number of a topic.
// No conversation, key or project file goes to it, and nothing that is asked here leaves the device.
import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:http/http.dart' as http;
import 'package:llamadart/llamadart.dart';
import 'package:path_provider/path_provider.dart';

import 'help_find.dart';

const localTutorId = 'collabrater-tutor';
const localTutorName = 'CollabRater Tutor';
const tutorModelUrl = 'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf';
const tutorModelHash = '74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db';
const tutorMaxBytes = 510000000;

abstract interface class StarterTutor {
  bool get ready;
  Future<String?> answer(String question, String language);

  /// Ends the answer that is being looked for. A download goes on.
  void cancel();
}

/// The only accepted output is exactly one candidate number. The returned
/// material is the app's reviewed, localized Help, not the model's prose.
int? tutorChoice(String output, int count) {
  if (!RegExp(r'^[1-9][0-9]?$').hasMatch(output.trim())) return null;
  final number = int.tryParse(output.trim());
  return number != null && number <= count ? number - 1 : null;
}

/// Reading almost 500 MB takes seconds, so it is done beside the screen and only when the file has just come in.
Future<bool> _isTheModel(String path) => Isolate.run(() async {
      final f = File(path);
      return await f.exists() && await f.length() <= tutorMaxBytes && (await sha256.bind(f.openRead()).first).toString() == tutorModelHash;
    });

class DeviceTutor extends ChangeNotifier implements StarterTutor {
  DeviceTutor(this.file);
  final File file;
  bool _ready = false, _installing = false, _answering = false;
  double? _progress;
  http.Client? _download;
  int _downloads = 0, _generation = 0;
  LlamaEngine? _engine;
  Timer? _rest;

  @override
  bool get ready => _ready;
  bool get installing => _installing;

  /// How much of the download is here, from 0 to 1. Null while that is unknown.
  double? get progress => _progress;

  /// Written once the file was checked, with its size and its time. While both are the same, the start of the app needn't read it all again.
  File get _mark => File('${file.path}.ok');
  Future<String> _markOf() async {
    final s = await file.stat();
    return '$tutorModelHash ${s.size} ${s.modified.millisecondsSinceEpoch}';
  }

  /// Null where the tutor can't run: it begins on Android, on phones and tablets with 64 bits and room for four AIs, which is 4 GB of memory.
  /// There the Help and the spoken lesson teach as before.
  static Future<DeviceTutor?> open({required int seats}) async {
    if (!Platform.isAndroid || seats < 4 || !const {Abi.androidArm64, Abi.androidX64}.contains(Abi.current())) return null;
    try {
      final root = await getApplicationSupportDirectory();
      final tutor = DeviceTutor(File('${root.path}/tutor/qwen2.5-0.5b-instruct-q4_k_m.gguf'));
      tutor._ready = await tutor.file.exists() && await tutor._mark.exists() && await tutor._mark.readAsString() == await tutor._markOf();
      return tutor;
    } catch (_) {
      return null;
    }
  }

  /// Only the Download button calls this, after the user has read what it is and how large it is. It goes on when the page is closed.
  Future<bool> install() async {
    if (_ready) return true;
    if (_installing || _answering) return false;
    _installing = true;
    _progress = null;
    notifyListeners();
    final part = File('${file.path}.part'), client = _download = http.Client(), mine = ++_downloads;
    IOSink? sink;
    try {
      await file.parent.create(recursive: true);
      if (await part.exists()) await part.delete();
      final response = await client.send(http.Request('GET', Uri.parse(tutorModelUrl))).timeout(const Duration(seconds: 45));
      final all = response.contentLength ?? 0;
      if (response.statusCode != 200 || all > tutorMaxBytes) return false;
      sink = part.openWrite();
      var bytes = 0, shown = 0;
      await for (final some in response.stream.timeout(const Duration(seconds: 45))) {
        if (mine != _downloads) return false;
        bytes += some.length;
        if (bytes > tutorMaxBytes) return false;
        sink.add(some);
        // A few megabytes at a time: the memory stays small and the screen isn't drawn again for every packet.
        if (bytes - shown > 2 * 1024 * 1024) {
          shown = bytes;
          await sink.flush();
          _progress = all == 0 ? null : bytes / all;
          notifyListeners();
        }
      }
      await sink.close();
      sink = null;
      if (mine != _downloads || !await _isTheModel(part.path) || mine != _downloads) return false;
      await part.rename(file.path);
      await _mark.writeAsString(await _markOf(), flush: true);
      _ready = true;
      return true;
    } catch (_) {
      return false;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close();
      _download = null;
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      _installing = false;
      notifyListeners();
    }
  }

  void stopDownload() {
    _downloads++;
    _download?.close();
  }

  /// Takes the model off the device and gives its room back.
  Future<void> remove() async {
    cancel();
    _ready = false;
    notifyListeners();
    await _sleep();
    for (final f in [_mark, file]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  @override
  void cancel() {
    _generation++;
    try {
      _engine?.cancelGeneration();
    } catch (_) {}
  }

  Future<void> _sleep() async {
    _rest?.cancel();
    final engine = _engine;
    _engine = null;
    try {
      await engine?.dispose();
    } catch (_) {}
  }

  @override
  Future<String?> answer(String question, String language) async {
    if (!_ready || _answering || _installing || question.trim().isEmpty || question.length > 500) return null;
    final topics = topicsFor(question, language, most: 5);
    if (topics.isEmpty) return null;
    _answering = true;
    _rest?.cancel();
    final mine = ++_generation;
    try {
      final engine = _engine ??= await LlamaEngine.load(
        LlamaModel(ModelSource.path(file.path)),
        params: const LlamaCppModelParams(contextSize: 2048, gpuLayers: 0),
      );
      if (mine != _generation) return null;
      final candidates = [for (final (i, t) in topics.indexed) '${i + 1}. ${t.title}'].join('\n');
      final output = StringBuffer();
      await for (final chunk in engine.create([
        const LlamaChatMessage.fromText(
            role: LlamaChatRole.system,
            text: 'You classify questions about CollabRater. Output only the number of the Help topic that best answers the question. Output 0 if none applies. Do not answer the question itself.'),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: 'Help topics:\n$candidates\n\nQuestion:\n$question'),
      ], params: const GenerationParams(maxTokens: 8, temp: 0.0))) {
        if (mine != _generation) return null;
        output.write(chunk.text);
      }
      if (mine != _generation) return null;
      final chosen = tutorChoice(output.toString(), topics.length);
      return chosen == null ? null : '${topics[chosen].title}\n\n${topics[chosen].text}';
    } catch (_) {
      unawaited(_sleep());
      return null;
    } finally {
      _answering = false;
      // The next question is quick, and after a while the memory is free again.
      _rest = Timer(const Duration(minutes: 2), _sleep);
    }
  }

  @override
  void dispose() {
    stopDownload();
    cancel();
    unawaited(_sleep());
    super.dispose();
  }
}
