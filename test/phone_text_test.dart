import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thinklet/phone_text.dart';

ContextMenuButtonItem _button(ContextMenuButtonType type) =>
    ContextMenuButtonItem(type: type, onPressed: () {});

void main() {
  test('the browser menu keeps only the buttons that work there', () {
    final all = [
      _button(ContextMenuButtonType.cut),
      _button(ContextMenuButtonType.copy),
      _button(ContextMenuButtonType.paste),
      _button(ContextMenuButtonType.lookUp),
      _button(ContextMenuButtonType.searchWeb),
      _button(ContextMenuButtonType.share),
      _button(ContextMenuButtonType.selectAll),
    ];
    expect(menuButtons(all, browser: true).map((b) => b.type), [
      ContextMenuButtonType.cut,
      ContextMenuButtonType.copy,
      ContextMenuButtonType.paste,
      ContextMenuButtonType.selectAll,
    ]);
    expect(menuButtons(all, browser: false), all);
  });

  test('every text box and selectable text uses that menu', () {
    final box = RegExp(
      r'(?<![\w.])(TextField|SelectableText(?:\.rich)?|SelectionArea)\(',
    );
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final code = f.readAsLinesSync().where((l) => !l.trim().startsWith('//'));
      final text = code.join('\n');
      expect(
        'contextMenuBuilder:'.allMatches(text).length,
        box.allMatches(text).length,
        reason: '${f.path}: add contextMenuBuilder: textMenu (or areaMenu)',
      );
    }
  });
}
