import 'package:flutter/widgets.dart';

import '../shell.dart';
import 'ai.dart';
import 'focus_timer.dart';
import 'store.dart';

/// What the planner's pages share.
class Planner {
  Planner({
    required this.store,
    required this.timer,
    required this.go,
    this.ai,
  });

  final PlannerStore store;
  final FocusTimer timer;

  /// Opens another page of the app.
  final void Function(AppTab tab) go;

  /// Claude, for the "plan it for me" buttons. None: they're left out.
  final PlanAi? ai;

  final _typed = <String, String>{};

  /// The controller for the text box [name]. What's typed in it is there again
  /// after the sheet was closed or another page opened.
  TextEditingController typed(String name) {
    final box = TextEditingController(text: _typed[name]);
    return box..addListener(() => _typed[name] = box.text);
  }
}
