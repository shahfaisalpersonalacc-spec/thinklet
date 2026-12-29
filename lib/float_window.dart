// "Float" a note so it stays on top of other apps. The Windows app shrinks its
// own window ([FloatWindow.enter]); Chrome and Edge on a computer open a
// separate little window ([FloatWindow.openPane]). Phones can't do either.
import 'package:flutter/foundation.dart';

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
  /// from the tap, before anything is awaited.
  Future<FloatPane> openPane(
    FloatContent content, {
    required void Function(String title, String body) onEdit,
    required VoidCallback onClosed,
  }) => throw UnsupportedError('No floating window here.');

  /// Shrinks the window and keeps it on top.
  Future<void> enter();

  /// Puts the window back the way it was before [enter].
  Future<void> exit();
}

/// What the floating window shows. Colours are CSS colours.
class FloatContent {
  const FloatContent({
    required this.title,
    required this.body,
    required this.checklist,
    required this.background,
    required this.ink,
    required this.muted,
  });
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
