import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:two_probe/probe_main.dart';

void main() {
  const channel = MethodChannel('two/device');

  for (final testDevice in [
    (
      size: const Size(360, 740),
      watch: false,
      round: false,
      title: 'TWO 设备验证 · 手机布局',
      button: '读取测试消息',
    ),
    (
      size: const Size(220, 220),
      watch: false,
      round: true,
      title: '手表布局',
      button: '发送测试消息',
    ),
    (
      size: const Size(220, 220),
      watch: true,
      round: false,
      title: '手表布局',
      button: '发送测试消息',
    ),
  ]) {
    testWidgets(
      'layout selected from watch=${testDevice.watch} round=${testDevice.round}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = testDevice.size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async => {
            'isWatch': testDevice.watch,
            'isRound': testDevice.round,
            'api': 29,
            'abis': 'arm64-v8a',
            'model': 'Test device',
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          ),
        );

        await tester.pumpWidget(const TwoProbeApp());
        await tester.pumpAndSettle();

        expect(find.text(testDevice.title), findsOneWidget);
        final button = find.widgetWithText(FilledButton, testDevice.button);
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        if (testDevice.watch || testDevice.round) {
          final bounds = tester.getRect(button);
          final center = testDevice.size.center(Offset.zero);
          final radius = testDevice.size.shortestSide / 2;
          expect((bounds.topLeft - center).distance, lessThan(radius));
          expect((bounds.topRight - center).distance, lessThan(radius));
          expect((bounds.bottomLeft - center).distance, lessThan(radius));
          expect((bounds.bottomRight - center).distance, lessThan(radius));
        }

        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.text('此 APK 尚未配置测试接口'), findsOneWidget);
      },
    );
  }
}
