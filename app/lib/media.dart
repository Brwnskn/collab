import 'dart:async' show unawaited;
import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:calls/calls.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';

import 'board.dart' show showSource;
import 'device.dart';
import 'files.dart';
import 'mail.dart';
import 'mail_microsoft.dart';
import 'models.dart' show Attachment;
import 'sound.dart';
import 'ui.dart';

String _clock(double seconds) => '${seconds ~/ 60}:${(seconds % 60).toStringAsFixed(1).padLeft(4, '0')}';

/// The frame around each tool on the board: its name, an X, and its controls.
class _Tool extends StatelessWidget {
  const _Tool({required this.title, required this.onClose, required this.children, this.everywhere = false});
  final String title;
  final VoidCallback onClose;
  final List<Widget> children;

  /// The mixer and the editors need Android. Calls and email do not.
  final bool everywhere;
  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Row(children: [
          Expanded(child: heading(context, title)),
          IconButton(key: const Key('closeTool'), tooltip: t.close, icon: const Icon(Icons.close), onPressed: onClose),
        ]),
        const SizedBox(height: 8),
        if (!mediaWorks && !everywhere) Note(t.androidOnly, icon: Icons.phone_android) else Gap(children),
      ]),
    );
  }
}

Widget _slide(BuildContext context, String label, double value, double low, double high, String words, ValueChanged<double>? on) => Row(children: [
      SizedBox(width: 96, child: Text(label)),
      Expanded(child: Slider(value: value.clamp(low, max(low, high)), min: low, max: max(low + .001, high), onChanged: on, semanticFormatterCallback: (_) => words)),
      SizedBox(width: 56, child: Text(words, textAlign: TextAlign.end)),
    ]);

/// Shared by the mixer and the sound editor: opening, playing and saving sounds.
mixin _Sounds<W extends StatefulWidget> on State<W> {
  bool busy = false;
  bool playing = false;
  int _plays = 0;
  final _mine = <String>[];

  Future<String> _place(String end) async {
    final path = '${(await getTemporaryDirectory()).path}/${DateTime.now().microsecondsSinceEpoch}$end';
    _mine.add(path);
    return path;
  }

  Future<R?> hold<R>(Future<R?> Function() job) async {
    setState(() => busy = true);
    try {
      return await job();
    } catch (_) {
      if (mounted) tell(context, T.of(context).mediaFailed);
      return null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<Track?> openTrack() => hold(() async {
        final found = await openMedia('audio/*');
        if (found == null) return null;
        _mine.add(found.path);
        final samples = await _place('.pcm');
        final how = await decodeSound(found.path, samples);
        final length = await File(samples).length() / (2 * how.channels * how.rate);
        return Track(name: found.name, path: samples, rate: how.rate, channels: how.channels, length: length);
      });

  Future<String?> _mix(List<Track> tracks) async {
    final out = await _place('.wav');
    await compute(mixDown, ([for (final t in tracks) t.toMap()], out));
    return out;
  }

  Future<void> play(List<Track> tracks) async {
    if (playing) {
      await stopPlaying();
      if (mounted) setState(() => playing = false);
      return;
    }
    final path = await hold(() => _mix(tracks));
    if (path == null || !mounted) return;
    final started = await playMedia(path);
    if (!mounted) return;
    setState(() => playing = started);
    // The button goes back to Play when the sound is over.
    final mine = ++_plays;
    final long = [for (final t in tracks) t.end].fold(0.0, max);
    await Future<void>.delayed(Duration(milliseconds: (long * 1000).ceil() + 300));
    if (mounted && playing && mine == _plays) setState(() => playing = false);
  }

  Future<bool?> keep(List<Track> tracks, String name) => hold(() async {
        final path = await _mix(tracks);
        final done = await saveMedia('$name.wav', path!);
        if (done && mounted) tell(context, savedWords(T.of(context)));
        return null;
      });

  void tidy() {
    if (mediaWorks) stopPlaying().ignore();
    for (final path in _mine) {
      File(path).delete().ignore();
    }
  }
}

/// Up to 19 sounds side by side, each with its own volume, side and place in time.
class MixerTool extends StatefulWidget {
  const MixerTool({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  State<MixerTool> createState() => _MixerToolState();
}

class _MixerToolState extends State<MixerTool> with _Sounds {
  int _channels = 3;
  final _tracks = <int, Track>{};

  @override
  void dispose() {
    tidy();
    super.dispose();
  }

  List<Track> get _on => [for (final e in _tracks.entries) if (e.key < _channels && !e.value.mute) e.value];

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final longest = [for (final x in _tracks.values) x.length, 60.0].reduce(max);
    return _Tool(title: t.mixer, onClose: widget.onClose, children: [
      Text(t.mixerNote),
      DropdownButtonFormField<int>(
        decoration: InputDecoration(labelText: t.channels),
        initialValue: _channels,
        items: [for (final n in const [3, 5, 7, 11, 17, 19]) DropdownMenuItem(value: n, child: Text('$n'))],
        onChanged: (v) => setState(() => _channels = v!),
      ),
      if (busy) const LinearProgressIndicator(),
      Wrap(spacing: 8, runSpacing: 4, children: [
        FilledButton.icon(onPressed: busy || (_on.isEmpty && !playing) ? null : () => play(_on), icon: Icon(playing ? Icons.stop : Icons.play_arrow), label: Text(playing ? t.stop : t.play)),
        OutlinedButton(onPressed: busy || _on.isEmpty ? null : () => keep(_on, t.mixer), child: Text(t.saveSound)),
      ]),
      for (var i = 0; i < _channels; i++)
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('${i + 1}. ${_tracks[i]?.name ?? t.emptyChannel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
                if (_tracks[i] case final x?) ...[
                  IconButton(tooltip: t.mute, isSelected: x.mute, icon: const Icon(Icons.volume_up), selectedIcon: const Icon(Icons.volume_off), onPressed: () => setState(() => x.mute = !x.mute)),
                  IconButton(tooltip: t.remove, icon: const Icon(Icons.close), onPressed: () => setState(() => _tracks.remove(i))),
                ] else
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final x = await openTrack();
                            if (x != null && mounted) setState(() => _tracks[i] = x);
                          },
                    child: Text(t.openSound),
                  ),
              ]),
              if (_tracks[i] case final x?) ...[
                _slide(context, t.volume, x.volume, 0, 2, '${(x.volume * 100).round()}%', (v) => setState(() => x.volume = v)),
                _slide(context, t.leftRight, x.side, -1, 1, x.side.abs() < .05 ? '0' : '${x.side < 0 ? 'L' : 'R'} ${(x.side.abs() * 100).round()}', (v) => setState(() => x.side = v)),
                _slide(context, t.startsAt, x.start, 0, longest, _clock(x.start), (v) => setState(() => x.start = v)),
              ],
            ]),
          ),
        ),
    ]);
  }
}

