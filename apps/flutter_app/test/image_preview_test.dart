import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:two_probe/image_preview.dart';

void main() {
  for (final size in [192.0, 240.0, 390.0]) {
    testWidgets('image preview fits and handles tap gestures at $size dp', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size.square(size);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const ImagePreview(image: ColoredBox(color: Colors.blue)),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (size < 280) {
        final fit = tester.getRect(
          find.byKey(const ValueKey('image-preview-fit')),
        );
        final center = Offset(size / 2, size / 2);
        expect((fit.topLeft - center).distance, lessThan(size / 2));
        expect((fit.bottomRight - center).distance, lessThan(size / 2));
        expect(
          (tester.getCenter(find.byTooltip('关闭预览')) - center).distance,
          lessThan(size / 2 - 24),
        );
      }
      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      final initial = viewer.transformationController!.value.clone();
      final center = tester.getCenter(find.byType(InteractiveViewer));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(
        viewer.transformationController!.value.getMaxScaleOnAxis(),
        greaterThan(1),
      );
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(viewer.transformationController!.value, initial);
      expect(find.byType(ImagePreview), findsOneWidget);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byType(ImagePreview), findsNothing);
    });
  }
}
