import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:two_probe/two_ai_pages.dart';
import 'package:two_probe/two_controller.dart';

class AdminFixture extends TwoController {
  AdminFixture()
    : super(PocketBase('https://example.test'), const FlutterSecureStorage()) {
    api.authStore.save(
      'fixture',
      RecordModel.fromJson({'id': 'aaaaaaaaaaaaaaa'}),
    );
    space = 'bbbbbbbbbbbbbbb';
  }
  bool cleared = false;
  Map? lastClear;
  final queries = <Map<String, dynamic>>[];
  final config = <String, dynamic>{
    'ai': {
      'enabled': false,
      'auto': false,
      'thinking': true,
      'search': false,
      'hours': 1,
      'model': 'ep-original',
      'temperature': 0.5,
      'max_tokens': 512,
    },
    'published': List.generate(
      4,
      (i) => {'emoji': '❤️', 'label': 'original$i'},
    ),
    'candidates': List.generate(
      4,
      (i) => {'emoji': '❤️', 'label': 'candidate$i'},
    ),
    'hasKey': true,
    'hasSearchKey': false,
    'revision': 1,
    'people': [],
    'usage': [
      {
        'day': '2026-11-28',
        'model': 'test-model',
        'feature': 'chat',
        'requests': 2,
        'failed': 0,
        'input': 5,
        'output': 9,
      },
    ],
  };
  @override
  Future<void> refresh() async {}
  @override
  Future<Map<String, dynamic>> featureRequest(
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic> query = const {},
  }) async {
    if (path == 'admin/config') {
      return Map<String, dynamic>.from(jsonDecode(jsonEncode(config)) as Map);
    }
    if (path == 'admin/messages') {
      queries.add(query);
      return {
        'items': cleared
            ? []
            : [
                {
                  'id': 'ccccccccccccccc',
                  'body': 'fixture message',
                  'kind': 'text',
                  'created': '2026-11-28 01:00:00Z',
                },
              ],
        'more': false,
        'epoch': cleared ? 4 : 3,
        'revision': 1,
        'stats': {
          'activeAttachmentCount': 2,
          'activeAttachmentBytes': 4096,
          'unknownAttachmentCount': 1,
          'retentionDays': 7,
        },
      };
    }
    if (path == 'admin/messages/clear') {
      lastClear = body;
      cleared = true;
      return {'epoch': 4, 'revision': 2};
    }
    throw StateError('Unexpected $path');
  }
}

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Future<void> visibleTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'admin categories preserve drafts across navigation and refresh',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);
      addTearDown(tester.view.reset);
      final model = AdminFixture();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: AdminPage(model: model)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await visibleTap(tester, find.text('快速发送与候选库'));
      const draft = '❤️ 我在\n❤️ 想你\n❤️ 好呀\n❤️ 晚安';
      await tester.enterText(field('四条文案 · 每行 Emoji 加文字'), draft);
      await visibleTap(tester, find.byTooltip('返回管理分类'));
      await visibleTap(tester, find.text('AI 配置'));
      await tester.ensureVisible(field('方舟模型或推理接入点'));
      await tester.pumpAndSettle();
      await tester.enterText(field('方舟模型或推理接入点'), 'ep-unsaved');
      model.config['published'] = List.generate(
        4,
        (i) => {'emoji': '❤️', 'label': 'server$i'},
      );
      (model.config['ai'] as Map)['model'] = 'ep-new-server';
      final refresh = tester
          .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
          .show();
      await tester.pumpAndSettle();
      await refresh;
      expect(
        tester.widget<TextField>(field('方舟模型或推理接入点')).controller!.text,
        'ep-unsaved',
      );
      await visibleTap(tester, find.byTooltip('返回管理分类'));
      await visibleTap(tester, find.text('快速发送与候选库'));
      expect(
        tester.widget<TextField>(field('四条文案 · 每行 Emoji 加文字')).controller!.text,
        draft,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('chat filters and irreversible clear require two confirmations', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.reset);
    final model = AdminFixture();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: AdminPage(model: model)),
      ),
    );
    await tester.pumpAndSettle();
    await visibleTap(tester, find.text('聊天记录'));
    await visibleTap(tester, find.text('语音'));
    expect(model.queries.last['type'], 'voice');
    expect(find.textContaining('4.0 KB'), findsOneWidget);
    expect(find.textContaining('1 个文件大小未知'), findsOneWidget);
    await visibleTap(tester, find.text('清空当前空间聊天'));
    expect(model.lastClear, isNull);
    await visibleTap(tester, find.text('继续'));
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '永久清空'))
          .onPressed,
      isNull,
    );
    await tester.enterText(field('请输入“清空聊天”'), '清空聊天');
    await tester.pump();
    await visibleTap(tester, find.text('永久清空'));
    expect(model.lastClear, {
      'space': 'bbbbbbbbbbbbbbb',
      'epoch': 3,
      'confirmation': '清空聊天',
    });
    expect(find.text('fixture message'), findsNothing);
    expect(find.text('没有符合条件的消息'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('round watch admin stays read-only', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(192, 192);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(body: AdminPage(model: AdminFixture(), readOnly: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('密钥已配置'), findsOneWidget);
    expect(find.text('聊天记录'), findsNothing);
    await tester.ensureVisible(find.textContaining('2026-11-28'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-11-28'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