/// One sound: cut the ends, change the volume and fade it.
class SoundTool extends StatefulWidget {
  const SoundTool({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  State<SoundTool> createState() => _SoundToolState();
}

class _SoundToolState extends State<SoundTool> with _Sounds {
  Track? _track;

  @override
  void dispose() {
    tidy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final x = _track;
    return _Tool(title: t.audioEditor, onClose: widget.onClose, children: [
      Text(t.audioNote),
      OutlinedButton(
        onPressed: busy
            ? null
            : () async {
                final found = await openTrack();
                if (found != null && mounted) setState(() => _track = found);
              },
        child: Text(t.openSound),
      ),
      if (busy) const LinearProgressIndicator(),
      if (x != null) ...[
        Text(x.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        _slide(context, t.cutFrom, x.from, 0, x.length, _clock(x.from), (v) => setState(() => x.from = min(v, max(0, x.to - .1)))),
        _slide(context, t.cutTo, x.to, 0, x.length, _clock(x.to), (v) => setState(() => x.to = max(v, min(x.length, x.from + .1)))),
        _slide(context, t.volume, x.volume, 0, 2, '${(x.volume * 100).round()}%', (v) => setState(() => x.volume = v)),
        _slide(context, t.fadeIn, x.fadeIn, 0, 10, _clock(x.fadeIn), (v) => setState(() => x.fadeIn = v)),
        _slide(context, t.fadeOut, x.fadeOut, 0, 10, _clock(x.fadeOut), (v) => setState(() => x.fadeOut = v)),
        Wrap(spacing: 8, runSpacing: 4, children: [
          FilledButton.icon(onPressed: busy ? null : () => play([x]), icon: Icon(playing ? Icons.stop : Icons.play_arrow), label: Text(playing ? t.stop : t.play)),
          OutlinedButton(onPressed: busy ? null : () => keep([x], x.name.split('.').first), child: Text(t.saveSound)),
        ]),
      ],
    ]);
  }
}

/// One video: cut the ends, and keep or drop its sound.
class VideoTool extends StatefulWidget {
  const VideoTool({super.key, required this.onClose});
  final VoidCallback onClose;
  @override
  State<VideoTool> createState() => _VideoToolState();
}

class _VideoToolState extends State<VideoTool> with _Sounds {
  String? _path;
  String _name = '';
  double _length = 0, _from = 0, _to = 0;
  bool _sound = true;
  Uint8List? _first, _last;

  @override
  void dispose() {
    tidy();
    super.dispose();
  }

  Future<bool?> _open() => hold(() async {
        final found = await openMedia('video/*');
        if (found == null) return null;
        _mine.add(found.path);
        final length = await mediaLength(found.path) / 1000;
        _path = found.path;
        _name = found.name;
        _length = _to = length;
        _from = 0;
        await _look();
        return null;
      });

  Future<void> _look() async {
    final path = _path!;
    final first = await videoFrame(path, (_from * 1000).round());
    final last = await videoFrame(path, (max(0, _to - .1) * 1000).round());
    if (mounted) {
      setState(() {
        _first = first;
        _last = last;
      });
    }
  }

  Future<bool?> _save() => hold(() async {
        final out = await _place('.mp4');
        await cutVideo(_path!, out, (_from * 1000).round(), (_to * 1000).round(), sound: _sound);
        final done = await saveMedia('${_name.split('.').first}.mp4', out);
        if (done && mounted) tell(context, savedWords(T.of(context)));
        return null;
      });

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    Widget still(String label, Uint8List? picture) => Expanded(
          child: Column(children: [
            AspectRatio(aspectRatio: 16 / 9, child: ColoredBox(color: Colors.black, child: picture == null ? null : Image.memory(picture, fit: BoxFit.contain, gaplessPlayback: true))),
            Text(label),
          ]),
        );
    return _Tool(title: t.videoEditor, onClose: widget.onClose, children: [
      Text(t.videoNote),
      OutlinedButton(onPressed: busy ? null : _open, child: Text(t.openVideo)),
      if (busy) const LinearProgressIndicator(),
      if (_path != null) ...[
        Text(_name, style: const TextStyle(fontWeight: FontWeight.bold)),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [still(t.cutFrom, _first), const SizedBox(width: 12), still(t.cutTo, _last)]),
        _slide(context, t.cutFrom, _from, 0, _length, _clock(_from), (v) => setState(() => _from = min(v, max(0, _to - .5)))),
        _slide(context, t.cutTo, _to, 0, _length, _clock(_to), (v) => setState(() => _to = max(v, min(_length, _from + .5)))),
        OutlinedButton(onPressed: busy ? null : () => hold<bool>(() async {
                    await _look();
                    return true;
                  }), child: Text(t.showPictures)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(t.keepSound), value: _sound, onChanged: (v) => setState(() => _sound = v)),
        FilledButton(onPressed: busy ? null : _save, child: Text(t.saveVideo)),
      ],
    ]);
  }
}

/// Video calls in another company's service, which never go through B².
typedef CallService = ({String id, String name, String start, List<String> hosts});
const callServices = <CallService>[
  (id: 'meet', name: 'Google Meet', start: 'https://meet.google.com/new', hosts: ['meet.google.com']),
  (id: 'teams', name: 'Microsoft Teams', start: 'https://teams.microsoft.com/', hosts: ['teams.microsoft.com', 'teams.live.com']),
  (id: 'zoom', name: 'Zoom', start: 'https://zoom.us/start/videomeeting', hosts: ['zoom.us', 'zoom.com']),
];

/// The full address of an invitation, or null if it does not belong to this service.
String? callLink(CallService service, String words) {
  var link = words.trim();
  if (!link.contains('://')) link = 'https://$link';
  final uri = Uri.tryParse(link);
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.path.length < 2) return null;
  return service.hosts.any((h) => uri.host == h || uri.host.endsWith('.$h')) ? link : null;
}

