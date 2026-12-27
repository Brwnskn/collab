import 'package:flutter/material.dart';

import 'ai.dart';
import 'colors.dart';
import 'ui.dart';
import 'workspace.dart';

/// Every chatbot with its color, who makes it and what it is good for. Tapping one changes its color.
Future<void> showColorPage(BuildContext context, Workspace w) => showPanel(
      context,
      T.of(context).colorsTitle,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final t = T.of(context);
          return Gap(space: 8, [
            Text(t.colorsNote),
            for (final ai in allAis.followedBy(laterAis)) _box(context, t, w, ai),
          ]);
        },
      ),
    );

Widget _box(BuildContext context, T t, Workspace w, AiInfo ai) {
  final fill = aiColor(ai.id, w.settings.colors);
  final ink = onColor(fill);
  return Material(
    key: Key('colorOf-${ai.id}'),
    color: fill,
    // The edge keeps pale and dark colors from vanishing into the window.
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => showColors(context, w, ai.id),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ai.name == ai.maker ? ai.name : '${ai.name} · ${ai.maker}', style: TextStyle(color: ink, fontWeight: FontWeight.bold)),
              Text(t.goodFor(ai.good.map((g) => goodWord(t, g)).join(', ')), style: TextStyle(color: ink)),
              if (laterAis.contains(ai)) Text(t.notYet, style: TextStyle(color: ink)),
            ]),
          ),
          const SizedBox(width: 8),
          Icon(Icons.palette_outlined, color: ink, semanticLabel: t.color),
        ]),
      ),
    ),
  );
}

/// Models for developers. They are listed apart from the chatbots, so nobody takes them for one.
Future<void> showDeveloperTools(BuildContext context) => showPanel(
      context,
      T.of(context).devTools,
      width: 480,
      (context) => Gap(space: 8, [
        Text(T.of(context).devNote),
        for (final (name, maker) in developerModels)
          ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
            leading: const Icon(Icons.code),
            title: Text(name),
            subtitle: Text('$maker\n${T.of(context).notYet}'),
          ),
      ]),
    );
