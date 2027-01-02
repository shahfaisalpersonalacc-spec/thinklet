// The planner inside the whole app: search, reminders, the running timer, and
// what happens when the server can't be reached or something changes elsewhere.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thinklet/home_page.dart';
import 'package:thinklet/notify.dart';
import 'package:thinklet/planner/art.dart';
import 'package:thinklet/planner/models.dart';
import 'package:thinklet/planner/today.dart';
import 'package:thinklet/shell.dart';
import 'package:thinklet/widgets/common.dart' show Loader;

import 'backend_flow_test.dart' show FakeNotifier, openTab, settle;
import 'demo.dart';

const laptop = Size(1440, 900);

Future<void> ctrlK(
  WidgetTester tester, [
  LogicalKeyboardKey ctrl = LogicalKeyboardKey.controlLeft,
]) async {
  await tester.sendKeyDownEvent(ctrl);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(ctrl);
  await settle(tester);
}

final searchLine = find.widgetWithText(TextField, 'Search or add something…');

Future<void> lookFor(WidgetTester tester, String words) async {
  await tester.enterText(searchLine, words);
  await settle(tester); // notes are asked for after a moment
}

Future<void> end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(loadFonts);

  group('Search', () {
    testWidgets('Ctrl+K finds tasks, notes and pages', (tester) async {
      await startApp(tester, size: laptop);
      await ctrlK(tester);
      await lookFor(tester, 'karachi');
      expect(find.bySemanticsLabel(RegExp('^Flight to Karachi,')), findsOne);
      expect(find.bySemanticsLabel(RegExp('^Trip to Karachi,')), findsOne);
      await tester.tap(find.bySemanticsLabel(RegExp('^Trip to Karachi,')));
      await settle(tester);
      // The note is open, on the Notes page.
      expect(find.widgetWithText(TextField, 'Trip to Karachi'), findsOneWidget);

      await ctrlK(tester);
      await lookFor(tester, 'habi');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await settle(tester);
      expect(find.text('Drink water'), findsWidgets);
      await end(tester);
    });

    testWidgets('what you typed can be added as a task', (tester) async {
      final server = await startApp(tester);
      await tester.tap(find.bySemanticsLabel('Search'));
      await settle(tester);
      await lookFor(tester, 'Water the plants tomorrow 9am');
      final add = find.bySemanticsLabel(
        RegExp('^Add "Water the plants" as a task'),
      );
      await tester.ensureVisible(add);
      await tester.tap(add);
      await settle(tester);
      final task = server.planner.items.last;
      expect(task['title'], 'Water the plants');
      expect(task['time'], '09:00');
      expect(find.text('Task added'), findsOneWidget);
      await end(tester);
    });

    testWidgets('without a connection it finds what is on the device', (
      tester,
    ) async {
      final server = await startApp(tester, size: laptop);
      server.offline = true;
      await ctrlK(tester);
      await lookFor(tester, 'karachi');
      expect(find.bySemanticsLabel(RegExp('^Flight to Karachi,')), findsOne);
      expect(find.byType(Loader), findsNothing); // it gave up on the notes
      await end(tester);
    });

    testWidgets('once the sign-in ran out it goes to the login', (
      tester,
    ) async {
      final server = await startApp(tester, size: laptop);
      server.expired = true;
      await ctrlK(tester);
      await lookFor(tester, 'karachi');
      expect(find.text('Welcome back'), findsOneWidget);
      expect(searchLine, findsNothing);
      await end(tester);
    });

    testWidgets('a note opens whatever its page was showing', (tester) async {
      await startApp(tester, size: laptop, tab: AppTab.notes);
      await tester.tap(find.bySemanticsLabel('Archive'));
      await settle(tester);
      expect(find.text('Shopping'), findsNothing);
      await ctrlK(tester);
      await lookFor(tester, 'karachi');
      await tester.tap(find.bySemanticsLabel(RegExp('^Trip to Karachi,')));
      await settle(tester);
      expect(find.widgetWithText(TextField, 'Trip to Karachi'), findsOneWidget);
      expect(find.text('Shopping'), findsOneWidget); // all notes again
      await end(tester);
    });

    testWidgets("Cmd+K on a Mac, where Ctrl+K is the text box's own", (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await startApp(tester, size: laptop);
        await ctrlK(tester);
        expect(searchLine, findsNothing);
        await ctrlK(tester, LogicalKeyboardKey.metaLeft);
        expect(searchLine, findsOneWidget);
        await end(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  testWidgets('a phone held sideways stays a phone', (tester) async {
    await startApp(tester, size: const Size(844, 390));
    expect(find.byType(BottomNav), findsOneWidget);
    expect(find.byType(SideNav), findsNothing);
    await end(tester);
  });

  testWidgets("a tablet's keyboard leaves the text being written alone", (
    tester,
  ) async {
    await startApp(tester, size: const Size(768, 1024), tab: AppTab.write);
    final box = find.byType(EditableText).first;
    await tester.enterText(box, 'I has a apple');
    final was = tester.state<EditableTextState>(box);
    tester.view.viewInsets = const FakeViewPadding(bottom: 420);
    await settle(tester);
    expect(tester.state(box), same(was));
    expect(was.widget.focusNode.hasFocus, isTrue);
    expect(find.text('I has a apple'), findsOneWidget);
    tester.view.viewInsets = FakeViewPadding.zero;
    await settle(tester);
    expect(tester.state(box), same(was));
    await end(tester);
  });

  testWidgets('a message on Write leaves its button free', (tester) async {
    await startApp(tester);
    final today = tester.widget<TodayPage>(find.byType(TodayPage));
    await goTo(tester, AppTab.write);
    today.planner.store.say!('Saved');
    await settle(tester);
    final message = tester.getRect(find.text('Saved'));
    final button = tester.getRect(find.bySemanticsLabel('Correct').last);
    expect(message.bottom, lessThan(button.top));
    await end(tester);
  });

  testWidgets('says hello by name', (tester) async {
    await startApp(tester, size: laptop, name: 'ali_khan92');
    expect(find.text('Hello, Ali! 👋'), findsOneWidget);
    await end(tester);
  });

  testWidgets('offline says so, until the server is back', (tester) async {
    final server = await startApp(tester);
    const line = "You're offline. Changes are kept and sent later.";
    expect(find.text(line), findsNothing);
    server.offline = true;
    final tick = find.bySemanticsLabel('Mark Fix the login bug as done').first;
    await tester.ensureVisible(tick);
    await settle(tester);
    await tester.tap(tick);
    await settle(tester);
    expect(find.text(line), findsOneWidget);
    server.offline = false;
    await tester.pump(const Duration(minutes: 1)); // it tries by itself
    await settle(tester);
    expect(find.text(line), findsNothing);
    final bug = server.planner.items.singleWhere((i) => i['id'] == 'bug');
    expect(bug['done_at'], isNotNull);
    await end(tester);
  });

  // An animation that never ends would keep a phone awake, and warm.
  testWidgets('the mascot comes to rest', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Mascot()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(seconds: 12));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a reminder comes up on any page; Done ticks the task', (
    tester,
  ) async {
    final was = Notifier.instance;
    final notifier = Notifier.instance = FakeNotifier();
    addTearDown(() => Notifier.instance = was);
    final server = await startApp(tester, tab: AppTab.notes);
    final now = DateTime.now();
    server.planner.items.add({
      'id': 'tea',
      'kind': 'task',
      'title': 'Make the tea',
      'date': dayKey(now),
      'time': timeKey(now.hour * 60 + now.minute),
      'remind': 0,
      'created_at': '2027-01-01T00:00:00Z',
    });
    final app = tester.state(find.byType(HomePage)) as dynamic;
    app.handleLiveEvent('planner'); // it was added on another device
    await settle(tester);
    await tester.pump(
      const Duration(seconds: 15),
    ); // the next look at the clock
    await settle(tester);
    expect(find.text('Make the tea'), findsOneWidget);
    expect(notifier.shown.single, startsWith('Make the tea | '));
    await tester.tap(find.bySemanticsLabel('Done'));
    await settle(tester);
    expect(find.text('Make the tea'), findsNothing);
    expect(
      server.planner.items.singleWhere((t) => t['id'] == 'tea')['done_at'],
      isNotNull,
    );
    await end(tester);
  });

  testWidgets('the focus timer goes on behind the other pages', (tester) async {
    await startApp(tester);
    await openTab(tester, 'Focus');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Start'));
    await settle(tester);
    await goTo(tester, AppTab.tasks);
    final chip = find.bySemanticsLabel('Focusing, open Focus');
    expect(chip, findsOneWidget);
    await tester.tap(chip);
    await settle(tester);
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a planner that did not load can be tried again', (tester) async {
    final server = await startApp(tester, failFirst: true);
    expect(find.text("Couldn't open your planner"), findsOneWidget);
    expect(find.text('Server error. Try again.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Fix the login bug'), findsWidgets);
    expect(server.planner.calls.where((c) => c == 'GET'), hasLength(2));
    await end(tester);
  });

  testWidgets('an expired sign-in goes back to the login', (tester) async {
    final server = await startApp(tester);
    server.planner.failNext = 401;
    final tick = find.bySemanticsLabel('Mark Fix the login bug as done').first;
    await tester.ensureVisible(tick);
    await settle(tester);
    await tester.tap(tick);
    await settle(tester);
    expect(find.text('Welcome back'), findsOneWidget);
    await end(tester);
  });
}