class CallTool extends StatefulWidget {
  const CallTool(this.service, {super.key, required this.onClose});
  final CallService service;
  final VoidCallback onClose;
  @override
  State<CallTool> createState() => _CallToolState();
}

class _CallToolState extends State<CallTool> {
  final _link = TextEditingController();
  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _join() {
    final link = callLink(widget.service, _link.text);
    link == null ? tell(context, T.of(context).callBadLink(widget.service.name)) : openLink(link);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return _Tool(title: widget.service.name, onClose: widget.onClose, everywhere: true, children: [
      Text(t.callNote(widget.service.name)),
      FilledButton.icon(key: const Key('startCall'), onPressed: () => openLink(widget.service.start), icon: const Icon(Icons.video_call), label: Text(t.callStart)),
      TextField(
        key: const Key('callLink'),
        controller: _link,
        decoration: InputDecoration(labelText: t.callLink),
        keyboardType: TextInputType.url,
        textDirection: TextDirection.ltr,
        autocorrect: false,
        onSubmitted: (_) => _join(),
      ),
      OutlinedButton(key: const Key('joinCall'), onPressed: _join, child: Text(t.callJoin)),
    ]);
  }
}

/// Shows someone's picture. The tests put something else here, because they have no video engine.
typedef ShowPicture = Widget Function(MediaStream stream, {required bool own});

