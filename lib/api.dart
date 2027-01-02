import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'notes/note.dart';

/// A backend call failed; [message] is safe to show the user.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.status});
  final String message;
  final int? status; // the HTTP status, when the server answered

  /// The server's reason, when it gives one ('unverified', 'expired').
  final String? code;
  @override
  String toString() => message;
}

/// The sign-in is missing, expired or was rejected: show the login screen.
class AuthExpired extends ApiException {
  AuthExpired() : super('Please sign in again.');
}

/// Signed in with the right password, but the email isn't confirmed yet
/// (the server has emailed a code).
class NeedsVerification extends ApiException {
  NeedsVerification(super.message, {this.email}) : super(code: 'unverified');

  /// The account's email (when signing in with a username).
  final String? email;
}

/// The backend couldn't be reached at all.
class Offline extends ApiException {
  Offline() : super("You're offline. Check your connection and try again.");
}

/// The signed-in user. Older accounts may have no [username] yet.
class Profile {
  const Profile({this.username, required this.email});
  factory Profile.fromJson(Map<String, dynamic> j) =>
      Profile(username: j['username'] as String?, email: j['email'] as String);
  final String? username;
  final String email;

  /// Shown as the name: the username, else the part of the email before @.
  String get name => username ?? email.split('@').first;
}

/// "sara mentioned you" (deleted by the server after 24 hours).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.actor,
    required this.body,
    required this.read,
    required this.at,
    this.postId,
  });
  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    actor: j['actor'] as String,
    body: j['body'] as String,
    read: j['read'] as bool? ?? false,
    at: DateTime.parse(j['created_at'] as String).toLocal(),
    postId: j['post_id'] as String?,
  );
  final String id, actor, body;
  final String? postId;
  final bool read;
  final DateTime at;

  AppNotification asRead() => AppNotification(
    id: id,
    actor: actor,
    body: body,
    read: true,
    at: at,
    postId: postId,
  );
}

/// A message on the Home wall.
class Post {
  Post({
    required this.id,
    required this.author,
    required this.body,
    required this.at,
    this.mine = false,
    this.canDelete = false,
  });

  factory Post.fromJson(Map<String, dynamic> j) => Post(
    id: j['id'] as String,
    author: j['author'] as String,
    body: j['body'] as String,
    at: DateTime.parse(j['created_at'] as String).toLocal(),
    mine: j['mine'] as bool? ?? false,
    canDelete: j['can_delete'] as bool? ?? false,
  );

  final String id;
  final String author; // the name before "@" in their email
  final String body;
  final DateTime at;
  final bool mine;
  final bool canDelete;
}

/// One saved Correct / Translate / Tone result.
class HistoryEntry {
  HistoryEntry(this.id, this.kind, this.before, this.after, this.at);

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
    j['id'] as String,
    j['kind'] as String,
    j['before'] as String,
    j['after'] as String,
    DateTime.parse(j['created_at'] as String).toLocal(),
  );

  final String id;
  final String kind; // "Corrected", a tone name, or a language name
  final String before;
  final String after;
  final DateTime at;
}

/// Thinklet's backend (thinklet/vercel/api): login, Claude, history, notes.
class ApiClient {
  ApiClient({required this.base, http.Client? client, this.token})
    : _client = client ?? http.Client();

  /// "/api" on the hosted web app, or a full "https://…/api" URL.
  final String base;
  final http.Client _client;
  String? token;

  /// Whose [token] it is, as the server wrote in it. Only for keeping apart
  /// what different users leave on this device.
  String? get owner {
    try {
      final data = base64Url.normalize(token!.split('.').first);
      final json = jsonDecode(utf8.decode(base64Url.decode(data)));
      return (json as Map)['sub'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// The HTTP client, shared with ClaudeService so all calls go one way.
  http.Client get httpClient => _client;

  Uri _uri(String path, [Map<String, String>? query]) {
    final u = Uri.base.resolve('$base/$path');
    return query == null || query.isEmpty
        ? u
        : u.replace(queryParameters: query);
  }

  /// Sends a request; returns the decoded JSON body or throws an ApiException.
  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    final req = http.Request(method, _uri(path, query));
    req.headers['content-type'] = 'application/json';
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    // Our live-sync socket: the server won't echo our own changes back.
    if (socketId != null) req.headers['x-socket-id'] = socketId!;
    if (body != null) req.body = jsonEncode(body);
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _client.send(req));
    } catch (_) {
      throw Offline();
    }
    if (res.statusCode == 401 && path != 'login' && path != 'auth') {
      throw AuthExpired();
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException(
        'The server sent an unreadable reply (${res.statusCode}).',
      );
    }
    if (res.statusCode != 200) {
      final err = json['error'];
      final message = err is Map
          ? '${err['message']}'
          : 'Server error (${res.statusCode}).';
      final code = err is Map ? err['code'] as String? : null;
      if (code == 'unverified') {
        throw NeedsVerification(message, email: err['email'] as String?);
      }
      throw ApiException(message, code: code, status: res.statusCode);
    }
    return json;
  }

