import 'package:flutter/material.dart';

import 'ai.dart';
import 'colors.dart';
import 'models.dart';
import 'ui.dart';
import 'workspace.dart';

/// Where the windows go.
enum Seating {
  /// Side by side above the conversation.
  row,

  /// Around the user, like people at a table. For big screens.
  table,

  /// On a screen of their own. For screens too small to show them beside the conversation.
  screen,
}

/// A window for each AI, and one for the user. Each shows who it is, its job, what it is doing and its newest words.
/// Tapping an AI's window opens its whole conversation, and tapping again closes it.
class AiWindows extends StatelessWidget {
  const AiWindows(this.w, {super.key, required this.open, required this.room, required this.shown, required this.left, required this.onTap, required this.onYou, this.speaking, this.seating = Seating.row});
  final Workspace w;

  /// The AI whose conversation is open.
  final String? open;

  /// How tall the screen is. A short one gets one thin row.
  final double room;
  final String Function(String) shown;

  /// The free time that is left, or the paid plan.
  final String left;
  final ValueChanged<String> onTap;
  final VoidCallback onYou;

  /// Who is speaking: an AI's id, or 'user'.
  final String? speaking;
  final Seating seating;

  @override
  Widget build(BuildContext context) {
    final c = w.current!;
    return LayoutBuilder(builder: (context, box) {
      if (seating == Seating.screen) return _screen(context, c, box.maxWidth);
      if (seating == Seating.table && open == null && c.seats.length <= 3) return _table(context, c, box.maxWidth < 620);
      // A phone gets one row, so the conversation keeps its room.
      final thin = open != null || room < 660 || box.maxWidth < 620;
      final lines = thin ? (open == null && room >= 660 ? 1 : 0) : room >= 800 ? 4 : 2;
      final tiles = [
        for (final seat in c.seats) _ai(context, c, seat, thin, lines),
        if (!thin) _you(context, 4),
      ];
      // More than fit side by side can be slid sideways.
      final wide = (box.maxWidth - (tiles.length - 1) * 12) / tiles.length;
      if (wide < 92) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [for (final tile in tiles) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: SizedBox(width: 120, child: tile))]),
        );
      }
      return IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (n, tile) in tiles.indexed) ...[
            if (n > 0) SizedBox(width: thin ? 8 : 12),
            Expanded(child: tile),
          ],
        ]),
      );
    });
  }

  Widget _screen(BuildContext context, Chat c, double width) {
    final side = width >= 560 && c.seats.length <= 3;
    final tiles = [for (final seat in c.seats) _ai(context, c, seat, false, side ? 4 : 2), _you(context, side ? 4 : 2)];
    if (!side) return Gap(space: 10, tiles);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (n, tile) in tiles.indexed) ...[if (n > 0) const SizedBox(width: 10), Expanded(child: tile)],
      ]),
    );
  }

  /// The user sits in the middle, the lead AI across from them, and the supporting AIs on either side.
  Widget _table(BuildContext context, Chat c, bool narrow) {
    // As on the approved home page: a small letter, the name, the line, and one line of words.
    const low = true;
    const lines = 1;
    final lead = c.seats.firstWhere((s) => s.ai == c.lead, orElse: () => c.seats.first);
    final sides = [for (final s in c.seats) if (s != lead) _ai(context, c, s, low, lines)];
    const gap = SizedBox(width: 14, height: 12);
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        key: const Key('table'),
        constraints: const BoxConstraints(maxWidth: 940),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(color: colors.brightness == Brightness.light ? const Color(0xFFE7E2DE) : colors.surfaceContainerHighest, borderRadius: BorderRadius.circular(46), border: Border.all(color: colors.outlineVariant)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [const Spacer(), gap, Expanded(flex: narrow ? 2 : 1, child: _ai(context, c, lead, low, lines)), gap, const Spacer()]),
          gap,
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: sides.isNotEmpty ? sides[0] : const SizedBox()),
              gap,
              Expanded(child: _you(context, lines)),
              gap,
              Expanded(child: sides.length > 1 ? sides[1] : const SizedBox()),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _ai(BuildContext context, Chat c, Seat seat, bool thin, int lines) {
    final t = T.of(context);
    final ai = aiById(seat.ai);
    final fill = Color(palette[w.placeOf(seat.ai)]);
    final color = onColor(fill);
    final working = w.thinking == seat.ai || (c.team?.jobs.any((j) => j.manager == seat.ai && j.going) ?? false) || c.quick.any((j) => j.manager == seat.ai && j.going);
    // What an AI says in private never shows here.
    final live = w.alone == null ? w.live : null;
    final newest = working && live?.who == seat.ai && live!.text.isNotEmpty
        ? live
        : c.messages.where((m) => m.who == seat.ai && (m.text.isNotEmpty || m.problem != null)).lastOrNull;
    final waiting = c.messages.where((m) => m.who == seat.ai).expand((m) => m.proposals).where((p) => p.status == 'pending').length;
    final doing = switch (newest) {
      _ when working && (newest == null || newest != live) => t.isThinking(ai.name),
      final m? when m.text.isNotEmpty => lines == 1 ? firstWords(plainWords(shown(m.text))) : plainWords(shown(m.text)),
      final m? => problemWords(t, m.problem!, m.name),
      null => t.goodFor(ai.good.take(3).map((g) => goodWord(t, g)).join(', ')),
    };
    final role = [if (seat.ai == c.lead) t.lead, if (seat.job.trim().isNotEmpty) seat.job.trim()].join(' · ');
    return _Frame(
      key: Key('window-${seat.ai}'),
      fill: fill,
      strong: working || open == seat.ai,
      speaking: speaking == seat.ai,
      thin: thin,
      room: seating == Seating.table ? 12 : null,
      expanded: open == seat.ai,
      onTap: () => onTap(seat.ai),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SeatMark(ai.name, color, size: thin ? 24 : 32),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${ai.name}${seating == Seating.table && seat.ai == c.lead ? ' · ${t.lead}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: thin && seating != Seating.table ? 13 : 15)),
              if (!thin && role.isNotEmpty) Text(role, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
          ),
          if (waiting > 0) Badge(label: Text('$waiting'), backgroundColor: color, textColor: fill),
        ]),
        SizedBox(height: thin ? 6 : 8),
        // The little line that shows who is at work.
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: SizedBox(
            height: 3,
            child: working ? LinearProgressIndicator(color: color, backgroundColor: color.withValues(alpha: .2)) : ColoredBox(color: color.withValues(alpha: .28)),
          ),
        ),
        if (lines > 0) ...[
          SizedBox(height: thin ? 5 : 8),
          Text(doing, maxLines: lines, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: thin && seating != Seating.table ? 12 : 13, height: 1.35)),
        ],
      ]),
    );
  }

  Widget _you(BuildContext context, int lines) {
    final t = T.of(context);
    // The user is always white with black words, in light and dark.
    const color = Colors.black;
    return _Frame(
      key: const Key('window-you'),
      fill: Colors.white,
      strong: false,
      speaking: speaking == 'user',
      onTap: onYou,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SeatMark(t.you, color, size: lines == 1 ? 24 : 32),
          const SizedBox(width: 8),
          Expanded(child: Text(t.you, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 15))),
        ]),
        const SizedBox(height: 8),
        SizedBox(height: 3, child: ColoredBox(color: color.withValues(alpha: .28))),
        const SizedBox(height: 8),
        Text(lines == 1 ? left.split('\n').last : left, maxLines: lines, overflow: TextOverflow.ellipsis, style: const TextStyle(color: color, fontSize: 13, height: 1.35)),
      ]),
    );
  }
}