/// CollabRater's own video call: start or join, everyone's picture, and the buttons for microphone, camera and hanging up.
class OwnCallTool extends StatefulWidget {
  const OwnCallTool(this.call, {super.key, required this.onClose, this.show = _Picture.new});
  final OwnCall call;
  final VoidCallback onClose;
  final ShowPicture show;
  @override
  State<OwnCallTool> createState() => _OwnCallToolState();
}

class _OwnCallToolState extends State<OwnCallTool> {
  final _invitation = TextEditingController();
  @override
  void dispose() {
    _invitation.dispose();
    super.dispose();
  }

  String? _words(T t, CallTrouble? trouble) => switch (trouble) {
        null => null,
        CallTrouble.full => t.callFull,
        CallTrouble.over => t.callOver,
        CallTrouble.noWay => t.callNoWay,
        CallTrouble.signedOut || CallTrouble.server => t.errOther,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.call,
        builder: (context, _) {
          final t = T.of(context), c = widget.call, trouble = _words(t, c.trouble);
          return _Tool(title: t.ownCall, onClose: widget.onClose, everywhere: true, children: [
            if (trouble != null) Note(trouble, icon: Icons.error_outline),
            if (c.stage != CallStage.inside) ..._door(t, c) else ..._room(context, t, c),
          ]);
        },
      );

  List<Widget> _door(T t, OwnCall c) {
    final ready = c.possible && c.stage == CallStage.out;
    return [
      Text(t.ownCallNote),
      if (!c.possible) Note(t.callNotYet, icon: Icons.info_outline),
      if (c.stage == CallStage.starting) ...[const LinearProgressIndicator(), Text(t.callConnecting)],
      FilledButton.icon(key: const Key('ownStart'), onPressed: ready ? c.start : null, icon: const Icon(Icons.video_call), label: Text(t.callStart)),
      TextField(
        key: const Key('ownInvitation'),
        controller: _invitation,
        enabled: ready,
        decoration: InputDecoration(labelText: t.callPaste),
        textDirection: TextDirection.ltr,
        autocorrect: false,
      ),
      OutlinedButton(key: const Key('ownJoin'), onPressed: ready ? () => c.join(_invitation.text) : null, child: Text(t.callJoin)),
    ];
  }

  List<Widget> _room(BuildContext context, T t, OwnCall c) {
    final colors = Theme.of(context).colorScheme;
    final others = c.others;
    Widget tile(MediaStream? stream, {bool own = false}) {
      final seen = stream != null && stream.getVideoTracks().isNotEmpty && (!own || c.camera);
      return AspectRatio(
        aspectRatio: 4 / 3,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: colors.surfaceContainerHighest,
            child: Stack(fit: StackFit.expand, children: [
              // Also without a picture, because the sound comes out of the same place.
              if (stream != null && (seen || !own)) widget.show(stream, own: own),
              if (!seen) Icon(Icons.person, size: 56, color: colors.onSurfaceVariant),
              if (own)
                Align(
                  alignment: AlignmentDirectional.bottomStart,
                  child: Container(
                    margin: const EdgeInsets.all(8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
                    child: Text(t.you, style: const TextStyle(color: Colors.white)),
                  ),
                ),
            ]),
          ),
        ),
      );
    }

