// App flows against a fake backend: login, history, Save to notes, the
// Notes tab (editor, autosave, checklist, trash + Undo), expired sign-in.
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thinklet/api.dart';
import 'package:thinklet/float_window.dart';
import 'package:thinklet/home_page.dart';
import 'package:thinklet/main.dart';
import 'package:thinklet/notes/note.dart';
import 'package:thinklet/notify.dart';
import 'package:thinklet/post_body.dart';
import 'package:thinklet/theme.dart';

import 'fake_planner.dart';

/// In-memory stand-in for thinklet/vercel/api.
class FakeBackend {
  final notes = <Map<String, dynamic>>[];
  final folders = <Map<String, dynamic>>[];
  final posts = <Map<String, dynamic>>[]; // the Home wall, oldest first
  // Accounts made through sign-up; every emailed code is [code].
  final accounts = <String, ({String password, bool verified})>{};
  final usernames = <String, String>{}; // username -> email
  String? myName = 'me_user'; // GET/PATCH /api/me
  final people = ['sara', 'sarah.k', 'ali']; // GET /api/users
  final alerts = <Map<String, dynamic>>[]; // GET /api/notifications
  final authCalls = <String>[];
  final planner = FakePlanner();
  bool offline = false; // nobody can reach it
  bool expired = false; // nobody is signed in any more
  static const code = '123456';
  final history = <Map<String, dynamic>>[];
  final requests = <String>[];
  bool rejectClaude = false; // simulate an expired sign-in

  /// Claude's answer to a request, when it matters what it says.
  String Function(Map<String, dynamic> body)? claudeSays;
  int _id = 0;
  int _tick = 0;

  String _now() => DateTime.utc(
    2026,
    11,
    20,
    10,
  ).add(Duration(seconds: ++_tick)).toIso8601String();

  http.Response _json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  late final client = MockClient((req) async {
    if (offline) throw http.ClientException('no net');
    final path = req.url.path.split('/').last;
    final q = req.url.queryParameters;
    final body = req.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(req.body) as Map<String, dynamic>;
    requests.add('${req.method} $path${q.isEmpty ? '' : ' $q'}');
    if (path == 'planner') return planner.handle(req);
    final signedIn = _json({
      'token': 'tok',
      'expiresAt': DateTime(2030).millisecondsSinceEpoch,
    });
    if (path == 'login') {
      // Username or email (a username has no @).
      final login = body['email'] as String;
      final email = login.contains('@') ? login : (usernames[login] ?? login);
      final pending = accounts[email];
      if (pending != null && pending.password == body['password']) {
        return pending.verified
            ? signedIn
            : _json({
                'error': {
                  'message': 'Confirm your email first. We sent you a code.',
                  'code': 'unverified',
                  'email': email,
                },
              }, 403);
      }
      return email == 'me' && body['password'] == 'pw'
          ? signedIn
          : _json({
              'error': {'message': 'Wrong username, email or password.'},
            }, 401);
    }
    if (path == 'auth') {
      authCalls.add('${q['action']} $body');
      final email = body['email'] as String;
      switch (q['action']) {
        case 'register':
          usernames[body['username'] as String] = email;
          accounts[email] = (
            password: body['password'] as String,
            verified: false,
          );
          return _json({'ok': true});
        case 'verify' || 'reset':
          if (body['code'] != code) {
            return _json({
              'error': {
                'message': 'Wrong code. Check the email and try again.',
              },
            }, 400);
          }
          final a = accounts[email]!;
          accounts[email] = (
            password: (body['password'] as String?) ?? a.password,
            verified: true,
          );
          return signedIn;
        case 'forgot' || 'resend':
          return _json({'ok': true});
      }
    }
    if (expired || req.headers['authorization'] != 'Bearer tok') {
      return _json({
        'error': {'message': 'Please sign in again.'},
      }, 401);
    }
    switch ((req.method, path)) {
      case ('POST', 'claude'):
        if (rejectClaude) {
          return _json({
            'error': {'message': 'Please sign in again.'},
          }, 401);
        }
        return _json({
          'stop_reason': 'end_turn',
          'content': [
            {
              'type': 'text',
              'text': claudeSays?.call(body) ?? 'I have an apple.',
            },
          ],
        });
      case ('GET', 'history'):
        return _json({'history': history.reversed.toList()});
      case ('POST', 'history'):
        final h = {...body, 'id': 'h${++_id}', 'created_at': _now()};
        history.add(h);
        return _json({'entry': h});
      case ('GET', 'notes'):
        final view = q['view'] ?? 'all';
        final list = notes
            .where((n) {
              final trashed = n['deleted_at'] != null;
              return switch (view) {
                'trash' => trashed,
                'archive' => !trashed && n['archived'] == true,
                'pinned' => !trashed && n['pinned'] == true,
                _ => !trashed && n['archived'] != true,
              };
            })
            .where((n) => q['folder'] == null || n['folder_id'] == q['folder'])
            .where(
              (n) => '${n['title']}\n${n['body']}'.toLowerCase().contains(
                (q['q'] ?? '').toLowerCase(),
              ),
            );
        return _json({'notes': list.toList()});
      case ('GET', 'users'):
        final prefix = (q['q'] ?? '').toLowerCase();
        return _json({
          'users': [
            for (final p in people)
              if (p.startsWith(prefix)) {'username': p},
          ],
        });
      case ('GET', 'notifications'):
        return _json({
          'notifications': alerts,
          'unread': alerts.where((n) => n['read'] != true).length,
        });
      case ('POST', 'notifications'):
        for (final n in alerts) {
          n['read'] = true;
        }
        return _json({'ok': true});
      case ('GET', 'me'):
        return _json({'username': myName, 'email': 'me@example.com'});
      case ('PATCH', 'me'):
        if (body['username'] == 'taken') {
          return _json({
            'error': {
              'message': 'That username is taken. Try another.',
              'code': 'username_taken',
            },
          }, 409);
        }
        myName = body['username'] as String;
        for (final p in posts) {
          if (p['mine'] == true) p['author'] = myName;
        }
        return _json({'username': myName, 'email': 'me@example.com'});
      case ('GET', 'posts'):
        // Newest first, 50 a page; ?before=<created_at> for older ones.
        final before = q['before'];
        final search = (q['search'] ?? '').toLowerCase();
        final all = posts.reversed.where(
          (p) =>
              (before == null ||
                  DateTime.parse(
                    p['created_at'] as String,
                  ).isBefore(DateTime.parse(before))) &&
              '${p['body']}\n${p['author']}'.toLowerCase().contains(search),
        );
        return _json({'posts': all.take(50).toList()});
      case ('POST', 'posts'):
        final p = {
          'id': 'p${++_id}',
          'author': 'me',
          'body': (body['body'] as String).trim(),
          'created_at': _now(),
          'mine': true,
          'can_delete': true,
        };
        posts.add(p);
        return _json({'post': p});
      case ('DELETE', 'posts'):
        posts.removeWhere((p) => p['id'] == q['id']);
        return _json({'ok': true});
      case ('GET', 'folders'):
        return _json({
          'folders': [
            for (final f in folders)
              {
                ...f,
                'count': notes
                    .where(
                      (n) =>
                          n['folder_id'] == f['id'] &&
                          n['deleted_at'] == null &&
                          n['archived'] != true,
                    )
                    .length,
              },
          ],
        });
      case ('POST', 'folders'):
        final f = {'id': 'f${++_id}', 'name': body['name']};
        folders.add(f);
        return _json({'folder': f});
      case ('PATCH', 'folders'):
        final f = folders.firstWhere((x) => x['id'] == q['id']);
        f['name'] = body['name'];
        return _json({'folder': f});
      case ('DELETE', 'folders'):
        folders.removeWhere((x) => x['id'] == q['id']);
        for (final n in notes) {
          if (n['folder_id'] == q['id']) n['folder_id'] = null;
        }
        return _json({'ok': true});
      case ('POST', 'notes'):
        if (q['action'] != null) {
          final n = notes.firstWhere((x) => x['id'] == q['id']);
          n['deleted_at'] = q['action'] == 'trash' ? _now() : null;
          return _json({'note': n});
        }
        final dup = notes.where(
          (n) =>
              body['source_key'] != null &&
              n['source_key'] == body['source_key'],
        );
        if (dup.isNotEmpty) return _json({'note': dup.first, 'existing': true});
        final n = {
          'id': 'n${++_id}',
          'title': '',
          'body': '',
          'color': 'none',
          'tags': <String>[],
          'pinned': false,
          'archived': false,
          'checklist': false,
          'source': null,
          'source_key': null,
          'created_at': _now(),
          'updated_at': _now(),
          'deleted_at': null,
          ...body,
        };
        notes.insert(0, n);
        return _json({'note': n});
      case ('PATCH', 'notes'):
        final n = notes.firstWhere((x) => x['id'] == q['id']);
        n
          ..addAll(body)
          ..['updated_at'] = _now();
        return _json({'note': n});
      case ('DELETE', 'notes'):
        notes.removeWhere((x) => x['id'] == q['id']);
        return _json({'ok': true});
    }
    return _json({
      'error': {'message': 'not found'},
    }, 404);
  });
}

