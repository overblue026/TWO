import 'two_preferences.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'two_controller.dart';
import 'two_motion.dart';
import 'two_chat.dart';
import 'two_ai_pages.dart';
import 'two_pages.dart';

class WatchBackGesture extends StatelessWidget {
  const WatchBackGesture({
    super.key,
    required this.child,
    required this.onBack,
  });
  final Widget child;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final edge = math.max(16.0, MediaQuery.systemGestureInsetsOf(context).left);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: edge,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              final distance = details.localPosition.dx - edge;
              final velocity = details.primaryVelocity ?? 0;
              if (velocity < -300 ||
                  (distance < 40 && (distance < 12 || velocity < 300))) {
                return;
              }
              if (MediaQuery.viewInsetsOf(context).bottom > 0) {
                FocusManager.instance.primaryFocus?.unfocus();
              } else {
                onBack();
              }
            },
          ),
        ),
      ],
    );
  }
}

class RoundWatchFrame extends StatelessWidget {
  const RoundWatchFrame({
    super.key,
    required this.child,
    this.room = false,
    this.history = false,
  });
  final Widget child;
  final bool room;
  final bool history;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final horizontal = size.width * (room ? .10 : .16);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final vertical = size.height * (room ? .12 : .16);
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          horizontal,
          keyboard ? 4 : (history ? size.height * .05 : vertical),
          horizontal,
          keyboard ? 0 : (history ? size.height * .06 : vertical),
        ),
        child: child,
      ),
    );
  }
}

class WatchSpace extends StatefulWidget {
  const WatchSpace({super.key, required this.model});
  final TwoController model;
  @override
  State<WatchSpace> createState() => _WatchSpaceState();
}

class _WatchSpaceState extends State<WatchSpace> {
  final horizontal = PageController();
  final vertical = PageController();
  int selected = 0;
  int home = 0;
  bool picking = false;
  TwoController get model => widget.model;

  void go(int page) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (MediaQuery.disableAnimationsOf(context)) {
      horizontal.jumpToPage(page);
    } else {
      horizontal.animateToPage(
        page,
        duration: TwoMotion.page,
        curve: TwoMotion.curve,
      );
    }
  }

  Future<void> quick() async {
    if (picking) return;
    picking = true;
    try {
      final action = await TwoMotion.picker<QuickAction>(
        context,
        title: '快速发送',
        builder: (dialog) {
          final colors = Theme.of(dialog).colorScheme;
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: model.actions.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisExtent: 48,
              crossAxisSpacing: 4,
              mainAxisSpacing: 4,
            ),
            itemBuilder: (_, index) {
              final action = model.actions[index];
              return PressMotion(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    backgroundColor: colors.surfaceContainer,
                    foregroundColor: colors.onSurface,
                    side: BorderSide(
                      color: colors.outline.withValues(alpha: .65),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.pop(dialog, action),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(action.emoji, style: const TextStyle(fontSize: 14)),
                      Text(
                        action.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );
      if (mounted && action != null) {
        await model.send('quick', '${action.emoji} ${action.label}');
      }
    } finally {
      picking = false;
    }
  }

  Widget summary({required bool own}) {
    final row = model.statusFor(own: own);
    final label = row == null
        ? '尚未设置'
        : "${row.get<String>('emoji')} ${row.get<String>('body')}";
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        hint: own ? '长按设置状态' : null,
        child: InkWell(
          onLongPress: own ? () => editTwoStatus(context, model) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      own ? '我的状态' : '对方状态',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    if (own) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.edit_outlined,
                        size: 10,
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget control(String label, VoidCallback action) => PressMotion(
    child: FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 32),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        textStyle: const TextStyle(fontSize: 12),
      ),
      onPressed: action,
      child: Text(label),
    ),
  );

  Widget glance(bool own) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = math.min(constraints.maxWidth, constraints.maxHeight);
        final full = size * .86;
        final narrow = size * .73;
        return Center(
          child: SizedBox(
            width: full,
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: size * .14),
                  SizedBox(
                    width: narrow,
                    child: summary(own: own),
                  ),
                  if (own)
                    control('快速发送', quick)
                  else if (!model.chatLoaded)
                    SizedBox(
                      width: narrow,
                      child: const LoadingContent(label: '正在读取未读数量'),
                    )
                  else
                    Semantics(
                      label: '打开聊天',
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: () => go(1),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              model.unread == 0
                                  ? '暂无未读'
                                  : '${model.unread} 条未读',
                            ),
                            if (model.unreadPreview.isNotEmpty)
                              Text(
                                model.unreadPreview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget pane(int index, Widget child) => TickerMode(
    enabled: selected == index,
    child: RoundWatchFrame(
      room: true,
      history: index == 1 || index == 2,
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final settings = model.isAdmin ? 4 : 3;
    return PopScope(
      canPop: selected == 0 && home == 0,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (selected != 0) {
          go(selected - 1);
        } else if (home != 0) {
          vertical.jumpToPage(0);
        }
      },
      child: Scaffold(
        body: PageView(
          controller: horizontal,
          onPageChanged: (page) {
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() => selected = page);
          },
          children: [
            PageView(
              key: const PageStorageKey('watch-home'),
              controller: vertical,
              reverse: true,
              scrollDirection: Axis.vertical,
              onPageChanged: (page) => setState(() => home = page),
              children: [glance(false), glance(true)],
            ),
            pane(
              1,
              ChatPanel(
                key: ValueKey('chat-${model.space}-${model.chatEpoch}'),
                model: model,
                active: selected == 1,
                watch: true,
              ),
            ),
            pane(
              2,
              selected == 2
                  ? AiPage(
                      key: ValueKey('ai-${model.space}-${model.chatEpoch}'),
                      model: model,
                      compact: true,
                    )
                  : const SizedBox.shrink(),
            ),
            if (model.isAdmin)
              pane(
                3,
                selected == 3
                    ? AdminPage(model: model, readOnly: true)
                    : const SizedBox.shrink(),
              ),
            pane(
              settings,
              ListView(
                children: [
                  Text(
                    model.user?.get<String>('email') ?? '',
                    textAlign: TextAlign.center,
                  ),
                  Text(
                    model.online ? '已连接' : '未连接',
                    textAlign: TextAlign.center,
                  ),
                  TwoPreferences(model: model),
                  control('同步', model.refresh),
                  control('清空 AI 对话', () => resetAi(context, model)),
                  control('退出登录', model.signOut),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    horizontal.dispose();
    vertical.dispose();
    super.dispose();
  }
}
