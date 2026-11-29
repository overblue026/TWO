import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'two_motion.dart';

const phoneChromeWidthFraction = 1080 / 1206;

class FloatingComposer extends StatelessWidget {
  const FloatingComposer({
    super.key,
    required this.history,
    required this.composer,
  });

  final WidgetBuilder history;
  final Widget composer;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final bottom = math.max(media.padding.bottom, keyboard);
    return Scaffold(
      primary: false,
      backgroundColor: Colors.transparent,
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: Builder(builder: history),
      bottomNavigationBar: TweenAnimationBuilder<double>(
        tween: Tween(end: bottom),
        duration: keyboard > 0 || media.disableAnimations
            ? Duration.zero
            : TwoMotion.page,
        curve: TwoMotion.curve,
        child: LayoutBuilder(
          builder: (_, constraints) => Padding(
            padding: EdgeInsets.symmetric(
              horizontal:
                  constraints.maxWidth * (1 - phoneChromeWidthFraction) / 2 + 4,
            ),
            child: BackdropGroup(child: composer),
          ),
        ),
        builder: (_, offset, child) => Padding(
          padding: EdgeInsets.only(bottom: offset),
          child: child,
        ),
      ),
    );
  }
}

class ComposerGlass extends StatelessWidget {
  const ComposerGlass({
    super.key,
    required this.child,
    this.emphasized = false,
  });

  final Widget child;
  final bool emphasized;
  static const _radius = BorderRadius.all(Radius.circular(24));

  static InputDecoration input(InputDecoration decoration, Color focus) =>
      decoration.copyWith(
        filled: false,
        enabledBorder: const OutlineInputBorder(
          borderRadius: _radius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: _radius,
          borderSide: BorderSide(color: focus.withValues(alpha: .75)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: _radius,
      child: BackdropFilter.grouped(
        filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : TwoMotion.conceal,
          curve: TwoMotion.curve,
          color: (emphasized ? colors.surface : colors.surfaceContainer)
              .withValues(alpha: emphasized ? .64 : .5),
          foregroundDecoration: BoxDecoration(
            borderRadius: _radius,
            border: Border.all(
              color: emphasized
                  ? colors.primary.withValues(alpha: .92)
                  : colors.outline.withValues(alpha: .45),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
