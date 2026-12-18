// A multi-line text box that, on phone browsers, is the browser's own
// <textarea> instead of a Flutter TextField.
//
// Why: in Flutter web on phones, holding to select / copy / paste in a
// TextField runs Flutter's own selection handles and magnifier on top of the
// browser's hidden input, and the two fight — the page hangs. A real
// <textarea> gets the browser's native hold, handles, magnifier and
// Copy/Paste menu, which work in every mobile browser.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'native_text_area_stub.dart'
    if (dart.library.js_interop) 'native_text_area_web.dart'
    as impl;

/// Phone browsers use [NativeTextArea]; everything else keeps TextField.
bool get useNativeTextArea =>
    kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);

class NativeTextArea extends StatelessWidget {
  const NativeTextArea({
    super.key,
    required this.controller,
    required this.style,
    this.hint,
    this.hintColor,
    this.label,
    this.onChanged,
    this.minLines = 1,
    this.maxLines,
    this.maxHeight,
    this.expands = false,
  });

  final TextEditingController controller;
  final TextStyle style;
  final String? hint;
  final Color? hintColor;

  /// Accessibility label (aria-label).
  final String? label;
  final ValueChanged<String>? onChanged;

  /// Grows with its text from [minLines] up to [maxLines] / [maxHeight],
  /// then scrolls inside. With [expands] it fills the height it's given.
  final int minLines;
  final int? maxLines;
  final double? maxHeight;
  final bool expands;

  /// Puts the cursor back in the box tied to [controller] (if shown).
  static void focus(TextEditingController controller) =>
      impl.focusNativeTextArea(controller);

  @override
  Widget build(BuildContext context) => impl.nativeTextAreaView(this);
}
