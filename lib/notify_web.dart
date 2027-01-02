import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'notify.dart';

Notifier platformNotifier() => _WebNotifier();

class _WebNotifier implements Notifier {
  // Missing on some browsers (e.g. iPhone Safari outside the Home Screen app).
  // Browsers on Android have it, but refuse to show one this way.
  @override
  late final bool supported =
      globalContext.has('Notification') &&
      !web.window.navigator.userAgent.contains('Android');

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

  web.AudioContext? _audio; // browsers allow only a few

  @override
  void chime() {
    try {
      final audio = _audio ??= web.AudioContext();
      if (audio.state == 'suspended') audio.resume();
      final now = audio.currentTime;
      // Two notes, the second a fourth higher, each fading out.
      for (final (i, hz) in [659.25, 880.0].indexed) {
        final from = now + i * .16;
        final note = audio.createOscillator()..frequency.value = hz;
        final volume = audio.createGain();
        volume.gain
          ..setValueAtTime(.0001, from)
          ..exponentialRampToValueAtTime(.16, from + .02)
          ..exponentialRampToValueAtTime(.0001, from + .9);
        note.connect(volume);
        volume.connect(audio.destination);
        note
          ..start(from)
          ..stop(from + 1);
      }
    } catch (_) {
      // No sound before the page was first touched: then it stays quiet.
    }
  }
}
