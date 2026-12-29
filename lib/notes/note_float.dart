import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../float_window.dart';
import '../theme.dart';
import 'note.dart';

/// A note open in the browser's floating window. It saves by itself, so it
/// keeps working when the note (or the Notes page) is closed in the app.
class NoteFloat {
  NoteFloat._(this._note, this._api, this._onAuthExpired)
    : _title = _note.title,
      _body = _note.body;

  static NoteFloat? _current;

  /// Set by the Notes page while it's on screen: the floating note was saved.
  static ValueChanged<Note>? listener;

  Note _note;
  final ApiClient _api;
  final VoidCallback _onAuthExpired;
  String _title;
  String _body;
  FloatPane? _pane;
  Timer? _timer;
  bool _dirty = false;
  bool _saving = false;

  /// Id of the note that's floating, if any.
  static String? get noteId => _current?._note.id;

  static FloatContent _content(Note n) => FloatContent(
    title: n.title,
    body: n.body,
    checklist: n.checklist,
    background: _css(n.fillValue ?? TC.card),
    ink: _css(TC.ink),
    muted: _css(TC.muted),
  );

  static String _css(Color c) =>
      'rgb(${(c.r * 255).round()}, ${(c.g * 255).round()}, '
      '${(c.b * 255).round()})';

  /// Call straight from the tap (see [FloatWindow.openPane]).
  static Future<void> open(
    Note note,
    ApiClient api,
    VoidCallback onAuthExpired,
  ) async {
    close();
    final session = NoteFloat._(note, api, onAuthExpired);
    final opening = FloatWindow.instance.openPane(
      _content(note),
      onEdit: session._edit,
      onClosed: () => session._closed(),
    );
    _current = session;
    try {
      session._pane = await opening;
    } catch (_) {
      if (_current == session) _current = null;
      rethrow;
    }
  }

  /// The app saved or fetched a newer version of a note.
  static void changed(Note n) {
    final s = _current;
    if (s == null || s._note.id != n.id || s._dirty || s._saving) return;
    s._note = n;
    s._title = n.title;
    s._body = n.body;
    s._pane?.show(_content(n));
  }

  /// Closes the floating window (only if it shows [id], when given).
  static void close([String? id]) {
    final s = _current;
    if (s == null || (id != null && s._note.id != id)) return;
    s._pane?.close();
    s._closed();
  }

  void _closed() {
    if (_current == this) _current = null;
    _timer?.cancel();
    if (_dirty) _save();
  }

  void _edit(String title, String body) {
    _title = title;
    _body = body;
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 1), _save);
  }

  Future<void> _save() async {
    _timer?.cancel();
    if (!_dirty || _saving) return;
    _dirty = false;
    _saving = true;
    try {
      _note = await _api.updateNote(_note.id, {'title': _title, 'body': _body});
      listener?.call(_note);
    } on AuthExpired {
      _saving = false;
      _dirty = false;
      close();
      return _onAuthExpired();
    } on ApiException {
      _dirty = true;
      _timer = Timer(const Duration(seconds: 3), _save);
    }
    _saving = false;
    // Typed more while that was being sent.
    if (_dirty && !(_timer?.isActive ?? false)) await _save();
  }
}
