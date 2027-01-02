// Live sync: the Pusher socket handshake, events, keep-alive and reconnect,
// against a fake socket and a fake Thinklet server.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:thinklet/api.dart';
import 'package:thinklet/live_sync.dart';

class FakeSocket implements LiveSocket {
  final incoming = StreamController<dynamic>();
  final sent = <Map<String, dynamic>>[];
  @override
  int? closeCode;

  @override
  Stream<dynamic> get stream => incoming.stream;
  @override
  void send(String text) => sent.add(jsonDecode(text) as Map<String, dynamic>);
  @override
  void close() {
    if (!incoming.isClosed) incoming.close();
  }

  /// Pusher sends [event] (data is JSON-in-a-string, as on the wire).
  void receive(String event, [Object? data, String? channel]) => incoming.add(
    jsonEncode({
      'event': event,
      'data': jsonEncode(data ?? {}),
      'channel': ?channel,
    }),
  );

  /// The server drops the connection with [code].
  void drop([int? code]) {
    closeCode = code;
    incoming.close();
  }
}

void main() {
  late List<http.Request> requests;
  late bool enabled;
  late List<FakeSocket> sockets;
  late List<Uri> urls;
  late List<String> events;

  ApiClient api() => ApiClient(
    base: 'https://t.test/api',
    token: 'tok',
    client: MockClient((req) async {
      requests.add(req);
      if (req.url.path.endsWith('/realtime') && req.method == 'GET') {
        return http.Response(
          jsonEncode(
            enabled
                ? {
                    'enabled': true,
                    'key': 'k1',
                    'cluster': 'ap2',
                    'channel': 'private-thinklet',
                  }
                : {'enabled': false},
          ),
          200,
        );
      }
      if (req.url.path.endsWith('/realtime')) {
        final b = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'auth': 'k1:sig-${b['socket_id']}'}),
          200,
        );
      }
      return http.Response(jsonEncode({'history': []}), 200);
    }),
  );

  LiveSync live(ApiClient a) => LiveSync(
    a,
    onEvent: events.add,
    connect: (url) {
      urls.add(url);
      return (sockets..add(FakeSocket())).last;
    },
  );

  setUp(() {
    requests = [];
    enabled = true;
    sockets = [];
    urls = [];
    events = [];
  });

  testWidgets('not set up on the server: no socket at all', (tester) async {
    enabled = false;
    final sync = live(api());
    await sync.start();
    await tester.pump(const Duration(minutes: 5));
    expect(sockets, isEmpty);
    sync.stop();
  });

  testWidgets('joins the private channel and passes on our events', (
    tester,
  ) async {
    final a = api();
    final sync = live(a);
    await sync.start();
    expect(
      urls.single.toString(),
      'wss://ws-ap2.pusher.com/app/k1?protocol=7&client=thinklet-dart&version=1.0',
    );
    final s = sockets.single;
    s.receive('pusher:connection_established', {
      'socket_id': '12.34',
      'activity_timeout': 120,
    });
    await tester.pump();
    expect(s.sent.single, {
      'event': 'pusher:subscribe',
      'data': {'channel': 'private-thinklet', 'auth': 'k1:sig-12.34'},
    });
    expect(a.socketId, '12.34');

    // Our socket id goes with API calls, so our own changes aren't echoed.
    await a.history();
    expect(requests.last.headers['x-socket-id'], '12.34');

    s.receive('pusher_internal:subscription_succeeded', {}, 'private-thinklet');
    s.receive('notes', {}, 'private-thinklet');
    s.receive('history', {}, 'private-thinklet');
    s.receive('notes', {}, 'private-someone-else'); // not ours
    await tester.pump();
    expect(events, ['notes', 'history']); // nothing extra on first join

    // Keep-alive: answer pings; ping ourselves after a quiet spell.
    s.receive('pusher:ping');
    await tester.pump();
    expect(s.sent.last['event'], 'pusher:pong');
    await tester.pump(const Duration(seconds: 121));
    expect(s.sent.last['event'], 'pusher:ping');
    sync.stop();
  });

  testWidgets('dropped: reconnects, then refreshes in case of missed changes', (
    tester,
  ) async {
    final a = api();
    final sync = live(a);
    await sync.start();
    sockets.last
      ..receive('pusher:connection_established', {'socket_id': '1.1'})
      ..receive(
        'pusher_internal:subscription_succeeded',
        {},
        'private-thinklet',
      );
    await tester.pump();

    sockets.last.drop(); // e.g. Wi-Fi blip
    await tester.pump();
    expect(a.socketId, isNull);
    await tester.pump(const Duration(seconds: 3)); // retry after a short wait
    expect(sockets, hasLength(2));
    sockets.last
      ..receive('pusher:connection_established', {'socket_id': '2.2'})
      ..receive(
        'pusher_internal:subscription_succeeded',
        {},
        'private-thinklet',
      );
    await tester.pump();
    expect(events, ['planner', 'notes', 'history', 'posts', 'notifications']);
    expect(a.socketId, '2.2');

    // Pusher says don't come back (e.g. app disabled): no more retries.
    sockets.last.drop(4001);
    await tester.pump(const Duration(minutes: 5));
    expect(sockets, hasLength(2));
    sync.stop();
  });
}
