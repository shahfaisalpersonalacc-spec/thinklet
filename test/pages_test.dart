// The planner's pages, used the way people use them. The clock stands at
// Wednesday, 13 January 2027, 2:10 pm.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thinklet/planner/calendar.dart';
import 'package:thinklet/planner/charts.dart' show ColumnChart;
import 'package:thinklet/planner/focus.dart';
import 'package:thinklet/planner/goals.dart';
import 'package:thinklet/planner/habits.dart';
import 'package:thinklet/planner/insights.dart';
import 'package:thinklet/planner/models.dart';
import 'package:thinklet/planner/planner.dart';
import 'package:thinklet/planner/quick_add.dart';
import 'package:thinklet/planner/store.dart';
import 'package:thinklet/planner/tasks.dart';
import 'package:thinklet/planner/think.dart';
import 'package:thinklet/planner/time_grid.dart';
import 'package:thinklet/planner/today.dart';
import 'package:thinklet/planner/ui.dart' show DayDots;

import 'demo.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A button or a card by its name, as a screen reader says it. A card's own
/// text can follow.
Finder named(Pattern name) => find.bySemanticsLabel(
  name is RegExp ? name : RegExp('^${RegExp.escape('$name')}(\n|\$)'),
);

extension on WidgetTester {
  Future<void> push(Finder f) async {
    await ensureVisible(f.last);
    await settle(this);
    await tap(f.last);
    await settle(this);
  }

  Future<void> type(String text) async {
    await enterText(find.byType(EditableText).last, text);
    await settle(this);
  }

  /// A tap beside the open sheet, which closes it.
  Future<void> tapBeside() async {
    await tapAt(const Offset(190, 10));
    await settle(this);
  }

  /// Picks a time in the open time picker.
  Future<void> pickTime(String hour, String minute, String half) async {
    final keyboard = find.byIcon(Icons.keyboard_outlined);
    if (keyboard.evaluate().isNotEmpty) await push(keyboard);
    final boxes = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(EditableText),
    );
    await enterText(boxes.at(0), hour);
    await enterText(boxes.at(1), minute);
    await push(find.text(half));
    await push(find.text('OK'));
  }
}