    Widget button(String key, IconData icon, String words, bool on, VoidCallback? tap) => IconButton.filledTonal(
          key: Key(key),
          tooltip: words,
          isSelected: on,
          iconSize: 28,
          onPressed: tap,
          icon: Icon(icon),
        );
    return [
      if (!c.connected) Text(t.callConnecting) else if (others.isEmpty) Text(t.callWaiting),
      if (c.devicesRefused) Note(t.callNoDevice, icon: Icons.videocam_off_outlined),
      LayoutBuilder(builder: (context, room) {
        final all = [
          for (final o in others.entries) KeyedSubtree(key: ValueKey(o.key), child: tile(o.value)),
          KeyedSubtree(key: const ValueKey('own'), child: tile(c.mine, own: true)),
        ];
        // Two beside each other where there is room, or where one under the other would get too long. Three on a large screen.
        final beside = all.length > 4 && room.maxWidth >= 900 ? 3 : all.length > 4 || (room.maxWidth >= 480 && all.length > 1) ? 2 : 1;
        final width = ((room.maxWidth - 12 * (beside - 1)) / beside).floorToDouble();
        return Wrap(spacing: 12, runSpacing: 12, children: [for (final a in all) SizedBox(key: a.key, width: width, child: a)]);
      }),
      Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
        button('callMic', c.microphone && c.hasMicrophone ? Icons.mic : Icons.mic_off, t.callMic, c.microphone && c.hasMicrophone, c.hasMicrophone ? () => c.setMicrophone(!c.microphone) : null),
        button('callCamera', c.camera && c.hasCamera ? Icons.videocam : Icons.videocam_off, t.camera, c.camera && c.hasCamera, c.hasCamera ? () => c.setCamera(!c.camera) : null),
        if (onPhone && c.hasCamera) button('callFlip', Icons.cameraswitch_outlined, t.callFlip, false, c.otherCamera),
        FilledButton.icon(
          key: const Key('callHangUp'),
          style: FilledButton.styleFrom(backgroundColor: colors.error, foregroundColor: colors.onError),
          onPressed: c.hangUp,
          icon: const Icon(Icons.call_end),
          label: Text(t.callHangUp),
        ),
      ]),
      const Divider(),
      Text(t.callInvite),
      SelectableText(c.invitation, key: const Key('callInvitation'), textDirection: TextDirection.ltr, style: Theme.of(context).textTheme.bodySmall),
      OutlinedButton.icon(
        key: const Key('callCopy'),
        onPressed: () async {
          await copyText(c.invitation);
          if (context.mounted) tell(context, t.copied);
        },
        icon: const Icon(Icons.copy),
        label: Text(t.copy),
      ),
    ];
  }
}

/// The real picture and sound of one person.
class _Picture extends StatefulWidget {
  const _Picture(this.stream, {required this.own});
  final MediaStream stream;
  final bool own;
  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  final _screen = RTCVideoRenderer();
  bool _ready = false, _gone = false;

  @override
  void initState() {
    super.initState();
    _screen.initialize().then((_) {
      if (_gone) return _screen.dispose();
      _screen.srcObject = widget.stream;
      setState(() => _ready = true);
    });
  }

  @override
  void didUpdateWidget(_Picture old) {
    super.didUpdateWidget(old);
    if (_ready) _screen.srcObject = widget.stream;
  }

  @override
  void dispose() {
    _gone = true;
    if (_ready) {
      _screen.srcObject = null;
      _screen.dispose();
    }
    super.dispose();
  }

  // My own picture is turned like a mirror. The others see it the right way round.
  @override
  Widget build(BuildContext context) => _ready
      ? RTCVideoView(_screen, mirror: widget.own, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain)
      : const SizedBox.expand();
}

/// Where an email can be written: the device's own email app, or a website.
enum MailPlace { app, gmail, outlook }

/// The address that opens a new email with the words filled in. Nothing is sent until the user sends it there.
String mailLink(MailPlace place, {String to = '', String subject = '', String words = ''}) {
  final e = Uri.encodeComponent;
  // Email addresses keep their @ and commas, so every email app understands them.
  final people = e(to.trim()).replaceAll('%40', '@').replaceAll('%2C', ',');
  final body = e(words.trim().replaceAll('\r\n', '\n').replaceAll('\n', '\r\n'));
  return switch (place) {
    MailPlace.app => 'mailto:$people?subject=${e(subject.trim())}&body=$body',
    MailPlace.gmail => 'https://mail.google.com/mail/?view=cm&fs=1&to=$people&su=${e(subject.trim())}&body=$body',
    MailPlace.outlook => 'https://outlook.live.com/mail/0/deeplink/compose?to=$people&subject=${e(subject.trim())}&body=$body',
  };
}

