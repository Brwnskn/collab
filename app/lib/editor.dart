import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

import 'ai.dart';
import 'export.dart';
import 'models.dart';
import 'panels.dart' show editorFonts;
import 'ui.dart';
import 'workspace.dart';

/// One simple word editor, shared by every chat. It works without internet.
class EditorScreen extends StatefulWidget {
  const EditorScreen(this.w, {super.key, this.doc, this.insert, required this.toChat, required this.onEmail, required this.onClose, this.onBack, this.onTouch});
  final Workspace w;
  final Doc? doc;
  final String? insert;
  final ValueChanged<String> toChat;
  final ValueChanged<Doc> onEmail;

  /// Takes the editor off the board.
  final VoidCallback onClose;

  /// Back to the list of finished work, when it was opened from there.
  final VoidCallback? onBack;

  /// Called for every change, so the window does not close while the user writes.
  final VoidCallback? onTouch;
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late Doc _doc;
  late QuillController _text;
  StreamSubscription<Object?>? _watch;
  List<Suggestion>? _suggestions;
  bool _checking = false;
  String? _problem;
  Workspace get w => widget.w;

  @override
  void initState() {
    super.initState();
    // The user's own newest document, not one a team finished.
    var own = widget.doc ?? w.docs.where((d) => d.chat == null).firstOrNull;
    if (own == null) {
      own = Doc(title: '', content: [{'insert': '\n'}]);
      w.docs.insert(0, own);
    }
    _open(own);
    if (widget.insert case final words?) {
      final end = _text.document.length - 1;
      _text.replaceText(end, 0, '${end > 0 ? '\n' : ''}$words', null);
    }
  }

  void _open(Doc doc) {
    _doc = doc;
    Document content;
    try {
      content = Document.fromJson(doc.content);
    } catch (_) {
      content = Document();
    }
    _text = QuillController(document: content, selection: const TextSelection.collapsed(offset: 0));
    _suggestions = null;
    _watch = _text.document.changes.listen((_) => _save());
  }

  void _save() {
    widget.onTouch?.call();
    _doc.content = _text.document.toDelta().toJson();
    w.changed();
  }

  void _close() {
    _watch?.cancel();
    _text.dispose();
  }

  void _switch(Doc doc) => setState(() {
        _close();
        _open(doc);
      });

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  String get _title => _doc.title.isEmpty ? T.of(context).untitled : _doc.title;

