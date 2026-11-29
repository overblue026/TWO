import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:two_probe/two_ai_pages.dart';
import 'package:two_probe/two_chat.dart';
import 'package:two_probe/two_controller.dart';
import 'package:two_probe/two_motion.dart';
import 'package:two_probe/two_pages.dart';
import 'package:two_probe/two_phone_chrome.dart';
import 'package:two_probe/two_voice.dart';
import 'package:two_probe/watch_space.dart';

void main() {
  for (final floating in [false, true]) {
    for (final textScale in [1.0, 1.3, 1.8]) {
      testWidgets(
        'chat and AI share composer geometry floating=$floating text=$textScale',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = textScale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final model = _ComposerModel();
          for (final ai in [false, true]) {
            await tester.pumpWidget(
              _app(
                ai
                    ? AiPage(
                        key: ValueKey(ai),
                        model: model,
                        floating: floating,
                      )
                    : ChatPanel(
                        key: ValueKey(ai),
                        model: model,
                        active: true,
                        floating: floating,
                      ),
              ),
            );
            await tester.pumpAndSettle();
            final field = find.byType(TextField);
            final expected = composerVisualHeight(tester.element(field));
            final fieldRect = tester.getRect(field);
            expect(fieldRect.height, closeTo(expected, .1));
            final container = InputDecorator.containerOf(
              tester.element(
                find.descendant(of: field, matching: find.byType(EditableText)),
              ),
            )!;
            expect(container.size.height, closeTo(expected, .1));
            expect(
              container.localToGlobal(Offset.zero).dy +
                  container.size.height / 2,
              closeTo(fieldRect.center.dy, .1),
            );
            final actions = ai
                ? [
                    find.byTooltip('深入思考 · 已关闭'),
                    find.byTooltip('联网搜索 · 已关闭'),
                    find.byTooltip('发送给 AI'),
                  ]
                : [
                    find.byTooltip('AI 建议'),
                    find.byTooltip('发送附件'),
                    floating
                        ? find.byTooltip('发送')
                        : find.widgetWithText(FilledButton, '发送'),
                  ];
            for (final action in actions) {
              final surface = floating
                  ? find
                        .ancestor(
                          of: action,
                          matching: find.byType(ComposerGlass),
                        )
                        .first
                  : _buttonMaterial(action);
              final rect = tester.getRect(surface);
              expect(rect.height, closeTo(expected, .1));
              expect(rect.center.dy, closeTo(fieldRect.center.dy, .1));
              expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
              if (!floating) {
                final material = tester.widget<Material>(surface);
                expect(material.shape, isA<StadiumBorder>());
                expect(material.color, _colors.surfaceContainer);
              }
            }
            if (!ai) {
              final mic = find
                  .descendant(
                    of: find.byType(VoiceRecordButton),
                    matching: find.byWidgetPredicate(
                      (widget) =>
                          widget is AnimatedContainer &&
                          widget.decoration is ShapeDecoration,
                    ),
                  )
                  .first;
              final rect = tester.getRect(mic);
              expect(rect.height, closeTo(expected, .1));
              expect(rect.center.dy, closeTo(fieldRect.center.dy, .1));
              final decoration =
                  tester.widget<AnimatedContainer>(mic).decoration!
                      as ShapeDecoration;
              expect(decoration.shape, isA<StadiumBorder>());
              expect(
                decoration.color,
                floating ? Colors.transparent : _colors.surfaceContainer,
              );
            }
            final send = actions.last;
            expect(
              tester.getRect(send).left - fieldRect.right,
              greaterThanOrEqualTo(8),
            );
            if (floating) {
              final control = find
                  .ancestor(of: field, matching: find.byType(BackdropGroup))
                  .first;
              expect(
                tester.getSize(control).width,
                closeTo(390 * phoneChromeWidthFraction - 8, .1),
              );
            } else {
              final decoration = tester.widget<TextField>(field).decoration!;
              final border = decoration.enabledBorder! as OutlineInputBorder;
              expect(decoration.fillColor, _colors.surfaceContainer);
              expect(
                border.borderSide.color,
                _colors.outline.withValues(alpha: .45),
              );
              expect(border.borderRadius, BorderRadius.circular(expected / 2));
            }
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          model.dispose();
          await tester.pump(Duration.zero);
        },
      );
    }
  }

  for (final size in [192.0, 240.0]) {
    testWidgets(
      'watch composer retains 36 dp surfaces and 48 dp touch at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size.square(size);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final model = _ComposerModel();
        await tester.pumpWidget(
          _app(
            RoundWatchFrame(
              room: true,
              history: true,
              child: ChatPanel(model: model, active: true, watch: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final mic = find.descendant(
          of: find.byType(VoiceRecordButton),
          matching: find.byType(AnimatedContainer),
        );
        final write = find.widgetWithText(FilledButton, '写消息');
        final writeSurface = find
            .descendant(of: write, matching: find.byType(Material))
            .first;
        expect(tester.getSize(mic).height, 36);
        expect(tester.getSize(writeSurface).height, 36);
        expect(tester.getCenter(mic).dy, tester.getCenter(writeSurface).dy);
        expect(tester.getSize(find.byTooltip('按住说话')).height, 48);
        expect(tester.getSize(write).height, 48);
        expect(
          tester.widget<Material>(writeSurface).color,
          _colors.primaryContainer,
        );
        expect(
          (tester.widget<AnimatedContainer>(mic).decoration! as ShapeDecoration)
              .color,
          _colors.primaryContainer,
        );
        await tester.tap(write);
        await tester.pumpAndSettle();
        final field = find.byType(TextField);
        expect(tester.getSize(field).height, 36);
        for (final label in ['AI 建议', '发送']) {
          final target = find.byTooltip(label);
          final surface = _buttonMaterial(target);
          expect(tester.getSize(surface).height, 36);
          final touch = find
              .ancestor(of: target, matching: find.byType(IconButton))
              .first;
          expect(tester.getSize(touch).height, 48);
          expect(
            tester.getCenter(surface).dy,
            closeTo(tester.getCenter(field).dy, .1),
          );
        }
        final aiSurface = tester.getRect(
          _buttonMaterial(find.byTooltip('AI 建议')),
        );
        await tester.tapAt(Offset(aiSurface.center.dx, aiSurface.top - 4));
        await tester.pumpAndSettle();
        expect(
          model.suggestions,
          1,
          reason: 'the padded area remains interactive',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        model.dispose();
        await tester.pump(Duration.zero);
      },
    );
  }

  testWidgets(
    'flat AI toggles use one circular surface with a highlighted edge',
    (tester) async {
      final model = _ComposerModel();
      await tester.pumpWidget(_app(AiPage(model: model)));
      await tester.pumpAndSettle();
      for (final label in ['深入思考', '联网搜索']) {
        final before = tester.getRect(find.byTooltip('$label · 已关闭'));
        await tester.tap(find.byTooltip('$label · 已关闭'));
        await tester.pumpAndSettle();
        final selected = find.byTooltip('$label · 已开启');
        expect(
          find.ancestor(of: selected, matching: find.byType(ComposerGlass)),
          findsNothing,
        );
        expect(tester.getRect(selected), before);
        final material = tester.widget<Material>(_buttonMaterial(selected));
        expect(material.color, _colors.surface);
        final shape = material.shape! as StadiumBorder;
        expect(shape.side.color, _colors.primary.withValues(alpha: .92));
        expect(before.width, closeTo(before.height, .1));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
      await tester.pump(Duration.zero);
    },
  );

  for (final size in [192.0, 240.0]) {
    testWidgets(
      'watch AI entry and editor keep round aligned controls at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size.square(size);
        addTearDown(tester.view.reset);
        final model = _ComposerModel();
        await tester.pumpWidget(
          _app(
            RoundWatchFrame(
              room: true,
              history: true,
              child: AiPage(model: model, compact: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final entry = find.widgetWithText(FilledButton, '问 AI');
        expect(entry, findsOneWidget);
        expect(
          tester.widget<Material>(_buttonMaterial(entry)).shape,
          isA<StadiumBorder>(),
        );
        await tester.tap(entry);
        await tester.pumpAndSettle();
        final first = _buttonMaterial(find.byTooltip('深入思考 · 已关闭'));
        final second = _buttonMaterial(find.byTooltip('联网搜索 · 已关闭'));
        final send = _buttonMaterial(find.byTooltip('发送给 AI'));
        final field = find.byType(TextField);
        final controls = [first, second, send];
        for (final control in controls) {
          final rect = tester.getRect(control);
          expect(rect.width, closeTo(36, .1));
          expect(rect.height, closeTo(36, .1));
          expect(rect.center.dy, closeTo(tester.getCenter(field).dy, .1));
          expect(tester.widget<Material>(control).shape, isA<StadiumBorder>());
        }
        expect(
          tester.getRect(second).left - tester.getRect(first).right,
          closeTo(4, .1),
        );
        expect(
          tester.getRect(field).left - tester.getRect(second).right,
          closeTo(4, .1),
        );
        expect(
          tester.getRect(send).left - tester.getRect(field).right,
          closeTo(4, .1),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        model.dispose();
        await tester.pump(Duration.zero);
      },
    );
  }

  testWidgets('status input keeps its emoji and two line editor without AI', (
    tester,
  ) async {
    final model = _ComposerModel();
    final editor = TextEditingController();
    await tester.pumpWidget(
      _app(
        DraftInput(
          model: model,
          target: 'status',
          editor: editor,
          hint: '状态',
          prefix: IconButton(
            tooltip: '选择状态 Emoji',
            onPressed: () {},
            icon: const Text('😊'),
          ),
        ),
      ),
    );
    expect(find.byTooltip('AI 建议'), findsNothing);
    expect(find.byTooltip('选择状态 Emoji'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.maxLength, 80);
    expect(field.maxLines, 2);
    await tester.enterText(find.byType(TextField), '今天有空');
    expect(editor.text, '今天有空');
    await tester.pumpWidget(const SizedBox.shrink());
    editor.dispose();
    model.dispose();
    await tester.pump(Duration.zero);
  });

  for (final viewport in [const Size(192, 192), const Size(390, 844)]) {
    testWidgets('status emoji control matches editor at $viewport', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.reset);
      final model = _ComposerModel();
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => editTwoStatus(context, model),
              child: const Text('编辑状态'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('编辑状态'));
      await tester.pumpAndSettle();

      final emojiButton = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == '选择状态 Emoji',
      );
      final button = tester.widget<IconButton>(emojiButton);
      final fieldRect = tester.getRect(find.byType(TextField));
      final buttonRect = tester.getRect(emojiButton);
      final compact = viewport.shortestSide < 280;
      expect(
        button.style?.minimumSize?.resolve({})?.height,
        closeTo(
          composerVisualHeight(tester.element(emojiButton), compact: compact),
          .1,
        ),
      );
      expect(button.style?.shape?.resolve({}), isA<StadiumBorder>());
      expect(buttonRect.height, greaterThanOrEqualTo(48));
      expect(buttonRect.center.dy, closeTo(fieldRect.center.dy, .1));
      expect(
        find.ancestor(of: emojiButton, matching: find.byType(PressMotion)),
        findsOneWidget,
      );

      Navigator.of(tester.element(emojiButton)).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
      await tester.pump(const Duration(milliseconds: 150));
    });
  }
}

const _colors = ColorScheme.dark(
  primary: Color(0xffb0c4de),
  onPrimary: Color(0xff003153),
  primaryContainer: Color(0xff245678),
  onPrimaryContainer: Colors.white,
  surfaceContainer: Color(0xff0a3c60),
  outline: Color(0xff7093b4),
);

Finder _buttonMaterial(Finder action) {
  final descendant = find.descendant(
    of: action,
    matching: find.byType(Material),
  );
  return descendant.evaluate().isNotEmpty
      ? descendant.first
      : find.ancestor(of: action, matching: find.byType(Material)).first;
}

Widget _app(Widget child) => MaterialApp(
  theme: ThemeData(colorScheme: _colors),
  home: Scaffold(body: child),
);

class _ComposerModel extends TwoController {
  _ComposerModel()
    : super(PocketBase('https://example.test'), const FlutterSecureStorage()) {
    api.authStore.save('test-token', RecordModel.fromJson({'id': 'owner'}));
    space = 'space';
    aiEnabled = aiThinking = aiSearch = true;
  }
  @override
  bool get chatLoaded => true;
  int suggestions = 0;
  @override
  Future<Map<String, dynamic>> featureRequest(
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic> query = const {},
  }) async {
    if (path == 'ai/suggest') suggestions++;
    return {'items': <Map>[]};
  }
}