/// Longer addresses than this are cut off or refused, so the words are copied instead.
bool mailFits(MailPlace place, String link) => link.length <= (place != MailPlace.app ? 6000 : onPhone ? 50000 : 1800);

/// Starts an email in the user's own account. Nothing is sent from here.
class EmailTool extends StatefulWidget {
  const EmailTool({super.key, required this.onClose, required this.onRead, this.to = '', this.subject = '', this.words = ''});
  final VoidCallback onClose, onRead;
  final String to, subject, words;
  @override
  State<EmailTool> createState() => _EmailToolState();
}

class _EmailToolState extends State<EmailTool> {
  late final _to = TextEditingController(text: widget.to);
  late final _subject = TextEditingController(text: widget.subject);
  late final _words = TextEditingController(text: widget.words);
  @override
  void dispose() {
    for (final c in [_to, _subject, _words]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _write(MailPlace place) async {
    final t = T.of(context);
    var link = mailLink(place, to: _to.text, subject: _subject.text, words: _words.text);
    if (!mailFits(place, link)) {
      await copyText(_words.text);
      link = mailLink(place, to: _to.text, subject: _subject.text);
      if (mounted) tell(context, t.emailCopied);
    }
    if (!await openMail(link) && mounted) tell(context, t.emailNone);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    return _Tool(title: t.email, onClose: widget.onClose, everywhere: true, children: [
      FilledButton.tonalIcon(key: const Key('readMail'), onPressed: widget.onRead, icon: const Icon(Icons.inbox_outlined), label: Text(t.mailRead)),
      Text(t.emailNote),
      TextField(
        key: const Key('emailTo'),
        controller: _to,
        decoration: InputDecoration(labelText: t.emailTo),
        keyboardType: TextInputType.emailAddress,
        textDirection: TextDirection.ltr,
        autocorrect: false,
      ),
      TextField(key: const Key('emailSubject'), controller: _subject, decoration: InputDecoration(labelText: t.emailSubject)),
      TextField(key: const Key('emailWords'), controller: _words, decoration: InputDecoration(labelText: t.emailWords, alignLabelWithHint: true), minLines: 5, maxLines: 12),
      Text(t.emailWith),
      for (final (place, name) in [(MailPlace.app, t.emailApp), (MailPlace.gmail, 'Gmail'), (MailPlace.outlook, 'Outlook')])
        OutlinedButton.icon(key: Key('mail-${place.name}'), onPressed: () => _write(place), icon: const Icon(Icons.mail_outline), label: Text(name)),
    ]);
  }
}

/// The user's own inbox, to read. An AI sees an email only when the user adds it to a message.
class InboxTool extends StatefulWidget {
  const InboxTool({super.key, required this.account, required this.onAccount, required this.onRenewed, required this.onUse, required this.onReply, required this.onClose, this.line, this.app = microsoftApp});
  final MailAccount? account;
  final ValueChanged<MailAccount?> onAccount;

  /// The same account has a new key from Microsoft, which has to be saved.
  final ValueChanged<MailAccount> onRenewed;
  final ValueChanged<Attachment> onUse;
  final void Function(String to, String subject) onReply;
  final VoidCallback onClose;

  /// Only for tests.
  final MailLine? line;

  /// CollabRater's number at Microsoft. Empty in a copy that was made without it.
  final String app;
  @override
  State<InboxTool> createState() => _InboxToolState();
}

class _InboxToolState extends State<InboxTool> {
  late MailAccount? _account = widget.account;
  final _address = TextEditingController(), _password = TextEditingController(), _server = TextEditingController();
  List<Letter>? _letters;
  Letter? _open;
  MailWords? _words;
  String? _problem;
  bool _busy = false;

  /// The code for Microsoft's page, while the app waits for the user to sign in there.
  MicrosoftCode? _code;

  @override
  void initState() {
    super.initState();
    if (_account != null) unawaited(_read(_account!));
  }

  @override
  void dispose() {
    for (final c in [_address, _password, _server]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _do(Future<void> Function() work) async {
    if (_busy) return;
    final onRenewed = widget.onRenewed;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      await work();
    } on MailProblem catch (e) {
      problem = e.name;
    }
    // After every piece of work, also when it failed or the page was closed meanwhile.
    if (_account case final a? when a.keys?.renewed ?? false) {
      a.keys!.renewed = false;
      onRenewed(a);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _problem = problem;
      });
    }
  }

  Future<void> _read(MailAccount a) => _do(() async {
        final letters = widget.line == null ? await readInbox(a) : await readInbox(a, line: widget.line!);
        if (!mounted) return;
        _letters = letters;
        // Only a password that works is kept.
        if (_account != a) widget.onAccount(_account = a);
        _password.clear();
      });

  bool _isAddress(String words) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(words);

  /// Signs in on Microsoft's own page, for Outlook, Hotmail and companies that have their email there.
  void _microsoft() {
    final address = _address.text.trim();
    if (!_isAddress(address)) return setState(() => _problem = 'login');
    MailAccount? account;
    unawaited(_do(() async {
      final code = await askMicrosoft(app: widget.app);
      if (!mounted) return;
      setState(() => _code = code);
      try {
        account = await waitForMicrosoft(address, code, app: widget.app, stopped: () => !mounted || _code != code);
      } finally {
        if (_code == code) _code = null;
      }
    }).then((_) {
      if (mounted && account != null) unawaited(_read(account!));
    }));
  }

  void _connect() {
    final address = _address.text.trim();
    if (!_isAddress(address)) return setState(() => _problem = 'login');
    if (microsoftMail(address)) return widget.app.isEmpty ? setState(() => _problem = 'microsoft') : _microsoft();
    if (_password.text.isEmpty) return setState(() => _problem = 'login');
    final server = _server.text.trim();
    unawaited(_read(MailAccount(address, _password.text, server.isEmpty ? mailServer(address) : server)));
  }

  /// The next older emails, under the ones that are here.
  void _older() => unawaited(_do(() async {
        final here = _letters!;
        final before = here.map((l) => l.place).reduce(min);
        final more = widget.line == null ? await readInbox(_account!, before: before) : await readInbox(_account!, before: before, line: widget.line!);
        final known = {for (final l in here) l.uid};
        _letters = [...here, ...more.where((l) => !known.contains(l.uid))];
      }));

  /// Shows a file where the app can, and otherwise saves it on the device.
  void _file(Letter l, int which) => unawaited(_do(() async {
        final words = _words!;
        // The email was larger than the app takes, so its last file is not whole.
        if (words.cut && which == words.files.length - 1) return tell(context, T.of(context).mailCut);
        final (:name, :bytes) = words.files[which];
        Attachment? file;
        try {
          file = readFile(name, bytes);
        } on FileProblem {
          file = null;
        }
        if (!mounted) return;
        final t = T.of(context);
        if (file != null) {
          unawaited(showSource(context, file, widget.onUse));
        } else {
          final done = await saveFile(name, bytes);
          if (done && mounted) tell(context, savedWords(t));
        }
      }));

  void _show(Letter l) {
    setState(() {
      _open = l;
      _words = null;
    });
    unawaited(_do(() async {
      final words = widget.line == null ? await readLetter(_account!, l.uid) : await readLetter(_account!, l.uid, line: widget.line!);
      if (!mounted || _open != l) return;
      setState(() => _words = words);
      if (!words.cut) return;
      // The words are on the screen. Now the large files come.
      final whole = widget.line == null ? await readLetter(_account!, l.uid, whole: true) : await readLetter(_account!, l.uid, whole: true, line: widget.line!);
      if (mounted && _open == l) _words = whole;
    }));
  }

  void _use(Letter l, String words) {
    final text = 'From: ${l.from}\nSubject: ${l.subject}\nDate: ${l.date?.toLocal() ?? ''}\n\n$words';
    final name = l.subject.replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ').replaceAll(RegExp(' +'), ' ').trim();
    widget.onUse(Attachment(name: '${name.isEmpty ? 'Email' : String.fromCharCodes(name.runes.take(40)).trim()}.txt', mime: 'text/plain', bytes: utf8.encode(text), text: text));
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context), l = _open, letters = _letters;
    final trouble = switch (_problem) {
      null => null,
      'microsoft' => t.mailMicrosoft,
      'login' => t.mailRefused,
      'microsoft-off' => t.mailImapOff,
      'microsoft-again' || 'microsoft-no' => t.mailMicrosoftNo,
      _ => t.mailOffline,
    };
    return _Tool(title: l == null ? t.mailRead : l.subject, onClose: l == null ? widget.onClose : () => setState(() => _open = null), everywhere: true, children: [
      if (_busy) const LinearProgressIndicator(),
      if (trouble != null) Note(trouble),
      if (l != null) ...[
        Text(l.from, style: const TextStyle(fontWeight: FontWeight.w600)),
        if (_words case final words?) ...[
          SelectableText(words.text, style: const TextStyle(height: 1.5)),
          if (words.cut && !_busy) Note(t.mailCut),
          for (final (i, f) in words.files.indexed)
            ListTile(
              key: Key('mailFile-$i'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.attach_file),
              title: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: TextButton(onPressed: _busy ? null : () => _file(l, i), child: Text(t.open)),
              onTap: _busy ? null : () => _file(l, i),
            ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(key: const Key('mailUse'), onPressed: () => _use(l, words.text), child: Text(t.useFile)),
            OutlinedButton(key: const Key('mailReply'), onPressed: () => widget.onReply(l.replyTo, l.subject), child: Text(t.mailReply)),
          ]),
        ] else if (!_busy)
          TextButton(onPressed: () => _show(l), child: Text(t.tryAgain)),
      ] else if (_code case final code?) ...[
        Text(t.mailCode),
        Center(child: SelectableText(code.code, key: const Key('microsoftCode'), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 3))),
        Wrap(spacing: 8, runSpacing: 8, children: [
          CopyButton(code.code),
          FilledButton(key: const Key('microsoftPage'), onPressed: () => openLink(code.page), child: Text(t.mailCodeOpen)),
          TextButton(key: const Key('microsoftStop'), onPressed: () => setState(() => _code = null), child: Text(t.close)),
        ]),
        Text(t.mailMicrosoftPrivate, style: soft(context)),
      ] else if (_account == null) ...[
        Text(widget.app.isEmpty ? '${t.mailNote} ${t.mailMicrosoft}' : '${t.mailNote} ${t.mailMicrosoftHow}'),
        TextField(key: const Key('mailAddress'), controller: _address, decoration: InputDecoration(labelText: t.email), keyboardType: TextInputType.emailAddress, textDirection: TextDirection.ltr, autocorrect: false),
        TextField(key: const Key('mailPassword'), controller: _password, decoration: InputDecoration(labelText: t.mailPassword), obscureText: true, textDirection: TextDirection.ltr),
        TextField(key: const Key('mailServer'), controller: _server, decoration: InputDecoration(labelText: t.mailServer, helperText: t.automatic), textDirection: TextDirection.ltr, autocorrect: false),
        FilledButton(key: const Key('mailConnect'), onPressed: _busy ? null : _connect, child: Text(t.mailRead)),
        if (widget.app.isNotEmpty) OutlinedButton(key: const Key('mailMicrosoft'), onPressed: _busy ? null : _microsoft, child: Text(t.mailWithMicrosoft)),
        Text(widget.app.isEmpty ? t.mailPrivate : '${t.mailPrivate} ${t.mailMicrosoftPrivate}', style: soft(context)),
      ] else ...[
        if (letters != null && letters.isEmpty) Text(t.mailEmpty),
        for (final x in letters ?? const <Letter>[])
          ListTile(
            key: Key('letter-${x.uid}'),
            contentPadding: EdgeInsets.zero,
            title: Text(x.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: x.seen ? null : const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(x.from, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: x.date == null ? null : Text(MaterialLocalizations.of(context).formatShortMonthDay(x.date!.toLocal())),
            onTap: _busy ? null : () => _show(x),
          ),
        if (letters != null && letters.isNotEmpty && letters.every((x) => x.place > 1))
          TextButton(key: const Key('mailOlder'), onPressed: _busy ? null : _older, child: Text(t.mailOlder)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (_problem == 'microsoft-again' && widget.app.isNotEmpty)
            FilledButton(
              key: const Key('microsoftAgain'),
              onPressed: () {
                _address.text = _account!.address;
                _microsoft();
              },
              child: Text(t.mailWithMicrosoft),
            ),
          OutlinedButton(key: const Key('mailAgain'), onPressed: _busy ? null : () => _read(_account!), child: Text(t.mailCheck)),
          TextButton(
            key: const Key('mailStop'),
            onPressed: _busy
                ? null
                : () {
                    widget.onAccount(null);
                    setState(() {
                      _account = null;
                      _letters = null;
                    });
                  },
            child: Text(t.mailStop),
          ),
        ]),
      ],
    ]);
  }
}
