import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:two_probe/two_chat.dart';
import 'package:two_probe/two_controller.dart';
import 'package:two_probe/two_motion.dart';
import 'package:two_probe/two_preferences.dart';
import 'package:two_probe/two_voice.dart';
import 'package:two_probe/watch_space.dart';

void main() {
  test('voice duration keeps minutes beyond an hour', () {
    expect(voiceDurationLabel(const Duration(seconds: 7)), '00:07');
    expect(voiceDurationLabel(const Duration(seconds: 61)), '01:01');
    expect(
      voiceDurationLabel(const Duration(minutes: 125, seconds: 3)),
      '125:03',
    );
  });

  for (final size in [192.0, 240.0, 390.0]) {
    for (final scale in [1.0, 1.2]) {
      testWidgets('recording remains centered and clear at $size dp x $scale', (
        tester,
      ) async {
        final dpi = scale == 1 ? 1.0 : 3.0;
        tester.view.devicePixelRatio = dpi;
        tester.view.physicalSize = Size.square(size * dpi);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final fake = _RecorderFake(tester);
        final model = _VoiceChatController()..uiScale = scale;
        final watch = size < 280;
        await tester.pumpWidget(_chatApp(model, watch: watch));
        await tester.pumpAndSettle();
        if (watch) {
          expect(find.byTooltip('发送附件'), findsNothing);
          final mic = tester.getRect(find.byTooltip('按住说话'));
          final compose = tester.getRect(
            find.widgetWithText(FilledButton, '写消息'),
          );
          expect((mic.left + compose.right) / 2, closeTo(size / 2, .1));
          final button = tester.widget<FilledButton>(
            find.widgetWithText(FilledButton, '写消息'),
          );
          expect(
            button.style!.backgroundColor!.resolve({}),
            const Color(0xff245678),
          );
        }
        final gesture = await tester.startGesture(
          tester.getCenter(find.byTooltip('按住说话')),
        );
        await _flushIo(tester);
        expect(fake.starts, 1);
        final fade = find.byKey(const ValueKey('voice-recording-fade'));
        expect(tester.widget<FadeTransition>(fade).opacity.value, 0);
        await tester.pump(const Duration(milliseconds: 90));
        expect(
          tester.widget<FadeTransition>(fade).opacity.value,
          inExclusiveRange(0, 1),
        );
        await tester.pump(const Duration(milliseconds: 90));
        final bubble = tester.getRect(
          find.byKey(const ValueKey('voice-recording-bubble')),
        );
        expect(bubble.center.dx, closeTo(size / 2, .1));
        final waveform = find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint && widget.painter is VoiceWaveformPainter,
        );
        expect(tester.getCenter(find.text('00:00')).dx, closeTo(size / 2, .1));
        expect(
          tester.getRect(waveform).bottom,
          lessThan(tester.getRect(find.text('00:00')).top),
        );
        if (watch) {
          final mic = tester.getRect(find.byTooltip('按住说话'));
          final compose = tester.getRect(
            find.widgetWithText(FilledButton, '写消息'),
          );
          expect(
            bubble.bottom,
            lessThanOrEqualTo(
              (mic.top < compose.top ? mic.top : compose.top) - 8 * scale + .1,
            ),
          );
          for (final corner in [
            bubble.topLeft,
            bubble.topRight,
            bubble.bottomLeft,
            bubble.bottomRight,
          ]) {
            expect(
              (corner - Offset(size / 2, size / 2)).distance,
              lessThan(size / 2),
            );
          }
        } else {
          expect(bubble.center.dy, closeTo(size / 2, .1));
        }
        final scrim =
            tester
                    .widget<CustomPaint>(
                      find.byKey(const ValueKey('voice-recording-scrim')),
                    )
                    .painter!
                as VoiceRecordingScrimPainter;
        final overlay = tester.renderObject<RenderBox>(find.byType(Overlay));
        final surface = find.descendant(
          of: find.byType(VoiceRecordButton),
          matching: find.byType(AnimatedContainer),
        );
        final buttonRect = tester.getRect(surface);
        final localButton = Rect.fromPoints(
          overlay.globalToLocal(buttonRect.topLeft),
          overlay.globalToLocal(buttonRect.bottomRight),
        );
        expect(scrim.buttonRect.left, closeTo(localButton.left, .1));
        expect(scrim.buttonRect.top, closeTo(localButton.top, .1));
        expect(scrim.buttonRect.width, closeTo(localButton.width, .1));
        expect(scrim.path(overlay.size).contains(localButton.center), isFalse);
        expect(scrim.path(overlay.size).contains(const Offset(4, 4)), isTrue);
        final decoration =
            tester.widget<AnimatedContainer>(surface).decoration!
                as ShapeDecoration;
        expect(decoration.color, const Color(0xffb0c4de));
        expect(find.byType(VoiceRecordButton), findsOneWidget);
        await gesture.up();
        await _flushIo(tester);
        expect(
          fake.stops,
          1,
          reason: 'the original button must retain the pointer',
        );
        expect(fade, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 70));
        expect(
          tester.widget<FadeTransition>(fade).opacity.value,
          inExclusiveRange(0, 1),
        );
        await tester.pumpAndSettle();
        expect(fade, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await _flushIo(tester);
        model.dispose();
        await tester.pump(Duration.zero);
      });
    }
  }

  testWidgets(
    'voice bubbles fade in and retain their surface on confirmation',
    (tester) async {
      final model = _VoiceChatController();
      await tester.pumpWidget(_chatApp(model, watch: false));
      await tester.pumpAndSettle();
      model.queueVoice();
      await tester.pump();
      final voice = find.byType(VoiceMessageButton);
      expect(voice, findsOneWidget);
      final arrival = find.ancestor(
        of: voice,
        matching: find.byType(BubbleArrival),
      );
      final opacity = find
          .descendant(of: arrival, matching: find.byType(Opacity))
          .first;
      expect(tester.widget<Opacity>(opacity).opacity, 0);
      await tester.pump(TwoMotion.enter);
      expect(tester.widget<Opacity>(opacity).opacity, 1);
      final surface = find.ancestor(
        of: voice,
        matching: find.byType(BubbleSurface),
      );
      final element = tester.element(surface);
      final shimmer = find.ancestor(
        of: voice,
        matching: find.byType(LoadingShimmer),
      );
      final shimmerElement = tester.element(shimmer);
      expect(tester.widget<LoadingShimmer>(shimmer).pending, isTrue);
      expect(tester.widget<BubbleSurface>(surface).pending, isTrue);
      expect(find.text('待发送'), findsOneWidget);
      expect(find.text('保存'), findsNothing);
      model.confirmVoice();
      await tester.pump();
      expect(tester.element(surface), same(element));
      expect(tester.element(shimmer), same(shimmerElement));
      expect(tester.widget<LoadingShimmer>(shimmer).pending, isFalse);
      expect(tester.widget<BubbleSurface>(surface).pending, isFalse);
      expect(tester.widget<Opacity>(opacity).opacity, 1);
      expect(find.text('待发送'), findsNothing);
      await tester.pumpAndSettle();
      await tester.longPress(voice);
      await tester.pumpAndSettle();
      expect(find.text('引用'), findsOneWidget);
      expect(find.text('保存'), findsNothing);
      expect(find.byIcon(Icons.download_rounded), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
      await tester.pump(Duration.zero);
    },
  );

  testWidgets('cancel and hold again reverses the same recording overlay', (
    tester,
  ) async {
    final fake = _RecorderFake(tester);
    await tester.pumpWidget(_app(onRecorded: (_) async {}));
    final mic = find.byTooltip('按住说话');
    final gesture = await tester.startGesture(tester.getCenter(mic));
    await _flushIo(tester);
    await tester.pump(const Duration(milliseconds: 180));
    final fade = find.byKey(const ValueKey('voice-recording-fade'));
    final entry = tester.element(fade);
    await gesture.cancel();
    await _flushIo(tester);
    await tester.pump(const Duration(milliseconds: 60));
    final opacity = tester.widget<FadeTransition>(fade).opacity.value;
    expect(opacity, inExclusiveRange(0, 1));
    final next = await tester.startGesture(tester.getCenter(mic));
    await _flushIo(tester);
    expect(fake.starts, 2);
    expect(tester.element(fade), same(entry));
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      closeTo(opacity, .001),
    );
    await tester.pump(const Duration(milliseconds: 90));
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      greaterThan(opacity),
    );
    await next.cancel();
    await _flushIo(tester);
    await tester.pumpAndSettle();
    expect(fade, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await _flushIo(tester);
  });

  testWidgets('reduced motion keeps a short fade and no recording scale', (
    tester,
  ) async {
    _RecorderFake(tester);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: VoiceRecordButton(
            owner: 'owner',
            space: 'space',
            active: true,
            onRecorded: (_) async {},
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byTooltip('按住说话')),
    );
    await _flushIo(tester);
    final fade = find.byKey(const ValueKey('voice-recording-fade'));
    expect(tester.widget<FadeTransition>(fade).opacity.value, 0);
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      inExclusiveRange(0, 1),
    );
    expect(
      tester
          .widget<ScaleTransition>(
            find.byKey(const ValueKey('voice-recording-scale')),
          )
          .scale
          .value,
      1,
    );
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    await gesture.cancel();
    await _flushIo(tester);
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      inExclusiveRange(0, 1),
    );
    await tester.pumpAndSettle();
    expect(fade, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await _flushIo(tester);
  });

  testWidgets('microphone grant after release never starts a late recording', (
    tester,
  ) async {
    final fake = _RecorderFake(tester, permitted: false);
    final permission = Completer<bool>();
    fake.permission = permission.future;
    await tester.pumpWidget(_app(onRecorded: (_) async {}));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byTooltip('按住说话')),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
    final released = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byType(VoiceRecordButton),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(
      (released.decoration! as ShapeDecoration).color,
      Theme.of(
        tester.element(find.byType(VoiceRecordButton)),
      ).colorScheme.surfaceContainer,
    );
    permission.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(fake.starts, 0);
    expect(find.text('已允许麦克风，请重新按住说话'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _flushIo(tester);
  });

  testWidgets('short recordings are discarded and never queued', (
    tester,
  ) async {
    final fake = _RecorderFake(tester);
    var sent = 0;
    await tester.pumpWidget(_app(onRecorded: (_) async => sent++));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byTooltip('按住说话')),
    );
    await _flushIo(tester);
    expect(fake.starts, 1, reason: fake.calls.toString());
    expect(find.text('00:00'), findsOneWidget);
    await gesture.up();
    await _flushIo(tester);
    await tester.pump(const Duration(milliseconds: 200));
    expect(fake.stops, 1);
    expect(sent, 0);
    expect(find.text('录音时长过短'), findsOneWidget);
    expect(File(fake.path!).existsSync(), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _flushIo(tester);
  });

  testWidgets(
    'releasing during preparation reports a short hold and never records',
    (tester) async {
      final fake = _RecorderFake(tester);
      final preparation = Completer<void>();
      await tester.pumpWidget(
        _app(onRecorded: (_) async {}, beforeRecord: () => preparation.future),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byTooltip('按住说话')),
      );
      await tester.pump();
      final surface = find.descendant(
        of: find.byType(VoiceRecordButton),
        matching: find.byType(AnimatedContainer),
      );
      final colors = Theme.of(tester.element(surface)).colorScheme;
      expect(
        (tester.widget<AnimatedContainer>(surface).decoration!
                as ShapeDecoration)
            .color,
        colors.primary,
      );
      await gesture.up();
      await tester.pump();
      expect(
        (tester.widget<AnimatedContainer>(surface).decoration!
                as ShapeDecoration)
            .color,
        colors.surfaceContainer,
      );
      expect(find.text('录音时长过短'), findsOneWidget);
      preparation.complete();
      await _flushIo(tester);
      expect(fake.starts, 0);
      expect(
        find.byKey(const ValueKey('voice-recording-bubble')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _flushIo(tester);
    },
  );

  testWidgets('leaving the foreground cancels the recording', (tester) async {
    final fake = _RecorderFake(tester);
    var sent = 0;
    await tester.pumpWidget(_app(onRecorded: (_) async => sent++));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byTooltip('按住说话')),
    );
    await _flushIo(tester);
    expect(fake.starts, 1, reason: fake.calls.toString());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _flushIo(tester);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(fake.cancels, greaterThanOrEqualTo(1));
    expect(fake.stops, 0);
    expect(sent, 0);
    expect(find.text('录音已中断，未发送'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _flushIo(tester);
  });

  testWidgets('release queues the recording with duration and real waveform', (
    tester,
  ) async {
    final fake = _RecorderFake(tester);
    Map<String, dynamic>? sent;
    await tester.pumpWidget(_app(onRecorded: (value) async => sent = value));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byTooltip('按住说话')),
    );
    await _flushIo(tester);
    expect(fake.starts, 1, reason: fake.calls.toString());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await _flushIo(tester);
    await gesture.up();
    await _flushIo(tester);
    await tester.pumpAndSettle();
    await _flushIo(tester);
    expect(sent, isNotNull);
    expect(sent!['voice_duration_ms'], greaterThanOrEqualTo(1000));
    final waveform = jsonDecode(sent!['voice_waveform'] as String) as List;
    expect(waveform, isNotEmpty);
    expect(waveform.length, lessThanOrEqualTo(64));
    expect(waveform.first, closeTo(.316, .01));
    expect(
      sent!['attachment_name'],
      endsWith(defaultTargetPlatform == TargetPlatform.iOS ? '.wav' : '.m4a'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _flushIo(tester);
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));
}

