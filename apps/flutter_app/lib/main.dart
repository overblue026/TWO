import 'two_preferences.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'two_controller.dart';
import 'two_motion.dart';
import 'two_pages.dart';
import 'watch_space.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TwoApp());
}

class TwoApp extends StatefulWidget {
  const TwoApp({super.key, this.openController = TwoController.open});

  final Future<TwoController> Function() openController;

  @override
  State<TwoApp> createState() => _TwoAppState();
}

class _TwoAppState extends State<TwoApp> with WidgetsBindingObserver {
  final navigator = GlobalKey<NavigatorState>();
  TwoController? controller;
  String lastSpace = '';
  int lastFeedback = 0;
  String notificationPromptOwner = '';
  late final opening = _open();

  Future<({TwoController model, bool watch})> _open() async {
    final device = _isAndroidWatch();
    final value = await widget.openController();
    final watch = await device;
    if (!mounted) {
      value.dispose();
    } else {
      controller = value;
      value.addListener(_clearSpaceDialogs);
      value.start();
    }
    return (model: value, watch: watch);
  }

  Future<bool> _isAndroidWatch() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      final device = await const MethodChannel(
        'two/device',
      ).invokeMapMethod<String, Object?>('getDeviceInfo');
      return device?['isRound'] == true || device?['isWatch'] == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void _clearSpaceDialogs() {
    final space = controller!.space;
    if (lastSpace.isNotEmpty && lastSpace != space) {
      navigator.currentState?.popUntil((route) => route.isFirst);
    }
    lastSpace = space;
    final model = controller!;
    if (model.supportsDeviceNotifications &&
        space.isNotEmpty &&
        model.offerNotifications &&
        notificationPromptOwner != model.userId) {
      final owner = notificationPromptOwner = model.userId;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final context = navigator.currentContext;
        if (!mounted ||
            context == null ||
            model.userId != owner ||
            model.space != space) {
          return;
        }
        await promptMessageNotifications(context, model);
      });
    }
    if (lastFeedback != controller!.feedbackVersion) {
      lastFeedback = controller!.feedbackVersion;
      final text = controller!.feedback;
      final error = controller!.feedbackError;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = navigator.currentContext;
        if (mounted && context != null) {
          TwoMotion.toast(context, text, error: error);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final model = controller;
      if (model != null) {
        if (model.userId.isNotEmpty) unawaited(model.resumeNotifications());
        unawaited(model.refresh());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller?.dispose();
    super.dispose();
  }

  ThemeData theme() {
    const background = Color(0xff003153);
    const accent = Color(0xffb0c4de);
    const input = Color(0xff0a3c60);
    const outline = Color(0xff7093b4);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ).copyWith(
          surface: background,
          surfaceContainer: input,
          surfaceContainerHigh: const Color(0xff144a70),
          onSurface: Colors.white,
          onSurfaceVariant: accent,
          primary: accent,
          onPrimary: background,
          primaryContainer: const Color(0xff245678),
          onPrimaryContainer: Colors.white,
          secondaryContainer: accent,
          onSecondaryContainer: background,
          outline: outline,
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(48, 48)),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: input,
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: outline),
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: accent, width: 2),
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        scrolledUnderElevation: 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TWO',
    navigatorKey: navigator,
    theme: theme(),
    debugShowCheckedModeBanner: false,
    builder: (context, child) => FutureBuilder(
      future: opening,
      builder: (context, snapshot) {
        final app = snapshot.data;
        if (app == null) return child!;
        return TwoScale(
          model: app.model,
          child: app.watch
              ? Theme(
                  data: Theme.of(context).copyWith(
                    inputDecorationTheme: Theme.of(context).inputDecorationTheme
                        .copyWith(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 7,
                          ),
                          constraints: const BoxConstraints(minHeight: 0),
                        ),
                  ),
                  child: WatchBackGesture(
                    onBack: () async {
                      if (await navigator.currentState?.maybePop() == false) {
                        await SystemNavigator.pop();
                      }
                    },
                    child: child!,
                  ),
                )
              : child!,
        );
      },
    ),
    home: FutureBuilder(
      future: opening,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Scaffold(
            body: Center(child: Text('无法读取安全存储。请从 HTTPS 地址重新打开 TWO。')),
          );
        }
        final app = snapshot.data;
        if (app == null) {
          return const Scaffold(body: LoadingContent());
        }
        final model = app.model;
        return ListenableBuilder(
          listenable: model,
          builder: (context, _) {
            final key = ValueKey('${model.userId}/${model.space}');
            final page = switch (model.user) {
              null => SignInPage(model: model),
              _ when !model.spaceConfirmed => ConnectionPage(model: model),
              _ when model.space.isEmpty => PairPage(key: key, model: model),
              _ when app.watch => WatchSpace(key: key, model: model),
              _ => TwoSpace(key: key, model: model),
            };
            return app.watch && page is! WatchSpace
                ? RoundWatchFrame(child: page)
                : page;
          },
        );
      },
    ),
  );
}
