// Selecting, copying and pasting text in phone browsers.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'phone_text_stub.dart'
    if (dart.library.js_interop) 'phone_text_web.dart'
    as impl;

/// Call once, before runApp. Does nothing outside phone and tablet browsers.
///
/// Flutter draws every text box itself and lays an invisible browser text box
/// over it for the keyboard. On a phone both answer the same finger: two sets
/// of selection handles, no dependable Copy menu, and (from iOS 27) the
/// browser can keep the finger's "up" to itself, which leaves the box stuck.
/// Here only Flutter handles touches, so there is one selection, one set of
/// handles and one Cut / Copy / Paste menu, in every box and result.
Future<void> setUpPhoneText() async {
  if (!kIsWeb) return;
  if (defaultTargetPlatform != TargetPlatform.iOS &&
      defaultTargetPlatform != TargetPlatform.android) {
    return;
  }
  try {
    await impl.setUpPhoneText();
  } catch (e) {
    debugPrint('Phone text setup: $e'); // the app must still open
  }
}

/// The menu for a selection in a text box ([TextField.contextMenuBuilder]).
Widget textMenu(BuildContext context, EditableTextState box) {
  if (!kIsWeb && SystemContextMenu.isSupportedByField(box)) {
    return SystemContextMenu.editableText(editableTextState: box);
  }
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: box.contextMenuAnchors,
    buttonItems: menuButtons(box.contextMenuButtonItems, browser: kIsWeb),
  );
}

/// The same for text that is only read ([SelectionArea.contextMenuBuilder]).
Widget areaMenu(BuildContext context, SelectableRegionState area) =>
    AdaptiveTextSelectionToolbar.buttonItems(
      anchors: area.contextMenuAnchors,
      buttonItems: menuButtons(area.contextMenuButtonItems, browser: kIsWeb),
    );

/// Look Up, Search Web and Share do nothing in a browser: Flutter can't reach
/// the phone for them there, and they push Select All off the menu.
List<ContextMenuButtonItem> menuButtons(
  List<ContextMenuButtonItem> all, {
  required bool browser,
}) => [
  for (final b in all)
    if (!browser ||
        b.type != ContextMenuButtonType.lookUp &&
            b.type != ContextMenuButtonType.searchWeb &&
            b.type != ContextMenuButtonType.share)
      b,
];
