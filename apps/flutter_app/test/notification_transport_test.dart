import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:two_probe/notifications_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('received message invokes the native notification transport', () async {
    const channel = MethodChannel('two/device');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await showMessage('message-id', '收到的消息'), isTrue);
    expect(calls.single.method, 'showMessage');
    expect(calls.single.arguments, {'id': 'message-id', 'body': '收到的消息'});
  });
}
