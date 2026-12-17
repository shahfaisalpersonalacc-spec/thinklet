import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'notify.dart';

Notifier platformNotifier() => _WebNotifier();

class _WebNotifier implements Notifier {
  // Missing on some browsers (e.g. iPhone Safari outside the Home Screen app).
  @override
  bool get supported => globalContext.has('Notification');

  @override
  String get permission => supported ? web.Notification.permission : 'denied';

  @override
  Future<String> request() async {
    if (!supported) return 'denied';
    return (await web.Notification.requestPermission().toDart).toDart;
  }

  @override
  bool get pageHidden => web.document.hidden;

  @override
  void show(String title, String body, {void Function()? onClick}) {
    if (permission != 'granted') return;
    final n = web.Notification(
      title,
      web.NotificationOptions(body: body, icon: 'icons/Icon-192.png'),
    );
    n.onclick = ((web.Event _) {
      web.window.focus();
      n.close();
      onClick?.call();
    }).toJS;
  }
}
