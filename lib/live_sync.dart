import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

/// One open socket (the real WebSocket, or a fake in tests).
abstract class LiveSocket {
  Stream<dynamic> get stream;
  void send(String text);
  void close();

  /// Why the server closed it (Pusher's 4000-4099 = don't retry).
  int? get closeCode;
}

class _WebSocket implements LiveSocket {
  _WebSocket(Uri url) : _ch = WebSocketChannel.connect(url);
  final WebSocketChannel _ch;

  @override
  Stream<dynamic> get stream => _ch.stream;
  @override
  void send(String text) => _ch.sink.add(text);
  @override
  void close() => _ch.sink.close();
  @override
  int? get closeCode => _ch.closeCode;
}

/// Live sync over a WebSocket to Pusher Channels: when something changes on
/// another device or tab, the server announces it and [onEvent] gets what it
/// was, e.g. "notes" or "planner" (all of them after a reconnect, in case
/// something was missed). Does nothing if the server has no live sync set up.
///
/// Protocol: https://pusher.com/docs/channels/library_auth_reference/pusher-websockets-protocol/
class LiveSync {
  LiveSync(
    this.api, {
    required this.onEvent,
    LiveSocket Function(Uri url)? connect,
  }) : _connect = connect ?? _WebSocket.new;

  final ApiClient api;
  final void Function(String event) onEvent;
  final LiveSocket Function(Uri url) _connect;

  ({String key, String cluster, List<String> channels})? _cfg;
  LiveSocket? _socket;
  StreamSubscription<dynamic>? _sub;
  Timer? _retry, _idle, _pongWait;
  Duration _activity = const Duration(seconds: 120);
  int _failures = 0;
  bool _stopped = false;
  bool _joinedBefore = false;
  bool _rejoining = false; // reconnected after a drop: refresh once

  bool get connected => api.socketId != null;

  Future<void> start() async {
    try {
      _cfg ??= await api.realtimeConfig();
    } on Offline {
      return _scheduleRetry(); // no network yet: try again later
    } on ApiException {
      return; // not set up on this server (or signed out): stay off
    }
    if (_cfg == null || _stopped) return;
    final c = _cfg!;
    final socket = _socket = _connect(
      Uri.parse(
        'wss://ws-${c.cluster}.pusher.com/app/${c.key}'
        '?protocol=7&client=thinklet-dart&version=1.0',
      ),
    );
    _sub = socket.stream.listen(
      _onMessage,
      onDone: _onDropped,
      onError: (_) => _onDropped(),
      cancelOnError: true,
    );
  }

  void stop() {
    _stopped = true;
    _teardown();
  }

  void _send(Map<String, Object?> msg) => _socket?.send(jsonEncode(msg));

  Future<void> _onMessage(dynamic raw) async {
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    _keepAlive();
    final event = msg['event'];
    switch (event) {
      case 'pusher:connection_established':
        final data = jsonDecode(msg['data'] as String) as Map<String, dynamic>;
        final socketId = data['socket_id'] as String;
        final secs = (data['activity_timeout'] as num?)?.toInt();
        if (secs != null) _activity = Duration(seconds: secs);
        try {
          for (final channel in _cfg!.channels) {
            final auth = await api.realtimeAuth(socketId, channel);
            if (_stopped) return;
            _send({
              'event': 'pusher:subscribe',
              'data': {'channel': channel, 'auth': auth},
            });
          }
          api.socketId = socketId;
        } on ApiException {
          _socket?.close(); // can't join: drop and retry later
        }
      case 'pusher_internal:subscription_succeeded':
        _failures = 0;
        // Back after a drop: changes made meanwhile were missed.
        if (_rejoining) {
          _rejoining = false;
          onEvent('planner');
          onEvent('notes');
          onEvent('history');
          onEvent('posts');
          onEvent('notifications');
        }
        _joinedBefore = true;
      case 'pusher:ping':
        _send({'event': 'pusher:pong', 'data': {}});
      case String name
          when (_cfg?.channels.contains(msg['channel']) ?? false) &&
              !name.startsWith('pusher'):
        onEvent(name);
    }
  }

  /// Any message shows the line is alive; after [_activity] of silence,
  /// ping, and reconnect if no answer comes.
  void _keepAlive() {
    _idle?.cancel();
    _pongWait?.cancel();
    _idle = Timer(_activity, () {
      _send({'event': 'pusher:ping', 'data': {}});
      _pongWait = Timer(const Duration(seconds: 30), () => _socket?.close());
    });
  }

  void _onDropped() {
    final code = _socket?.closeCode;
    if (_joinedBefore) _rejoining = true;
    _teardown();
    if (_stopped) return;
    // 4000-4099: Pusher says don't come back (bad key, app disabled...).
    if (code != null && code >= 4000 && code < 4100) return;
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_stopped) return;
    _failures++;
    final wait = Duration(seconds: math.min(60, 1 << math.min(_failures, 6)));
    _retry?.cancel();
    _retry = Timer(wait, start);
  }

  void _teardown() {
    api.socketId = null;
    _retry?.cancel();
    _idle?.cancel();
    _pongWait?.cancel();
    _sub?.cancel();
    _sub = null;
    _socket?.close();
    _socket = null;
  }
}
