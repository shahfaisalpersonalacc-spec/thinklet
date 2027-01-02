// What works behind the planner's pages: Claude's answers, the focus timer
// and the reminders.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thinklet/api.dart';
import 'package:thinklet/claude_service.dart';
import 'package:thinklet/notify.dart';
import 'package:thinklet/planner/ai.dart';
import 'package:thinklet/planner/focus_timer.dart';
import 'package:thinklet/planner/models.dart';
import 'package:thinklet/planner/reminders.dart';
import 'package:thinklet/planner/store.dart';

import 'fake_planner.dart';

class _Notes implements Notifier {
  final shown = <String>[];
  int chimes = 0;

  @override
  bool get supported => true;
  @override
  String get permission => 'granted';
  @override
  Future<String> request() async => 'granted';
  @override
  bool get pageHidden => false;
  @override
  void show(String title, String body, {void Function()? onClick}) =>
      shown.add('$title | $body');
  @override
  void chime() => chimes++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Saturday, 2 January 2027, 10:00.
  final start = DateTime(2027, 1, 2, 10);
  late DateTime now;
  late FakePlanner server;
  late PlannerStore store;

  void later(Duration d) => now = now.add(d);

  /// The planner as another tab has it, or another account.
  Future<PlannerStore> open([String token = 't']) async {
    final s = PlannerStore(
      ApiClient(
        base: 'http://test/api',
        token: token,
        client: MockClient((req) async => server.handle(req)),
      ),
      clock: () => now,
    );
    await s.load();
    return s;
  }

  setUp(() async {
    now = start;
    SharedPreferences.setMockInitialValues({});
    server = FakePlanner();
    store = await open();
  });

  group("Claude's answers", () {
    /// What was sent, and an answer to it.
    (PlanAi, List<Json>) claude(Object answer) {
      final sent = <Json>[];
      return (
        PlanAi(
          ClaudeService.proxy(
            'http://test/claude',
            client: MockClient((req) async {
              sent.add(jsonDecode(req.body) as Json);
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode({
                    'stop_reason': 'end_turn',
                    'content': [
                      {'type': 'text', 'text': jsonEncode(answer)},
                    ],
                  }),
                ),
                200,
              );
            }),
          ),
        ),
        sent,
      );
    }

    Json item(Json j) => {
      'kind': 'task', 'title': 'T', 'date': null, 'time': null, //
      'minutes': null, 'priority': 'none', 'repeat': 'none', 'days': [],
      'list': null, 'place': null, 'steps': [], ...j,
    };

    test('thoughts become tasks, events and habits', () async {
      final work = store.add<PlanList>('list', {'name': 'Work'});
      final (ai, sent) = claude({
        'items': [
          item({
            'title': ' Finish the report ',
            'priority': 'high',
            'list': 'Work',
            'steps': ['Write it', ' '],
          }),
          item({
            'kind': 'event',
            'title': 'Dentist',
            'date': '2027-01-08',
            'time': '15:00',
            'minutes': 30,
            'place': 'City Dental',
          }),
          item({
            'kind': 'habit',
            'title': 'Gym',
            'repeat': 'weekly',
            'days': [5, 1, 3, 9],
          }),
          item({'title': '  '}), // nothing to add
        ],
      });
      expect(await ai.fromThoughts('report, dentist, gym', store), [
        {
          'kind': 'task',
          'title': 'Finish the report',
          'priority': 3,
          'list_id': work.id,
          'subtasks': [
            {'text': 'Write it', 'done': false},
          ],
        },
        {
          'kind': 'event',
          'title': 'Dentist',
          'date': '2027-01-08',
          'start': '15:00',
          'end': '15:30',
          'remind': 10,
          'place': 'City Dental',
        },
        {
          'kind': 'habit',
          'name': 'Gym',
          'days': [1, 3, 5],
        },
      ]);
      // It's told what day it is, and what the lists are called.
      expect(sent.single['system'], contains('Saturday 2027-01-02, 10:00'));
      expect(sent.single['system'], contains('["Work"]'));
    });

    test('days and times that make no sense are left out', () async {
      final (ai, _) = claude({
        'items': [
          item({'title': 'A', 'date': '2027-02-31', 'time': '25:00'}),
          item({'title': 'B', 'date': 'soon', 'minutes': -5}),
          item({'title': 'C', 'time': '18:00', 'list': 'No such list'}),
        ],
      });
      expect(await ai.fromThoughts('x', store), [
        {'kind': 'task', 'title': 'A'},
        {'kind': 'task', 'title': 'B'},
        // A time alone means today.
        {
          'kind': 'task',
          'title': 'C',
          'date': '2027-01-02',
          'time': '18:00',
          'remind': 0,
        },
      ]);
    });