/// Records notifications instead of showing them.
class FakeNotifier implements Notifier {
  String perm = 'granted';
  bool hidden = false;
  final shown = <String>[];
  @override
  bool get supported => true;
  @override
  String get permission => perm;
  @override
  Future<String> request() async => perm = 'granted';
  @override
  bool get pageHidden => hidden;
  @override
  void show(String title, String body, {void Function()? onClick}) =>
      shown.add('$title | $body');
  int chimes = 0;
  @override
  void chime() => chimes++;
}

/// Opens a page that's behind More on the phone's bar.
Future<void> openTab(WidgetTester tester, String name) async {
  await tester.tap(find.bySemanticsLabel(RegExp('[Mm]ore pages')));
  await settle(tester);
  await tester.tap(find.bySemanticsLabel(name).last);
}

Finder searchBox() => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.hintText == 'Search posts or people',
);

/// The Home share box's fields (not the search box above it).
Finder composer() => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.hintText != 'Search posts or people',
);

void main() {
  late FakeBackend server;

  Future<void> start(WidgetTester tester, {bool signedIn = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844); // phone
    addTearDown(tester.view.reset);
    // Already signed in: reopen on Write, as most tests expect.
    SharedPreferences.setMockInitialValues(
      signedIn ? {'thinklet.tab': 'write'} : {},
    );
    server = FakeBackend();
    final api = ApiClient(
      base: 'https://thinklet.test/api',
      client: server.client,
      token: signedIn ? 'tok' : null,
    );
    await tester.pumpWidget(ThinkletApp(api: api));
    await settle(tester);
  }

  testWidgets('login: wrong password shows an error, right one opens the app', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'me');
    await tester.enterText(find.byType(TextField).at(1), 'nope');
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text('Wrong username, email or password.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'pw');
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text('Welcome back'), findsNothing);
    // Signing in opens Today.
    expect(find.textContaining('Welcome to your planner'), findsOneWidget);
    expect(find.bySemanticsLabel('Notes'), findsOneWidget); // on the bar
    // Remembered on this device.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('thinklet.token'), 'tok');
  });

  testWidgets('sign up: confirm the emailed code, then the app opens', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Create an account'));
    await settle(tester);
    expect(find.text('Create your account'), findsOneWidget);
    final fields = find.byType(TextField);
    // Username is required.
    await tester.enterText(fields.at(1), 'new@example.com');
    await tester.enterText(fields.at(2), 'longpassword');
    await tester.enterText(fields.at(3), 'longpassword');
    await tester.tap(find.text('Create account'));
    await settle(tester);
    expect(
      find.text('Enter a username, your email and a password.'),
      findsOneWidget,
    );
    await tester.enterText(fields.at(0), 'new user!'); // only a-z 0-9 _ . kept
    await settle(tester);
    expect(find.text('newuser'), findsOneWidget);
    await tester.enterText(fields.at(0), 'new_user');
    await tester.enterText(fields.at(3), 'different!!');
    await tester.tap(find.text('Create account'));
    await settle(tester);
    expect(find.text("The two passwords don't match."), findsOneWidget);

    await tester.enterText(fields.at(3), 'longpassword');
    await tester.tap(find.text('Create account'));
    await settle(tester);
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('new@example.com'), findsOneWidget);
    expect(find.textContaining('Send again in'), findsOneWidget); // 60 s wait

    await tester.enterText(find.byType(TextField), '000000');
    await settle(tester); // the 6th digit sends it
    expect(
      find.text('Wrong code. Check the email and try again.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), FakeBackend.code);
    await settle(tester);
    expect(find.textContaining('Welcome to your planner'), findsOneWidget);
    expect(server.accounts['new@example.com']!.verified, isTrue);
    expect(server.usernames['new_user'], 'new@example.com');
  });

  testWidgets('sign in with the username; unconfirmed goes to that email', (
    tester,
  ) async {
    await start(tester);
    server.accounts['zed@example.com'] = (
      password: 'longpassword',
      verified: false,
    );
    server.usernames['zed_dev'] = 'zed@example.com';
    expect(find.text('Username or email'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'zed_dev');
    await tester.enterText(find.byType(TextField).at(1), 'longpassword');
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('zed@example.com'), findsOneWidget);
    await tester.enterText(find.byType(TextField), FakeBackend.code);
    await settle(tester);
    expect(find.textContaining('Welcome to your planner'), findsOneWidget);
  });

  testWidgets('unconfirmed sign-in goes to the code; forgot password resets', (
    tester,
  ) async {
    await start(tester);
    server.accounts['ali@example.com'] = (
      password: 'oldpassword',
      verified: false,
    );
    await tester.enterText(find.byType(TextField).at(0), 'ali@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'oldpassword');
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text('Check your email'), findsOneWidget);
    expect(
      find.text('Confirm your email first. We sent you a code.'),
      findsOneWidget,
    );

    // Back, then forgot password.
    await tester.tap(find.byTooltip('Back to sign in'));
    await settle(tester);
    await tester.tap(find.text('Forgot password?'));
    await settle(tester);
    expect(find.text('Forgot your password?'), findsOneWidget);
    await tester.tap(find.text('Send code'));
    await settle(tester);
    expect(server.authCalls.last, contains('forgot'));
    expect(find.text('Choose a new password'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), FakeBackend.code);
    await tester.enterText(fields.at(1), 'brandnewpass');
    await tester.enterText(fields.at(2), 'brandnewpass');
    await tester.tap(find.text('Save and sign in'));
    await settle(tester);
    expect(find.textContaining('Welcome to your planner'), findsOneWidget);
    expect(server.accounts['ali@example.com']!.password, 'brandnewpass');
  });

  testWidgets('Save to notes: one tap saves, a second tap adds no duplicate', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    await tester.enterText(find.byType(TextField), 'i has a apple');
    await settle(tester);
    await tester.tap(find.text('Correct').last);
    await settle(tester);
    expect(find.text('Apply to text'), findsOneWidget);
    expect(server.history.single['after'], 'I have an apple.'); // saved history

    // Top-right corner of the card: above the buttons, right of them.
    final save = tester.getCenter(find.bySemanticsLabel('Save to notes'));
    final apply = tester.getCenter(find.text('Apply to text'));
    expect(save.dy, lessThan(apply.dy));
    expect(save.dx, greaterThan(apply.dx));

    await tester.tap(find.bySemanticsLabel('Save to notes'));
    await settle(tester);
    expect(find.bySemanticsLabel('Saved to notes'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Saved to notes'));
    await settle(tester);
    expect(server.notes.length, 1);
    expect(server.notes.single['title'], 'Correction');
    expect(
      server.notes.single['body'],
      'I have an apple.\n\nOriginal: i has a apple',
    );
    expect(server.notes.single['tags'], ['correct']);

    // It shows up in the Notes tab.
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    expect(find.text('Correction'), findsOneWidget);
    expect(find.text('#correct'), findsWidgets);
  });

  testWidgets('notes: create, autosave, checklist, trash with Undo, restore', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    expect(find.textContaining('No notes yet'), findsOneWidget);

    await tester.tap(find.text('New note'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Groceries');
    await tester.pump(const Duration(milliseconds: 1500)); // autosave delay
    await settle(tester);
    expect(server.notes.single['title'], 'Groceries');
    expect(find.bySemanticsLabel('Saved'), findsOneWidget);

    // Checklist: type an item, tick it.
    await tester.tap(find.bySemanticsLabel('Turn into checklist'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, '').last, 'milk');
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.tap(find.byType(Checkbox).first);
    await settle(tester);
    expect(server.notes.single['checklist'], true);
    expect(server.notes.single['body'], '[x] milk');

    // Back to the list, then trash it and undo.
    await tester.tap(find.bySemanticsLabel('Back to notes'));
    await settle(tester);
    expect(find.text('Groceries'), findsOneWidget);
    // The card shows the ticked item struck through (with a drawn tick box).
    expect(
      tester.widget<Text>(find.text('milk')).style?.decoration,
      TextDecoration.lineThrough,
    );
    await tester.tap(find.text('Groceries'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Move to trash'));
    await settle(tester);
    expect(server.notes.single['deleted_at'], isNotNull);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(server.notes.single['deleted_at'], isNull);
    expect(find.text('Groceries'), findsOneWidget);

    // Trash view: restore from there too.
    await tester.tap(find.text('Groceries'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Move to trash'));
    await settle(tester);
    // The filter chips scroll sideways; Trash is at the far end.
    await tester.scrollUntilVisible(
      find.text('Trash'),
      150,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('note-filters')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.text('Trash'));
    await settle(tester);
    await tester.tap(find.text('Trash'));
    await settle(tester);
    expect(find.text('Restore'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await settle(tester);
    expect(server.notes.single['deleted_at'], isNull);
  });

  testWidgets('checklist: a long item wraps, Enter still adds the next one', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    await tester.tap(find.text('New note'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Turn into checklist'));
    await settle(tester);

    final item = find.widgetWithText(TextField, '').last;
    await tester.enterText(item, 'milk');
    await settle(tester);
    final oneLine = tester.getSize(find.widgetWithText(TextField, 'milk'));

    // Longer than any row: grows down instead of being cut off.
    final long = List.filled(40, 'groceries').join(' ');
    await tester.enterText(find.widgetWithText(TextField, 'milk'), long);
    await settle(tester);
    final field = find.widgetWithText(TextField, long);
    expect(
      tester.getSize(field).height,
      greaterThanOrEqualTo(oneLine.height * 2),
    );
    // The tick box stays beside the first line.
    expect(
      tester.getCenter(find.byType(Checkbox).first).dy,
      closeTo(tester.getTopLeft(field).dy + oneLine.height / 2, 1),
    );

    // Enter adds an item, not a line break.
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await settle(tester);
    expect(find.byType(Checkbox), findsNWidgets(2));

    // A pasted line break can't split an item in two.
    await tester.enterText(find.widgetWithText(TextField, '').last, 'a\nb');
    await tester.pump(const Duration(milliseconds: 1500)); // autosave delay
    await settle(tester);
    expect(server.notes.single['body'], '[ ] $long\n[ ] ab');
  });

  /// Opens a checklist note with [body] in the editor.
  Future<void> openChecklist(WidgetTester tester, String body) async {
    await start(tester, signedIn: true);
    server.notes.add({
      'id': 'c1',
      'title': 'Trip',
      'body': body,
      'color': 'none',
      'tags': [],
      'pinned': false,
      'archived': false,
      'checklist': true,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    await tester.tap(find.text('Trip'));
    await settle(tester);
  }

  /// Drags the item with [text] by its handle, [dy] px down.
  Future<TestGesture> dragItem(
    WidgetTester tester,
    String text,
    double dy, {
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) async {
    final row = tester.getTopLeft(find.widgetWithText(TextField, text));
    final handle = find.byIcon(Icons.drag_indicator_rounded);
    final at = [
      for (final e in handle.evaluate())
        tester.getCenter(find.byWidget(e.widget)),
    ].reduce((a, b) => (a.dy - row.dy).abs() < (b.dy - row.dy).abs() ? a : b);
    final g = await tester.startGesture(at, kind: kind);
    for (var i = 0; i < 20; i++) {
      await g.moveBy(Offset(0, dy / 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    return g;
  }

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('checklist: drag an item to move it (${kind.name})', (
      tester,
    ) async {
      await openChecklist(tester, '[ ] one\n[x] two\n[ ] three');

      // Mid-edit too: the typed text goes along.
      await tester.enterText(find.widgetWithText(TextField, 'two'), 'two!');
      final g = await dragItem(tester, 'two!', 60, kind: kind);
      await g.up();
      await settle(tester);
      expect(server.notes.single['body'], '[ ] one\n[ ] three\n[x] two!');

      // Each row still edits, and removes, its own item.
      await tester.enterText(find.widgetWithText(TextField, 'three'), '3');
      await tester.pump(const Duration(milliseconds: 1500)); // autosave delay
      await settle(tester);
      expect(server.notes.single['body'], '[ ] one\n[ ] 3\n[x] two!');

      final up = await dragItem(tester, 'two!', -110, kind: kind);
      await up.up();
      await settle(tester);
      expect(server.notes.single['body'], '[x] two!\n[ ] one\n[ ] 3');
      await tester.tap(find.byTooltip('Remove item').first);
      await tester.pump(const Duration(milliseconds: 1500));
      await settle(tester);
      expect(server.notes.single['body'], '[ ] one\n[ ] 3');
    });
  }

  testWidgets('checklist: dragging to the edge scrolls, the text scrolls too', (
    tester,
  ) async {
    final names = [for (var i = 10; i < 50; i++) 'item $i'];
    await openChecklist(tester, names.map((n) => '[ ] $n').join('\n'));

    // Hold an item at the bottom edge: the note scrolls under it.
    final g = await dragItem(tester, 'item 10', 530);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await g.up();
    await settle(tester);
    final order = ChecklistItem.parse(
      server.notes.single['body'] as String,
    ).map((i) => i.text).toList();
    expect(order.toSet(), names.toSet());
    expect(order.indexOf('item 10'), greaterThan(15));

    // Swiping on the text scrolls and moves nothing.
    final body = server.notes.single['body'];
    final list = find
        .ancestor(
          of: find.byType(SliverReorderableList),
          matching: find.byType(Scrollable),
        )
        .first;
    final before = tester.state<ScrollableState>(list).position.pixels;
    await tester.drag(
      find.byType(Checkbox).at(3),
      const Offset(60, 200),
      warnIfMissed: false,
    );
    await settle(tester);
    expect(
      tester.state<ScrollableState>(list).position.pixels,
      lessThan(before),
    );
    expect(server.notes.single['body'], body);
  });

  testWidgets('reload shows a note changed somewhere else', (tester) async {
    await start(tester, signedIn: true);
    server.notes.add({
      'id': 'x1',
      'title': 'Plan',
      'body': 'old text',
      'color': 'none',
      'tags': <String>[],
      'pinned': false,
      'archived': false,
      'checklist': false,
      'source': null,
      'source_key': null,
      'created_at': '2026-11-20T10:00:00.000Z',
      'updated_at': '2026-11-20T10:00:00.000Z',
      'deleted_at': null,
    });
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);

    // Changed on another device: the list button picks up the new title.
    server.notes.single
      ..['title'] = 'Plan v2'
      ..['updated_at'] = '2026-11-20T11:00:00.000Z';
    // Pull the list down to refresh (live sync does this by itself).
    await tester.fling(find.text('Plan'), const Offset(0, 400), 1500);
    await settle(tester);
    expect(find.text('Plan v2'), findsOneWidget);

    // Open it, change it elsewhere again, reload from inside the note.
    await tester.tap(find.text('Plan v2'));
    await settle(tester);
    expect(find.text('old text'), findsOneWidget);
    server.notes.single
      ..['body'] = 'new text from my phone'
      ..['updated_at'] = '2026-11-20T12:00:00.000Z';
    await tester.tap(find.bySemanticsLabel('Reload note'));
    await settle(tester);
    expect(find.text('new text from my phone'), findsOneWidget);
    expect(find.text('old text'), findsNothing);
  });

  testWidgets('folders: make one, add a note, move it out, delete', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);

    // New folder button in the search row: it opens, empty.
    await tester.tap(find.bySemanticsLabel('New folder'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Work');
    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(server.folders.single['name'], 'Work');
    expect(find.textContaining('This folder is empty'), findsOneWidget);

    // A note made here goes in the folder.
    await tester.tap(find.text('New note'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Meeting');
    await tester.pump(const Duration(milliseconds: 1500));
    await settle(tester);
    expect(server.notes.single['folder_id'], server.folders.single['id']);
    await tester.tap(find.bySemanticsLabel('Back to notes'));
    await settle(tester);
    expect(find.text('Meeting'), findsOneWidget);
    expect(find.text('Work  1'), findsOneWidget); // chip shows the count

    // In All notes the card says which folder it's in.
    await tester.tap(find.text('All'));
    await settle(tester);
    expect(find.text('Work'), findsOneWidget); // label on the card

    // Move it out of the folder from the note's menu.
    await tester.tap(find.text('Meeting'));
    await settle(tester);
    await tester.tap(find.byTooltip('Folder: Work'));
    await settle(tester);
    await tester.tap(find.text('No folder'));
    await settle(tester);
    expect(server.notes.single['folder_id'], isNull);
    expect(find.text('Taken out of the folder'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back to notes'));
    await settle(tester);

    // Delete the folder: the note is still there.
    await tester.tap(find.text('Work'));
    await settle(tester);
    await tester.tap(find.byTooltip('Delete folder'));
    await settle(tester);
    await tester.tap(find.text('Delete folder'));
    await settle(tester);
    expect(server.folders, isEmpty);
    expect(server.notes.single['title'], 'Meeting');
    expect(find.text('Meeting'), findsOneWidget); // back in All notes
  });

  testWidgets('notes: list or two-column grid, remembered', (tester) async {
    await start(tester, signedIn: true);
    for (final t in ['One', 'Two', 'Three']) {
      server.notes.add({
        'id': t,
        'title': t,
        'body': 'body of $t',
        'color': 'none',
        'tags': <String>[],
        'pinned': false,
        'archived': false,
        'checklist': false,
        'source': null,
        'source_key': null,
        'folder_id': null,
        'created_at': '2026-11-20T10:00:00.000Z',
        'updated_at': '2026-11-20T10:00:00.000Z',
        'deleted_at': null,
      });
    }
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    double x(String t) => tester.getTopLeft(find.text(t)).dx;
    expect(x('One'), x('Two')); // list: one under the other

    await tester.tap(find.byTooltip('Show as grid'));
    await settle(tester);
    expect(x('Two'), greaterThan(x('One') + 100)); // side by side
    expect(x('Three'), x('One')); // next row, left column
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('thinklet.notesLayout'), 'grid');

    await tester.tap(find.byTooltip('Show as list'));
    await settle(tester);
    expect(x('One'), x('Two'));
    expect(prefs.getString('thinklet.notesLayout'), 'list');
  });

  testWidgets('Home wall: read posts, share one, delete your own', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    server.posts.add({
      'id': 'p0',
      'author': 'sara',
      'body': 'Good morning everyone',
      'created_at': '2026-11-20T09:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    await openTab(tester, 'Feed');
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('^Your post')), findsOneWidget);
    expect(find.text('Good morning everyone'), findsOneWidget);
    expect(find.text('sara'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Delete post by sara'),
      findsNothing,
    ); // not mine

    await tester.enterText(composer(), '  Hello from Thinklet  ');
    await settle(tester);
    expect(find.text('19 / 5000'), findsOneWidget);
    await tester.tap(find.text('Share'));
    await settle(tester);
    expect(server.posts.last['body'], 'Hello from Thinklet');
    expect(find.text('Hello from Thinklet'), findsOneWidget);
    expect(find.text('me (you)'), findsOneWidget);
    // Newest first.
    expect(
      tester.getTopLeft(find.text('Hello from Thinklet')).dy,
      lessThan(tester.getTopLeft(find.text('Good morning everyone')).dy),
    );

    await tester.tap(find.bySemanticsLabel('Delete post by me'));
    await settle(tester);
    await tester.tap(find.text('Delete').last); // the dialog's button
    await settle(tester);
    expect(server.posts.map((p) => p['id']), ['p0']);
    expect(find.text('Hello from Thinklet'), findsNothing);

    // Code mode: a message box and a code box; the code goes in a code
    // block under the message.
    await tester.tap(find.bySemanticsLabel('Code off'));
    await settle(tester);
    await tester.enterText(composer().at(0), 'Try this:');
    await tester.enterText(composer().at(1), 'curl https://x.dev\n  -d a=1');
    await settle(tester);
    await tester.tap(find.text('Share'));
    await settle(tester);
    expect(
      server.posts.last['body'],
      'Try this:\n\n```\ncurl https://x.dev\n  -d a=1\n```',
    );
    expect(find.text('Try this:'), findsOneWidget);
    expect(find.text('curl'), findsOneWidget);

    // Reopens on Home next time (the tab is remembered).
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('thinklet.tab'), 'home');
  });

  testWidgets('Home share box: Enter posts, Shift+Enter does not', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    await openTab(tester, 'Feed');
    await settle(tester);
    await tester.tap(composer().first);
    await tester.enterText(composer().first, 'line one');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(tester);
    expect(server.posts, isEmpty); // Shift+Enter: just a new line
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(server.posts.single['body'], 'line one');

    // Code box: Enter is a new line; Ctrl+Enter posts.
    await tester.tap(find.bySemanticsLabel('Code off'));
    await settle(tester);
    await tester.tap(composer().at(1));
    await tester.enterText(composer().at(1), 'ls -la');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(server.posts.length, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(tester);
    expect(server.posts.length, 2);
  });

  testWidgets('typing @ lists usernames; picking one fills it in', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    await openTab(tester, 'Feed');
    await settle(tester);
    final box = composer().first;
    await tester.tap(box);
    await tester.enterText(box, 'thanks @sa');
    await tester.pump(const Duration(milliseconds: 200)); // search delay
    await settle(tester);
    expect(find.text('@sara'), findsOneWidget);
    expect(find.text('@sarah.k'), findsOneWidget);
    expect(find.text('@ali'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Mention sarah.k'));
    await settle(tester);
    expect(tester.widget<TextField>(box).controller!.text, 'thanks @sarah.k ');
    expect(find.text('@sara'), findsNothing); // list closed

    // Emails don't open the list.
    await tester.enterText(box, 'mail me@sa');
    await tester.pump(const Duration(milliseconds: 200));
    await settle(tester);
    expect(find.text('@sara'), findsNothing);
  });

  testWidgets('bell: unread count, list of mentions, read when opened', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    server.alerts.add({
      'id': 'n1',
      'actor': 'sara',
      'body': 'Thanks @me_user for the tip',
      'read': false,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'post_id': 'p1',
    });
    final home = tester.state(find.byType(HomePage)) as dynamic;
    home.handleLiveEvent('notifications');
    await settle(tester);
    expect(find.bySemanticsLabel('Notifications, 1 new'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Notifications, 1 new'));
    await settle(tester);
    expect(find.text('“Thanks @me_user for the tip”'), findsOneWidget);
    expect(server.alerts.single['read'], isTrue);
    await tester.tap(
      find.bySemanticsLabel('sara mentioned you: Thanks @me_user for the tip'),
    );
    await settle(tester);
    expect(
      find.bySemanticsLabel(RegExp('^Your post')),
      findsOneWidget,
    ); // opened Home
    expect(find.bySemanticsLabel('Notifications'), findsOneWidget); // no badge
  });

  testWidgets('Home wall: older posts load as you scroll', (tester) async {
    await start(tester, signedIn: true);
    for (var i = 0; i < 60; i++) {
      server.posts.add({
        'id': 'p$i',
        'author': 'sara',
        'body': 'Post number $i',
        'created_at': DateTime.utc(
          2026,
          12,
          1,
        ).add(Duration(minutes: i)).toIso8601String(),
        'mine': false,
        'can_delete': false,
      });
    }
    await openTab(tester, 'Feed');
    await settle(tester);
    expect(find.text('Load older posts'), findsNothing); // no button
    await tester.scrollUntilVisible(
      find.text('Post number 0'),
      600,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await settle(tester);
    expect(find.text('Post number 0'), findsOneWidget); // from page two
    await tester.scrollUntilVisible(
      find.text("That's everything from the last 30 days."),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  });

  testWidgets('Home wall: name on top, the post fills the card', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    const body = '```\nfinal greeting = "hello";\nprint(greeting);\n```';
    server.posts.add({
      'id': 'p0',
      'author': 'sara',
      'body': body,
      'created_at': '2026-11-20T09:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    await openTab(tester, 'Feed');
    await settle(tester);
    final name = tester.getRect(find.text('sara'));
    final logo = tester.getRect(find.text('S'));
    final code = tester.getRect(find.byType(CodeBlock));
    expect((name.center.dy - logo.center.dy).abs(), lessThan(4)); // one row
    expect(name.bottom, lessThan(code.top)); // above the post
    // The card is 14 from each side of the 390 screen; the post is 10 (and
    // the 1 px border) inside it.
    expect(code.left, 25);
    expect(code.right, 365);
  });

  testWidgets(
    'posts and notes show behind the tab bar, the last one clears it',
    (tester) async {
      await start(tester, signedIn: true);
      for (var i = 0; i < 12; i++) {
        server.posts.add({
          'id': 'p$i',
          'author': 'sara',
          'body': 'Post number $i',
          'created_at': DateTime.utc(2026, 12, 1, 0, i).toIso8601String(),
          'mine': false,
          'can_delete': false,
        });
        server.notes.add({
          'id': 'n$i',
          'title': 'Note number $i',
          'body': 'Some text',
          'color': 'none',
          'tags': <String>[],
          'pinned': false,
          'archived': false,
          'checklist': false,
          'source': null,
          'source_key': null,
          'created_at': '2026-11-20T09:00:00.000Z',
          'updated_at': '2026-11-20T09:00:00.000Z',
          'deleted_at': null,
        });
      }
      double barTop() =>
          tester.getTopLeft(find.byKey(const ValueKey('tab-bar'))).dy;

      await openTab(tester, 'Feed');
      await settle(tester);
      expect(tester.getBottomLeft(find.byType(CustomScrollView)).dy, 844);
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -4000),
        8000,
      );
      await settle(tester);
      final end = find.text("That's everything from the last 30 days.");
      expect(tester.getBottomLeft(end).dy, lessThan(barTop()));

      await tester.tap(find.bySemanticsLabel('Notes'));
      await settle(tester);
      final list = find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.vertical,
      );
      expect(tester.getBottomLeft(list).dy, 844);
      expect(
        tester.getBottomLeft(find.text('New note')).dy,
        lessThan(barTop()),
      );
      await tester.fling(list, const Offset(0, -4000), 8000);
      await settle(tester);
      expect(
        tester.getBottomLeft(find.text('Note number 11')).dy,
        lessThan(barTop()),
      );

      // Write keeps its buttons above the bar.
      await openTab(tester, 'Write');
      await settle(tester);
      expect(find.byKey(const ValueKey('tab-bar')), findsOneWidget);
    },
  );

  testWidgets('Home wall: save a post to notes (once)', (tester) async {
    await start(tester, signedIn: true);
    server.posts.add({
      'id': 'p7',
      'author': 'sara',
      'body': 'Use git switch -c',
      'created_at': '2026-12-01T09:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    await openTab(tester, 'Feed');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Save post by sara to notes'));
    await settle(tester);
    expect(server.notes.length, 1);
    expect(server.notes.first['title'], 'Feed post by sara');
    expect(server.notes.first['body'], 'Use git switch -c');
    expect(server.notes.first['tags'], ['feed']);
    expect(find.text('Saved'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Save post by sara to notes'));
    await settle(tester);
    expect(server.notes.length, 1); // not saved twice
  });

  testWidgets('a saved post with code opens formatted in Notes', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    server.posts.add({
      'id': 'p8',
      'author': 'sara',
      'body': 'List files:\n\n```\nls -la\n```',
      'created_at': '2026-12-01T09:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    await openTab(tester, 'Feed');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Save post by sara to notes'));
    await settle(tester);
    await tester.pump(
      const Duration(seconds: 5),
    ); // 'Saved to Notes' message goes
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    expect(find.textContaining('```'), findsNothing); // card hides fences
    await tester.tap(find.text('Feed post by sara'));
    await settle(tester);
    expect(find.text('List files:'), findsOneWidget);
    expect(find.text('code'), findsOneWidget); // black code box
    expect(find.text('ls -la'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Edit note text'));
    await settle(tester);
    expect(find.text('code'), findsNothing); // raw text to edit
  });

  testWidgets('a note can float on top and come back with what was typed', (
    tester,
  ) async {
    final window = _FakeFloatWindow();
    final before = FloatWindow.instance;
    FloatWindow.instance = window;
    addTearDown(() => FloatWindow.instance = before);
    await start(tester, signedIn: true);
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    await tester.tap(find.text('New note'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Float on top'));
    await settle(tester);
    expect(window.floating, isTrue);
    expect(find.text('+ Add tag'), findsNothing); // only title and text

    await tester.enterText(find.byType(TextField).last, 'typed while floating');
    await tester.tap(find.bySemanticsLabel('Back to app'));
    await settle(tester);
    expect(window.floating, isFalse);
    expect(server.notes.single['body'], 'typed while floating');
    expect(find.text('typed while floating'), findsOneWidget); // editor behind
  });

  testWidgets('a browser floating window saves even after the note closes', (
    tester,
  ) async {
    final window = _FakeBrowserFloat();
    final before = FloatWindow.instance;
    FloatWindow.instance = window;
    addTearDown(() => FloatWindow.instance = before);
    await start(tester, signedIn: true);
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    await tester.tap(find.text('New note'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Float on top'));
    await settle(tester);

    // The empty note is kept while it floats.
    await tester.tap(find.bySemanticsLabel('Back to notes'));
    await settle(tester);
    expect(server.notes.length, 1);

    window.onEdit!('From the float', 'typed in the little window');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(server.notes.single['body'], 'typed in the little window');
    expect(find.text('From the float'), findsOneWidget); // list updated

    // Typing in the app is shown in the floating window.
    await tester.tap(find.text('From the float'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'changed in the app');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(window.shown?.body, 'changed in the app');

    await tester.tap(find.bySemanticsLabel('Move to trash'));
    await settle(tester);
    expect(window.closed, isTrue);
  });

  testWidgets('Home search shows matching posts, clearing brings all back', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    for (final (id, author, body) in [
      // Listed newest last: these fill the screen below the two.
      for (var i = 3; i < 12; i++) ('p$i', 'zed', 'Filler $i'),
      ('p1', 'sara', 'Use curl for that'),
      ('p2', 'omar', 'Lunch at noon'),
    ]) {
      server.posts.add({
        'id': id,
        'author': author,
        'body': body,
        'created_at': '2026-12-01T09:00:00.000Z',
        'mine': false,
        'can_delete': false,
      });
    }
    await openTab(tester, 'Feed');
    await settle(tester);
    expect(find.text('Lunch at noon'), findsOneWidget);

    // The search box stays at the top while the posts scroll.
    final top = tester.getTopLeft(searchBox()).dy;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await settle(tester);
    // Phones have no title row, so the search is already at the top.
    expect(tester.getTopLeft(searchBox()).dy, lessThanOrEqualTo(top));
    expect(tester.getTopLeft(searchBox()).dy, greaterThan(0));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await settle(tester);

    await tester.enterText(searchBox(), 'curl');
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    expect(find.text('Use curl for that'), findsOneWidget);
    expect(find.text('Lunch at noon'), findsNothing);

    await tester.enterText(searchBox(), 'nobody');
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    expect(find.text('No posts match "nobody"'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Clear search'));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    expect(find.text('Lunch at noon'), findsOneWidget);
  });

  testWidgets('float a Home post, or the Write box with its result', (
    tester,
  ) async {
    final window = _FakeBrowserFloat();
    final before = FloatWindow.instance;
    FloatWindow.instance = window;
    addTearDown(() => FloatWindow.instance = before);
    await start(tester, signedIn: true);
    server.posts.add({
      'id': 'p1',
      'author': 'sara',
      'body': 'Use curl for that',
      'created_at': '2026-12-01T09:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    await openTab(tester, 'Feed');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Float post by sara'));
    await settle(tester);
    expect(window.shown?.kind, FloatKind.post);
    expect(window.shown?.body, 'Use curl for that');

    await openTab(tester, 'Write');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Float on top'));
    await settle(tester);
    expect(window.shown?.kind, FloatKind.write);
    expect(window.shown?.action, 'Correct');

    // Typed and checked from the little window.
    window.onEdit!('', 'i has a apple');
    window.onAction!();
    await settle(tester);
    expect(window.shown?.body, 'i has a apple');
    expect(window.shown?.result, isNotEmpty);
  });

  testWidgets('an empty new note is thrown away on close', (tester) async {
    await start(tester, signedIn: true);
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);
    await tester.tap(find.text('New note'));
    await settle(tester);
    expect(server.notes.length, 1);
    await tester.tap(find.bySemanticsLabel('Back to notes'));
    await settle(tester);
    expect(server.notes, isEmpty);
  });

  testWidgets('expired sign-in: back to login, typed text kept', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    server.rejectClaude = true;
    await tester.enterText(find.byType(TextField), 'keep this text');
    await settle(tester);
    await tester.tap(find.text('Correct').last);
    await settle(tester);
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'me');
    await tester.enterText(find.byType(TextField).at(1), 'pw');
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text('keep this text'), findsOneWidget);
  });

  testWidgets('reload reopens the tab you left (Notes or Write)', (
    tester,
  ) async {
    await start(tester, signedIn: true);
    expect(find.text('Your line'), findsOneWidget); // last tab: Write
    await tester.tap(find.bySemanticsLabel('Notes'));
    await settle(tester);

    Future<void> reload() async {
      await tester.pumpWidget(const SizedBox()); // the page goes away…
      await tester.pumpWidget(
        ThinkletApp(
          api: ApiClient(
            base: 'https://thinklet.test/api',
            client: server.client,
            token: 'tok', // still signed in
          ),
        ),
      ); // …and loads again, with the same saved sign-in and settings
      await settle(tester);
    }

    await reload();
    expect(find.text('New note'), findsOneWidget);
    expect(find.text('Your line'), findsNothing);

    await openTab(tester, 'Write');
    await settle(tester);
    await reload();
    expect(find.text('Your line'), findsOneWidget);
  });

  testWidgets('signing in offers to turn on notifications', (tester) async {
    final notifier = FakeNotifier()..perm = 'default';
    final before = Notifier.instance;
    Notifier.instance = notifier;
    addTearDown(() => Notifier.instance = before);

    // Reopening while signed in: no question.
    await start(tester, signedIn: true);
    expect(find.text('Turn on notifications?'), findsNothing);

    await tester.pumpWidget(const SizedBox()); // fresh app
    await start(tester); // login screen
    await tester.enterText(find.byType(TextField).at(0), 'me');
    await tester.enterText(find.byType(TextField).at(1), 'pw');
    await tester.tap(find.text('Sign in'));
    await settle(tester);
    expect(find.text('Turn on notifications?'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    await settle(tester);
    expect(notifier.perm, 'granted');
    expect(find.text('Turn on notifications?'), findsNothing);
  });

  testWidgets('new posts by others notify (not your own), on any tab', (
    tester,
  ) async {
    final notifier = FakeNotifier();
    final before = Notifier.instance;
    Notifier.instance = notifier;
    addTearDown(() => Notifier.instance = before);
    await start(tester, signedIn: true); // opens on Write
    server.posts.add({
      'id': 'p1',
      'author': 'sara',
      'body': 'old one',
      'created_at': '2099-01-01T09:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    // First event: p1 is newer than the (empty) wall the app saw.
    final home = tester.state(find.byType(HomePage)) as dynamic;
    home.handleLiveEvent('posts');
    await settle(tester);
    notifier.shown.clear();

    server.posts.add({
      'id': 'p2',
      'author': 'sara',
      'body': 'Try this:\n\n```\nls -la\n```',
      'created_at': '2099-01-01T10:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    server.posts.add({
      'id': 'p3',
      'author': 'me',
      'body': 'my own',
      'created_at': '2099-01-01T10:01:00.000Z',
      'mine': true,
      'can_delete': true,
    });
    home.handleLiveEvent('posts');
    await settle(tester);
    expect(notifier.shown, ['sara posted on Thinklet | Try this: ls -la']);

    // Looking at the Home wall: still notified.
    await openTab(tester, 'Feed');
    await settle(tester);
    server.posts.add({
      'id': 'p4',
      'author': 'ali',
      'body': 'hi',
      'created_at': '2099-01-01T11:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    home.handleLiveEvent('posts');
    await settle(tester);
    expect(notifier.shown.last, 'ali posted on Thinklet | hi');
    notifier.hidden = true; // another browser tab
    server.posts.add({
      'id': 'p5',
      'author': 'ali',
      'body': 'again',
      'created_at': '2099-01-01T12:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    home.handleLiveEvent('posts');
    await settle(tester);
    expect(notifier.shown.last, 'ali posted on Thinklet | again');
    // A post that tags you says so.
    server.posts.add({
      'id': 'p6',
      'author': 'ali',
      'body': 'ping @ME_USER',
      'created_at': '2099-01-01T13:00:00.000Z',
      'mine': false,
      'can_delete': false,
    });
    home.handleLiveEvent('posts');
    await settle(tester);
    expect(notifier.shown.last, 'ali mentioned you | ping @ME_USER');
  });

  testWidgets('profile menu: change username, theme, sign out', (tester) async {
    await start(tester, signedIn: true);
    expect(find.bySemanticsLabel('Sign out'), findsNothing); // inside the menu
    await tester.tap(find.bySemanticsLabel('Profile'));
    await settle(tester);
    expect(find.text('me_user'), findsOneWidget);
    expect(find.text('Shown on your Feed posts'), findsOneWidget);

    // Theme switch stays in the menu.
    final wasDark = AppTheme.dark.value;
    await tester.tap(
      find.bySemanticsLabel(
        wasDark ? 'Switch to light mode' : 'Switch to dark mode',
      ),
    );
    await settle(tester);
    expect(AppTheme.dark.value, !wasDark);
    // The open sheet's background follows the new theme.
    expect(
      find.byWidgetPredicate((w) => w is Material && w.color == TC.card),
      findsWidgets,
    );
    AppTheme.dark.value = wasDark;
    await settle(tester);

    await tester.tap(find.bySemanticsLabel('Change username'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'taken');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('That username is taken. Try another.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'new_name');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(server.myName, 'new_name');
    expect(find.text('N'), findsOneWidget); // the button's new initial

    await tester.tap(find.bySemanticsLabel('Profile'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Sign out'));
    await settle(tester);
    expect(find.text('Welcome back'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('thinklet.token'), isNull);
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _FakeFloatWindow extends FloatWindow {
  bool floating = false;

  @override
  bool get supported => true;

  @override
  Future<void> enter() async => floating = true;

  @override
  Future<void> exit() async => floating = false;
}

class _FakeBrowserFloat extends FloatWindow implements FloatPane {
  void Function(String title, String body)? onEdit;
  FloatContent? shown;
  VoidCallback? onAction;
  bool closed = false;

  @override
  bool get supported => true;

  @override
  bool get ownPane => true;

  @override
  Future<void> enter() async {}

  @override
  Future<void> exit() async {}

  @override
  Future<FloatPane> openPane(
    FloatContent content, {
    required void Function(String title, String body) onEdit,
    required VoidCallback onClosed,
    VoidCallback? onAction,
    VoidCallback? onTick,
  }) async {
    this.onAction = onAction;
    this.onEdit = onEdit;
    shown = content;
    return this;
  }

  @override
  void show(FloatContent content) => shown = content;

  @override
  void close() => closed = true;
}
