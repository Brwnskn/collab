import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'files.dart';
import 'models.dart';
import 'ui.dart';

/// Services the user already has. CollabRater opens them, and never signs in to them.
/// [reads] is true where a link to a shared document can be read straight into a message.
typedef Connection = ({String id, String name, String start, IconData icon, bool reads});
const connections = <Connection>[
  (id: 'drive', name: 'Google Drive', start: 'https://drive.google.com/', icon: Icons.add_to_drive, reads: false),
  (id: 'docs', name: 'Google Docs', start: 'https://docs.google.com/document/', icon: Icons.article_outlined, reads: true),
  (id: 'calendar', name: 'Google Calendar', start: 'https://calendar.google.com/', icon: Icons.calendar_month_outlined, reads: false),
  (id: 'onedrive', name: 'OneDrive', start: 'https://onedrive.live.com/', icon: Icons.cloud_outlined, reads: false),
  (id: 'github', name: 'GitHub', start: 'https://github.com/', icon: Icons.code, reads: true),
];

/// Where a shared document's words can be read, and a name for it. Null if the link is not one of these.
({Uri at, String name})? sharedFile(String words) {
  var link = words.trim();
  if (!link.contains('://')) link = 'https://$link';
  final uri = Uri.tryParse(link);
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) return null;
  final parts = uri.pathSegments;
  if (uri.host == 'docs.google.com') {
    final d = parts.indexOf('d');
    if (d < 1 || d + 1 >= parts.length || !RegExp(r'^[\w-]{20,}$').hasMatch(parts[d + 1])) return null;
    final kind = switch (parts[d - 1]) { 'document' => 'txt', 'spreadsheets' => 'csv', _ => null };
    if (kind == null) return null;
    return (
      at: Uri.https('docs.google.com', '/${parts[d - 1]}/d/${parts[d + 1]}/export', {'format': kind}),
      name: kind == 'txt' ? 'Google Docs.txt' : 'Google Sheets.csv',
    );
  }
  if (uri.host == 'github.com' && parts.length >= 5 && parts[2] == 'blob') {
    return (at: Uri(scheme: 'https', host: 'raw.githubusercontent.com', pathSegments: [parts[0], parts[1], ...parts.skip(3)]), name: parts.last);
  }
  return null;
}

/// Reads a shared document. It asks as a stranger would, so a private one stays private.
Future<Attachment> fetchShared(({Uri at, String name}) file, {http.Client? client}) async {
  final own = client ?? http.Client();
  try {
    final answer = await own.send(http.Request('GET', file.at)).timeout(const Duration(seconds: 20));
    // A sign-in page comes back instead of the document when it isn't shared.
    if (answer.statusCode != 200 || (answer.headers['content-type'] ?? '').contains('text/html')) throw const FileProblem('not_shared');
    final bytes = BytesBuilder(copy: false);
    await for (final part in answer.stream.timeout(const Duration(seconds: 20))) {
      bytes.add(part);
      if (bytes.length > fileLimit) throw const FileProblem('too_big');
    }
    return readFile(file.name, bytes.takeBytes());
  } on FileProblem {
    rethrow;
  } catch (_) {
    throw const FileProblem('not_shared');
  } finally {
    if (client == null) own.close();
  }
}

/// The board's page for one service.
class ConnectionTool extends StatefulWidget {
  const ConnectionTool(this.service, {super.key, required this.onClose, required this.onFile});
  final Connection service;
  final VoidCallback onClose;
  final ValueChanged<Attachment> onFile;
  @override
  State<ConnectionTool> createState() => _ConnectionToolState();
}

class _ConnectionToolState extends State<ConnectionTool> {
  final _link = TextEditingController();
  bool _reading = false;
  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final t = T.of(context);
    final name = widget.service.name;
    final file = sharedFile(_link.text);
    if (file == null) return tell(context, t.linkBad(name));
    setState(() => _reading = true);
    try {
      final read = await fetchShared(file);
      if (!mounted) return;
      widget.onFile(read);
      widget.onClose();
    } on FileProblem catch (e) {
      if (mounted) tell(context, switch (e.name) { 'too_big' => t.fileTooBig, 'unknown_type' => t.fileUnknown, 'damaged' => t.fileDamaged, _ => t.linkBad(name) });
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final s = widget.service;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Row(children: [
          Expanded(child: heading(context, s.name)),
          IconButton(key: const Key('closeTool'), tooltip: t.close, icon: const Icon(Icons.close), onPressed: widget.onClose),
        ]),
        const SizedBox(height: 8),
        Gap([
          Text(t.connectionNote(s.name)),
          FilledButton.icon(key: const Key('openConnection'), onPressed: () => openLink(s.start), icon: Icon(s.icon), label: Text(t.openService(s.name))),
          if (s.reads) ...[
            TextField(
              key: const Key('sharedLink'),
              controller: _link,
              decoration: InputDecoration(labelText: t.sharedLink),
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              autocorrect: false,
              onSubmitted: (_) => _reading ? null : _add(),
            ),
            Text(t.sharedNote),
            OutlinedButton(key: const Key('addShared'), onPressed: _reading ? null : _add, child: Text(t.addToMessageButton)),
          ] else if (s.id != 'calendar')
            Text(t.cloudFiles),
        ]),
      ]),
    );
  }
}
