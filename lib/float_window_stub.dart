import 'float_window.dart';

FloatWindow platformFloatWindow() => _NoFloatWindow();

class _NoFloatWindow extends FloatWindow {
  @override
  bool get supported => false;

  @override
  Future<void> enter() async {}

  @override
  Future<void> exit() async {}
}
