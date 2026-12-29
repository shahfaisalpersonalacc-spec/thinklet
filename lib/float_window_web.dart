import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'float_window.dart';
import 'notes/note.dart';

FloatWindow platformFloatWindow() => _BrowserFloatWindow();

// Document Picture-in-Picture: not in package:web yet.
@JS('documentPictureInPicture')
external _DocumentPip get _documentPip;

extension type _DocumentPip._(JSObject _) implements JSObject {
  external JSPromise<web.Window> requestWindow(_PipOptions options);
}

extension type _PipOptions._(JSObject _) implements JSObject {
  external factory _PipOptions({int width, int height});
}

class _BrowserFloatWindow extends FloatWindow {
  @override
  bool get supported => globalContext.has('documentPictureInPicture');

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
  }) async {
    final win = await _documentPip
        .requestWindow(_PipOptions(width: 340, height: 420))
        .toDart;
    final pane = _BrowserPane(win, content, onEdit);
    win.addEventListener('pagehide', ((web.Event _) => onClosed()).toJS);
    return pane;
  }
}

class _BrowserPane extends FloatPane {
  _BrowserPane(this._win, FloatContent content, this._onEdit) {
    final doc = _win.document;
    doc.title = 'Thinklet note';
    _title = doc.createElement('input') as web.HTMLInputElement;
    _title
      ..placeholder = 'Title'
      ..setAttribute('aria-label', 'Title');
    _style(_title, {'font-size': '18px', 'font-weight': '700'});
    _title.addEventListener('input', _changed);
    _holder = doc.createElement('div') as web.HTMLDivElement;
    _style(_holder, {'flex': '1', 'min-height': '0', 'margin-top': '10px'});
    final body = doc.body!;
    _style(body, {
      'margin': '0',
      'padding': '14px 16px',
      'box-sizing': 'border-box',
      'height': '100vh',
      'display': 'flex',
      'flex-direction': 'column',
      'font-family': "system-ui, -apple-system, 'Segoe UI', sans-serif",
    });
    body
      ..appendChild(_title)
      ..appendChild(_holder);
    show(content);
  }

  final web.Window _win;
  final void Function(String title, String body) _onEdit;
  late final web.HTMLInputElement _title;
  late final web.HTMLDivElement _holder;
  late final JSFunction _changed = ((web.Event _) => _report()).toJS;

  web.HTMLTextAreaElement? _text; // plain note
  final _rows =
      <(web.HTMLInputElement, web.HTMLTextAreaElement)>[]; // checklist
  bool _checklist = false;
  String _ink = '';

  String get _body => _checklist
      ? ChecklistItem.format([
          for (final (box, text) in _rows)
            ChecklistItem(text.value, done: box.checked),
        ])
      : _text?.value ?? '';

  void _report() => _onEdit(_title.value, _body);

  static void _style(web.HTMLElement el, Map<String, String> css) =>
      css.forEach((k, v) => el.style.setProperty(k, v));

  /// A box that looks like plain text.
  void _bare(web.HTMLElement el) => _style(el, {
    'border': 'none',
    'outline': 'none',
    'background': 'transparent',
    'color': _ink,
    'font-family': 'inherit',
    'padding': '0',
  });

  @override
  void show(FloatContent c) {
    _ink = c.ink;
    final body = _win.document.body!;
    _style(body, {'background': c.background, 'color': c.ink});
    // Thin scrollbars in the note's colours, not the browser's white ones
    // (inherited by the text box).
    _style(body, {
      'scrollbar-width': 'thin',
      'scrollbar-color': '${c.muted} transparent',
    });
    _bare(_title);
    if (_title.value != c.title) _title.value = c.title;
    final built = _text != null || _rows.isNotEmpty;
    if (built && c.checklist == _checklist && c.body == _body) return;
    _checklist = c.checklist;
    _holder.style.setProperty('overflow', _checklist ? 'auto' : 'hidden');
    _holder.textContent = '';
    _text = null;
    _rows.clear();
    if (_checklist) {
      final items = ChecklistItem.parse(c.body);
      for (final i in items.isEmpty ? [ChecklistItem('')] : items) {
        _addRow(i, _rows.length);
      }
      return;
    }
    final t =
        _win.document.createElement('textarea') as web.HTMLTextAreaElement;
    t
      ..placeholder = 'Write your note…'
      ..setAttribute('aria-label', 'Note text')
      ..value = c.body;
    _bare(t);
    _style(t, {
      'display': 'block',
      'width': '100%',
      'height': '100%',
      'box-sizing': 'border-box',
      'scrollbar-width': 'thin',
      'scrollbar-color': '${c.muted} transparent',
      'resize': 'none',
      'font-size': '15px',
      'line-height': '1.55',
    });
    t.addEventListener('input', _changed);
    _holder.appendChild(t);
    _text = t;
  }

  web.HTMLTextAreaElement _addRow(ChecklistItem item, int at) {
    final doc = _win.document;
    final row = doc.createElement('div') as web.HTMLDivElement;
    _style(row, {
      'display': 'flex',
      'gap': '8px',
      'padding': '4px 0',
      'align-items': 'flex-start', // tick stays beside the first line
    });
    final box = doc.createElement('input') as web.HTMLInputElement;
    box
      ..type = 'checkbox'
      ..checked = item.done;
    box.addEventListener('change', _changed);
    // A textarea so long items wrap; it grows with its text.
    final text = doc.createElement('textarea') as web.HTMLTextAreaElement;
    text
      ..rows = 1
      ..value = item.text
      ..placeholder = 'List item';
    _bare(text);
    _style(text, {
      'flex': '1',
      'min-width': '0',
      'font-size': '15px',
      'line-height': '1.4',
      'resize': 'none',
      'overflow': 'hidden',
      'field-sizing': 'content',
    });
    text.addEventListener(
      'input',
      ((web.Event _) {
        // Each saved line is one item: a pasted line break becomes a space.
        if (text.value.contains('\n')) {
          text.value = text.value.replaceAll(RegExp(r'[\r\n]+'), ' ');
        }
        _report();
      }).toJS,
    );
    // Enter adds a line, Backspace on an empty line removes it.
    text.addEventListener(
      'keydown',
      ((web.KeyboardEvent e) {
        final i = _rows.indexWhere((r) => r.$2 == text);
        if (e.key == 'Enter') {
          e.preventDefault();
          _addRow(ChecklistItem(''), i + 1).focus();
          _report();
        } else if (e.key == 'Backspace' && text.value.isEmpty && i > 0) {
          e.preventDefault();
          _rows.removeAt(i);
          row.remove();
          _rows[i - 1].$2.focus();
          _report();
        }
      }).toJS,
    );
    row
      ..appendChild(box)
      ..appendChild(text);
    if (at >= _rows.length) {
      _holder.appendChild(row);
    } else {
      _holder.insertBefore(row, _rows[at].$2.parentElement);
    }
    _rows.insert(at, (box, text));
    return text;
  }

  @override
  void close() => _win.close();
}