  // ------------------------------------------------------------- session

  ({String token, DateTime expiresAt}) _signedIn(Map<String, dynamic> j) {
    token = j['token'] as String;
    return (
      token: token!,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(j['expiresAt'] as int),
    );
  }

  /// Signs in with email (or the original username) and password; on
  /// success [token] is set. Throws [NeedsVerification] for an account whose
  /// email isn't confirmed yet.
  Future<({String token, DateTime expiresAt})> login(
    String email,
    String password,
  ) async => _signedIn(
    await _send('POST', 'login', body: {'email': email, 'password': password}),
  );

  Future<Map<String, dynamic>> _auth(String action, Map<String, String> body) =>
      _send('POST', 'auth', query: {'action': action}, body: body);

  /// New account; the server emails a 6-digit code to confirm the email.
  Future<void> register(String username, String email, String password) =>
      _auth('register', {
        'username': username,
        'email': email,
        'password': password,
      });

  /// Confirms the email with its code, and signs in.
  Future<({String token, DateTime expiresAt})> verifyEmail(
    String email,
    String code,
  ) async => _signedIn(await _auth('verify', {'email': email, 'code': code}));

  /// Sends another code ([purpose]: 'verify' or 'reset').
  Future<void> resendCode(String email, String purpose) =>
      _auth('resend', {'email': email, 'purpose': purpose});

  /// Emails a password-reset code (same answer whether or not the email has
  /// an account).
  Future<void> forgotPassword(String email) =>
      _auth('forgot', {'email': email});

  /// Sets a new password with the emailed code, and signs in.
  Future<({String token, DateTime expiresAt})> resetPassword(
    String email,
    String code,
    String password,
  ) async => _signedIn(
    await _auth('reset', {'email': email, 'code': code, 'password': password}),
  );

  // ----------------------------------------------------------- live sync

  /// The live-sync socket of this app, once connected (see LiveSync).
  String? socketId;

  /// How to open the live-sync socket, and the channels to join (the user's
  /// own, and the shared Home wall); null when the server has none.
  Future<({String key, String cluster, List<String> channels})?>
  realtimeConfig() async {
    final j = await _send('GET', 'realtime');
    if (j['enabled'] != true) return null;
    return (
      key: j['key'] as String,
      cluster: j['cluster'] as String,
      channels: [j['channel'] as String, ?(j['feed'] as String?)],
    );
  }

  // -------------------------------------------------------- Home wall

  /// Newest posts first; [before]: older ones (for "load more").
  /// Usernames starting with [prefix], for the @mention list.
  Future<List<String>> searchUsers(String prefix) async {
    final j = await _send('GET', 'users', query: {'q': prefix});
    return [
      for (final u in j['users'] as List) (u as Map)['username'] as String,
    ];
  }

  Future<({List<AppNotification> list, int unread})> notifications() async {
    final j = await _send('GET', 'notifications');
    return (
      list: [
        for (final n in j['notifications'] as List)
          AppNotification.fromJson(n as Map<String, dynamic>),
      ],
      unread: (j['unread'] as num).toInt(),
    );
  }

  Future<void> markNotificationsRead() =>
      _send('POST', 'notifications', query: {'action': 'read'});

  Future<Profile> me() async => Profile.fromJson(await _send('GET', 'me'));

  Future<Profile> setUsername(String username) async => Profile.fromJson(
    await _send('PATCH', 'me', body: {'username': username}),
  );

  Future<List<Post>> posts({DateTime? before, String search = ''}) async {
    final j = await _send(
      'GET',
      'posts',
      query: {
        if (before != null) 'before': before.toUtc().toIso8601String(),
        if (search.isNotEmpty) 'search': search,
      },
    );
    return [
      for (final p in j['posts'] as List)
        Post.fromJson(p as Map<String, dynamic>),
    ];
  }

  Future<Post> createPost(String text) async => Post.fromJson(
    (await _send('POST', 'posts', body: {'body': text}))['post'],
  );

  Future<void> deletePost(String id) =>
      _send('DELETE', 'posts', query: {'id': id});

  /// Permission for [socketId] to join the private [channel].
  Future<String> realtimeAuth(String socketId, String channel) async =>
      (await _send(
            'POST',
            'realtime',
            body: {'socket_id': socketId, 'channel_name': channel},
          ))['auth']
          as String;

  // ------------------------------------------------------------- history

  Future<List<HistoryEntry>> history() async {
    final j = await _send('GET', 'history');
    return [
      for (final h in j['history'] as List)
        HistoryEntry.fromJson(h as Map<String, dynamic>),
    ];
  }