    test('times never overlap, or start before now', () async {
      final tasks = [
        for (final title in ['One', 'Two', 'Three', 'Four', 'Five'])
          TaskOn(
            store.add<Task>('task', {'title': title, 'date': '2027-01-02'}),
            store.today,
          ),
      ];
      store.add('event', {
        'title': 'Lunch',
        'date': '2027-01-02',
        'start': '13:00',
        'end': '14:00',
      });
      final (ai, sent) = claude({
        'plan': [
          {'task': 2, 'start': '14:00', 'minutes': 30},
          {'task': 1, 'start': '11:00', 'minutes': 60},
          {'task': 3, 'start': '13:30', 'minutes': 30}, // during lunch
          {'task': 4, 'start': '09:00', 'minutes': 30}, // already past
          {'task': 5, 'start': '11:30', 'minutes': 20}, // on top of One
          {'task': 9, 'start': '16:00', 'minutes': 30}, // no such task
        ],
      });
      final ideas = await ai.times(tasks, store.today, store);
      expect(
        [
          for (final i in ideas)
            (i.task.task.title, timeKey(i.time), i.minutes),
        ],
        [('One', '11:00', 60), ('Two', '14:00', 30)],
      );
      final asked = sent.single['messages'][0]['content'] as String;
      expect(asked, contains('"from":"13:00","to":"14:00","what":"Lunch"'));
    });

    test('looking back keeps to a few short lines', () async {
      final (ai, _) = claude({
        'went_well': ['a', ' ', 'b', 'c'],
        'in_the_way': [],
        'next': ['Walk', 'Read', 'Rest', 'Too many'],
      });
      final r = await ai.review(7, store);
      expect(r.good, ['a', 'b']);
      expect(r.hard, isEmpty);
      expect(r.next, ['Walk', 'Read', 'Rest']);
    });

