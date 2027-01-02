import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'store.dart';

/// The focus timer. It belongs to the whole app, so it keeps going while
/// other pages are open, and a reload of the page doesn't lose it.
class FocusTimer extends ChangeNotifier {
  FocusTimer(this._store) {
    _restore();
  }

  final PlannerStore _store;

  /// Called when a session or a break is over, with what to tell the user.
  void Function(String title, String text)? onDone;

  String get _key => 'thinklet.focus ${_store.owner}';
  static const breakMinutes = 5;

  int _planned = 25; // the length chosen for focusing
  bool _isBreak = false;
  String? _taskId;
  // What's counted is added under this id: two open tabs count it once.
  String _id = newId();
  DateTime? _endsAt; // set while it runs
  Duration _left = const Duration(minutes: 25); // while it doesn't
  Timer? _ticker;

  int get planned => _planned;
  bool get isBreak => _isBreak;
  Task? get task => _store.task(_taskId);
  bool get running => _endsAt != null;

  /// Running, or paused part of the way.
  bool get started => running || _left < total;

  Duration get total => Duration(minutes: _isBreak ? breakMinutes : _planned);

  Duration get left {
    final end = _endsAt;
    if (end == null) return _left;
    final left = end.difference(_store.clock());
    return left.isNegative ? Duration.zero : left;
  }

  /// How much of it has passed, 0 to 1.
  double get share =>
      1 - left.inMilliseconds / total.inMilliseconds.clamp(1, 1 << 31);

  /// "24:59".
  String get text {
    final s = (left.inMilliseconds / 1000).ceil();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------- controls

  /// Sets the length, and ends what was going on.
  void choose(int minutes) {
    _logSoFar();
    _planned = minutes;
    _isBreak = false;
    _reset();
  }

  void linkTask(String? id) {
    _taskId = id;
    _changed();
  }

  /// Starts (or goes on), to focus on [taskId] when given.
  void start({String? taskId}) {
    if (taskId != null && (taskId != _taskId || _isBreak)) {
      _logSoFar();
      _stop();
      _taskId = taskId;
      _isBreak = false;
      _left = total;
    }
    if (running) return;
    _endsAt = _store.clock().add(_left);
    _run();
    _changed();
  }

  void pause() {
    _left = left;
    _stop();
    _changed();
  }

  /// Ends it now. The minutes so far still count.
  void finish() {
    _logSoFar();
    _isBreak = false;
    _reset();
  }

  void _reset() {
    _stop();
    _left = total;
    _changed();
  }

  void _stop() {
    _ticker?.cancel();
    _ticker = null;
    _endsAt = null;
  }

  void _run() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  /// Once a second while it runs.
  void tick() {
    if (!running) return;
    if (left > Duration.zero) return notifyListeners();
    final end = _endsAt!, wasBreak = _isBreak;
    if (_missed(end)) {
      _isBreak = false;
      return _reset();
    }
    if (!wasBreak) _log(_planned, end);
    final what = task?.title;
    _isBreak = !wasBreak;
    _reset();
    if (wasBreak) {
      onDone?.call('Break over', 'Ready for another round?');
    } else {
      onDone?.call(
        'Well done! $_planned minutes of focus',
        what == null ? 'Time for a short break.' : '$what. Take a short break.',
      );
    }
  }

  /// It ended so long ago that nobody was there any more: the computer slept,
  /// or the app was closed. That doesn't count.
  bool _missed(DateTime end) =>
      _store.clock().difference(end) > const Duration(hours: 1);

  void _logSoFar() => _log((total - left).inMinutes, _store.clock());

  void _log(int minutes, DateTime end) {
    if (_isBreak || minutes < 1) return;
    final title = task?.title;
    _store.add<FocusSession>('focus', {
      'id': _id,
      'day': dayKey(end),
      'minutes': minutes,
      'label': title != null && title.length > 200
          ? title.substring(0, 200)
          : title,
      'task_id': task?.id,
    });
    _id = newId();
  }

  // -------------------------------------------------------------- remembering

  void _changed() {
    notifyListeners();
    _save();
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _key,
        jsonEncode({
          'planned': _planned,
          'break': _isBreak,
          'task': _taskId,
          'id': _id,
          'ends': _endsAt?.millisecondsSinceEpoch,
          'left': _left.inSeconds,
        }),
      );
    } catch (_) {
      // No storage (a private window): it just isn't remembered.
    }
  }

  Future<void> _restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString(_key) ?? '') as Json;
      if (started) return; // already in use
      _planned = j['planned'] as int;
      _isBreak = j['break'] as bool;
      _taskId = j['task'] as String?;
      _id = j['id'] as String;
      _left = Duration(seconds: j['left'] as int);
      if (j['ends'] case final int ends) {
        final end = DateTime.fromMillisecondsSinceEpoch(ends);
        if (_missed(end)) {
          _isBreak = false;
          _left = total;
        } else {
          _endsAt = end;
          _run();
        }
      }
      notifyListeners();
    } catch (_) {
      // Nothing saved yet.
    }
  }
}
