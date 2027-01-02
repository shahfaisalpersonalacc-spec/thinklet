// Every page on every kind of screen, with something on it: nothing may be
// cut off or run over its edge (Flutter reports that as an error).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thinklet/planner/ui.dart';
import 'package:thinklet/shell.dart';
import 'package:thinklet/theme.dart';

import 'demo.dart';

void main() {
  setUpAll(loadFonts);

  /// Goes through all the pages, and says which ones don't fit.
  Future<void> walk(WidgetTester tester, Size size) async {
    await startApp(tester, size: size);
    final wrong = <String>[];
    void look(String where) {
      for (var e = tester.takeException(); e != null;) {
        wrong.add('$where: ${'$e'.split('\n').first}');
        e = tester.takeException();
      }
    }

    look('start');
    for (final tab in AppTab.values) {
      await goTo(tester, tab);
      look(tab.label);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(wrong, isEmpty);
  }

  for (final (what, size) in const [
    ('a very small phone', Size(320, 568)),
    ('a small phone', Size(360, 640)),
    ('a phone', Size(390, 844)),
    ('a phone on its side', Size(844, 390)),
    ('a tablet', Size(768, 1024)),
    ('a tablet on its side', Size(1024, 768)),
    ('a laptop', Size(1440, 900)),
    ('a wide monitor', Size(1920, 1080)),
  ]) {
    testWidgets('everything fits on $what', (t) => walk(t, size));
  }

  testWidgets('and with larger text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await walk(tester, const Size(390, 844));
  });

  testWidgets('what is left of a place goes to the one that grows', (
    tester,
  ) async {
    Future<(double, double)> heights(double min, Widget a, Widget b) async {
      await tester.pumpWidget(
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: min),
            child: FillColumn(space: 10, children: [a, b]),
          ),
        ),
      );
      double of(String key) => tester.getSize(find.byKey(ValueKey(key))).height;
      return (of('a'), of('b'));
    }

    Widget a() => ConstrainedBox(
      key: const ValueKey('a'),
      constraints: const BoxConstraints(minHeight: 50),
      child: const SizedBox(width: 20),
    );
    Widget b() => ConstrainedBox(
      key: const ValueKey('b'),
      constraints: const BoxConstraints(minHeight: 50),
      child: const SizedBox(width: 20),
    );
    expect(await heights(300, a(), b()), (50, 240));
    expect(await heights(300, Grow(child: a()), b()), (240, 50));
    expect(await heights(0, a(), b()), (50, 50));
  });

  // Emoji and other scripts get their font after they're first shown.
  testWidgets('a row fits its text when the font comes in late', (
    tester,
  ) async {
    const text = Text(
      'Send the weekly report',
      style: TextStyle(fontFamily: 'Late', fontSize: 14),
    );
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 200,
            child: Column(
              children: [
                EvenRow(space: 0, columns: 1, children: [text]),
                SizedBox(key: ValueKey('alone'), width: 200, child: text),
              ],
            ),
          ),
        ),
      ),
    );
    double row() => tester.getSize(find.byType(EvenRow)).height;
    final before = row();
    await tester.runAsync(() async {
      final font = FontLoader('Late')
        ..addFont(rootBundle.load('assets/fonts/Inter-400.ttf'));
      await font.load();
      // Time for the engine to say that there's a new font.
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(row(), lessThan(before)); // it fits on one line now
    expect(row(), tester.getSize(find.byKey(const ValueKey('alone'))).height);
  });

  testWidgets("a filter's name isn't cut when its count comes later", (
    tester,
  ) async {
    Future<void> show(int? count) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SideScroll(
            side: 0,
            space: 7,
            children: [
              SmallPill(label: 'Personal', count: count, onTap: () {}),
            ],
          ),
        ),
      ),
    );
    await show(null);
    await show(12);
    final name = tester.renderObject<RenderParagraph>(find.text('Personal'));
    expect(name.didExceedMaxLines, isFalse);
  });

  testWidgets('and in light', (tester) async {
    AppTheme.dark.value = false;
    addTearDown(() => AppTheme.dark.value = true);
    await walk(tester, const Size(390, 844));
  });
}
