// Browser notifications (web only). Other platforms get a no-op version.
import 'notify_stub.dart' if (dart.library.js_interop) 'notify_web.dart';

/// Shows system notifications. Tests swap in a fake via [instance].
abstract class Notifier {
  static Notifier instance = platformNotifier();

  /// This browser can show notifications.
  bool get supported;

  /// 'granted', 'denied' or 'default' (not asked yet).
  String get permission;

  /// Asks the user (must follow a tap). Returns the new [permission].
  Future<String> request();

  /// The page isn't visible (another tab, minimized).
  bool get pageHidden;

  void show(String title, String body, {void Function()? onClick});

  /// A short, soft sound.
  void chime();
}