    test('an answer that was cut short says so', () async {
      final ai = PlanAi(
        ClaudeService.proxy(
          'http://test/claude',
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'stop_reason': 'max_tokens',
                'content': [
                  {'type': 'text', 'text': '{"steps": ["Wri'},
                ],
              }),
              200,
            ),
          ),
        ),
      );
      await expectLater(
        ai.steps('Report'),
        throwsA(
          isA<ClaudeException>().having(
            (e) => e.message,
            'message',
            contains('too much at once'),
          ),
        ),
      );
    });
  });

  group('the focus timer', () {
    late FocusTimer timer;
    late List<String> told;

    setUp(() {
      told = [];
      timer = FocusTimer(store)..onDone = (title, text) => told.add(title);
      addTearDown(timer.dispose);
    });

    test('counts down, pauses, and saves the session at the end', () async {
      final t = store.add<Task>('task', {'title': 'Report'});
      timer.start(taskId: t.id);
      later(const Duration(minutes: 10));
      expect(timer.text, '15:00');
      timer.pause();
      later(const Duration(hours: 1)); // time stands still
      expect(timer.text, '15:00');
      timer.start();
      later(const Duration(minutes: 15, seconds: 1));
      timer.tick();
      expect(told, ['Well done! 25 minutes of focus']);
      final s = store.sessions.single;
      expect((s.minutes, s.label, dayKey(s.day)), (25, 'Report', '2027-01-02'));
      // A break comes next, and isn't counted as focus.
      expect((timer.isBreak, timer.running, timer.text), (true, false, '5:00'));
      timer.start();
      later(const Duration(minutes: 6));
      timer.tick();
      expect(told.last, 'Break over');
      expect(store.sessions, hasLength(1));
      expect(timer.isBreak, isFalse);
    });

    test('ending early keeps the minutes so far', () {
      timer
        ..choose(50)
        ..start();
      later(const Duration(minutes: 12, seconds: 40));
      timer.finish();
      expect(store.sessions.single.minutes, 12);
      expect(timer.text, '50:00');
      // Less than a minute isn't worth keeping.
      timer.start();
      later(const Duration(seconds: 30));
      timer.finish();
      expect(store.sessions, hasLength(1));
    });

    test('goes on after the page was reloaded', () async {
      timer
        ..choose(45)
        ..start();
      await pumpEventQueue(); // remembered
      later(const Duration(minutes: 20));
      final again = FocusTimer(store);
      addTearDown(again.dispose);
      await pumpEventQueue();
      expect((again.running, again.text), (true, '25:00'));
    });

    test('a task that is being counted goes on; another begins anew', () {
      final report = store.add<Task>('task', {'title': 'Report'});
      final slides = store.add<Task>('task', {'title': 'Slides'});
      timer.start(taskId: report.id);
      later(const Duration(minutes: 10));
      timer.start(taskId: report.id);
      expect(timer.text, '15:00');
      timer.start(taskId: slides.id);
      expect((timer.running, timer.text), (true, '25:00'));
      // The ten minutes before count for the first one.
      final s = store.sessions.single;
      expect((s.label, s.minutes), ('Report', 10));
    });

    test('starting a task ends the break', () {
      final t = store.add<Task>('task', {'title': 'Report'});
      timer.start(taskId: t.id);
      later(const Duration(minutes: 25));
      timer
        ..tick()
        ..start(); // the break
      later(const Duration(minutes: 2));
      expect((timer.isBreak, timer.text), (true, '3:00'));
      timer.start(taskId: t.id);
      expect((timer.isBreak, timer.text), (false, '25:00'));
      expect(store.sessions, hasLength(1)); // a break isn't focus
    });

    test('what ended while the computer slept does not count', () async {
      timer.start();
      await pumpEventQueue(); // remembered
      later(const Duration(hours: 3));
      timer.tick();
      expect(store.sessions, isEmpty);
      expect(told, isEmpty);
      expect((timer.isBreak, timer.running), (false, false));
      expect(timer.text, '25:00');
      // A few minutes late it still does.
      timer.start();
      later(const Duration(minutes: 40));
      timer.tick();
      expect(store.sessions.single.minutes, 25);
    });

    test('closed for the night while it ran: a fresh one', () async {
      timer.start();
      await pumpEventQueue();
      later(const Duration(hours: 12));
      final again = FocusTimer(store);
      addTearDown(again.dispose);
      await pumpEventQueue();
      expect((again.running, again.text), (false, '25:00'));
      expect(store.sessions, isEmpty);
    });

    test('over midnight it counts for the day it ended', () {
      List<String> days() => [for (final s in store.sessions) dayKey(s.day)];
      now = DateTime(2027, 1, 2, 23, 50);
      timer.start();
      later(const Duration(minutes: 25));
      timer.tick();
      expect(days(), ['2027-01-03']);
      // Over before midnight, and seen after it.
      timer.finish();
      now = DateTime(2027, 1, 3, 23, 30);
      timer.start();
      now = DateTime(2027, 1, 4, 0, 10);
      timer.tick();
      expect(days(), ['2027-01-03', '2027-01-03']);
    });

    test('two tabs count the same session once', () async {
      timer.start();
      await pumpEventQueue();
      final tab = FocusTimer(await open());
      addTearDown(tab.dispose);
      await pumpEventQueue();
      later(const Duration(minutes: 25));
      timer.tick();
      tab.tick();
      await pumpEventQueue();
      final saved = server.items.where((i) => i['kind'] == 'focus');
      expect(saved.single['minutes'], 25);
    });

    test('another account on this computer has its own', () async {
      timer.start();
      await pumpEventQueue();
      final sub = base64Url.encode(utf8.encode('{"sub":"someone"}'));
      final other = FocusTimer(await open('$sub.signature'));
      addTearDown(other.dispose);
      await pumpEventQueue();
      expect(other.running, isFalse);
    });

    test('a very long name is cut, so that the server takes it', () {
      final t = store.add<Task>('task', {'title': 'x' * 300});
      timer.start(taskId: t.id);
      later(const Duration(minutes: 25));
      timer.tick();
      expect(store.sessions.single.label, hasLength(200));
    });
  });

  group('reminders', () {
    late _Notes notes;
    late Reminders reminders;
    List<String> due() => [for (final d in reminders.due) d.title];

    Future<void> begin() async {
      reminders = Reminders(store, onOpen: (_) {});
      await reminders.start();
    }

    Future<void> reload() async {
      await pumpEventQueue(); // what was told is remembered
      reminders.dispose();
      await begin();
    }

    setUp(() async {
      notes = _Notes();
      final before = Notifier.instance;
      Notifier.instance = notes;
      await begin();
      addTearDown(() {
        reminders.dispose();
        Notifier.instance = before;
      });
    });

    test('tell in time, once', () {
      store
        ..add('task', {
          'title': 'Call',
          'date': '2027-01-02',
          'time': '10:30',
          'remind': 10,
        })
        ..add('task', {
          'title': 'No reminder',
          'date': '2027-01-02',
          'time': '10:20',
        });
      later(const Duration(minutes: 19));
      reminders.check();
      expect(due(), isEmpty);
      later(const Duration(minutes: 1));
      reminders
        ..check()
        ..check();
      expect(due(), ['Call']);
      expect(notes.shown, ['Call | In 10 min, 10:30 am']);
      expect(notes.chimes, 1);
    });

    test('a day before, and from nine for a whole day', () {
      now = DateTime(2027, 1, 2, 8, 59);
      store
        ..add('event', {
          'title': 'Birthday',
          'date': '2027-01-03',
          'remind': 1440,
        })
        ..add('event', {'title': 'Fair', 'date': '2027-01-02', 'remind': 0});
      reminders.check();
      expect(due(), isEmpty);
      later(const Duration(minutes: 1));
      reminders.check();
      expect(due().toSet(), {'Birthday', 'Fair'});
      expect(notes.shown, contains('Birthday | Tomorrow, all day'));
    });

    test('done ticks it; what was done elsewhere goes away', () {
      final h = store.add<Habit>('habit', {'name': 'Read', 'time': '10:00'});
      final t = store.add<Task>('task', {
        'title': 'Call',
        'date': '2027-01-02',
        'time': '10:00',
        'remind': 0,
      });
      reminders.check();
      expect(due().toSet(), {'Read', 'Call'});
      reminders.done(reminders.due.firstWhere((d) => d.item.id == h.id));
      expect(store.habits.single.doneOn(store.today), isTrue);
      store.toggle(TaskOn(store.task(t.id)!, store.today));
      reminders.check();
      expect(due(), isEmpty);
    });

    test('again in 10 minutes, also after a reload', () async {
      store.add('task', {
        'title': 'Call',
        'date': '2027-01-02',
        'time': '10:00',
        'remind': 0,
      });
      reminders
        ..check()
        ..later(reminders.due.single);
      later(const Duration(minutes: 9));
      reminders.check();
      expect(due(), isEmpty);
      later(const Duration(minutes: 1));
      reminders.check();
      expect(due(), ['Call']);

      // Put off once more, then the page is reloaded.
      reminders.later(reminders.due.single);
      await reload();
      expect(due(), ['Call']);

      // Put away: it stays away.
      reminders.close(reminders.due.single);
      await reload();
      expect(due(), isEmpty);
    });

    test('old ones are left alone', () {
      store.add('task', {
        'title': 'This morning',
        'date': '2027-01-02',
        'time': '08:00',
        'remind': 0,
      });
      reminders.check();
      expect(due(), isEmpty);
    });

    test('the day before still comes when Thinklet is opened later', () {
      store.add('event', {
        'title': 'Birthday',
        'date': '2027-01-03',
        'remind': 1440,
      });
      later(const Duration(hours: 8));
      reminders.check();
      expect(notes.shown, ['Birthday | Tomorrow, all day']);
    });

    test('something all day is told until its day is over', () {
      store.add('event', {'title': 'Fair', 'date': '2027-01-02', 'remind': 0});
      now = DateTime(2027, 1, 2, 22);
      reminders.check();
      expect(notes.shown, ['Fair | Today, all day']);
    });

    test('moved to another time, it is told again then', () {
      final e = store.add<Event>('event', {
        'title': 'Lunch',
        'date': '2027-01-02',
        'start': '10:05',
        'end': '11:00',
        'remind': 10,
      });
      reminders.check();
      expect(due(), ['Lunch']);
      store.change(e.id, {'start': '12:00', 'end': '13:00'});
      // Its card is gone at once, also before the next look at the clock.
      expect(reminders.isOpen(reminders.due.single), isFalse);
      reminders.check();
      expect(due(), isEmpty);
      now = DateTime(2027, 1, 2, 11, 50);
      reminders.check();
      expect(notes.shown.last, 'Lunch | In 10 min, 12 pm');
    });

    test('Done never takes a tick away', () {
      final t = store.add<Task>('task', {
        'title': 'Call',
        'date': '2027-01-02',
        'time': '10:00',
        'remind': 0,
      });
      reminders.check();
      final card = reminders.due.single;
      store.toggle(TaskOn(t, store.today)); // ticked on its page meanwhile
      reminders.done(card);
      expect(store.task(t.id)!.doneOn(store.today), isTrue);
      expect(due(), isEmpty);
    });
  });
}
