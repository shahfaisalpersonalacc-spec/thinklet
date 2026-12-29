import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:window_manager/window_manager.dart';

import 'float_window.dart';

FloatWindow platformFloatWindow() => _WindowsFloatWindow();

class _WindowsFloatWindow extends FloatWindow {
  static const _size = Size(360, 460);
  static const _minSize = Size(280, 240);

  Rect? _before;
  bool _wasMaximized = false;

  @override
  bool get supported => defaultTargetPlatform == TargetPlatform.windows;

  @override
  Future<void> enter() async {
    await windowManager.ensureInitialized();
    _wasMaximized = await windowManager.isMaximized();
    if (_wasMaximized) await windowManager.unmaximize();
    final b = await windowManager.getBounds();
    _before = b;
    await windowManager.setMinimumSize(_minSize);
    // Top-right corner of where the app was, so it stays on screen.
    await windowManager.setBounds(
      Rect.fromLTWH(b.right - _size.width, b.top, _size.width, _size.height),
    );
    await windowManager.setAlwaysOnTop(true);
  }

  @override
  Future<void> exit() async {
    final b = _before;
    if (b == null) return;
    _before = null;
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setBounds(b);
    if (_wasMaximized) await windowManager.maximize();
  }
}