Widget _app({
  required Future<void> Function(Map<String, dynamic>) onRecorded,
  FutureOr<void> Function()? beforeRecord,
}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: VoiceRecordButton(
        owner: 'test-owner',
        space: 'test-space',
        active: true,
        onRecorded: onRecorded,
        beforeRecord: beforeRecord,
      ),
    ),
  ),
);

Widget _chatApp(_VoiceChatController model, {required bool watch}) =>
    MaterialApp(
      theme: ThemeData(
        colorScheme: const ColorScheme.dark(
          primary: Color(0xffb0c4de),
          primaryContainer: Color(0xff245678),
          onPrimaryContainer: Colors.white,
        ),
      ),
      builder: (context, child) => TwoScale(model: model, child: child!),
      home: Scaffold(
        body: ListenableBuilder(
          listenable: model,
          builder: (_, _) => watch
              ? RoundWatchFrame(
                  room: true,
                  history: true,
                  child: ChatPanel(model: model, active: true, watch: true),
                )
              : ChatPanel(model: model, active: true),
        ),
      ),
    );

class _VoiceChatController extends TwoController {
  _VoiceChatController()
    : super(PocketBase('https://example.test'), const FlutterSecureStorage()) {
    api.authStore.save('test-token', RecordModel.fromJson({'id': 'owner'}));
    space = 'space';
    spaceConfirmed = true;
  }
  @override
  bool get chatLoaded => true;

