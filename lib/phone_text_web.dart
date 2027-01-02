import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

// Where Flutter keeps its invisible text box while you type.
const _host = 'flt-text-editing-host';

Future<void> setUpPhoneText() async {
  final style = web.document.createElement('style');
  // pointer-events: fingers reach Flutter's text, never the invisible box.
  // opacity 0: Safari then leaves out its own handles and menu, which would
  // otherwise sit on top of Flutter's. Not for the sign-in boxes (their
  // autocomplete says what they hold), so passwords still fill in.
  style.textContent =
      '$_host input, $_host textarea { pointer-events: none !important; }\n'
      '$_host textarea, $_host input[autocomplete="on"],\n'
      '$_host input[autocomplete="off"], $_host input:not([autocomplete])'
      ' { opacity: 0 !important; }';
  web.document.head?.append(style);
  _keepKeyboardOnTap();
  // Flutter shows its own Cut / Copy / Paste menu once the browser's is off.
  await BrowserContextMenu.disableContextMenu();
}

/// Holding to select puts the cursor in the box without opening the keyboard.
/// A tap after that used to land on the invisible box, which opened it; now
/// that the tap goes to Flutter, ask for the keyboard here. Browsers only
/// allow it while the tap is being handled.
void _keepKeyboardOnTap() {
  const maxTap = 300; // ms; longer is a hold to select
  const maxMove = 10;
  var downAt = 0.0, downX = 0.0, downY = 0.0;
  final passive = web.AddEventListenerOptions(passive: true, capture: true);
  web.document.addEventListener(
    'touchstart',
    ((web.TouchEvent e) {
      final t = e.changedTouches.item(0);
      if (t == null) return;
      // A second finger: not a tap.
      downAt = e.touches.length == 1 ? e.timeStamp : double.negativeInfinity;
      downX = t.clientX.toDouble();
      downY = t.clientY.toDouble();
    }).toJS,
    passive,
  );
  web.document.addEventListener(
    'touchend',
    ((web.TouchEvent e) {
      final t = e.changedTouches.item(0);
      final box = web.document.activeElement;
      if (t == null || box == null || box.closest(_host) == null) return;
      if (e.timeStamp - downAt > maxTap ||
          (t.clientX - downX).abs() > maxMove ||
          (t.clientY - downY).abs() > maxMove) {
        return;
      }
      // A tap elsewhere has closed the box by now, so this one is in it or on
      // its menu. The menu floats above the text and must not open the
      // keyboard. The invisible box is only as tall as its text, so the empty
      // part below counts as well.
      if (t.clientY < box.getBoundingClientRect().top) return;
      (box as web.HTMLElement).focus(web.FocusOptions(preventScroll: true));
    }).toJS,
    passive,
  );
}
