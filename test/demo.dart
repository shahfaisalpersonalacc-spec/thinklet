// A planner with something on every page, for tests.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thinklet/api.dart';
import 'package:thinklet/claude_service.dart';
import 'package:thinklet/main.dart';
import 'package:thinklet/planner/ai.dart';
import 'package:thinklet/planner/focus_timer.dart';
import 'package:thinklet/planner/models.dart';
import 'package:thinklet/planner/planner.dart';
import 'package:thinklet/planner/store.dart';
import 'package:thinklet/shell.dart';

import 'backend_flow_test.dart' show FakeBackend, openTab, settle;

/// A busy planner around [now].
List<Json> demo(DateTime now) {
  String k(int n) => dayKey(addDays(dayOf(now), n));
  String at(int n, int h) =>
      DateTime(now.year, now.month, now.day + n, h).toUtc().toIso8601String();
  var id = 0;
  Json x(String kind, Json j) => {
    'id': 'x${id++}',
    'kind': kind,
    'created_at': '2026-12-01T08:00:00Z',
    ...j,
  };
  Json step(String text, [bool done = false]) => {'text': text, 'done': done};
  Json log(bool Function(int ago) on, [int n = 1]) => {
    for (var i = 1; i < 40; i++)
      if (on(i)) k(-i): n,
  };
  return [
    x('list', {'id': 'work', 'name': 'Work', 'emoji': '💼', 'color': 'sky'}),
    x('list', {
      'id': 'home',
      'name': 'Personal',
      'emoji': '🏡',
      'color': 'butter',
    }),
    x('task', {
      'id': 'bug',
      'title': 'Fix the login bug',
      'date': k(0),
      'priority': 3,
      'doing': true,
      'list_id': 'work',
      'minutes': 90,
      'goal_id': 'launch',
    }),
    x('task', {
      'id': 'call',
      'title': 'Call Ahmed about the invoice',
      'date': k(0),
      'time': '16:30',
      'list_id': 'work',
      'priority': 2,
      'remind': 10,
    }),
    x('task', {
      'id': 'shop',
      'title': 'Buy groceries for the weekend',
      'date': k(0),
      'list_id': 'home',
      'subtasks': [step('Milk', true), step('Eggs'), step('Bread')],
    }),
    x('task', {
      'id': 'read',
      'title': 'Read 20 pages of Deep Work',
      'date': k(-20),
      'repeat': 'daily',
      'log': log((i) => i % 4 != 0),
    }),
    x('task', {
      'id': 'sent',
      'title': 'Send the weekly report',
      'date': k(0),
      'done_at': at(0, 11),
      'time': '11:00',
    }),
    x('task', {
      'id': 'bill',
      'title': 'Pay the electricity bill',
      'date': k(-1),
      'list_id': 'home',
      'priority': 3,
    }),
    x('task', {'title': 'Reply to Maria about the trip', 'date': k(1)}),
    x('task', {
      'title': 'Write the release notes',
      'date': k(2),
      'time': '10:00',
      'minutes': 60,
      'goal_id': 'launch',
    }),
    x('task', {'title': 'Renew the passport', 'date': k(20)}),
    x('task', {
      'title': 'Try the new pasta recipe',
      'tags': ['food'],
    }),
    for (var i = 1; i < 34; i++)
      for (var n = 0; n < (i * 7) % 5; n++)
        x('task', {
          'title': 'Done thing $i.$n',
          'date': k(-i),
          'done_at': at(-i, 9 + n * 3),
        }),
    x('event', {
      'title': 'Team standup',
      'date': k(-30),
      'repeat': 'weekdays',
      'start': '09:30',
      'end': '09:45',
      'color': 'sky',
    }),
    x('event', {
      'id': 'review',
      'title': 'Design review with the client',
      'date': k(0),
      'start': '14:00',
      'end': '15:00',
      'color': 'lilac',
      'place': 'Google Meet',
    }),
    x('event', {
      'title': 'Flight to Karachi',
      'date': k(3),
      'start': '21:15',
      'end': '04:30',
      'end_date': k(4),
      'color': 'sky',
      'place': 'Terminal 3',
    }),
    x('event', {
      'title': "Hina's birthday",
      'date': k(5),
      'color': 'pink',
      'repeat': 'yearly',
    }),
    x('event', {
      'title': 'Conference',
      'date': k(8),
      'end_date': k(10),
      'color': 'mint',
    }),
    x('habit', {
      'id': 'water',
      'name': 'Drink water',
      'emoji': '💧',
      'color': 'sky',
      'target': 8,
      'unit': 'glasses',
      'log': {...log((i) => i % 6 != 0, 8), k(0): 5},
    }),
    x('habit', {
      'id': 'walk',
      'name': 'Walk outside',
      'emoji': '🚶',
      'color': 'butter',
      'log': log((i) => i < 13),
    }),
    x('habit', {
      'id': 'rest',
      'name': 'Long run',
      'emoji': '🏃',
      'color': 'peach',
      'days': [now.weekday % 7 + 1], // not today
      'log': log((i) => i % 7 == 6),
    }),
    x('goal', {
      'id': 'launch',
      'title': 'Launch Thinklet 2.0',
      'emoji': '🚀',
      'color': 'lilac',
      'due': k(18),
      'steps': [
        step('Agree on the design', true),
        step('Build the planner', true),
        step('Test on phones'),
        step('Write the help pages'),
      ],
    }),
    x('goal', {
      'title': 'Read 24 books this year',
      'emoji': '📚',
      'color': 'butter',
      'notes': 'Two a month.',
    }),
    x('goal', {
      'title': 'Save for the new laptop',
      'emoji': '💻',
      'color': 'mint',
      'done_at': at(-12, 10),
      'steps': [step('Open an account', true)],
    }),
    for (var i = 0; i < 34; i++)
      if (i % 6 != 5)
        x('focus', {
          'day': k(-i),
          'minutes': 25 + (i * 11) % 60,
          'label': i.isEven ? 'Fix the login bug' : 'Read',
        }),
  ];
}