/// An AI's words on one line, without the marks used for headings, lists and bold.
String plainWords(String text) => text.replaceAll(RegExp(r'[*#`>]+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The first thing an AI says, for a box with one line. "The flyer is ready. It's on the right." becomes "The flyer is ready".
String firstWords(String text) {
  final end = RegExp(r'[.!?:]\s|[。！？]').firstMatch(text);
  return end == null || end.start < 8 ? text : text.substring(0, text[end.start] == '?' ? end.start + 1 : end.start);
}

/// An AI's first letter in its own color.
class SeatMark extends StatelessWidget {
  const SeatMark(this.name, this.color, {super.key, this.size = 32});
  final String name;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          // The edge keeps pale and dark colors from vanishing into the screen.
          decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
          child: Text(name[0],
              textScaler: TextScaler.noScaling,
              style: TextStyle(color: onColor(color), fontWeight: FontWeight.bold, fontSize: size * .5, height: 1)),
        ),
      );
}

/// A made-up face for an AI, always on that AI's color. The pictures are drawn, never photos of real people.
class AiFace extends StatelessWidget {
  const AiFace(this.ai, this.color, {super.key, this.size = 32});
  final String ai;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * .28), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
        child: ExcludeSemantics(
          child: Image.asset('assets/faces/$ai.png',
              filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => Center(child: SeatMark(aiById(ai).name, color, size: size * .8))),
        ),
      );
}

class _Frame extends StatelessWidget {
  const _Frame({super.key, this.room, required this.fill, required this.strong, required this.onTap, required this.child, this.expanded, this.thin = false, this.speaking = false});
  final bool thin;
  final double? room;

  /// The box grows while its owner speaks. It is only drawn larger, so nothing around it moves.
  final bool speaking;
  final Color fill;
  final bool strong;
  final bool? expanded;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: speaking && !still ? 1.05 : 1,
      duration: const Duration(milliseconds: 200),
      child: Semantics(
      container: true,
      button: true,
      expanded: expanded,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: strong || speaking ? colors.onSurface : colors.outlineVariant, width: speaking ? 4 : strong ? 3 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(padding: EdgeInsets.all(room ?? (thin ? 8 : 12)), child: child),
          ),
        ),
      ),
    ));
  }
}
