import 'notify.dart';

Notifier platformNotifier() => _NoNotifier();

class _NoNotifier implements Notifier {
  @override
  bool get supported => false;
  @override
  String get permission => 'denied';
  @override
  Future<String> request() async => 'denied';
  @override
  bool get pageHidden => false;
  @override
  void show(String title, String body, {void Function()? onClick}) {}
}
