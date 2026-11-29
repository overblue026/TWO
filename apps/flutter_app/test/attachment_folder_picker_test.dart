import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:two_probe/attachment_folder_picker.dart';

void main() {
  for (final size in [192.0, 240.0]) {
    testWidgets('round folder picker chooses a subfolder at $size dp', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size.square(size);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const channel = MethodChannel('two/device');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'listAttachmentFolders') {
          return call.arguments['directory'] == 'Download/'
              ? ['TWO']
              : <String>[];
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await selectAttachmentDirectory(
                  context,
                  'picture.png',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('下载'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下载'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('TWO'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TWO'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('保存到此处'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存到此处'));
      await tester.pumpAndSettle();
      expect(selected, 'Download/TWO/');
      expect(find.byType(AttachmentFolderPicker), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
