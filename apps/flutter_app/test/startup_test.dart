import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show AdaptiveGlass, GlassQuality;
import 'package:pocketbase/pocketbase.dart';
import 'package:two_probe/main.dart';
import 'package:two_probe/two_ai_pages.dart';
import 'package:two_probe/two_chat.dart';
import 'package:two_probe/two_controller.dart';
import 'package:two_probe/two_motion.dart';
import 'package:two_probe/two_pages.dart';
import 'package:two_probe/two_phone_chrome.dart';
import 'package:two_probe/watch_space.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:two_probe/message_time.dart';
import 'package:two_probe/two_preferences.dart';

void main() {
  setUp(
    () => PackageInfo.setMockInitialValues(
      appName: 'TWO',
      packageName: 'two.overblue.cn',
      version: '1.0.11',
      buildNumber: '23',
      buildSignature: '',
    ),
  );
  testWidgets('preferences show actual build and validate a login username', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final model = _StartupController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: TwoPreferences(model: model)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1.0.11 (23)'), findsOneWidget);
    await tester.tap(find.text('登录用户名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('需含字母，仅限 3–32 位字母、数字、下划线'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Two_User');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(model.user!.get<String>('username'), 'two_user');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    model.dispose();
    await tester.pump(Duration.zero);
  });

  testWidgets(
    'iPhone offers local notification permission and keeps email settings',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final calls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('two/device');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final model = _StartupController()..confirmSpace('test-space');
      await tester.pumpWidget(TwoApp(openController: () async => model));
      await tester.pumpAndSettle();
      model.offerNotifications = true;
      model.confirmSpace('test-space');
      await tester.pumpAndSettle();
      await tester.tap(find.text('开启通知'));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'notifications');
      expect(calls.single.arguments['request'], isTrue);
      expect(calls.single.arguments['space'], 'test-space');
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(find.text('邮件通知'), findsOneWidget);
      expect(find.text('消息通知'), findsOneWidget);
      expect(find.text('随 iOS 后台刷新检查，提醒可能延迟'), findsOneWidget);
      await tester.tap(find.text('测试通知'));
      await tester.pumpAndSettle();
      expect(calls.last.method, 'testNotification');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  testWidgets(
    'phone chat and AI composers return directly to the bottom dock',
    (tester) async {
      _mockDevice(tester, round: false);
      final view = tester.view;
      view.devicePixelRatio = 1;
      view.physicalSize = const Size(390, 844);
      view.viewPadding = view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(view.reset);
      final model = _StartupController()
        ..aiEnabled = true
        ..aiThinking = true
        ..aiSearch = true
        ..confirmSpace('test-space');
      await tester.pumpWidget(TwoApp(openController: () async => model));
      await tester.pumpAndSettle();
      final glass = find.byType(AdaptiveGlass);
      final android =
          Theme.of(tester.element(find.byType(TwoSpace))).platform ==
          TargetPlatform.android;
      final bar = android ? tester.getRect(glass) : null;
      for (final tab in ['聊天', 'AI']) {
        await tester.tap(find.text(tab).hitTestable().last);
        await tester.pumpAndSettle();
        if (android && tab == '聊天') {
          expect(find.byTooltip('发送附件'), findsOneWidget);
          final history = find.descendant(
            of: find.byType(ChatPanel),
            matching: find.byType(ListView),
          );
          expect(tester.getRect(history).bottom, greaterThan(bar!.bottom));
        }
        final field = find.byType(TextField);
        final docked = tester.getBottomLeft(field).dy;
        final controls = find
            .ancestor(of: field, matching: find.byType(BackdropGroup))
            .first;
        final referenceWidth = bar?.width ?? 390 * 1080 / 1206;
        expect(tester.getSize(controls).width, closeTo(referenceWidth - 8, .1));
        expect(tester.getCenter(controls).dx, closeTo(195, .1));
        if (tab == 'AI') {
          for (final label in ['深入思考', '联网搜索']) {
            await tester.tap(find.byTooltip('$label · 已关闭'));
            await tester.pumpAndSettle();
            final surface = find.ancestor(
              of: find.byTooltip('$label · 已开启'),
              matching: find.byType(ComposerGlass),
            );
            expect(tester.widget<ComposerGlass>(surface).emphasized, isTrue);
          }
        }
        await tester.tap(field);
        view.padding = const FakeViewPadding();
        view.viewInsets = const FakeViewPadding(bottom: 310);
        await tester.pump();
        if (android) expect(tester.getRect(glass), bar);
        var previous = tester.getBottomLeft(field).dy;
        expect(previous, lessThanOrEqualTo(844 - 310));

        FocusManager.instance.primaryFocus?.unfocus();
        view.viewInsets = const FakeViewPadding();
        view.padding = view.viewPadding;
        await tester.pump();
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          final position = tester.getBottomLeft(field).dy;
          expect(position, inInclusiveRange(previous - .01, docked + .01));
          if (i == 0) expect(position, lessThan(docked));
          previous = position;
        }
        expect(previous, closeTo(docked, .01));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'Android glass bar keeps even margins at custom scales',
    (tester) async {
      _mockDevice(tester, round: false);
      final view = tester.view;
      view.devicePixelRatio = 1;
      view.physicalSize = const Size(390, 844);
      view.viewPadding = view.padding = const FakeViewPadding(bottom: 24);
      addTearDown(view.reset);
      final model = _StartupController()
        ..isAdmin = true
        ..confirmSpace('test-space');
      await tester.pumpWidget(TwoApp(openController: () async => model));
      await tester.pumpAndSettle();
      for (final (width, scale) in [
        (360.0, 1.0),
        (390.0, 1.0),
        (390.0, .95),
        (390.0, 1.2),
      ]) {
        view.physicalSize = Size(width, 844);
        model.previewScale(scale);
        await tester.pumpAndSettle();
        final glass = find.byType(AdaptiveGlass);
        final rect = tester.getRect(glass);
        expect(rect.left, closeTo(width - rect.right, .1));
        expect(rect.left, closeTo(844 - 24 - rect.bottom, .1));
        expect(rect.width, closeTo(width * 1080 / 1206, .1));
        expect(rect.height, closeTo(width * 186 / 1206, .1));
        final track = tester.widget<AdaptiveGlass>(glass);
        expect(
          track.quality,
          scale == 1 ? GlassQuality.premium : GlassQuality.minimal,
        );
      }
      final lens = find.byKey(const ValueKey('android-tab-lens'));
      final resting = tester.getSize(lens);
      for (final label in ['首页', '聊天', 'AI', '后台管理', '设置']) {
        final tab = find.text(label).hitTestable().last;
        final gesture = await tester.startGesture(tester.getCenter(tab));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(lens).dx,
          closeTo(tester.getCenter(tab).dx, .1),
        );
        expect(tester.getSize(lens).height, greaterThan(resting.height));
        final shell = tester.widget<AnimatedContainer>(
          find.descendant(of: lens, matching: find.byType(AnimatedContainer)),
        );
        expect(
          (shell.decoration as BoxDecoration).borderRadius,
          isA<BorderRadius>(),
        );
        await gesture.cancel();
        await tester.pumpAndSettle();
      }
      final home = tester.getCenter(find.text('首页').hitTestable().last);
      final ai = tester.getCenter(find.text('AI').hitTestable().last);
      final chat = tester.getCenter(find.text('聊天').hitTestable().last);
      Finder title(String label) =>
          find.descendant(of: find.byType(AppBar), matching: find.text(label));
      for (final cancel in [true, false]) {
        final drag = await tester.startGesture(home);
        await drag.moveTo(chat);
        await tester.pumpAndSettle();
        final pressedWidth = tester.getSize(lens).width;
        await drag.moveTo(ai);
        await tester.pump();
        expect(tester.getCenter(lens).dx, inExclusiveRange(chat.dx, ai.dx));
        expect(tester.getSize(lens).width, greaterThan(pressedWidth));
        expect(title('首页'), findsOneWidget);
        await drag.moveTo(chat);
        await tester.pumpAndSettle();
        expect(tester.getCenter(lens).dx, closeTo(chat.dx, .1));
        if (cancel) {
          await drag.cancel();
        } else {
          await drag.up();
        }
        await tester.pumpAndSettle();
        expect(title(cancel ? '首页' : '聊天'), findsOneWidget);
        expect(
          tester.getCenter(lens).dx,
          closeTo(cancel ? home.dx : chat.dx, .1),
        );
      }
      await tester.tap(find.text('设置').hitTestable().last);
      await tester.pumpAndSettle();
      final reset = find.text('清空 AI 对话');
      final sync = find.text('手动同步');
      await tester.ensureVisible(sync);
      expect(tester.getTopLeft(reset).dx, tester.getTopLeft(sync).dx);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'the queued chat bubble keeps its shimmer through acknowledgement',
    (tester) async {
      final model = _OutboxController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: model,
              builder: (_, _) => ChatPanel(model: model, active: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      model.queue();
      await tester.pump();
      final row = find.byKey(const ValueKey('local-id'));
      final body = find.descendant(
        of: row,
        matching: find.byType(LoadingShimmer),
      );
      final tint = find.descendant(
        of: row,
        matching: find.byType(BubbleSurface),
      );
      final fade = find
          .descendant(of: row, matching: find.byType(Opacity))
          .first;
      expect(tester.widget<Opacity>(fade).opacity, 0);
      expect(tester.widget<BubbleSurface>(tint).pending, isTrue);
      await tester.pump(const Duration(milliseconds: 500));
      final element = tester.element(body);
      expect(find.byType(ShaderMask), findsOneWidget);
      model.confirm();
      await tester.pump();
      expect(
        find.text(messageTime(_OutboxController.sentAt, DateTime.now())),
        findsOneWidget,
      );
      expect(tester.element(body), same(element));
      expect(tester.widget<BubbleSurface>(tint).pending, isFalse);
      expect(find.byType(ShaderMask), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(ShaderMask), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
      await tester.pump(Duration.zero);
    },
  );

  testWidgets('round AI composer keeps both active toggles beside the field', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(160, 160);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final model = _LoadingController()
      ..aiEnabled = true
      ..aiThinking = true
      ..aiSearch = true;
    model.history.complete({'items': []});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AiPage(model: model, compact: true)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('问 AI'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('深入思考 · 已关闭'));
    await tester.tap(find.byTooltip('联网搜索 · 已关闭'));
    await tester.pumpAndSettle();
    final controls = [
      find.byTooltip('深入思考 · 已开启'),
      find.byTooltip('联网搜索 · 已开启'),
      find.byType(TextField),
      find.byTooltip('发送给 AI'),
    ].map(tester.getCenter).toList();
    for (var i = 1; i < controls.length; i++) {
      expect(controls[i].dx, greaterThan(controls[i - 1].dx));
      expect(controls[i].dy, closeTo(controls.first.dy, 1));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('round status picker and layout scaling retain usable controls', (
    tester,
  ) async {
    _mockDevice(tester, round: true);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(192, 192);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final model = _StartupController()
      ..aiEnabled = true
      ..confirmSpace('test-space');
    await tester.pumpWidget(TwoApp(openController: () async => model));
    await tester.pumpAndSettle();
    expect(find.byType(WatchSpace), findsOneWidget);
    expect(find.byType(AdaptiveGlass), findsNothing);
    await tester.dragFrom(const Offset(90, 55), const Offset(0, 130));
    await tester.pumpAndSettle();
    for (final scale in [.8, 1.2]) {
      model.previewScale(scale);
      await tester.pumpAndSettle();
      expect(find.text('设置状态'), findsNothing);
      await tester.tap(find.text('我的状态'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.longPress(find.text('我的状态'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byTooltip('AI 建议'), findsNothing);
      await tester.tap(find.byTooltip('选择状态 Emoji'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('回应 ❤️'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('选择状态 Emoji'), findsOneWidget);
      await tester.tap(find.text('8 小时'));
      await tester.pumpAndSettle();
      expect(find.byType(DropdownButton<int>), findsNothing);
      for (final label in ['24 小时', '不过期']) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(label),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(paragraph.size.height, lessThan(22));
      }
      await tester.tap(find.text('2 小时'));
      await tester.pumpAndSettle();
      expect(find.text('2 小时'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
  testWidgets('saved session waits for a verified space across a retry', (
    tester,
  ) async {
    _mockDevice(tester, round: false);
    final controller = _StartupController();
    await tester.pumpWidget(TwoApp(openController: () async => controller));
    await tester.pump(Duration.zero);
    await tester.pump();

    expect(find.byType(ConnectionPage), findsOneWidget);
    expect(find.byType(PairPage), findsNothing);
    expect(find.byType(TwoSpace), findsNothing);

    controller.connectionFailed();
    await tester.pump();
    expect(find.text('重试连接'), findsOneWidget);
    expect(find.byType(PairPage), findsNothing);

    await tester.tap(find.text('重试连接'));
    await tester.pump();
    expect(find.byType(TwoSpace), findsOneWidget);
    expect(find.byType(PairPage), findsNothing);

    controller.confirmSpace('');
    await tester.pump();
    expect(find.byType(PairPage), findsOneWidget);
    expect(find.byType(TwoSpace), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets(
    'round Android opens watch actions and replies inside the screen',
    (tester) async {
      _mockDevice(tester, round: true);
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(192, 192);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final controller = _StartupController()
        ..aiEnabled = true
        ..confirmSpace('test-space');
      await tester.pumpWidget(TwoApp(openController: () async => controller));
      await tester.pumpAndSettle();
      expect(find.byType(WatchSpace), findsOneWidget);
      expect(find.byType(TwoSpace), findsNothing);
      expect(find.text('暂无未读'), findsOneWidget);
      expect(find.text('TWO'), findsNothing);
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(90, 55), const Offset(0, 130));
      await tester.pumpAndSettle();
      final quick = find.widgetWithText(FilledButton, '快速发送');
      expect(quick.hitTestable(), findsOneWidget);
      expect(tester.getSize(quick).height, greaterThanOrEqualTo(48));
      await tester.tap(quick);
      await tester.pumpAndSettle();
      final action = find.widgetWithText(OutlinedButton, '在干嘛？');
      expect(action, findsOneWidget);
      final quickButton = tester.widget<OutlinedButton>(action);
      final inner =
          quickButton.style!.shape!.resolve({})! as RoundedRectangleBorder;
      final card = find.ancestor(
        of: action,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Material &&
              widget.borderRadius == BorderRadius.circular(20),
        ),
      );
      expect(card, findsOneWidget);
      expect((inner.borderRadius as BorderRadius).topLeft.x + 8, 20);
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      final buttons = find.descendant(
        of: card,
        matching: find.byType(OutlinedButton),
      );
      expect(buttons, findsNWidgets(4));
      expect(buttons.hitTestable(), findsNWidgets(4));
      final positions = [
        for (final button in buttons.evaluate())
          tester.getRect(
            find.byElementPredicate((element) => element == button),
          ),
      ];
      expect(positions[0].top, closeTo(positions[1].top, .1));
      expect(positions[2].top, closeTo(positions[3].top, .1));
      expect(positions[1].left - positions[0].right, closeTo(4, .1));
      expect(positions[2].top - positions[0].bottom, closeTo(4, .1));
      await tester.dragFrom(const Offset(3, 90), const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(action, findsNothing);
      expect(quick.hitTestable(), findsOneWidget);
      await tester.tap(quick);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(controller.lastSent, ('quick', '👀 在干嘛？', null));

      await tester.dragFrom(const Offset(157, 90), const Offset(-135, 0));
      await tester.pumpAndSettle();
      expect(find.text('你好'), findsOneWidget);
      expect(find.byTooltip('发送附件'), findsNothing);
      final mic = tester.getRect(find.byTooltip('按住说话'));
      final compose = tester.getRect(find.widgetWithText(FilledButton, '写消息'));
      expect((mic.left + compose.right) / 2, closeTo(96, .1));
      final history = find.descendant(
        of: find.byType(ChatPanel),
        matching: find.byType(ListView),
      );
      expect(tester.getSize(history).height, greaterThanOrEqualTo(120));
      final bubble = find
          .ancestor(of: find.text('你好'), matching: find.byType(Material))
          .first;
      expect(tester.getSize(bubble).width, lessThan(90));
      await tester.tap(find.text('写消息'));
      await tester.pumpAndSettle();
      final watchField = find.byType(TextField);
      final watchSend = find.byTooltip('发送');
      expect(
        (tester.getCenter(watchField).dy - tester.getCenter(watchSend).dy)
            .abs(),
        lessThan(1),
      );
      expect(
        tester.getSize(find.byType(DraftInput)).height,
        lessThanOrEqualTo(48),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.longPress(find.text('你好'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Emoji 回复'));
      await tester.pumpAndSettle();
      final expand = find.byTooltip('展开全部 Emoji');
      final expandButton = find.ancestor(
        of: expand,
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(expandButton).width, greaterThanOrEqualTo(48));
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.byType(GridView), findsOneWidget);
      await tester.tap(find.byTooltip('收起全部 Emoji'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('回应 ❤️'));
      await tester.pumpAndSettle();
      expect(controller.lastSent, ('react', '❤️', 'test-message'));

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      Focus.of(tester.element(find.text('你好'))).requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('引用'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('引用'), findsNothing);
      expect(find.text('你好').hitTestable(), findsOneWidget);

      await tester.dragFrom(const Offset(3, 90), const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(quick.hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('对方状态').hitTestable(), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets(
    'draft input stays available while AI waits and clears old suggestions',
    (tester) async {
      final model = _StartupController()..aiEnabled = true;
      final editor = TextEditingController();
      addTearDown(editor.dispose);
      addTearDown(model.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DraftInput(
              model: model,
              target: 'message',
              editor: editor,
              hint: '写消息',
              trailing: FilledButton(onPressed: () {}, child: const Text('发送')),
            ),
          ),
        ),
      );
      final field = find.byType(TextField);
      final ai = find.byTooltip('AI 建议');
      final send = find.widgetWithText(FilledButton, '发送');
      expect(tester.getRect(send).left - tester.getRect(field).right, 8);
      expect(
        (tester.getCenter(field).dy - tester.getCenter(send).dy).abs(),
        lessThan(1),
      );

      await tester.enterText(field, '旧草稿');
      await tester.tap(ai);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(LoadingShimmer), findsNothing);
      expect(send.hitTestable(), findsOneWidget);
      await tester.enterText(field, '');
      model.suggestion.complete({
        'items': ['过期建议'],
      });
      await tester.pumpAndSettle();
      expect(find.text('过期建议'), findsNothing);

      await tester.tap(ai);
      await tester.pump();
      const longText = '这一条建议会在气泡里折叠，长按展开后可以看到剩余的全部内容，也可以按 Escape 键回到原来的气泡。';
      model.suggestion.complete({
        'items': ['新建议', longText],
      });
      await tester.pumpAndSettle();
      final first = find.widgetWithText(OutlinedButton, '新建议');
      final second = find.widgetWithText(OutlinedButton, longText);
      expect(tester.getRect(second).left - tester.getRect(first).right, 8);
      final preview = find.byKey(const ValueKey('full-draft-suggestion'));
      expect(tester.widget<OutlinedButton>(first).onLongPress, isNull);
      final origin = tester.getRect(second);
      final flight = find.byKey(const ValueKey('suggestion-preview-flight'));
      await tester.longPress(second);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(flight, findsOneWidget);
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);
      expect(editor.text, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(flight, findsOneWidget);
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      expect(tester.getRect(second), origin);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(editor.text, '新建议');
      expect(second, findsNothing);
      expect(ai.hitTestable(), findsOneWidget);
    },
  );

  testWidgets('unknown history has no fake bubbles and AI waits in its reply', (
    tester,
  ) async {
    final model = _LoadingController()..aiEnabled = true;
    final editor = find.byType(TextField);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ChatPanel(model: model, active: true)),
      ),
    );
    await tester.pump();
    expect(find.byType(LoadingContent), findsOneWidget);
    expect(find.byType(LoadingShimmer), findsNothing);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AiPage(model: model)),
      ),
    );
    await tester.pump();
    expect(find.byType(LoadingContent), findsOneWidget);
    expect(find.byType(LoadingShimmer), findsNothing);
    model.history.complete({'items': <Map>[]});
    await tester.pumpAndSettle();
    expect(find.byType(LoadingContent), findsNothing);
    final send = find.byTooltip('发送给 AI');
    expect(
      (tester.getCenter(editor).dy - tester.getCenter(send).dy).abs(),
      lessThan(1),
    );
    expect(
      tester.getRect(send).left - tester.getRect(editor).right,
      greaterThanOrEqualTo(8),
    );
    await tester.enterText(editor, '你好');
    await tester.tap(send);
    await tester.pump();
    expect(find.byType(LoadingShimmer), findsNWidgets(2));
    expect(find.text('正在回复…'), findsOneWidget);
    expect(find.byType(LoadingContent), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    final bubble = tester.element(find.byType(LoadingShimmer).last);
    expect(find.byType(ShaderMask), findsNWidgets(2));
    await tester.enterText(editor, '下一句');
    model.answer.complete({'state': 'ok', 'answer': '收到'});
    await tester.pump();
    expect(find.text('收到'), findsOneWidget);
    expect(tester.element(find.byType(LoadingShimmer).last), same(bubble));
    expect(find.byType(ShaderMask), findsNWidgets(2));
    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.text('下一句'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
    await tester.pump(Duration.zero);
  });
}

void _mockDevice(WidgetTester tester, {required bool round}) {
  const channel = MethodChannel('two/device');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) async => call.method == 'notifications'
        ? true
        : call.method == 'hasGlyph'
        ? true
        : {'isWatch': false, 'isRound': round},
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

class _StartupController extends TwoController {
  _StartupController()
    : super(PocketBase('https://example.test'), const FlutterSecureStorage()) {
    api.authStore.save('test-token', RecordModel.fromJson({'id': 'test-user'}));
  }

  @override
  void start() {}

  (String, String, String?)? lastSent;
  late Completer<Map<String, dynamic>> suggestion;

  @override
  Future<Map<String, dynamic>> featureRequest(
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic> query = const {},
  }) {
    if (path == 'profile') {
      return Future.value({'username': body?['username'] ?? ''});
    }
    if (path != 'ai/suggest') return Future.value({});
    suggestion = Completer();
    return suggestion.future;
  }

  @override
  List<RecordModel> get messages => [
    RecordModel.fromJson({
      'id': 'test-message',
      'sender': 'partner',
      'body': '你好',
    }),
  ];

  @override
  Future<bool> send(
    String kind,
    String text, {
    String? replyTo,
    Map<String, dynamic>? attachment,
  }) async {
    lastSent = (kind, text, replyTo);
    return true;
  }

  @override
  bool get chatLoaded => true;

  @override
  Future<bool> chatChange(String action, String id, [String? emoji]) async {
    lastSent = (action, emoji ?? '', id);
    return true;
  }

  void connectionFailed() {
    notice = '暂时无法连接，请检查网络。';
    notifyListeners();
  }

  @override
  Future<void> refresh() async => confirmSpace('test-space');

  void confirmSpace(String value) {
    space = value;
    spaceConfirmed = true;
    online = true;
    notice = null;
    notifyListeners();
  }
}

class _OutboxController extends _StartupController {
  static final sentAt = DateTime.now().subtract(const Duration(days: 2));
  final draft = <String, dynamic>{
    'client_message_id': 'local-id',
    'body': '离线待发送',
    'queued_at': sentAt.microsecondsSinceEpoch,
    'sent_at': sentAt.toUtc().toIso8601String(),
  };
  var waiting = false;
  var saved = false;
  @override
  Iterable<Map<String, dynamic>> get pending => waiting ? [draft] : [];
  @override
  List<RecordModel> get messages => [
    if (saved)
      RecordModel.fromJson({
        ...draft,
        'id': 'server-id',
        'sender': userId,
        'created': DateTime.now().toUtc().toIso8601String(),
      }),
    ...super.messages,
  ];
  void queue() {
    waiting = true;
    notifyListeners();
  }

  void confirm() {
    waiting = false;
    saved = true;
    notifyListeners();
  }
}

class _LoadingController extends _StartupController {
  final history = Completer<Map<String, dynamic>>();
  final answer = Completer<Map<String, dynamic>>();
  @override
  List<RecordModel> get messages => [];
  @override
  bool get chatLoaded => false;
  @override
  bool get online => true;
  @override
  Future<Map<String, dynamic>> featureRequest(
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic> query = const {},
  }) => history.future;
  @override
  Future<Map<String, dynamic>> askAi(
    String text, {
    required String requestId,
    bool thinking = false,
    bool search = false,
  }) => answer.future;
}
