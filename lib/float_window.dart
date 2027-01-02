// "Float" a note so it stays on top of other apps. The Windows app shrinks its
// own window ([FloatWindow.enter]); Chrome and Edge on a computer open a
// separate little window ([FloatWindow.openPane]). Phones can't do either.
import 'package:flutter/painting.dart';

import 'float_window_stub.dart'
    if (dart.library.io) 'float_window_io.dart'
    if (dart.library.js_interop) 'float_window_web.dart';

abstract class FloatWindow {
  /// Tests swap in a fake.
  static FloatWindow instance = platformFloatWindow();

  bool get supported;

  /// Floats in a window of its own (browser): use [openPane], not [enter].
  bool get ownPane => false;

  /// Opens the floating window. In a browser this must be called straight
  /// from the tap, before anything is awaited. [onTick] comes every second,
  /// also while the app's own tab is hidden and its timers are slowed down.
  Future<FloatPane> openPane(
    FloatContent content, {
    required void Function(String title, String body) onEdit,
    required VoidCallback onClosed,
    VoidCallback? onAction,
    VoidCallback? onTick,
  }) => throw UnsupportedError('No floating window here.');

  /// Shrinks the window and keeps it on top.
  Future<void> enter();

  /// Puts the window back the way it was before [enter].
  Future<void> exit();
}

/// A colour as the browser writes it.
String cssColor(Color c) =>
    'rgb(${(c.r * 255).round()}, ${(c.g * 255).round()}, '
    '${(c.b * 255).round()})';

/// A note (editable), a Home post (read only), the Write box or the focus
/// timer.
enum FloatKind { note, post, write, timer }

/// What the floating window shows. Colours are CSS colours.
class FloatContent {
  const FloatContent({
    required this.title,
    required this.body,
    required this.checklist,
    required this.background,
    required this.ink,
    required this.muted,
    this.kind = FloatKind.note,
    this.action = '',
    this.result = '',
    this.status = '',
    this.share = 0,
  });
  final FloatKind kind;

  /// Write box: the button's label, the answer and any error.
  final String action;
  final String result;
  final String status;

  /// Timer: how much of it has passed, 0 to 1.
  final double share;
  final String title;
  final String body;
  final bool checklist;
  final String background;
  final String ink;
  final String muted;
}

abstract class FloatPane {
  /// The note changed in the app.
  void show(FloatContent content);
  void close();
}