  final draft = <String, dynamic>{
    'client_message_id': 'local-voice',
    'kind': 'voice',
    'body': '[语音]',
    'voice_duration_ms': 2200,
    'attachment': 'voice.m4a',
    'attachment_name': 'voice.m4a',
  };
  var queued = false;
  var confirmed = false;
  @override
  Iterable<Map<String, dynamic>> get pending => queued ? [draft] : [];
  @override
  List<RecordModel> get messages => [
    if (confirmed)
      RecordModel.fromJson({
        ...draft,
        'id': 'confirmed-voice',
        'sender': userId,
      }),
  ];
  void queueVoice() {
    queued = true;
    notifyListeners();
  }

  void confirmVoice() {
    queued = false;
    confirmed = true;
    notifyListeners();
  }
}

Future<void> _flushIo(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
  }
}

class _RecorderFake {
  _RecorderFake(this.tester, {this.permitted = true}) {
    final messenger = tester.binding.defaultBinaryMessenger;
    const recorder = MethodChannel('com.llfbandit.record/messages');
    messenger.setMockMethodCallHandler(recorder, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'create':
          final state = MethodChannel(
            'com.llfbandit.record/events/${call.arguments['recorderId']}',
          );
          messenger.setMockMethodCallHandler(state, (_) async => null);
          addTearDown(() => messenger.setMockMethodCallHandler(state, null));
        case 'hasPermission':
          return call.arguments['request'] == true
              ? await (permission ?? Future.value(permitted))
              : permitted;
        case 'isEncoderSupported':
          return true;
        case 'start':
          path = call.arguments['path'] as String;
          File(path!).writeAsBytesSync(List<int>.filled(300, 1));
          starts++;
        case 'stop':
          stops++;
          return path;
        case 'cancel':
          cancels++;
          if (path != null && File(path!).existsSync()) {
            File(path!).deleteSync();
          }
        case 'getAmplitude':
          return {'current': -20.0, 'max': -10.0};
        case 'isRecording':
          return starts > stops + cancels;
      }
      return null;
    });
    const storage = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(storage, (_) async {
      root ??= await Directory.systemTemp.createTemp('two-voice-test-');
      return root!.path;
    });
    const device = MethodChannel('two/device');
    messenger.setMockMethodCallHandler(device, (_) async => null);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(recorder, null);
      messenger.setMockMethodCallHandler(storage, null);
      messenger.setMockMethodCallHandler(device, null);
      if (root != null) {
        assert(
          root!.absolute.path.startsWith(Directory.systemTemp.absolute.path),
        );
        assert(root!.path.contains('two-voice-test-'));
        root!.deleteSync(recursive: true);
      }
    });
  }
  final WidgetTester tester;
  final bool permitted;
  Future<bool>? permission;
  Directory? root;
  String? path;
  int starts = 0;
  int stops = 0;
  int cancels = 0;
  final calls = <String>[];
}
