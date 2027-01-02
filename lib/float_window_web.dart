import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'float_window.dart';
import 'notes/note.dart';
import 'post_body.dart';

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
    VoidCallback? onAction,
    VoidCallback? onTick,
  }) async {
    final win = await _documentPip
        .requestWindow(_PipOptions(width: 340, height: 420))
        .toDart;
    final pane = _BrowserPane(win, content, onEdit, onAction);
    win.addEventListener('pagehide', ((web.Event _) => onClosed()).toJS);
    // package:web has the time as the second argument, named otherwise.
    if (onTick != null) win.setInterval((() => onTick()).toJS, 1000.toJS);
    return pane;
  }
}

class _BrowserPane extends FloatPane {
  _BrowserPane(this._win, FloatContent content, this._onEdit, this._onAction) {
    final doc = _win.document;
    doc.title = 'Thinklet';
    _title = doc.createElement('input') as web.HTMLInputElement;
    _title
      ..placeholder = 'Title'
      ..setAttribute('aria-label', 'Title');
    _style(_title, {'font-size': '18px', 'font-weight': '700'});
    _title.addEventListener('input', _changed);
    _holder = doc.createElement('div') as web.HTMLDivElement;
    // No scrollbars: the wheel, touchpad and keyboard still scroll.
    _style(_holder, {
      'flex': '1',
      'min-height': '0',
      'margin-top': '10px',
      'scrollbar-width': 'none',
    });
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
    switch (content.kind) {
      case FloatKind.note:
        body
          ..appendChild(_title)
          ..appendChild(_holder);
      case FloatKind.post:
        _style(_holder, {'margin-top': '0', 'overflow': 'auto'});
        body.appendChild(_holder);
      case FloatKind.write:
        _buildWrite();
      case FloatKind.timer:
        _buildTimer();
    }
    show(content);
  }

  final VoidCallback? _onAction;
  late final web.HTMLButtonElement _action;
  late final web.HTMLDivElement _result;
  late final web.HTMLButtonElement _copyResult;
  String _answer = '';

  T _make<T extends web.HTMLElement>(String tag, [String text = '']) {
    final el = _win.document.createElement(tag) as T;
    if (text.isNotEmpty) el.textContent = text;
    return el;
  }

  web.HTMLButtonElement _button(String label, void Function() onTap) {
    final b = _make<web.HTMLButtonElement>('button', label);
    _style(b, {
      'align-self': 'flex-start',
      'border': '1px solid currentColor',
      'border-radius': '8px',
      'background': 'transparent',
      'color': 'inherit',
      'font': '600 13px inherit',
      'font-family': 'inherit',
      'padding': '6px 14px',
      'cursor': 'pointer',
    });
    b.addEventListener('click', ((web.Event _) => onTap()).toJS);
    return b;
  }

  /// Copy button that says so for a moment.
  web.HTMLButtonElement _copyButton(
    String Function() text, [
    String label = 'Copy',
  ]) {
    late final web.HTMLButtonElement b;
    b = _button(label, () {
      _win.navigator.clipboard.writeText(text());
      b.textContent = 'Copied';
      Timer(const Duration(seconds: 2), () => b.textContent = label);
    });
    return b;
  }

  /// The Write box: text, Correct/Translate, then the answer.
  void _buildWrite() {
    final t = _make<web.HTMLTextAreaElement>('textarea');
    t
      ..placeholder = 'Type or paste your text…'
      ..setAttribute('aria-label', 'Your text');
    _style(t, {
      'flex': '1',
      'min-height': '70px',
      'resize': 'none',
      'scrollbar-width': 'none',
    });
    t.addEventListener('input', _changed);
    _text = t;
    _action = _button('Correct', () => _onAction?.call());
    _result = _make<web.HTMLDivElement>('div');
    _style(_result, {
      'flex': '1',
      'min-height': '0',
      'overflow': 'auto',
      'white-space': 'pre-wrap',
      'overflow-wrap': 'anywhere',
      'font-size': '15px',
      'line-height': '1.55',
      'margin': '10px 0',
      'scrollbar-width': 'none',
    });
    _copyResult = _copyButton(() => _answer);
    _action.style.setProperty('margin-top', '10px');
    _win.document.body!
      ..appendChild(t)
      ..appendChild(_action)
      ..appendChild(_result)
      ..appendChild(_copyResult);
  }

