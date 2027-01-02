import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:thinklet/planner/models.dart';

/// The planner part of the backend, in memory (see vercel/api/planner.js).
class FakePlanner {
  final items = <Json>[];

  /// What was asked for, like "PATCH {title: x}".
  final calls = <String>[];

  /// Answers the next call with this status (e.g. 500) instead.
  int? failNext;

  /// Nobody can reach it.
  bool offline = false;

  http.Response handle(http.Request req) {
    if (offline) throw http.ClientException('no net');
    final body = req.body.isEmpty ? null : jsonDecode(req.body) as Json;
    calls.add('${req.method} ${body ?? ''}'.trim());
    if (failNext != null) {
      final status = failNext!;
      failNext = null;
      return _json({
        'error': {'message': 'Server error. Try again.'},
      }, status);
    }
    final id = req.url.queryParameters['id'];
    final i = items.indexWhere((x) => x['id'] == id);
    switch (req.method) {
      case 'GET':
        return _json({'items': items});
      case 'POST':
        final added = [for (final x in body!['items'] as List) x as Json];
        for (final x in added) {
          if (items.any((y) => y['id'] == x['id'])) continue;
          items.add({...x, 'created_at': '2027-01-01T00:00:00Z'});
        }
        final ids = added.map((x) => x['id']);
        return _json({
          'items': [...items.where((x) => ids.contains(x['id']))],
        });
      case _ when i < 0:
        return _json({
          'error': {'message': 'That was deleted.'},
        }, 404);
      case 'PATCH':
        items[i] = mergeItem(items[i], body!);
        return _json({'item': items[i]});
      default:
        items.removeAt(i);
        return _json({'ok': true});
    }
  }

  static http.Response _json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}
