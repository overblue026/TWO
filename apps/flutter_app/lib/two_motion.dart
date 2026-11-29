import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class TwoMotion {
  static const page = Duration(milliseconds: 220);
  static const enter = Duration(milliseconds: 220);
  static const exit = Duration(milliseconds: 190);
  static const reveal = Duration(milliseconds: 160);
  static const conceal = Duration(milliseconds: 120);
  static const curve = Cubic(.23, 1, .32, 1);
  static const fade = Curves.easeInOutCubic;
  static const sweep = Duration(milliseconds: 1200);
  static final _toasts = Expando<_FeedbackEntry>();

  static void toast(BuildContext context, String text, {bool error = false}) {
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ??
        Navigator.maybeOf(context, rootNavigator: true)?.overlay;
    if (overlay == null || text.isEmpty) return;
    final current = _toasts[overlay];
    if (current != null) {
      current.value.value = (text, error);
      return;
    }
    late final _FeedbackEntry entry;
    entry = _FeedbackEntry(context, text, error, () {
      if (_toasts[overlay] == entry) _toasts[overlay] = null;
      entry.dispose();
    });
    _toasts[overlay] = entry;
    overlay.insert(entry.overlay);
  }

  static Future<T?> picker<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
    Rect? anchor,
    bool editor = false,
    Object? morphTag,
  }) async {
    final currentFocus = FocusManager.instance.primaryFocus;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final view = MediaQuery.sizeOf(context);
    final watch = view.shortestSide < 280;
    final align = anchor == null || watch
        ? Alignment.center
        : Alignment(
            ((anchor.center.dx / view.width) * 2 - 1).clamp(-.88, .88),
            ((anchor.center.dy / view.height) * 2 - 1).clamp(-.68, .68),
          );
    final navigator = Navigator.of(context, rootNavigator: true);
    Widget morph(Widget child) =>
        morphTag == null || reduce ? child : anchoredHero(morphTag, child);
    final route = PageRouteBuilder<T>(
      opaque: false,
      requestFocus: morphTag == null,
      barrierColor: Colors.black45,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: reduce ? Duration.zero : enter,
      reverseTransitionDuration: reduce ? Duration.zero : exit,
      pageBuilder: (dialogContext, _, _) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
          ),
          child: Align(
            alignment: align,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: watch
                    ? view.shortestSide * (editor ? .04 : .12)
                    : 16,
                vertical:
                    watch && MediaQuery.viewInsetsOf(dialogContext).bottom > 0
                    ? 4
                    : watch
                    ? view.shortestSide * .15
                    : 16,
              ),
              child: morph(
                Semantics(
                  scopesRoute: true,
                  namesRoute: true,
                  explicitChildNodes: true,
                  label: title,
                  child: Material(
                    color: Theme.of(
                      dialogContext,
                    ).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(
                      editor ? (watch ? 22 : 36) : 20,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: FocusTraversalGroup(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.all(
                            watch ? (editor ? 4 : 8) : 12,
                          ),
                          child: builder(dialogContext),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: animation.drive(CurveTween(curve: fade)),
        child: child,
      ),
    );
    bool dismiss(KeyEvent event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          route.isCurrent) {
        scheduleMicrotask(() {
          if (route.isCurrent) navigator.pop();
        });
        return true;
      }
      return false;
    }

    HardwareKeyboard.instance.addHandler(dismiss);
    try {
      return await navigator.push(route);
    } finally {
      HardwareKeyboard.instance.removeHandler(dismiss);
      if (currentFocus?.context?.mounted == true) currentFocus!.requestFocus();
    }
  }

  static Widget anchoredHero(Object tag, Widget child) => Hero(
    tag: tag,
    createRectTween: (start, end) => RectTween(begin: start, end: end),
    flightShuttleBuilder: (context, animation, direction, from, to) => Material(
      key: const ValueKey('suggestion-preview-flight'),
      color: Theme.of(to).colorScheme.surfaceContainerHigh,
      shape: StadiumBorder(
        side: BorderSide(color: Theme.of(to).colorScheme.outline),
      ),
    ),
    child: child,
  );
}

class _FeedbackEntry {
  _FeedbackEntry(
    BuildContext context,
    String text,
    bool error,
    VoidCallback done,
  ) : value = ValueNotifier((text, error)) {
    final themes = InheritedTheme.capture(from: context, to: null);
    overlay = OverlayEntry(
      builder: (_) => themes.wrap(
        ValueListenableBuilder(
          valueListenable: value,
          builder: (_, feedback, _) => _FeedbackBubble(
            text: feedback.$1,
            error: feedback.$2,
            onFinished: done,
          ),
        ),
      ),
    );
  }
  final ValueNotifier<(String, bool)> value;
  late final OverlayEntry overlay;

  void dispose() {
    overlay.remove();
    overlay.dispose();
    value.dispose();
  }
}

class _FeedbackBubble extends StatefulWidget {
  const _FeedbackBubble({
    required this.text,
    required this.error,
    required this.onFinished,
  });
  final String text;
  final bool error;
  final VoidCallback onFinished;

  @override
  State<_FeedbackBubble> createState() => _FeedbackBubbleState();
}

class _FeedbackBubbleState extends State<_FeedbackBubble>
    with TickerProviderStateMixin {
  late final motion = AnimationController(vsync: this);
  late final countdown = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) unawaited(dismiss());
    });
  bool started = false;

  void show() {
    countdown.duration = Duration(seconds: widget.error ? 3 : 2);
    motion.forward();
    countdown.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    motion.duration = reduce
        ? const Duration(milliseconds: 80)
        : TwoMotion.reveal;
    motion.reverseDuration = reduce
        ? const Duration(milliseconds: 80)
        : TwoMotion.conceal;
    if (!started) {
      started = true;
      show();
    }
  }

  @override
  void didUpdateWidget(_FeedbackBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.error != widget.error) {
      show();
    }
  }

  Future<void> dismiss() async {
    try {
      await motion.reverse().orCancel;
      if (mounted && countdown.isCompleted) widget.onFinished();
    } on TickerCanceled {
      // A newer feedback message takes over the current transition.
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final watch =
        media.size.shortestSide < 320 &&
        media.size.aspectRatio > .9 &&
        media.size.aspectRatio < 1.1;
    final colors = Theme.of(context).colorScheme;
    return Positioned.fill(
      child: IgnorePointer(
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(
                top: watch ? media.size.height * .13 : 12,
              ),
              child: FadeTransition(
                opacity: motion.drive(CurveTween(curve: TwoMotion.fade)),
                child: SlideTransition(
                  position: motion.drive(
                    Tween(
                      begin: Offset(0, media.disableAnimations ? 0 : -.08),
                      end: Offset.zero,
                    ).chain(CurveTween(curve: TwoMotion.curve)),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    excludeSemantics: true,
                    label: widget.text,
                    child: Material(
                      key: const ValueKey('feedback-bubble'),
                      color: colors.surfaceContainerHigh,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: colors.primary.withValues(alpha: .45),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      elevation: 4,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: watch
                              ? media.size.width * .68
                              : (media.size.width - 32).clamp(0, 360),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: watch ? 10 : 14,
                            vertical: 8,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedSwitcher(
                                duration: media.disableAnimations
                                    ? Duration.zero
                                    : TwoMotion.conceal,
                                child: Text(
                                  widget.text,
                                  key: ValueKey((widget.text, widget.error)),
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.onSurface,
                                    fontSize: watch ? 12 : 14,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              AnimatedBuilder(
                                animation: countdown,
                                builder: (_, _) => LinearProgressIndicator(
                                  key: const ValueKey('feedback-countdown'),
                                  value: 1 - countdown.value,
                                  minHeight: 2,
                                  borderRadius: BorderRadius.circular(2),
                                  color: colors.primary,
                                  backgroundColor: colors.primary.withValues(
                                    alpha: .12,
                                  ),
                                  stopIndicatorRadius: 0,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    motion.dispose();
    countdown.dispose();
    super.dispose();
  }
}

class WatchHistoryEdge extends StatelessWidget {
  const WatchHistoryEdge({
    super.key,
    required this.enabled,
    required this.child,
  });
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final background = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        for (final top in [true, false])
          Positioned(
            left: 0,
            right: 0,
            top: top ? 0 : null,
            bottom: top ? null : 0,
            height: 9,
            child: IgnorePointer(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: top
                            ? Alignment.topCenter
                            : Alignment.bottomCenter,
                        end: top ? Alignment.bottomCenter : Alignment.topCenter,
                        colors: [background, background.withAlpha(0)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class PressMotion extends StatefulWidget {
  const PressMotion({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<PressMotion> createState() => _PressMotionState();
}

class _PressMotionState extends State<PressMotion> {
  bool down = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return Listener(
      onPointerDown: (_) => setState(() => down = true),
      onPointerUp: (_) => setState(() => down = false),
      onPointerCancel: (_) => setState(() => down = false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: down ? .96 : 1),
        duration: const Duration(milliseconds: 150),
        curve: TwoMotion.curve,
        child: widget.child,
        builder: (_, value, child) => Transform.scale(
          scale: value,
          transformHitTests: false,
          child: child,
        ),
      ),
    );
  }
}

class LoadingContent extends StatelessWidget {
  const LoadingContent({super.key, this.label = '正在加载'});
  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Semantics(
        label: label,
        child: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: MediaQuery.disableAnimationsOf(context) ? .6 : null,
          ),
        ),
      ),
    ),
  );
}

class BubbleArrival extends StatelessWidget {
  const BubbleArrival({super.key, required this.animate, required this.child});
  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: animate ? 0 : 1, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TwoMotion.enter,
    curve: TwoMotion.fade,
    child: child,
    builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
  );
}

class BubbleSurface extends StatelessWidget {
  const BubbleSurface({
    super.key,
    required this.color,
    required this.child,
    this.pending = false,
  });
  final Color color;
  final Widget child;
  final bool pending;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: pending ? const Color(0xff434952) : color),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TwoMotion.reveal,
    curve: TwoMotion.fade,
    child: child,
    builder: (_, tint, child) => Material(
      color: tint,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class LoadingShimmer extends StatefulWidget {
  const LoadingShimmer({super.key, required this.child, this.pending = true});
  final Widget child;
  final bool pending;

  @override
  State<LoadingShimmer> createState() => _LoadingShimmerState();
}

class _LoadingShimmerState extends State<LoadingShimmer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController glow = AnimationController(
    vsync: this,
    duration: TwoMotion.sweep,
  );
  bool active = true;
  bool reduce = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduce =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void didUpdateWidget(LoadingShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pending != widget.pending) _sync();
  }

  void _sync() {
    if (!active || reduce) {
      glow.stop();
      glow.value = 0;
    } else if (!widget.pending) {
      if (glow.isAnimating) glow.animateTo(1);
    } else if (!glow.isAnimating) {
      glow.value = 0;
      glow.repeat();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: glow,
        child: widget.child,
        builder: (context, child) => glow.value == 0 || glow.value == 1
            ? child!
            : ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment(-3 + 6 * glow.value, 0),
                  end: Alignment(-1 + 6 * glow.value, 0),
                  colors: [
                    Colors.transparent,
                    Colors.white.withValues(alpha: .4),
                    Colors.transparent,
                  ],
                ).createShader(bounds),
                child: child,
              ),
      ),
    );
  }
}