  late final web.HTMLDivElement _ring;
  late final web.HTMLDivElement _time;

  /// The focus timer: a ring with the time in it, what it's for, a button.
  void _buildTimer() {
    _ring = _make<web.HTMLDivElement>('div');
    _style(_ring, {
      'width': 'min(68vw, 52vh)',
      'aspect-ratio': '1',
      'border-radius': '50%',
      'display': 'grid',
      'place-items': 'center',
    });
    _time = _make<web.HTMLDivElement>('div');
    _style(_time, {
      'width': '88%',
      'aspect-ratio': '1',
      'border-radius': '50%',
      'display': 'grid',
      'place-items': 'center',
      'font-size': 'min(17vw, 13vh)',
      'font-weight': '800',
      'font-variant-numeric': 'tabular-nums',
    });
    _ring.appendChild(_time);
    _result = _make<web.HTMLDivElement>('div');
    _style(_result, {
      'font-size': '15px',
      'font-weight': '600',
      'text-align': 'center',
      'overflow-wrap': 'anywhere',
    });
    _action = _button('Start', () => _onAction?.call());
    _style(_action, {
      'align-self': 'center',
      'border': 'none',
      'border-radius': '22px',
      'background': '#a78bff',
      'color': '#17171f',
      'font-size': '15px',
      'font-weight': '700',
      'padding': '11px 28px',
    });
    final body = _win.document.body!;
    _style(body, {
      'align-items': 'center',
      'justify-content': 'center',
      'gap': '16px',
    });
    body
      ..appendChild(_ring)
      ..appendChild(_result)
      ..appendChild(_action);
  }

  void _showTimer(FloatContent c) {
    _ring.style.setProperty(
      'background',
      'conic-gradient(#a78bff ${c.share}turn, rgb(255 255 255 / .12) 0)',
    );
    _time.style.setProperty('background', c.background);
    _time.textContent = c.body;
    _result.textContent = c.title;
    _action.textContent = c.action;
  }

  void _showWrite(FloatContent c) {
    final t = _text!;
    _bare(t);
    _style(t, {'font-size': '15px', 'line-height': '1.55'});
    if (t.value != c.body) t.value = c.body;
    _action.textContent = c.action;
    _answer = c.result;
    _result.textContent = c.status.isNotEmpty ? c.status : c.result;
    _copyResult.style.setProperty('display', c.result.isEmpty ? 'none' : '');
  }

  /// A Home post: who wrote it, its text and code blocks, each copyable.
  void _showPost(FloatContent c) {
    _holder.textContent = '';
    _holder.appendChild(
      _make<web.HTMLDivElement>('div', c.title)
        ..style.setProperty('font-weight', '700'),
    );
    // A post that is only code needs one button, not one per block plus one.
    final parts = postParts(c.body).toList();
    final onlyCode = parts.length == 1 && parts.first.code;
    for (final part in parts) {
      final block = _make<web.HTMLDivElement>(part.code ? 'pre' : 'div');
      block.textContent = part.text;
      _style(block, {
        'white-space': 'pre-wrap',
        'overflow-wrap': 'anywhere',
        'font-size': part.code ? '13px' : '15px',
        'line-height': '1.55',
        'margin': '10px 0 6px',
        if (part.code) ...{
          'background': '#111418',
          'color': '#e8eaed',
          'border-radius': '8px',
          'padding': '10px 12px',
          'font-family': 'ui-monospace, Consolas, monospace',
        },
      });
      _holder.appendChild(block);
      if (part.code) {
        _holder.appendChild(
          _copyButton(() => part.text, onlyCode ? 'Copy' : 'Copy code'),
        );
      }
    }
    if (onlyCode) return;
    final hasCode = parts.any((p) => p.code);
    final all = _copyButton(() => c.body, hasCode ? 'Copy all' : 'Copy')
      ..style.setProperty('margin-top', '10px')
      ..style.setProperty('margin-left', hasCode ? '8px' : '0');
    _holder.appendChild(all);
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
    if (c.kind == FloatKind.post) return _showPost(c);
    if (c.kind == FloatKind.write) return _showWrite(c);
    if (c.kind == FloatKind.timer) return _showTimer(c);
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
      'scrollbar-width': 'none',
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