  Future<void> _improve() async {
    final t = T.of(context);
    final words = _text.document.toPlainText();
    if (words.trim().isEmpty) return;
    setState(() {
      _checking = true;
      _problem = null;
    });
    try {
      final found = await w.improve(words.length > 24000 ? words.substring(0, 24000) : words);
      if (mounted) setState(() => _suggestions = found);
    } on AiProblem catch (e) {
      if (mounted) setState(() => _problem = e.name == 'not_open' ? t.improveNeedsAi : problemWords(t, e.name, t.editor));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _drop(Suggestion s) => setState(() => _suggestions!.remove(s));

  void _accept(Suggestion s) {
    final at = _text.document.toPlainText().indexOf(s.find);
    if (at >= 0) _text.replaceText(at, s.find.length, s.replace, TextSelection.collapsed(offset: at + s.replace.length));
    _drop(s);
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final help = _help(context, t);
    return LayoutBuilder(builder: (context, box) {
    final wide = box.maxWidth >= 900;
    return Scaffold(
      key: const Key('editor'),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.onBack == null ? null : IconButton(key: const Key('backToWork'), tooltip: t.finishedWork, icon: const Icon(Icons.arrow_back), onPressed: widget.onBack),
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: InkWell(
          onTap: () async {
            final name = await askText(context, t.rename, start: _doc.title);
            if (name != null && name.trim().isNotEmpty) {
              setState(() => _doc.title = name.trim());
              w.changed();
            }
          },
          child: Text(_title, overflow: TextOverflow.ellipsis),
        ),
        actions: [
          // A phone has no room for the words, so there it is a button with a picture.
          if (box.maxWidth < 560)
            IconButton.filledTonal(key: const Key('improve'), tooltip: _checking ? t.checking : t.improve, icon: const Icon(Icons.auto_fix_high), onPressed: _checking ? null : _improve)
          else
            FilledButton(key: const Key('improve'), onPressed: _checking ? null : _improve, child: Text(_checking ? t.checking : t.improve)),
          PopupMenuButton<String>(
            tooltip: t.documentOptions,
            onSelected: (v) async {
              switch (v) {
                case 'new':
                  final d = Doc(title: '', content: [{'insert': '\n'}]);
                  w.docs.insert(0, d);
                  _switch(d);
                case 'chat':
                  final words = _text.document.toPlainText().trim();
                  widget.toChat(words);
                  widget.onClose();
                case 'word' || 'pdf':
                  await exportBlocks(context, _title, blocksFromDoc(_text.document.toDelta().toJson(), font: w.settings.editorFont), pdf: v == 'pdf');
                case 'email':
                  widget.onEmail(_doc);
                case 'delete':
                  if (!await confirm(context, t.deleteDocQuestion, t.delete) || !mounted) return;
                  w.docs.remove(_doc);
                  if (w.docs.isEmpty) w.docs.add(Doc(title: '', content: [{'insert': '\n'}]));
                  w.changed();
                  _switch(w.docs.first);
                default:
                  if (v.startsWith('p:')) {
                    _doc.project = v == 'p:' ? null : v.substring(2);
                    w.changed();
                  } else {
                    _switch(w.docs.firstWhere((d) => d.id == v));
                  }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'new', child: Text(t.newDocument)),
              PopupMenuItem(value: 'chat', child: Text(t.sendToChat)),
              PopupMenuItem(value: 'word', child: Text(t.saveWord)),
              PopupMenuItem(value: 'pdf', child: Text(t.savePdf)),
              PopupMenuItem(value: 'email', child: Text(t.emailSend)),
              PopupMenuItem(value: 'delete', child: Text(t.delete)),
              for (final p in w.projects)
                CheckedPopupMenuItem(value: 'p:${_doc.project == p.id ? '' : p.id}', checked: _doc.project == p.id, child: Text(p.name)),
              const PopupMenuDivider(),
              for (final d in w.docs)
                CheckedPopupMenuItem(value: d.id, checked: d == _doc, child: Text(d.title.isEmpty ? t.untitled : d.title)),
            ],
          ),
          IconButton(key: const Key('closeEditor'), tooltip: t.close, icon: const Icon(Icons.close), onPressed: widget.onClose),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: QuillSimpleToolbar(
              controller: _text,
              config: QuillSimpleToolbarConfig(
                multiRowsDisplay: false,
                showStrikeThrough: false,
                showInlineCode: false,
                showColorButton: false,
                showBackgroundColorButton: false,
                showCodeBlock: false,
                showQuote: false,
                showIndent: false,
                showLink: false,
                showSubscript: false,
                showSuperscript: false,
                showListCheck: false,
                buttonOptions: QuillSimpleToolbarButtonOptions(
                  fontFamily: QuillToolbarFontFamilyButtonOptions(items: {
                    for (final f in editorFonts) f: f,
                    'Default': 'Clear',
                  }),
                  fontSize: const QuillToolbarFontSizeButtonOptions(items: {
                    '10': '10', '12': '12', '14': '14', '16': '16', '18': '18', '24': '24', '32': '32', 'Default': '0',
                  }),
                ),
              ),
            ),
          ),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 820),
                    margin: const EdgeInsets.all(16),
                    color: Theme.of(context).colorScheme.surface,
                    // Words without a font of their own are shown in the user's default font.
                    child: DefaultTextStyle.merge(
                      style: TextStyle(fontFamily: w.settings.editorFont.isEmpty ? null : w.settings.editorFont),
                      child: QuillEditor.basic(
                        key: ValueKey(_doc.id),
                        controller: _text,
                        config: QuillEditorConfig(padding: const EdgeInsets.all(28), expands: true, placeholder: t.startWriting),
                      ),
                    ),
                  ),
                ),
              ),
              if (wide && help != null) SizedBox(width: 340, child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: help)),
            ]),
          ),
          if (!wide && help != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .4),
              child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: help),
            ),
        ]),
      ),
    );
    });
  }

  Widget? _help(BuildContext context, T t) {
    if (_problem case final p?) return Note(p, icon: Icons.info_outline);
    final found = _suggestions;
    if (found == null) return null;
    return Gap([
      Text(found.isEmpty ? t.nothingToFix : t.youDecide),
      for (final s in found)
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Gap(space: 6, [
              Text(s.find, style: const TextStyle(decoration: TextDecoration.lineThrough)),
              Text(s.replace, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(s.machine ? '${s.why}. ${t.machineNote}' : s.why, style: soft(context)),
              Wrap(spacing: 6, children: [
                FilledButton(onPressed: () => _accept(s), child: Text(t.accept)),
                OutlinedButton(onPressed: () => _drop(s), child: Text(t.ignore)),
                TextButton(
                  onPressed: () {
                    w.learn(s.find);
                    _drop(s);
                  },
                  child: Text(t.myWay),
                ),
              ]),
            ]),
          ),
        ),
    ]);
  }
}
