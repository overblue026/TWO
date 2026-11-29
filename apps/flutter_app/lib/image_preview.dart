import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'two_motion.dart';

class ImagePreview extends StatefulWidget {
  const ImagePreview({super.key, required this.image});
  final Widget image;

  @override
  State<ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<ImagePreview>
    with SingleTickerProviderStateMixin {
  final transform = TransformationController();
  late final AnimationController motion =
      AnimationController(vsync: this, duration: TwoMotion.enter)..addListener(
        () => transform.value = tween.transform(
          TwoMotion.curve.transform(motion.value),
        ),
      );
  Matrix4Tween tween = Matrix4Tween(
    begin: Matrix4.identity(),
    end: Matrix4.identity(),
  );
  Timer? taps;
  var count = 0;
  Offset? last;

  void zoom(Matrix4 target) {
    motion.stop();
    if (MediaQuery.disableAnimationsOf(context)) {
      transform.value = target;
      return;
    }
    tween = Matrix4Tween(begin: transform.value.clone(), end: target);
    motion.forward(from: 0);
  }

  void tap(TapUpDetails details) {
    taps?.cancel();
    if (last != null &&
        (last! - details.localPosition).distance > kDoubleTapSlop) {
      count = 0;
    }
    last = details.localPosition;
    count++;
    if (count == 2) {
      zoom(
        Matrix4.diagonal3Values(3, 3, 1)..setTranslationRaw(
          -details.localPosition.dx * 2,
          -details.localPosition.dy * 2,
          0,
        ),
      );
    } else if (count == 3) {
      zoom(Matrix4.identity());
    }
    taps = Timer(kDoubleTapTimeout, () {
      if (mounted && count == 1) Navigator.pop(context);
      count = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final watch = size.shortestSide < 280;
    return Material(
      color: Colors.black,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: transform,
                minScale: 1,
                maxScale: 5,
                onInteractionStart: (_) {
                  motion.stop();
                  taps?.cancel();
                  count = 0;
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: tap,
                  child: SizedBox.expand(
                    child: watch
                        ? Center(
                            child: SizedBox(
                              key: const ValueKey('image-preview-fit'),
                              width: size.shortestSide * .70,
                              height: size.shortestSide * .70,
                              child: widget.image,
                            ),
                          )
                        : widget.image,
                  ),
                ),
              ),
            ),
            Positioned(
              top: watch ? size.height * .125 : 4,
              right: watch ? size.width * .21 : 4,
              child: IconButton(
                tooltip: '关闭预览',
                onPressed: () => Navigator.pop(context),
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    taps?.cancel();
    motion.dispose();
    transform.dispose();
    super.dispose();
  }
}
