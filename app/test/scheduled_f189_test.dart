import 'dart:io';

import 'package:collabrater/ai.dart';
import 'package:collabrater/models.dart';
import 'package:collabrater/planner.dart' show awayReport;
import 'package:collabrater/store.dart';
import 'package:collabrater/vault.dart';
import 'package:collabrater/workspace.dart';
import 'package:collabrater/l10n/app_localizations.dart';
import 'package:flutter/material.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

int asked(Workspace w, String text) =>
    w.chats.expand((c) => c.messages).where((m) => m.who == 'user' && m.text == text).length;

Future<Workspace> opened(DateTime Function() clock, {Vault? vault}) async {
  PracticeAi.usedUp.clear();
  final w = Workspace(vault ?? Vault(null, MemoryStore()), practice: true, clock: clock, practicePause: Duration.zero);
  await w.open();
  w.settings.watchdog = false;
  addTearDown(w.dispose);
  return w;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('F189 an edit during the first save cancels the old run without changing the new schedule', () async {
    var now = DateTime(2027, 1, 1, 10, 1);
    final w = await opened(() => now);
    final due = Scheduled(text: 'Original report', at: now, every: 'day');
    w.schedule(due);
    final first = w.runDue(away: true);
    final later = now.add(const Duration(days: 2));
    w.editScheduled(due, text: 'Revised report', at: later, every: '', ai: '');
    expect(await first, isFalse);
    expect(asked(w, 'Original report'), 0);
    expect(asked(w, 'Revised report'), 0);
    expect(w.doneNow, isEmpty);
    expect((due.text, due.at, due.tries, due.last), ('Revised report', later, 0, null));
    expect(await w.runDue(away: true), isFalse);
    now = later;
    expect(await w.runDue(away: true), isTrue);
    expect(asked(w, 'Revised report'), 1);
    expect(w.scheduled, isEmpty);
    expect(w.doneNow.single.text, 'Revised report');
  });

  test('F189 an edit during the AI request preserves original notice and saves revised task for next time', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/w'), store = MemoryStore();
    var now = DateTime(2027, 1, 1, 10, 1);
    final w = await opened(() => now, vault: Vault(file, store));
    final due = Scheduled(text: 'Original report', at: now);
    final later = now.add(const Duration(days: 1));
    w.schedule(due);
    var edited = false;
    void editDuringRequest() {
      // The original user message is in the chat, but send has not finished.
      if (!edited && w.busy && asked(w, 'Original report') == 1) {
        edited = true;
        w.editScheduled(due, text: 'Revised report', at: later, every: '', ai: '');
      }
    }
    w.addListener(editDuringRequest);
    try {
      expect(await w.runDue(away: true), isTrue);
    } finally {
      w.removeListener(editDuringRequest);
    }
    expect(edited, isTrue, reason: 'the edit really happened while the request was running');
    expect(asked(w, 'Original report'), 1);
    expect(asked(w, 'Revised report'), 0);
    expect(w.scheduled.single, same(due));
    expect((due.text, due.at, due.tries, due.last, due.chat), ('Revised report', later, 0, null, null));
    final report = await w.finishDue(away: true);
    expect(report.saved, isTrue);
    expect(report.done.single.text, 'Original report');
    expect(report.done.single.ok, isTrue);
    final chat = w.chats.singleWhere((c) => c.id == report.done.single.chat);
    expect(chat.messages.any((m) => m.isAi && m.problem == null && m.text.isNotEmpty), isTrue);
    final notice = awayReport(lookupAppLocalizations(const Locale('en')), w, report.done, saved: report.saved);
    expect(notice['text'], 'Original report');
    expect(notice['title'], lookupAppLocalizations(const Locale('en')).schedReady);

    final reopened = await opened(() => now, vault: Vault(file, store));
    expect(asked(reopened, 'Original report'), 1);
    expect(asked(reopened, 'Revised report'), 0);
    final saved = reopened.scheduled.single;
    expect((saved.text, saved.at, saved.tries, saved.last, saved.chat), ('Revised report', later, 0, null, null));
    now = later;
    expect(await reopened.runDue(away: true), isTrue);
    expect(asked(reopened, 'Revised report'), 1);
    expect(reopened.scheduled, isEmpty);
    expect(reopened.doneNow.single.text, 'Revised report');
    expect(await reopened.save(), isTrue);
  });

  test('F189 deleting an in-flight job does not revive it or change the completed notice', () async {
    final now = DateTime(2027, 1, 1, 10, 1);
    final w = await opened(() => now);
    final due = Scheduled(text: 'Original report', at: now, every: 'day');
    w.schedule(due);
    var deleted = false;
    void removeDuringRequest() {
      if (!deleted && w.busy && asked(w, 'Original report') == 1) {
        deleted = true;
        w.unschedule(due);
      }
    }
    w.addListener(removeDuringRequest);
    try {
      expect(await w.runDue(away: true), isTrue);
    } finally {
      w.removeListener(removeDuringRequest);
    }
    expect(deleted, isTrue);
    expect(w.scheduled, isEmpty);
    final report = await w.finishDue(away: true);
    expect(report.saved, isTrue);
    expect(report.done.single.text, 'Original report');
    expect(report.done.single.ok, isTrue);
    expect(w.scheduled, isEmpty);
  });
}
