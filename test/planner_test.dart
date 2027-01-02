import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thinklet/api.dart';
import 'package:thinklet/planner/format.dart';
import 'package:thinklet/planner/models.dart';
import 'package:thinklet/planner/quick_parse.dart';
import 'package:thinklet/planner/store.dart';

import 'fake_planner.dart';

DateTime d(int y, int m, int day) => DateTime(y, m, day);

Task task(Json j) => Task({'id': 't', 'title': 'T', ...j});
Habit habit(Json j) => Habit({'id': 'h', 'name': 'H', ...j});

/// The days in January to March 2027 that something repeating falls on.
List<String> falls(Json j) {
  final t = task(j);
  return [
    for (var day = d(2027, 1, 1); day.month < 4; day = addDays(day, 1))
      if (t.isOn(day)) dayKey(day).substring(5),
  ];
}

void main() {
  // Saturday, 2 January 2027, 10:00.
  final now = DateTime(2027, 1, 2, 10);

  group('repeats', () {
    test('weekly on chosen days, from its start to its end', () {
      expect(
        falls({
          'date': '2027-01-06',
          'repeat': 'weekly',
          'days': [1, 3],
          'until': '2027-01-20',
          'skip': ['2027-01-13'],
        }),
        ['01-06', '01-11', '01-18', '01-20'],
      );
      // No days chosen: the weekday it began on.
      expect(falls({'date': '2027-03-20', 'repeat': 'weekly'}), [
        '03-20',
        '03-27',
      ]);
    });

    test('the 31st falls on the last day of shorter months', () {
      expect(falls({'date': '2027-01-31', 'repeat': 'monthly'}), [
        '01-31',
        '02-28',
        '03-31',
      ]);
    });

    test('weekdays, yearly on 29 February, and not repeating', () {
      expect(
        falls({
          'date': '2027-01-01',
          'repeat': 'weekdays',
          'until': '2027-01-06',
        }),
        ['01-01', '01-04', '01-05', '01-06'],
      );
      expect(falls({'date': '2024-02-29', 'repeat': 'yearly'}), ['02-28']);
      expect(falls({'date': '2027-02-03'}), ['02-03']);
      expect(falls({}), isEmpty);
    });

    test('an event over several days, past midnight', () {
      final e = Event({
        'id': 'e',
        'title': 'Night train',
        'date': '2027-01-02',
        'end_date': '2027-01-04',
        'start': '22:00',
        'end': '07:30',
      });
      expect(e.isOn(d(2027, 1, 1)), isFalse);
      expect(e.hoursOn(d(2027, 1, 2)), (start: 22 * 60, end: 1440));
      expect(e.hoursOn(d(2027, 1, 3)), isNull); // the whole day
      expect(e.isOn(d(2027, 1, 3)), isTrue);
      expect(e.hoursOn(d(2027, 1, 4)), (start: 0, end: 450));
      expect(e.isOn(d(2027, 1, 5)), isFalse);
      expect(e.minutes, (2 + 24 + 7) * 60 + 30);
    });

    test('a night shift every day is there twice: its end and its start', () {
      final e = Event({
        'id': 'e',
        'title': 'Shift',
        'date': '2027-01-02',
        ...eventHours(d(2027, 1, 2), 22 * 60, 8 * 60),
        'repeat': 'daily',
      });
      expect(e.partsOn(d(2027, 1, 2)), [
        (began: d(2027, 1, 2), start: 22 * 60, end: 1440),
      ]);
      expect(e.partsOn(d(2027, 1, 3)), [
        (began: d(2027, 1, 3), start: 22 * 60, end: 1440),
        (began: d(2027, 1, 2), start: 0, end: 6 * 60),
      ]);
    });

    test('until midnight: the day after is free', () {
      final e = Event({
        'id': 'e',
        'title': 'Party',
        'date': '2027-01-02',
        ...eventHours(d(2027, 1, 2), 21 * 60, 3 * 60),
      });
      expect(e.json['end'], '00:00');
      expect(e.json['end_date'], '2027-01-03');
      expect(e.minutes, 180);
      expect(e.hoursOn(d(2027, 1, 2)), (start: 21 * 60, end: 1440));
      expect(e.isOn(d(2027, 1, 3)), isFalse);
    });
  });

  group('habits', () {
    test('streaks skip days off, and today only counts once done', () {
      final h = habit({
        'days': [1, 2, 3, 4, 5],
        'created_at': '2026-12-01T10:00:00Z',
        'log': {
          for (final day in [22, 23, 24, 28, 29, 30, 31]) '2026-12-$day': 1,
        },
      });
      // Friday 1 January isn't done yet: the row up to Thursday stands.
      expect(h.streak(d(2027, 1, 1)), 4);
      // By Saturday, Friday was missed.
      expect(h.streak(d(2027, 1, 2)), 0);
      expect(h.bestStreak(d(2027, 1, 2)), 4);
    });

    test('counting up to a target', () {
      final h = habit({
        'target': 8,
        'created_at': '2026-12-31T00:00:00',
        'log': {'2026-12-31': 8, '2027-01-01': 5, '2027-01-02': 0},
      });
      expect(h.doneOn(d(2026, 12, 31)), isTrue);
      expect(h.doneOn(d(2027, 1, 1)), isFalse);
      // Days before it existed, and today, don't count against it.
      expect(h.score(d(2026, 12, 1), d(2027, 1, 2), d(2027, 1, 2)), (
        done: 1,
        of: 2,
      ));
    });
  });

  test('days and times read well', () {
    expect([0, 300, 720, 1050].map(clock), [
      '12 am',
      '5 am',
      '12 pm',
      '5:30 pm',
    ]);
    expect(clockSpan(540, 630), '9 – 10:30 am');
    expect(clockSpan(660, 780), '11 am – 1 pm');
    expect([45, 60, 90].map(length), ['45 min', '1 h', '1 h 30 min']);
    final today = d(2027, 1, 2);
    expect(
      [-1, 0, 1, 3, 9, 400].map((n) => dayLabel(addDays(today, n), today)),
      [
        'Yesterday',
        'Today',
        'Tomorrow',
        'Tuesday',
        'Mon 11 Jan',
        'Sun 6 Feb 2028',
      ],
    );
    expect([1, 2, 3, 11, 22].map(ordinal), [
      '1st',
      '2nd',
      '3rd',
      '11th',
      '22nd',
    ]);
    expect(repeatLabel(Every.weekly, days: [1, 3]), 'Every Mon, Wed');
  });

  group('quick add', () {
    String read(String text, {DateTime? at, DateTime? on}) {
      final q = parseQuickAdd(text, at ?? now, chosen: on);
      return [
        q.title,
        if (q.day != null) dayKey(q.day!),
        if (q.time != null) timeKey(q.time!),
        if (q.minutes != null) '${q.minutes}m',
        if (q.priority > 0) '!${q.priority}',
        for (final t in q.tags) '#$t',
        if (q.every != Every.none)
          '${q.every.name}${q.days.isEmpty ? '' : q.days}',
      ].join(' | ');
    }

    test('everything at once', () {
      expect(
        read('Dentist tomorrow 5pm for 30m !high #health'),
        'Dentist | 2027-01-03 | 17:00 | 30m | !3 | #health',
      );
      expect(
        read('Gym every mon, wed and fri at 6:30 am #fit #me'),
        'Gym | 2027-01-04 | 06:30 | #fit | #me | weekly[1, 3, 5]',
      );
    });

    test('times', () {
      expect(read('Call mum 5pm'), 'Call mum | 2027-01-02 | 17:00');
      expect(read('Call mum 9am'), 'Call mum | 2027-01-03 | 09:00'); // passed
      expect(read('Call at 5'), 'Call | 2027-01-02 | 17:00');
      expect(read('Call 17:45'), 'Call | 2027-01-02 | 17:45');
      expect(read('Meeting 3-4:30pm'), 'Meeting | 2027-01-02 | 15:00 | 90m');
      expect(read('Shift 11-1pm'), 'Shift | 2027-01-02 | 11:00 | 120m');
      expect(
        read('Class from 14:00 to 15:30'),
        'Class | 2027-01-02 | 14:00 | 90m',
      );
      expect(read('Call back in 2 hours'), 'Call back | 2027-01-02 | 12:00');
      expect(read('Lunch at noon'), 'Lunch | 2027-01-02 | 12:00');
      expect(read('Movie tonight'), 'Movie | 2027-01-02 | 21:00');
      expect(read('Study for 1.5h'), 'Study | 90m');
      expect(read('Nap for an hour and a half'), 'Nap | 90m');
      expect(read('Lunch @ 1 p.m.'), 'Lunch | 2027-01-02 | 13:00');
      expect(read('Call at 5.30'), 'Call | 2027-01-02 | 17:30');
      expect(read("Tea at 5 o'clock"), 'Tea | 2027-01-02 | 17:00');
      expect(read('Report by 5pm'), 'Report | 2027-01-02 | 17:00');
      expect(read('Upload at midnight'), 'Upload | 2027-01-02 | 23:59');
    });

    test('an hour without am or pm is the likelier one', () {
      expect(read('Dentist tomorrow 4:30'), 'Dentist | 2027-01-03 | 16:30');
      expect(read('Meeting at 3:30'), 'Meeting | 2027-01-02 | 15:30');
      expect(read('Breakfast 8:30'), 'Breakfast | 2027-01-03 | 08:30');
      expect(read('Bus 07:10'), 'Bus | 2027-01-03 | 07:10'); // written in 24
      // Unless the line names the part of the day.
      expect(read('Movie tonight at 8'), 'Movie | 2027-01-02 | 20:00');
      expect(
        read('Call Ali tomorrow evening at 8'),
        'Call Ali | 2027-01-03 | 20:00',
      );
      expect(
        read('Call mum tomorrow morning at 7'),
        'Call mum | 2027-01-03 | 07:00',
      );
      expect(read('Walk at 7 in the morning'), 'Walk | 2027-01-03 | 07:00');
      expect(read('Walk 7 in the morning'), 'Walk | 2027-01-03 | 07:00');
      expect(
        read('Kal shaam ko Ali se milna 8 baje'),
        'Ali se milna | 2027-01-03 | 20:00',
      );
      // After midnight it's the next day.
      expect(read('Movie tonight at 1'), 'Movie | 2027-01-03 | 01:00');
      expect(read('Flight kal raat 2 baje'), 'Flight | 2027-01-04 | 02:00');
      expect(read('Flight 5 jan at 2 at night'), 'Flight | 2027-01-05 | 02:00');
    });

    test('from one time to another', () {
      expect(read('Meeting 2:00-3:00'), 'Meeting | 2027-01-02 | 14:00 | 60m');
      expect(read('Meeting 3:30 to 4'), 'Meeting | 2027-01-02 | 15:30 | 30m');
      expect(read('Meeting from 3 to 4'), 'Meeting | 2027-01-02 | 15:00 | 60m');
      expect(read('Work 9:00-5:00'), 'Work | 2027-01-03 | 09:00 | 480m');
      expect(read('Work 9am to 5'), 'Work | 2027-01-03 | 09:00 | 480m');
      expect(read('Work 6:00-14:00'), 'Work | 2027-01-03 | 06:00 | 480m');
      expect(
        read('Night shift 10pm-6am'),
        'Night shift | 2027-01-02 | 22:00 | 480m',
      );
      expect(read('Shift 10-6am'), 'Shift | 2027-01-02 | 22:00 | 480m');
      expect(
        read('Party Friday 9pm to 12am'),
        'Party | 2027-01-08 | 21:00 | 180m',
      );
      expect(
        read('Class 8:00-9:30 in the evening'),
        'Class | 2027-01-02 | 20:00 | 90m',
      );
      expect(
        read('Read chapters 3-4 at 5pm'),
        'Read chapters 3-4 | 2027-01-02 | 17:00',
      );
    });

    test('days', () {
      expect(read('Pay rent on 5 jan'), 'Pay rent | 2027-01-05');
      expect(read('Party jan 1'), 'Party | 2028-01-01'); // passed: next year
      expect(read('Trip on 3 march 2027'), 'Trip | 2027-03-03');
      expect(read('Report friday'), 'Report | 2027-01-08');
      expect(read('Report next friday'), 'Report | 2027-01-08');
      expect(read('Report saturday'), 'Report | 2027-01-09'); // a week on
      expect(read('Report this saturday'), 'Report | 2027-01-02');
      expect(read('Plan next week'), 'Plan | 2027-01-04');
      expect(read('Plan in 3 days'), 'Plan | 2027-01-05');
      expect(read('Visa in a month'), 'Visa | 2027-02-02');
      expect(read('Visa 2027-02-10'), 'Visa | 2027-02-10');
      expect(read('Visa on 10/2'), 'Visa | 2027-02-10');
      expect(read('Rent on the 1st'), 'Rent | 2027-02-01');
      expect(read('Gym sat 7am #fit'), 'Gym | 2027-01-09 | 07:00 | #fit');
      expect(read('Homework for tomorrow'), 'Homework | 2027-01-03');
      expect(read('Fri 5pm drinks'), 'drinks | 2027-01-08 | 17:00');
      expect(
        read('Call mum on sunday at 7 in the evening'),
        'Call mum | 2027-01-03 | 19:00',
      );
      expect(read('Trip next weekend'), 'Trip | 2027-01-09');
      expect(read('Bills at the end of the month'), 'Bills | 2027-01-31');
      expect(read('Trip on Friday 5 March'), 'Trip | 2027-03-05');
      expect(read('Trip on the 5th of march'), 'Trip | 2027-03-05');
      expect(read('Visa 1/15/2027'), 'Visa | 2027-01-15');
      expect(read('Visa 15-01-2027'), 'Visa | 2027-01-15');
      expect(read('Birthday of Ali 29 feb'), 'Birthday of Ali | 2028-02-29');
      expect(
        read('Rent on the 31st', at: DateTime(2027, 4, 5)),
        'Rent | 2027-05-31',
      );
      expect(
        read('Rent monthly on the 1st', at: DateTime(2027, 12, 15)),
        'Rent | 2028-01-01 | monthly',
      );
    });

    test('a comma or full stop after them is fine', () {
      expect(
        read('Meeting tomorrow, bring the laptop'),
        'Meeting, bring the laptop | 2027-01-03',
      );
      expect(read('Tomorrow, call mum'), 'call mum | 2027-01-03');
      expect(read('Call mum at 5pm!'), 'Call mum! | 2027-01-02 | 17:00');
      expect(read('Tomorrow.'), 'Tomorrow. | 2027-01-03');
    });

    test('a line with only a time goes on the day it is typed on', () {
      final friday = d(2027, 1, 8);
      expect(read('Dentist 9am', on: friday), 'Dentist | 2027-01-08 | 09:00');
      expect(read('Gym every mon', on: friday), contains('2027-01-11'));
      expect(read('Call tomorrow', on: friday), 'Call | 2027-01-03');
      expect(read('Call 9am', on: now), 'Call | 2027-01-03 | 09:00');
      expect(read('Buy milk', on: friday), 'Buy milk'); // the list's own day
    });

    test('Hindi and Urdu words', () {
      expect(read('Doctor kal subah 8 baje'), 'Doctor | 2027-01-03 | 08:00');
      expect(
        read('Ammi ko call aaj shaam 6 baje'),
        'Ammi ko call | 2027-01-02 | 18:00',
      );
      expect(read('Bill bharna parso'), 'Bill bharna | 2027-01-04');
      expect(
        read('Walk roz 7 baje subah'),
        'Walk | 2027-01-03 | 07:00 | daily',
      );
      expect(
        read('Medicine har din raat 10 baje'),
        'Medicine | 2027-01-02 | 22:00 | daily',
      );
    });

    test('repeats', () {
      expect(
        read('Water plants every day'),
        'Water plants | 2027-01-02 | daily',
      );
      expect(
        read('Standup every weekday 10am'),
        'Standup | 2027-01-04 | 10:00 | weekdays',
      );
      expect(read('Report weekly'), 'Report | 2027-01-02 | weekly');
      expect(read('Rent every month on 5 jan'), 'Rent | 2027-01-05 | monthly');
      expect(
        read('Work mon-fri 9am-5pm'),
        'Work | 2027-01-04 | 09:00 | 480m | weekdays',
      );
      expect(
        read('Vitamins every morning'),
        'Vitamins | 2027-01-03 | 09:00 | daily',
      );
      expect(
        read('Medicine har raat 10 baje'),
        'Medicine | 2027-01-02 | 22:00 | daily',
      );
      expect(
        read('Movie every friday night at 8'),
        'Movie | 2027-01-08 | 20:00 | weekly[5]',
      );
    });

    test('ordinary words stay in the title', () {
      for (final text in [
        'Morning walk',
        'Buy sun cream',
        'Weekly report for the team',
        'Add 1/2 cup sugar',
        'Fix bug #123',
        'Read pages 5 to 10',
        'May I call you',
        'Wait for mom',
        'Win!!',
        'Meet at 45 Main Street',
        'Paint the 25pm sign',
        'Lunch in the sun',
        'Print the Friday report',
        'Party on the 45th',
        'Pay 31/31/2027',
        'Release 1.2.27',
        "Tomorrow's plan",
        'Visit 31 feb',
        // Of several, it can't tell which one is meant.
        'Take medicine at 8am and 8pm',
        'Math class monday and wednesday',
        'Goa trip 5 to 10 feb',
        'Goa trip 5 feb - 10 feb',
      ]) {
        expect(read(text), text);
      }
      expect(read('Report banao #काम'), 'Report banao | #काम');
      expect(
        read('Meet at 45 Main Street at 5'),
        'Meet at 45 Main Street | 2027-01-02 | 17:00',
      );
      // Nothing left: the words themselves are the title.
      expect(read('tomorrow'), 'tomorrow | 2027-01-03');
    });
  });

  group('the store', () {
    late FakePlanner server;
    late PlannerStore store;
    late List<String> said;
    VoidCallback? button;
    var clock = now;

    Future<void> settle() => pumpEventQueue();

    setUp(() async {
      clock = now;
      server = FakePlanner();
      said = [];
      store =
          PlannerStore(
              ApiClient(
                base: 'http://test/api',
                token: 't',
                client: MockClient((req) async => server.handle(req)),
              ),
              clock: () => clock,
            )
            ..say = (text, {action, onAction}) {
              said.add(text);
              button = onAction;
            };
      await store.load();
    });

    test('shows a change at once, then saves it', () async {
      final t = store.add<Task>('task', {
        'title': 'Call',
        'date': '2027-01-02',
      });
      store.change(t.id, {'title': 'Call mum'});
      expect(store.tasksOn(store.today).single.task.title, 'Call mum');
      expect(server.items, isEmpty);
      await settle();
      expect(server.items.single['title'], 'Call mum');
      expect(store.task(t.id)!.createdAt, isNotNull);
    });

    test('takes back what the server refuses; Try again sends it', () async {
      final t = store.add<Task>('task', {'title': 'Call'});
      await settle();
      server.failNext = 400;
      store
        ..change(t.id, {'title': 'Refused'})
        ..change(t.id, {'priority': 3}); // a later change still goes through
      expect(store.task(t.id)!.title, 'Refused');
      await settle();
      expect(said, ['Server error. Try again.']);
      expect(store.task(t.id)!.title, 'Call');
      expect(store.task(t.id)!.priority, 3);
      button!();
      await settle();
      expect(server.items.single['title'], 'Refused');
    });

    test('offline: nothing is lost on screen that was saved', () async {
      final t = store.add<Task>('task', {'title': 'Saved'});
      await settle();
      final away = PlannerStore(
        ApiClient(
          base: 'http://test/api',
          client: MockClient((_) async => throw http.ClientException('no net')),
        ),
        clock: () => clock,
      );
      await away.load();
      expect(away.loaded, isFalse);
      expect(away.error, contains('offline'));
      expect(store.task(t.id), isNotNull);
    });

    test('a reload waits its turn behind changes on their way', () async {
      final t = store.add<Task>('task', {'title': 'One'});
      await settle();
      store.change(t.id, {'title': 'Two'});
      final loading = store.load();
      expect(store.load(), same(loading)); // not asked for twice
      await loading;
      expect(store.task(t.id)!.title, 'Two');
      expect(server.calls.last, 'GET');
      expect(server.calls.where((c) => c == 'GET'), hasLength(2));
    });

    test('deleting can be undone', () async {
      final h = store.add<Habit>('habit', {
        'name': 'Read',
        'log': {'2027-01-01': 1},
      });
      await settle();
      store.remove(store.item(h.id)!, 'Habit deleted');
      expect(store.habits, isEmpty);
      await settle();
      expect(server.items, isEmpty);
      expect(said, ['Habit deleted']);
      button!();
      await settle();
      expect(store.habits.single.countOn(d(2027, 1, 1)), 1);
      expect(server.items.single['name'], 'Read');
    });

    test('something deleted elsewhere just goes away', () async {
      final t = store.add<Task>('task', {'title': 'Gone'});
      await settle();
      server.items.clear();
      store.change(t.id, {'title': 'Still here?'});
      await settle();
      expect(store.tasks, isEmpty);
      expect(said, isEmpty);
    });

    test('ticking a repeating task ticks one day', () async {
      store.add<Task>('task', {
        'title': 'Bins',
        'date': '2026-12-21',
        'repeat': 'weekly', // Mondays
      });
      // Saturday: last Monday was missed, so that's the one to do.
      expect(dayKey(store.open.single.day!), '2026-12-28');
      expect(store.overdue, hasLength(1));
      store.toggle(store.open.single);
      expect(dayKey(store.open.single.day!), '2027-01-04');
      expect(store.overdue, isEmpty);
      // Done ahead of time: the next one comes up.
      store.toggle(store.tasksOn(d(2027, 1, 4)).single);
      expect(dayKey(store.open.single.day!), '2027-01-11');
      expect(store.doneSince(d(2027, 1, 1)).single.day, d(2027, 1, 4));
    });

    test('moving one day of a repeating task leaves the rest', () async {
      store.add<Task>('task', {
        'title': 'Gym',
        'date': '2027-01-02',
        'time': '18:00',
        'repeat': 'daily',
      });
      store.moveTask(store.tasksOn(store.today).single, d(2027, 1, 9));
      expect(store.tasksOn(store.today), isEmpty);
      expect(store.tasksOn(d(2027, 1, 3)), hasLength(1));
      final there = store.tasksOn(d(2027, 1, 9));
      final moved = there.singleWhere((t) => !t.task.repeats);
      expect(there, hasLength(2));
      expect(moved.task.time, 18 * 60);
    });

    test('a missed day that was skipped is not the day before', () {
      store.add<Task>('task', {
        'title': 'Water plants',
        'date': '2026-12-28',
        'repeat': 'daily',
        'log': {'2027-01-01': 1},
      });
      final today = store.open.single;
      expect(today.day, store.today);
      store.skipDay(today.task, today.day!, 'Skipped for today');
      // Yesterday was done and today taken out, so tomorrow is next.
      expect(store.open.single.day, d(2027, 1, 3));
      button!(); // Undo
      expect(store.open.single.day, store.today);
      expect(store.task(today.task.id)!.json.containsKey('skip'), isFalse);
    });

    test('a move can be undone, also of one day of many', () async {
      final single = store.add<Task>('task', {
        'title': 'Call',
        'date': '2027-01-02',
        'time': '17:00',
        'remind': 10,
      });
      store.moveTask(TaskOn(single, single.date), null)();
      expect(store.task(single.id)!.json, containsPair('time', '17:00'));
      expect(store.task(single.id)!.json, containsPair('remind', 10));
      expect(store.task(single.id)!.date, store.today);

      final gym = store.add<Task>('task', {
        'title': 'Gym',
        'date': '2027-01-02',
        'repeat': 'daily',
      });
      final undo = store.moveTask(TaskOn(gym, store.today), d(2027, 1, 9));
      await settle();
      expect(server.items, hasLength(3));
      undo();
      await settle();
      expect(server.items, hasLength(2));
      expect(store.task(gym.id)!.isOn(store.today), isTrue);
    });

    test('a moved event keeps how long it is', () {
      final train = store.add<Event>('event', {
        'title': 'Night train',
        'date': '2027-01-04',
        ...eventHours(d(2027, 1, 4), 22 * 60, 9 * 60 + 30),
      });
      final undo = store.moveEvent(train, train.date, d(2027, 1, 6), start: 60);
      Json now() => store.item(train.id)!.json;
      expect(now()['date'], '2027-01-06');
      expect([now()['start'], now()['end']], ['01:00', '10:30']);
      expect(now().containsKey('end_date'), isFalse); // it's one day now
      undo();
      expect([now()['start'], now()['end']], ['22:00', '07:30']);
      expect(now()['end_date'], '2027-01-05');

      // Among the all-day ones: no hours. A holiday keeps its days.
      store.moveEvent(train, train.date, d(2027, 1, 6), allDay: true);
      expect(now().keys, isNot(contains('start')));
      expect(now().keys, isNot(contains('end_date')));
      final trip = store.add<Event>('event', {
        'title': 'Trip',
        'date': '2027-01-04',
        'end_date': '2027-01-08',
      });
      store.moveEvent(trip, trip.date, d(2027, 1, 11));
      expect(store.item(trip.id)!.json['end_date'], '2027-01-15');
    });

    test('days in a row count what was done, and wait for today', () {
      final t = store.add<Task>('task', {
        'title': 'Walk',
        'date': '2026-12-30',
        'repeat': 'daily',
        'log': {'2026-12-31': 1, '2027-01-01': 1},
      });
      expect(store.streak, 2);
      store.toggle(TaskOn(t, store.today));
      expect(store.streak, 3);
      store.change(t.id, {
        'log': {'2026-12-31': 0},
      });
      expect(store.streak, 2);
    });

    test('a day is scored from its tasks and habits', () {
      store
        ..add('task', {'title': 'A', 'date': '2027-01-02'})
        ..add('task', {'title': 'B', 'date': '2027-01-02', 'priority': 3})
        ..add('habit', {'name': 'Read'})
        ..add('habit', {
          'name': 'Gym',
          'days': [1],
        });
      expect(store.tasksOn(store.today).map((t) => t.task.title), ['B', 'A']);
      store.toggle(store.tasksOn(store.today).first);
      expect(store.scoreOn(store.today), (done: 1, of: 3));
      expect(store.scoreOn(store.today).percent, 33);
    });

    test('goals count their steps and linked tasks', () {
      final g = store.add<Goal>('goal', {
        'title': 'Move house',
        'steps': [
          {'text': 'Pack', 'done': true},
          {'text': 'Van', 'done': false},
        ],
      });
      store.add('task', {'title': 'Book van', 'goal_id': g.id});
      expect(store.goalScore(g), (done: 1, of: 3));
      store.change(g.id, {'done_at': '2027-01-02T10:00:00Z'});
      expect(store.goalScore(store.goal(g.id)!).percent, 100);
    });

    test('finds things by their text', () {
      store
        ..add('task', {'title': 'Buy milk', 'notes': 'and bread'})
        ..add('event', {'title': 'Milk round', 'date': '2027-01-03'})
        ..add('goal', {'title': 'Bake bread'});
      expect(store.search('milk').map((x) => x.runtimeType), [Event, Task]);
      expect(store.search('BREAD').map((x) => x.runtimeType), [Goal, Task]);
      expect(store.search(' '), isEmpty);
    });

    test('moves on to the next day after midnight', () {
      var told = 0;
      store.addListener(() => told++);
      store.tick();
      expect(told, 0);
      clock = clock.add(const Duration(minutes: 1)); // "now" moves on
      store.tick();
      expect(told, 1);
      told = 0;
      clock = DateTime(2027, 1, 3, 0, 1);
      store.tick();
      expect(store.today, d(2027, 1, 3));
      expect(told, 1);
    });
  });

  group('without a connection', () {
    late FakePlanner server;
    final said = <String>[];

    String tokenOf(String user) =>
        '${base64Url.encode(utf8.encode('{"sub":"$user"}')).replaceAll('=', '')}.x';

    PlannerStore open({String user = 'ali'}) => PlannerStore(
      ApiClient(
        base: 'http://test/api',
        token: tokenOf(user),
        client: MockClient((req) async => server.handle(req)),
      ),
      clock: () => now,
    )..say = (text, {action, onAction}) => said.add(text);

    List<Object?> titles() => [for (final x in server.items) x['title']];

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      server = FakePlanner();
      said.clear();
    });

    testWidgets('changes wait, and go out when it works again', (t) async {
      final store = open();
      await store.load();
      server.offline = true;
      final task = store.add<Task>('task', {'title': 'In the tunnel'});
      await t.pump();
      expect(store.offline, isTrue);
      store.change(task.id, {'priority': 2});
      await t.pump(const Duration(minutes: 1));
      expect(store.tasks.single.priority, 2); // stays on the screen
      expect(said, isEmpty);
      // Another device adds one meanwhile.
      server
        ..items.add({'id': 'x', 'kind': 'task', 'title': 'From my phone'})
        ..offline = false;
      await t.pump(const Duration(seconds: 16));
      await t.pump();
      expect(store.offline, isFalse);
      expect(titles(), ['From my phone', 'In the tunnel']);
      expect(server.items.last['priority'], 2);
      expect(store.tasks, hasLength(2));
      store.dispose();
    });

    testWidgets('closing the app does not lose them', (t) async {
      var store = open();
      await store.load();
      server.offline = true;
      store.add('task', {'title': 'Kept'});
      await t.pump();
      store.dispose();

      server.offline = false;
      // Not into somebody else's planner.
      store = open(user: 'sara');
      await store.load();
      await t.pump();
      expect(server.items, isEmpty);
      store.dispose();

      store = open();
      await store.load();
      await t.pump();
      expect(titles(), ['Kept']);
      expect(store.tasks.single.title, 'Kept');
      store.dispose();

      // And only once.
      server.items.clear();
      store = open();
      await store.load();
      await t.pump();
      expect(server.items, isEmpty);
      store.dispose();
    });

    testWidgets('they also wait for signing in again', (t) async {
      var store = open();
      await store.load();
      var expired = 0;
      store.onAuthExpired = () => expired++;
      server.failNext = 401;
      store.add('task', {'title': 'Typed too late'});
      await t.pump();
      expect(expired, 1);
      expect(server.items, isEmpty);
      store.dispose();
      store = open();
      await store.load();
      await t.pump();
      expect(titles(), ['Typed too late']);
      store.dispose();
    });

    testWidgets('a server that stumbles is asked again', (t) async {
      final store = open();
      await store.load();
      server.failNext = 500;
      store.add('task', {'title': 'Call'});
      await t.pump();
      expect(server.items, isEmpty);
      await t.pump(const Duration(seconds: 4));
      await t.pump();
      expect(titles(), ['Call']);
      expect(said, isEmpty);
      // But not for ever.
      store.add('task', {'title': 'Never'});
      for (final wait in [0, 4, 8]) {
        server.failNext = 500;
        await t.pump(Duration(seconds: wait));
        await t.pump();
      }
      expect(said, ['Server error. Try again.']);
      expect(store.tasks.single.title, 'Call');
      expect(store.offline, isFalse);
      store.dispose();
    });

    testWidgets('opening it says so, and opens by itself later', (t) async {
      server.offline = true;
      final store = open();
      await store.load();
      expect(store.loaded, isFalse);
      expect(store.error, contains('offline'));
      server.offline = false;
      await t.pump(const Duration(seconds: 4));
      await t.pump();
      expect(store.loaded, isTrue);
      expect(store.error, isNull);
      store.dispose();
    });
  });
}

typedef VoidCallback = void Function();