void main() {
  late DateTime now;
  setUpAll(loadFonts);
  setUp(() {
    now = DateTime(2027, 1, 13, 14, 10);
    TasksPage.show('today'); // it keeps what the test before chose
  });

  Future<Demo> start(
    WidgetTester tester,
    Widget Function(Planner planner) page, {
    Size size = const Size(390, 844),
  }) async {
    final d = await Demo.start(tester, page, now: () => now, size: size);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
    return d;
  }

  const wide = Size(1280, 1000);

  /// Opens the Add sheet.
  Future<Demo> adding(WidgetTester tester, {bool event = false}) async {
    final d = await start(
      tester,
      (p) => Builder(
        builder: (context) => TextButton(
          onPressed: () => quickAdd(context, p, event: event),
          child: const Text('open'),
        ),
      ),
    );
    await tester.push(find.text('open'));
    return d;
  }

  group('Today', () {
    testWidgets('ticking a task counts, and is saved', (tester) async {
      final d = await start(tester, (p) => TodayPage(planner: p));
      // Five tasks for today (one done), and two habits.
      expect(find.text('1 of 7 done'), findsOneWidget);
      await tester.push(named('Mark Fix the login bug as done'));
      expect(find.text('2 of 7 done'), findsOneWidget);
      expect(d.task('bug').doneOn(d.store.today), isTrue);
      expect(d.server.planner.calls.last, contains('done_at'));
    });

    testWidgets('late tasks move to today together, and back', (tester) async {
      final d = await start(tester, (p) => TodayPage(planner: p));
      d.store.add<Task>('task', {
        'id': 'tax',
        'title': 'Tax papers',
        'date': '2027-01-04',
      });
      List<String> days() => [
        for (final id in ['bill', 'tax']) dayKey(d.task(id).date!),
      ];
      await tester.push(find.text('Move to today'));
      expect(days(), ['2027-01-13', '2027-01-13']);
      expect(find.text('Move to today'), findsNothing);
      expect(d.said, ['2 tasks moved to today']);
      d.act!();
      await settle(tester);
      expect(days(), ['2027-01-12', '2027-01-04']);
    });

    testWidgets('one line adds a task, and the next can follow', (
      tester,
    ) async {
      final d = await start(tester, (p) => TodayPage(planner: p));
      final line = find.descendant(
        of: find.byType(QuickAddField).first,
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(line);
      await tester.enterText(line, 'Call Sam 5pm !high #work');
      await settle(tester);
      // Shown as understood before it's added.
      expect(find.text('5 pm'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      final t = d.store.open.singleWhere((t) => t.task.title == 'Call Sam');
      expect(t.task.time, 17 * 60);
      expect(t.task.priority, 3);
      expect(t.task.listId, 'work');
      expect(dayKey(t.task.date!), '2027-01-13');
      expect(tester.widget<TextField>(line).controller!.text, isEmpty);
    });

    testWidgets('Plan my day puts times on tasks, around what is there', (
      tester,
    ) async {
      final d = await start(tester, (p) => TodayPage(planner: p));
      d.server.claudeSays = (body) => jsonEncode({
        'plan': [
          {'task': 1, 'start': '15:00', 'minutes': 60},
          {'task': 2, 'start': '17:30', 'minutes': 45},
        ],
      });
      await tester.push(named('Plan this day with Thinklet'));
      expect(find.text('Use 2 times'), findsOneWidget);
      expect(d.task('bug').time, isNull); // nothing yet
      await tester.push(named('Use 2 times'));
      expect({
        for (final t in d.store.open)
          if (t.task.time case final time?) timeKey(time),
      }, containsAll(['15:00', '17:30']));
    });
  });

  group('Add', () {
    testWidgets('a task from one line', (tester) async {
      final d = await adding(tester);
      await tester.type('Read the contract tomorrow 5pm for 30 min');
      expect(named('Tomorrow'), findsOneWidget);
      expect(named('5 – 5:30 pm'), findsOneWidget);
      await tester.push(named('Add task'));
      final t = d.store.open.singleWhere(
        (t) => t.task.title == 'Read the contract',
      );
      expect((t.task.time, t.task.minutes), (17 * 60, 30));
      expect(find.text('Task added for tomorrow'), findsOneWidget);
      // The sheet stays, for the next one.
      expect(named('Add task'), findsOneWidget);
    });

    testWidgets('a length without a time can be changed', (tester) async {
      final d = await adding(tester);
      await tester.type('Read the contract for 45 min');
      await tester.push(named('45 min'));
      await tester.push(find.text('1 h'));
      await tester.push(named('Add task'));
      final t = d.store.open.singleWhere(
        (t) => t.task.title == 'Read the contract',
      );
      expect((t.task.time, t.task.minutes), (null, 60));
    });

    testWidgets('an event past midnight, moved to another day', (tester) async {
      final d = await adding(tester, event: true);
      await tester.type('Party tomorrow 11pm for 3 hours');
      expect(named('11 pm – 2 am'), findsOneWidget);
      await tester.push(named('Tomorrow'));
      await tester.push(named('16 January'));
      await tester.push(named('Add event'));
      expect(d.server.planner.items.last, containsPair('title', 'Party'));
      expect(d.server.planner.items.last, containsPair('date', '2027-01-16'));
      expect(
        d.server.planner.items.last,
        containsPair('end_date', '2027-01-17'),
      );
    });

    testWidgets("what only a task has doesn't go along to an event", (
      tester,
    ) async {
      final d = await adding(tester);
      await tester.type('Lunch with Sara friday 1pm');
      await tester.push(named('List'));
      await tester.push(find.textContaining('Work'));
      await tester.push(named('Priority'));
      await tester.push(find.text('High'));
      await tester.push(named('Event'));
      await tester.push(named('Add event'));
      final saved = d.server.planner.items.last;
      expect(saved['kind'], 'event');
      expect(saved.keys, isNot(contains('list_id')));
      expect(saved.keys, isNot(contains('priority')));
    });

    testWidgets('goes on the day it was opened for', (tester) async {
      final d = await start(tester, (p) => CalendarPage(planner: p));
      await tester.push(find.text('Week'));
      await tester.push(named('Add on Friday'));
      await tester.type('Dentist 9am'); // over by now today, not on Friday
      await tester.push(named('Add task'));
      expect(find.text('Task added for Friday'), findsOneWidget);
      final saved = d.server.planner.items.last;
      expect((saved['title'], saved['date']), ('Dentist', '2027-01-15'));
      expect(saved['time'], '09:00');
    });

    testWidgets('what was typed goes along to a habit or a goal', (
      tester,
    ) async {
      final d = await adding(tester);
      await tester.type('Stretch 7am');
      await tester.push(named('Habit'));
      expect(find.text('New habit'), findsOneWidget);
      await tester.push(named('Add habit'));
      final habit = d.store.habits.singleWhere((h) => h.name == 'Stretch');
      expect(habit.time, 7 * 60);

      await tester.push(find.text('open'));
      await tester.type('Learn to swim');
      await tester.push(named('Goal'));
      await tester.push(named('Add goal'));
      expect(d.store.search('Learn to swim').single, isA<Goal>());
      // It isn't in the line any more.
      await tester.push(find.text('open'));
      expect(find.text('Learn to swim'), findsNothing);
    });

    testWidgets('an event without hours has none in its details', (
      tester,
    ) async {
      final d = await adding(tester, event: true);
      await tester.type("Ali's wedding friday");
      await tester.push(named('Details'));
      expect(named(RegExp('^Starts time')), findsNothing);
      await tester.push(named('Add event'));
      final saved = d.server.planner.items.last;
      expect((saved['title'], saved['date']), ("Ali's wedding", '2027-01-15'));
      expect(saved['start'], isNull);
    });

    testWidgets('a line that was not added is there again', (tester) async {
      final d = await adding(tester);
      final typed = find.text('Ring Hina at noon');
      await tester.type('Ring Hina at noon');
      await tester.tapBeside();
      expect(typed, findsNothing);
      await tester.push(find.text('open'));
      expect(typed, findsOneWidget);
      await tester.push(named('Add task'));
      await tester.tapBeside();
      await tester.push(find.text('open'));
      expect(typed, findsNothing);
      expect(d.store.search('Ring Hina'), hasLength(1));
    });

    testWidgets('loose thoughts become a plan to tick', (tester) async {
      final d = await start(
        tester,
        (p) => Builder(
          builder: (context) => TextButton(
            onPressed: () => planThoughts(context, p),
            child: const Text('open'),
          ),
        ),
      );
      Json item(String kind, String title) => {
        'kind': kind, 'title': title, 'date': null, 'time': null, //
        'minutes': null, 'priority': 'none', 'repeat': 'none', 'days': [],
        'list': null, 'place': null, 'steps': [],
      };
      d.server.claudeSays = (_) => jsonEncode({
        'items': [item('task', 'Water plants'), item('habit', 'Stretch')],
      });
      await tester.push(find.text('open'));
      await tester.type('water plants, and I want to stretch every day');
      await tester.push(named('Sort it for me'));
      expect(find.text('Here is your plan'), findsOneWidget);
      await tester.push(find.text('Water plants')); // unticked
      await tester.push(named('Add 1 thing'));
      expect(d.store.habits.map((h) => h.name), contains('Stretch'));
      expect(d.store.search('Water plants'), isEmpty);
    });
  });

  group('a task', () {
    testWidgets('is changed and deleted in its sheet', (tester) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      await tester.push(named('Open Buy groceries for the weekend'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Buy groceries for the weekend'),
        'Buy food',
      );
      await tester.push(named(RegExp('^Priority')));
      await tester.push(find.text('Medium'));
      await tester.push(named('Save'));
      expect((d.task('shop').title, d.task('shop').priority), ('Buy food', 2));
      expect(find.text('Buy food'), findsOneWidget);

      await tester.push(named('Open Buy food'));
      await tester.push(named('Delete task'));
      expect(d.store.task('shop'), isNull);
      expect(find.text('Buy food'), findsNothing);
      expect(d.said.last, contains('deleted'));
    });

    testWidgets('Claude breaks it into steps', (tester) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      d.server.claudeSays = (body) {
        expect(jsonEncode(body), contains('Fix the login bug'));
        return jsonEncode({
          'steps': ['Repeat it', 'Fix it'],
        });
      };
      await tester.push(named('Open Fix the login bug'));
      await tester.push(named(RegExp('^Break it into steps')));
      expect(find.text('Repeat it'), findsOneWidget);
      await tester.push(named('Save'));
      expect(d.task('bug').subtasks.map((s) => s.text), [
        'Repeat it',
        'Fix it',
      ]);
    });

    testWidgets('a step and a tag count without Enter', (tester) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      await tester.push(named('Open Fix the login bug'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Add a step'),
        'Ask Omar',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Add a tag, like work'),
        'urgent, web',
      );
      await tester.push(named('Save'));
      expect(d.task('bug').subtasks.map((s) => s.text), ['Ask Omar']);
      expect(d.task('bug').tags, ['urgent', 'web']);
    });

    testWidgets('a new one closed by mistake can still be added', (
      tester,
    ) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      await tester.push(named('New task with details'));
      await tester.tapBeside(); // nothing typed: nothing to say
      expect(d.said, isEmpty);
      await tester.push(named('New task with details'));
      await tester.enterText(
        find.widgetWithText(TextField, 'What needs doing?'),
        'Pay the rent',
      );
      await tester.tapBeside();
      expect(d.said, ['Task not added']);
      expect(d.store.search('Pay the rent'), isEmpty);
      d.act!();
      expect(d.store.search('Pay the rent'), hasLength(1));
    });

    testWidgets('deleted on another device while it is open', (tester) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      await tester.push(named('Open Fix the login bug'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Fix the login bug'),
        'Fix the login page',
      );
      d.server.planner.items.removeWhere((i) => i['id'] == 'bug');
      await tester.runAsync(d.store.load); // what the live sync does
      await tester.push(named('Save'));
      expect(d.said, ['It was deleted on another device']);
      expect(d.store.task('bug'), isNull);
      d.act!();
      await settle(tester);
      expect(d.task('bug').title, 'Fix the login page');
      expect(d.server.planner.items.last['priority'], 3); // the rest too
    });

    testWidgets('ticked, and it no longer repeats', (tester) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      await tester.push(named('Open Read 20 pages of Deep Work'));
      expect(find.text('Only today:'), findsOneWidget);
      await tester.push(named('Mark as done'));
      await tester.push(named(RegExp('^Repeat')));
      await tester.push(find.text("Doesn't repeat"));
      expect(find.text('Only today:'), findsNothing);
      await tester.push(named('Save'));
      final t = d.task('read');
      expect((t.repeats, t.doneOn(d.store.today)), (false, true));
      // What's left is the day it was opened from, not the first one.
      expect(dayKey(t.date!), '2027-01-13');
    });

    testWidgets('only this day moves, along with what was changed', (
      tester,
    ) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      await tester.push(named('Open Read 20 pages of Deep Work'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Read 20 pages of Deep Work'),
        'Read 10 pages',
      );
      await tester.push(named('Move'));
      await tester.push(named('15 January'));
      expect(d.said.last, 'Moved to Friday');
      List<String> on(int day) => [
        for (final t in d.store.tasksOn(DateTime(2027, 1, day))) t.task.title,
      ];
      expect(on(13), isNot(contains('Read 10 pages')));
      expect(on(14), contains('Read 10 pages'));
      // The one that moved, and the one of that day.
      expect(on(15).where((t) => t == 'Read 10 pages'), hasLength(2));
      d.act!();
      expect(on(13), contains('Read 10 pages'));
      expect(on(15).where((t) => t == 'Read 10 pages'), hasLength(1));
    });

    testWidgets('added to Upcoming it is for tomorrow', (tester) async {
      final d = await start(tester, (p) => TasksPage(planner: p));
      await tester.push(named(RegExp('^Upcoming')));
      final line = find.widgetWithText(TextField, 'Add a task for tomorrow');
      await tester.enterText(line, 'Buy milk');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(find.text('Buy milk'), findsOneWidget); // in the list
      expect(d.server.planner.items.last['date'], '2027-01-14');
    });

    testWidgets('goes from To do to Done on the board', (tester) async {
      final d = await start(tester, (p) => TasksPage(planner: p), size: wide);
      await tester.push(find.text('Board'));
      final card = tester.getCenter(find.text('Buy groceries for the weekend'));
      final to = tester.getCenter(find.text('Done').last);
      final g = await tester.startGesture(card);
      await tester.pump(const Duration(milliseconds: 500)); // held
      await g.moveTo(Offset.lerp(card, to, .5)!);
      await tester.pump();
      await g.moveTo(to + const Offset(0, 90));
      await tester.pump();
      await g.up();
      await settle(tester);
      expect(d.task('shop').doneOn(d.store.today), isTrue);
    });
  });

  testWidgets('an event ends the next day, until its end is put right', (
    tester,
  ) async {
    final d = await start(tester, (p) => CalendarPage(planner: p), size: wide);
    await tester.push(named('New event'));
    await tester.enterText(
      find.widgetWithText(TextField, "What's happening?"),
      'Dinner',
    );
    await tester.push(named(RegExp('^Starts time')));
    await tester.pickTime('5', '00', 'PM');
    expect(named('Ends time: 6 pm'), findsOneWidget); // as long as before
    await tester.push(named(RegExp('^Ends time')));
    await tester.pickTime('6', '30', 'AM'); // meant pm
    expect(named('Ends day: Tomorrow'), findsOneWidget);
    await tester.push(named(RegExp('^Ends time')));
    await tester.pickTime('6', '30', 'PM');
    expect(named('Ends day: Today'), findsOneWidget);
    await tester.push(named('Add event'));
    final saved = d.server.planner.items.last;
    expect((saved['start'], saved['end']), ('17:00', '18:30'));
    expect(saved['end_date'], isNull);
  });

  group('Calendar', () {
    testWidgets('a day shows its events; another month is a tap away', (
      tester,
    ) async {
      await start(tester, (p) => CalendarPage(planner: p));
      await tester.push(find.text('Month'));
      expect(find.text('Design review with the client'), findsWidgets);
      await tester.push(named('18 January'));
      expect(find.text("Hina's birthday"), findsWidgets);
      await tester.push(named('Next month'));
      expect(find.textContaining('February'), findsWidgets);
    });

    testWidgets('an event is dragged to another hour', (tester) async {
      final d = await start(tester, (p) => CalendarPage(planner: p));
      await tester.push(find.text('Day'));
      final block = named(RegExp('^Design review with the client, 2 – 3 pm'));
      final from = tester.getTopLeft(block) + const Offset(30, 8);
      final hour = tester.getSize(block).height + 2; // it lasts an hour
      final g = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 500));
      for (var i = 1; i <= 8; i++) {
        await g.moveTo(from + Offset(0, hour * 2 * i / 8));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(tester);
      final e = d.store
          .eventsOn(d.store.today)
          .singleWhere((e) => e.id == 'review');
      expect((e.start, e.end), (16 * 60, 17 * 60));
    });

    testWidgets('a month too low for names shows dots', (tester) async {
      await start(
        tester,
        (p) => CalendarPage(planner: p),
        size: const Size(1100, 330), // a low window on a computer
      );
      await tester.push(find.text('Month'));
      expect(find.byType(ItemChip), findsNothing);
      final dots = tester.widgetList<DayDots>(find.byType(DayDots));
      expect(dots.where((d) => d.colors.isNotEmpty), isNotEmpty);
    });

    testWidgets('a click with an unsteady hand only opens it', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final d = await start(
          tester,
          (p) => CalendarPage(planner: p),
          size: wide,
        );
        d.store.add<Event>('event', {
          'title': 'Gym',
          'date': '2027-01-01',
          'repeat': 'daily',
          'start': '16:10',
          'end': '17:10',
        });
        await tester.push(find.text('Day'));
        final before = d.server.planner.calls.length;
        final g = await tester.startGesture(
          tester.getCenter(named(RegExp('^Gym, '))),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 40));
        await g.moveBy(const Offset(2, 1));
        await tester.pump(const Duration(milliseconds: 40));
        await g.up();
        await settle(tester);
        expect(find.widgetWithText(TextField, 'Gym'), findsOneWidget);
        await tester.push(named('Save'));
        expect(d.server.planner.calls, hasLength(before));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('let go where it was, nothing changes', (tester) async {
      final d = await start(tester, (p) => CalendarPage(planner: p));
      d.store.add<Task>('task', {
        'id': 'stretch',
        'title': 'Stretch',
        'date': '2027-01-01',
        'repeat': 'daily',
        'time': '16:05',
        'log': {'2027-01-13': 1},
      });
      await tester.push(find.text('Day'));
      final before = d.server.planner.calls.length;
      for (final f in [
        named(RegExp('^Stretch, ')),
        named('Read 20 pages of Deep Work'), // above the hours
      ]) {
        final g = await tester.startGesture(
          tester.getTopLeft(f.first) + const Offset(20, 8),
        );
        await tester.pump(const Duration(milliseconds: 500)); // held
        await g.up();
        await settle(tester);
      }
      expect(d.server.planner.calls, hasLength(before));
      expect(d.task('stretch').doneOn(d.store.today), isTrue);
    });

    testWidgets('a night moves as a whole, also by its second day', (
      tester,
    ) async {
      final d = await start(tester, (p) => CalendarPage(planner: p));
      d.store.add<Event>('event', {
        'id': 'night',
        'title': 'Night shift',
        'date': '2027-01-13',
        'end_date': '2027-01-14',
        'start': '22:00',
        'end': '02:00',
      });
      await tester.push(find.text('Day'));
      await tester.push(named('Thursday 14 January'));
      final block = named(RegExp('^Night shift, 12 – 2 am'));
      await tester.ensureVisible(block);
      await settle(tester);
      final from = tester.getTopLeft(block) + const Offset(20, 10);
      final g = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 500));
      for (var i = 1; i <= 6; i++) {
        await g.moveTo(from + Offset(0, 56.0 * 3 * i / 6)); // three hours
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(tester);
      Json saved() =>
          d.server.planner.items.singleWhere((i) => i['id'] == 'night');
      expect((saved()['date'], saved()['start']), ('2027-01-14', '01:00'));
      expect((saved()['end_date'], saved()['end']), (null, '05:00'));
      d.act!(); // Undo
      await settle(tester);
      expect((saved()['date'], saved()['start']), ('2027-01-13', '22:00'));
      expect((saved()['end_date'], saved()['end']), ('2027-01-14', '02:00'));
    });

    testWidgets('left open over midnight it is on the new day', (tester) async {
      final d = await start(
        tester,
        (p) => CalendarPage(planner: p, bottom: 84),
      );
      now = DateTime(2027, 1, 14, 0, 1);
      d.store.tick();
      await settle(tester);
      await tester.push(named('Add a task or an event'));
      await tester.type('Buy flowers');
      await tester.push(named('Add event'));
      expect(d.server.planner.items.last['date'], '2027-01-14');
    });

    testWidgets('a tap on an hour starts an event there', (tester) async {
      final d = await start(tester, (p) => CalendarPage(planner: p));
      await tester.push(find.text('Day'));
      final block = named(RegExp('^Design review with the client, 2 – 3 pm'));
      final box = tester.getRect(block);
      await tester.tapAt(box.topLeft - Offset(-60, box.height * .7));
      await settle(tester);
      expect(find.text('New event'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, "What's happening?"),
        'Coffee',
      );
      await tester.push(named('Add event'));
      final e = d.store
          .eventsOn(d.store.today)
          .singleWhere((e) => e.title == 'Coffee');
      expect((e.start, e.end), (13 * 60, 14 * 60));
    });
  });

  group('Habits', () {
    testWidgets('tick one, count another', (tester) async {
      final d = await start(tester, (p) => HabitsPage(planner: p));
      Habit h(String id) => d.store.habits.singleWhere((h) => h.id == id);
      await tester.push(named('Mark Walk outside as done'));
      expect(h('walk').doneOn(d.store.today), isTrue);
      await tester.push(named('One more Drink water'));
      expect(h('water').countOn(d.store.today), 6);
      await tester.push(named('One less Drink water'));
      await tester.push(named('One less Drink water'));
      expect(h('water').countOn(d.store.today), 4);
      // A day off: it's under Not today.
      expect(find.text('Not today'), findsOneWidget);
    });

    testWidgets('a new one from an idea; paused and started again', (
      tester,
    ) async {
      final d = await start(tester, (p) => HabitsPage(planner: p));
      await tester.push(named('Meditate'));
      await tester.push(named('Add habit'));
      expect(d.store.habits.map((h) => h.name), contains('Meditate'));
      await tester.push(named('Open Meditate'));
      await tester.push(named('Pause this habit'));
      expect(d.store.habits.map((h) => h.name), isNot(contains('Meditate')));
      await tester.push(find.text('Start again'));
      expect(d.store.habits.map((h) => h.name), contains('Meditate'));
    });
  });

  group('Goals', () {
    testWidgets('steps and linked tasks fill it up', (tester) async {
      final d = await start(tester, (p) => GoalsPage(planner: p));
      Goal goal() => d.store.goal('launch')!;
      // Two of four steps, none of two tasks.
      expect(d.store.goalScore(goal()).percent, 33);
      await tester.push(find.text('Test on phones'));
      expect(goal().steps.where((s) => s.done), hasLength(3));
      expect(find.textContaining('50%'), findsWidgets);
    });

    testWidgets('a step typed on one goal stays with it', (tester) async {
      final d = await start(tester, (p) => GoalsPage(planner: p));
      await tester.enterText(
        find.widgetWithText(TextField, 'Add a step').first, // the launch
        'Call the printer',
      );
      // Reached on another device: the next goal's card moves up.
      d.store.change('launch', {'done_at': '2027-01-13T10:00:00Z'});
      await settle(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      final other = d.store.goals.singleWhere((g) => g.title.contains('books'));
      expect(other.steps, isEmpty);
    });

    testWidgets('a new goal with its steps', (tester) async {
      final d = await start(tester, (p) => GoalsPage(planner: p));
      await tester.push(named('New goal'));
      await tester.enterText(
        find.widgetWithText(TextField, 'What do you want to reach?'),
        'Learn to swim',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Add a step').last,
        'Find a pool',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      await tester.push(named('Add goal'));
      final goal = d.store.search('Learn to swim').single as Goal;
      expect(goal.steps.single.text, 'Find a pool');
    });
  });

  group('Focus', () {
    testWidgets('runs, pauses, and keeps what was done', (tester) async {
      final d = await start(tester, (p) => FocusPage(planner: p));
      final before = d.store.sessions.length;
      await tester.push(named('15 min'));
      await tester.push(named(RegExp('^Start')));
      now = now.add(const Duration(minutes: 4));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('11:00'), findsOneWidget);
      await tester.push(named('Pause'));
      now = now.add(const Duration(minutes: 30));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('11:00'), findsOneWidget);
      d.planner.timer.finish();
      await settle(tester);
      expect(d.store.sessions.length, before + 1);
      expect(d.store.sessions.last.minutes, 4);
    });
  });

  group('Insights', () {
    testWidgets('a week, a month, and the numbers in a table', (tester) async {
      await start(tester, (p) => InsightsPage(planner: p));
      expect(find.text('Tasks done'), findsWidgets);
      await tester.push(find.text('As a table').first);
      expect(find.text('Wed 13 Jan'), findsOneWidget); // a line for each day
      await tester.push(named('Close'));
      await tester.push(find.text('Month'));
      expect(find.text('Wed 13 Jan'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('another range while a day is pointed at', (tester) async {
      await start(tester, (p) => InsightsPage(planner: p));
      await tester.push(find.text('Month'));
      final chart = find.byType(ColumnChart).first;
      await tester.ensureVisible(chart);
      await settle(tester);
      final box = tester.getRect(chart);
      await tester.tapAt(Offset(box.right - 20, box.top + 60)); // the last bar
      await settle(tester);
      await tester.push(find.text('Week'));
      expect(tester.takeException(), isNull);
      expect(find.byType(ColumnChart), findsWidgets);
    });

    testWidgets("Claude's idea becomes a task", (tester) async {
      final d = await start(tester, (p) => InsightsPage(planner: p));
      d.server.claudeSays = (_) => jsonEncode({
        'went_well': ['You finished a lot.'],
        'in_the_way': [],
        'next': ['Walk after work'],
      });
      await tester.push(named('Look back with Thinklet'));
      expect(find.text('You finished a lot.'), findsOneWidget);
      await tester.push(named('Add to today'));
      expect(d.store.search('Walk after work').single, isA<Task>());
      expect(named('Added to today'), findsOneWidget);
    });
  });

  testWidgets('Enter in the name adds the event', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final d = await start(
        tester,
        (p) => CalendarPage(planner: p),
        size: wide,
      );
      await tester.push(named('New event').first);
      final name = find.widgetWithText(TextField, "What's happening?");
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(name, findsOneWidget); // not without a name
      await tester.enterText(name, 'Coffee\nwith Sara'); // pasted
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(name, findsNothing);
      expect(d.store.search('Coffee with Sara').single, isA<Event>());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a mouse drags right away', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final d = await start(
        tester,
        (p) => CalendarPage(planner: p),
        size: wide,
      );
      await tester.push(find.text('Month'));
      // From its day in the month to the day after.
      final chip = find.text('Design review with the client').first;
      final from = tester.getCenter(chip);
      final to = tester.getCenter(named(RegExp('^Thursday 14 January')).first);
      final g = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
      await g.moveTo(Offset.lerp(from, to, .5)!);
      await tester.pump();
      await g.moveTo(to);
      await tester.pump();
      await g.up();
      await settle(tester);
      expect(
        d.store.eventsOn(addDays(d.store.today, 1)).map((e) => e.id),
        contains('review'),
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  // A Windows laptop can have a touch screen.
  testWidgets('a finger scrolls over an event, and drags it after holding', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final d = await start(tester, (p) => CalendarPage(planner: p));
      await tester.push(find.text('Day'));
      final event = find.text('Design review with the client');
      final scroll = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(TimeGrid),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      int? begins() => d.store.events
          .firstWhere((e) => e.id == 'review')
          .hoursOn(d.store.today)
          ?.start;
      final first = begins()!, top = scroll.pixels;
      await tester.fling(event, const Offset(0, -120), 1200);
      await settle(tester);
      expect(scroll.pixels, greaterThan(top + 60));
      expect(begins(), first);

      scroll.jumpTo(top); // it went out of sight
      await settle(tester);
      final g = await tester.startGesture(tester.getCenter(event));
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(0, 14));
        await tester.pump();
      }
      await g.up();
      await settle(tester);
      expect(begins(), first + 60);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a swipe goes to the next day, slow or fast', (tester) async {
    await start(tester, (p) => CalendarPage(planner: p));
    await tester.push(find.text('Day'));
    int day() => tester.widget<TimeGrid>(find.byType(TimeGrid)).days.single.day;
    final middle = tester.getCenter(find.byType(TimeGrid));

    /// Steps of so many pixels, each after so many milliseconds.
    Future<void> swipe(List<(double, int)> steps) async {
      final g = await tester.startGesture(middle);
      var at = Duration.zero;
      for (final (dx, ms) in steps) {
        at += Duration(milliseconds: ms);
        await g.moveBy(Offset(dx, 0), timeStamp: at);
        await tester.pump(Duration(milliseconds: ms));
      }
      await g.up(timeStamp: at + const Duration(milliseconds: 1));
      await settle(tester);
    }

    await swipe([for (var i = 0; i < 6; i++) (-25, 200)]); // no speed
    expect(day(), 14);
    await swipe([for (var i = 0; i < 6; i++) (-12, 8)]); // a short flick
    expect(day(), 15);
    await swipe([for (var i = 0; i < 6; i++) (12, 8)]);
    expect(day(), 14);
    await swipe([
      for (var i = 0; i < 8; i++) (-25, 16),
      for (var i = 0; i < 4; i++) (12, 8), // taken back
    ]);
    expect(day(), 14);
    await swipe([(-30, 200), (-10, 200)]); // not far enough
    expect(day(), 14);
  });
}