  Future<HistoryEntry> addHistory(
    String kind,
    String before,
    String after,
  ) async {
    final j = await _send(
      'POST',
      'history',
      body: {'kind': kind, 'before': before, 'after': after},
    );
    return HistoryEntry.fromJson(j['entry'] as Map<String, dynamic>);
  }

  Future<void> deleteHistory(String id) =>
      _send('DELETE', 'history', query: {'id': id});

  Future<void> clearHistory() =>
      _send('DELETE', 'history', query: {'all': '1'});

  // --------------------------------------------------------------- notes

  Future<List<Note>> notes({
    String view = 'all',
    String? tag,
    String? folder,
    String? search,
    String sort = 'edited',
  }) async {
    final j = await _send(
      'GET',
      'notes',
      query: {
        'view': view,
        'sort': sort,
        'tag': ?tag,
        'folder': ?folder,
        if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
      },
    );
    return [
      for (final n in j['notes'] as List)
        Note.fromJson(n as Map<String, dynamic>),
    ];
  }

  /// Creates a note. If one was already saved with the same `source_key`,
  /// returns that one instead.
  Future<Note> createNote(Map<String, dynamic> fields) async =>
      Note.fromJson((await _send('POST', 'notes', body: fields))['note']);

  Future<Note> updateNote(String id, Map<String, dynamic> fields) async =>
      Note.fromJson(
        (await _send(
          'PATCH',
          'notes',
          query: {'id': id},
          body: fields,
        ))['note'],
      );

  Future<Note> trashNote(String id) async => Note.fromJson(
    (await _send(
      'POST',
      'notes',
      query: {'action': 'trash', 'id': id},
    ))['note'],
  );

  Future<Note> restoreNote(String id) async => Note.fromJson(
    (await _send(
      'POST',
      'notes',
      query: {'action': 'restore', 'id': id},
    ))['note'],
  );

  Future<void> deleteNoteForever(String id) =>
      _send('DELETE', 'notes', query: {'id': id});

  // ------------------------------------------------------------- planner

  List<Map<String, dynamic>> _items(Map<String, dynamic> j) => [
    for (final x in j['items'] as List) x as Map<String, dynamic>,
  ];

  /// Everything in the planner (see planner/models.dart for the kinds).
  Future<List<Map<String, dynamic>>> plannerItems() async =>
      _items(await _send('GET', 'planner'));

  /// Adds up to 50 items, each with its own id and kind.
  Future<List<Map<String, dynamic>>> addPlannerItems(
    List<Map<String, dynamic>> items,
  ) async => _items(await _send('POST', 'planner', body: {'items': items}));

  /// Changes some fields; null removes one.
  Future<Map<String, dynamic>> updatePlannerItem(
    String id,
    Map<String, dynamic> patch,
  ) async =>
      (await _send('PATCH', 'planner', query: {'id': id}, body: patch))['item']
          as Map<String, dynamic>;

  Future<void> deletePlannerItem(String id) =>
      _send('DELETE', 'planner', query: {'id': id});

  // ------------------------------------------------------------- folders

  Future<List<Folder>> folders() async {
    final j = await _send('GET', 'folders');
    return [
      for (final f in j['folders'] as List)
        Folder.fromJson(f as Map<String, dynamic>),
    ];
  }

  Future<Folder> createFolder(String name) async => Folder.fromJson(
    (await _send('POST', 'folders', body: {'name': name}))['folder'],
  );

  Future<Folder> renameFolder(String id, String name) async => Folder.fromJson(
    (await _send(
      'PATCH',
      'folders',
      query: {'id': id},
      body: {'name': name},
    ))['folder'],
  );

  /// Deletes the folder; its notes stay, outside any folder.
  Future<void> deleteFolder(String id) =>
      _send('DELETE', 'folders', query: {'id': id});
}

/// Remembers the sign-in on this device (web: localStorage).
class Session {
  static const _tokenKey = 'thinklet.token';
  static const _expiresKey = 'thinklet.expires';

  /// The saved token, if there is one that hasn't expired.
  static Future<String?> load() async {
    final p = await SharedPreferences.getInstance();
    final token = p.getString(_tokenKey);
    final exp = p.getInt(_expiresKey) ?? 0;
    final valid = exp > DateTime.now().millisecondsSinceEpoch;
    return valid ? token : null;
  }

  static Future<void> save(String token, DateTime expiresAt) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_tokenKey, token);
    await p.setInt(_expiresKey, expiresAt.millisecondsSinceEpoch);
  }

  static const _tabKey = 'thinklet.tab';

  /// The tab the app was last on ("write" / "notes"), or null.
  static Future<String?> loadTab() async =>
      (await SharedPreferences.getInstance()).getString(_tabKey);

  static Future<void> saveTab(String tab) async =>
      (await SharedPreferences.getInstance()).setString(_tabKey, tab);

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_tokenKey);
    await p.remove(_expiresKey);
  }
}
