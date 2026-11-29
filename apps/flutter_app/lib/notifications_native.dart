import 'package:flutter/services.dart';

Future<bool> configureNotifications({
  required bool enabled,
  required bool request,
  required String url,
  required String token,
  required String space,
  String read = '',
}) async {
  try {
    return await const MethodChannel(
          'two/device',
        ).invokeMethod<bool>('notifications', {
          'enabled': enabled,
          'request': request,
          'url': url,
          'token': token,
          'space': space,
          'read': read,
        }) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<bool> showMessage(String id, String body) async {
  try {
    return await const MethodChannel(
          'two/device',
        ).invokeMethod<bool>('showMessage', {'id': id, 'body': body}) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<bool> testNotification() async {
  try {
    return await const MethodChannel(
          'two/device',
        ).invokeMethod<bool>('testNotification') ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