/// The whole app, signed in, with something on every page.
Future<FakeBackend> startApp(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  AppTab tab = AppTab.today,
  bool failFirst = false, // the planner doesn't load at first
  String? name, // the user's
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'thinklet.tab': tab.name});
  final now = DateTime.now();
  // Without its reminders: one would come up when its time of day is near.
  final items = demo(now)..forEach((i) => i.remove('remind'));
  final server = FakeBackend()..planner.items.addAll(items);
  if (failFirst) server.planner.failNext = 500;
  if (name != null) server.myName = name;
  Json note(String id, String title, String body, [Json more = const {}]) => {
    'id': id,
    'title': title,
    'body': body,
    'color': 'none',
    'tags': <String>[],
    'pinned': false,
    'archived': false,
    'checklist': false,
    'source': null,
    'source_key': null,
    'created_at': '2026-12-28T10:00:00Z',
    'updated_at': '2027-01-02T08:00:00Z',
    'deleted_at': null,
    ...more,
  };
  server.notes.addAll([
    note(
      'n1',
      'Trip to Karachi',
      'Hotel near the sea. Ask Ali about the car. Take the blue bag.',
      {
        'color': 'blue',
        'pinned': true,
        'tags': ['travel'],
      },
    ),
    note(
      'n2',
      'Shopping',
      '[ ] Milk\n[x] Eggs\n[ ] Bread and butter for the weekend breakfast',
      {'color': 'mint', 'checklist': true},
    ),
    note('n3', 'Curl', '```curl\ncurl https://example.com/api\n```'),
  ]);
  Json post(String id, String author, String body) => {
    'id': id,
    'author': author,
    'body': body,
    'created_at': '2027-01-01T10:00:00Z',
    'mine': author == server.myName,
    'can_delete': author == server.myName,
  };
  server.posts.addAll([
    post('p1', 'ali', 'Anyone tried the new planner yet?'),
    post('p2', 'a_rather_long_name.99', '```bash\ncurl https://a.test\n```'),
    post('p3', server.myName!, 'Good morning! @sara the calendar is ready.'),
  ]);
  await tester.pumpWidget(
    ThinkletApp(
      api: ApiClient(
        base: 'https://t.test/api',
        token: 'tok',
        client: server.client,
      ),
    ),
  );
  await settle(tester);
  return server;
}

/// Opens [tab] the way people do: in the sidebar, or on the phone's bar.
Future<void> goTo(WidgetTester tester, AppTab tab) async {
  Finder within(Type nav) => find.descendant(
    of: find.byType(nav),
    matching: find.bySemanticsLabel(tab.label),
  );
  if (find.byType(SideNav).evaluate().isNotEmpty) {
    await tester.ensureVisible(within(SideNav));
    await tester.tap(within(SideNav));
  } else if (AppTab.onBar.contains(tab)) {
    await tester.tap(within(BottomNav));
  } else {
    await openTab(tester, tab.label);
  }
  await settle(tester);
}

/// The planner on its own, at a set time.
class Demo {
  Demo._(this.server, this.planner, this.said);
  final FakeBackend server;
  final Planner planner;
  final List<String> said; // the short messages at the bottom
  VoidCallback? act; // what the last one's button does
  final opened = <AppTab>[];

  PlannerStore get store => planner.store;
  Task task(String id) => store.task(id)!;

  /// Shows [page] on a phone, or at [size].
  static Future<Demo> start(
    WidgetTester tester,
    Widget Function(Planner planner) page, {
    required DateTime Function() now,
    Size size = const Size(390, 844),
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final server = FakeBackend()..planner.items.addAll(demo(now()));
    final client = server.client;
    final store = PlannerStore(
      ApiClient(base: 'https://t.test/api', token: 'tok', client: client),
      clock: now,
    );
    await tester.runAsync(store.load);
    final timer = FocusTimer(store);
    addTearDown(timer.dispose);
    late final Demo d;
    d = Demo._(
      server,
      Planner(
        store: store,
        timer: timer,
        go: (tab) => d.opened.add(tab),
        ai: PlanAi(
          ClaudeService.proxy(
            'https://t.test/api/claude',
            client: client,
            token: () => 'tok',
          ),
        ),
      ),
      [],
    );
    store.say = (text, {action, onAction}) {
      d.said.add(text);
      d.act = onAction;
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
        home: Scaffold(body: page(d.planner)),
      ),
    );
    await tester.pump();
    return d;
  }
}

/// The app's own fonts and icons, so that text is as wide as it really is.
Future<void> loadFonts() async {
  final list = await rootBundle.loadString('FontManifest.json');
  for (final f in jsonDecode(list) as List) {
    final loader = FontLoader(f['family'] as String);
    for (final a in f['fonts'] as List) {
      loader.addFont(rootBundle.load(a['asset'] as String));
    }
    await loader.load();
  }
}
