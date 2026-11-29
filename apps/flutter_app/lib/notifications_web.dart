import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('Notification')
extension type BrowserNotification._(JSObject _) implements JSObject {
  external static JSString get permission;
  external static JSPromise<JSString> requestPermission();
}
@JS('navigator.serviceWorker')
external JSObject? get serviceWorker;

Future<JSObject>? _registration;

Future<bool> configureNotifications({
  required bool enabled,
  required bool request,
  required String url,
  required String token,
  required String space,
  String read = '',
}) async {
  if (!enabled) return true;
  if (!globalContext.hasProperty('Notification'.toJS).toDart) return false;
  try {
    if (request && BrowserNotification.permission.toDart == 'default') {
      await BrowserNotification.requestPermission().toDart;
    }
    if (BrowserNotification.permission.toDart != 'granted') return false;
    final worker = serviceWorker;
    if (worker == null) return false;
    _registration ??= worker
        .callMethod<JSPromise<JSObject>>(
          'register'.toJS,
          '/two-notifications.js'.toJS,
        )
        .toDart
        .then(
          (_) => (worker.getProperty<JSPromise<JSObject>>('ready'.toJS)).toDart,
        )
        .timeout(const Duration(seconds: 8));
    await _registration;
    return true;
  } catch (_) {
    _registration = null;
    return false;
  }
}

Future<bool> showMessage(String id, String body) async {
  final current = _registration;
  if (current == null || BrowserNotification.permission.toDart != 'granted') {
    return false;
  }
  try {
    final registration = await current;
    await registration
        .callMethod<JSPromise<JSAny?>>(
          'showNotification'.toJS,
          'TWO · 新消息'.toJS,
          {'body': body, 'tag': id, 'icon': '/icons/Icon-192.png'}.jsify(),
        )
        .toDart;
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> testNotification() => showMessage('two-test', 'TWO 通知测试成功。');
