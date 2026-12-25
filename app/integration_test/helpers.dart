import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Waits for something to show, up to 30 seconds, while the app runs for real.
Future<void> waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  await picture(tester, '0-stuck');
  fail('This never showed: $finder');
}

Future<void> press(WidgetTester tester, Finder finder) async {
  await waitFor(tester, finder);
  await tester.ensureVisible(finder.first);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(finder.first);
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> closePanel(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Close').last);
  await tester.pump(const Duration(milliseconds: 600));
}

/// Saves what the window shows.
Future<void> picture(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 400));
  final view = tester.binding.renderViews.first;
  // ignore: invalid_use_of_protected_member
  final image = await (view.layer! as OffsetLayer).toImage(Offset.zero & view.size);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('C:/pictures/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
}
