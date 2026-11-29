import 'two_preferences.dart';
import 'two_emoji.dart';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoTabBar;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:pocketbase/pocketbase.dart';

import 'two_controller.dart';
import 'two_chat.dart';
import 'two_ai_pages.dart';
import 'two_motion.dart';
import 'two_phone_chrome.dart' show phoneChromeWidthFraction;

class SignInPage extends StatefulWidget {
  const SignInPage({super.key, required this.model});

  final TwoController model;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final email = TextEditingController();
  final password = TextEditingController();
  final form = GlobalKey<FormState>();

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    return _EntryPage(
      title: '登录 TWO',
      child: Form(
        key: form,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: email,
                decoration: const InputDecoration(labelText: '邮箱或用户名'),
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                validator: (value) =>
                    value?.trim().isNotEmpty == true ? null : '请输入邮箱或用户名。',
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: password,
                decoration: const InputDecoration(labelText: '密码'),
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                validator: (value) =>
                    value?.isNotEmpty == true ? null : '请输入密码。',
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: model.busy ? null : _submit,
                child: const Text('登录'),
              ),
              TextButton(
                onPressed: model.busy
                    ? null
                    : () {
                        if (email.text.trim().contains('@')) {
                          model.resetPassword(email.text);
                        } else {
                          TwoMotion.toast(context, '先输入你的登录邮箱。', error: true);
                        }
                      },
                child: const Text('忘记密码？'),
              ),
              _Notice(model.notice),
            ],
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (!widget.model.busy && form.currentState?.validate() == true) {
      widget.model.signIn(email.text, password.text);
    }
  }
}

class ConnectionPage extends StatelessWidget {
  const ConnectionPage({super.key, required this.model});

  final TwoController model;

  @override
  Widget build(BuildContext context) => _EntryPage(
    title: '正在连接 TWO',
    subtitle: model.notice ?? '正在确认你的绑定状态。',
    child: model.notice == null
        ? const Center(child: CircularProgressIndicator())
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: model.busy ? null : model.refresh,
                child: const Text('重试连接'),
              ),
              TextButton(
                onPressed: model.busy ? null : model.signOut,
                child: const Text('退出登录'),
              ),
            ],
          ),
  );
}

class PairPage extends StatefulWidget {
  const PairPage({super.key, required this.model});

  final TwoController model;

  @override
  State<PairPage> createState() => _PairPageState();
}

class _PairPageState extends State<PairPage> {
  final code = TextEditingController();

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final invite = model.inviteCode;
    return _EntryPage(
      title: '连接你们两个人',
      subtitle: '一人生成邀请码，另一人用自己的账号兑换。邀请码 15 分钟内有效。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (invite != null) ...[
            SelectableText(
              invite,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: invite));
                if (context.mounted) {
                  TwoMotion.toast(context, '已复制邀请码。');
                }
              },
              child: const Text('复制邀请码'),
            ),
          ],
          OutlinedButton(
            onPressed: model.busy ? null : model.issueInvite,
            child: const Text('生成邀请码'),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: code,
            decoration: const InputDecoration(labelText: '对方的邀请码'),
            textCapitalization: TextCapitalization.characters,
            maxLength: 24,
            onChanged: (_) => setState(() {}),
          ),
          FilledButton(
            onPressed: model.busy || code.text.trim().length != 24
                ? null
                : () => model.redeem(code.text),
            child: const Text('确认绑定'),
          ),
          if (model.isAdmin)
            TextButton(
              onPressed: () => addTwoUser(context, model),
              child: const Text('添加用户'),
            ),
          _Notice(model.notice),
          TextButton(
            onPressed: model.busy ? null : model.signOut,
            child: const Text('退出登录'),
          ),
        ],
      ),
    );
  }
}

class _EntryPage extends StatelessWidget {
  const _EntryPage({
    required this.title,
    this.subtitle = '',
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 240;
          final theme = Theme.of(context);
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(compact ? 8 : 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!compact) ...[
                      Text(
                        'TWO',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                    Text(
                      title,
                      style: compact
                          ? theme.textTheme.titleMedium
                          : theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    if (subtitle.isNotEmpty) Text(subtitle),
                    SizedBox(height: compact ? 12 : 28),
                    child,
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class TwoSpace extends StatefulWidget {
  const TwoSpace({super.key, required this.model});

  final TwoController model;

  @override
  State<TwoSpace> createState() => _TwoSpaceState();
}

class _TwoSpaceState extends State<TwoSpace> {
  var selected = 0;
  bool adminOpened = false;

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final tabs = ['首页', '聊天', 'AI', if (model.isAdmin) '后台管理', '设置'];
    final icons = [
      Icons.home_outlined,
      Icons.chat_bubble_outline,
      Icons.auto_awesome_outlined,
      if (model.isAdmin) Icons.admin_panel_settings_outlined,
      Icons.settings_outlined,
    ];
    final active = selected.clamp(0, tabs.length - 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 780;
        final platform = Theme.of(context).platform;
        final android = !wide && !kIsWeb && platform == TargetPlatform.android;
        final ios = !wide && !kIsWeb && platform == TargetPlatform.iOS;
        if (model.isAdmin && active == 3) adminOpened = true;
        final content = IndexedStack(
          index: active,
          children: [
            _Home(model: model, onChat: () => setState(() => selected = 1)),
            TickerMode(
              enabled: active == 1,
              child: ChatPanel(
                key: ValueKey('chat-${model.space}-${model.chatEpoch}'),
                model: model,
                active: active == 1,
                floating: android || ios,
              ),
            ),
            active == 2
                ? AiPage(
                    key: ValueKey('ai-${model.space}-${model.chatEpoch}'),
                    model: model,
                    floating: android || ios,
                  )
                : const SizedBox.shrink(),
            if (model.isAdmin)
              adminOpened
                  ? AdminPage(
                      key: ValueKey('admin-${model.space}'),
                      model: model,
                    )
                  : const SizedBox.shrink(),
            _Settings(model: model),
          ],
        );
        final panel = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SizedBox.expand(child: content),
          ),
        );
        final body = SafeArea(
          bottom: !android && !ios,
          child: Column(
            children: [
              if (!model.online) const _Notice('未连接。待发消息会在联网后重试。'),
              _Notice(model.notice),
              Expanded(
                child: wide
                    ? Row(
                        children: [
                          NavigationRail(
                            selectedIndex: active,
                            labelType: NavigationRailLabelType.all,
                            onDestinationSelected: (i) =>
                                setState(() => selected = i),
                            destinations: [
                              for (var i = 0; i < tabs.length; i++)
                                NavigationRailDestination(
                                  icon: Icon(icons[i]),
                                  label: Text(tabs[i]),
                                ),
                            ],
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(child: panel),
                        ],
                      )
                    : panel,
              ),
            ],
          ),
        );
        return Scaffold(
          appBar: AppBar(title: Text(wide ? 'TWO' : tabs[active])),
          extendBody: android,
          resizeToAvoidBottomInset: !android && !ios,
          body: ios
              ? _IPhoneSpaceLayout(
                  tabs: tabs,
                  icons: icons,
                  active: active,
                  onTap: (i) => setState(() => selected = i),
                  child: body,
                )
              : body,
          bottomNavigationBar: android
              ? _AndroidGlassTabBar(
                  tabs: tabs,
                  icons: icons,
                  active: active,
                  scale: model.uiScale,
                  onTap: (i) {
                    if (i == active) return;
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() => selected = i);
                  },
                )
              : wide || ios
              ? null
              : NavigationBar(
                  selectedIndex: active,
                  onDestinationSelected: (i) => setState(() => selected = i),
                  destinations: [
                    for (var i = 0; i < tabs.length; i++)
                      NavigationDestination(
                        icon: Icon(icons[i]),
                        label: tabs[i],
                      ),
                  ],
                ),
        );
      },
    );
  }
}

class _AndroidGlassTabBar extends StatefulWidget {
  const _AndroidGlassTabBar({
    required this.tabs,
    required this.icons,
    required this.active,
    required this.scale,
    required this.onTap,
  });

  final List<String> tabs;
  final List<IconData> icons;
  final int active;
  final double scale;
  final ValueChanged<int> onTap;

  @override
  State<_AndroidGlassTabBar> createState() => _AndroidGlassTabBarState();
}

class _AndroidGlassTabBarState extends State<_AndroidGlassTabBar>
    with SingleTickerProviderStateMixin {
  int? pressedTab;
  double? dragPosition;
  late final spring = SingleSpringController(
    vsync: this,
    spring: GlassSpring.interactive(),
    initialValue: widget.active.toDouble(),
  );

  void aim(double position) {
    if (MediaQuery.disableAnimationsOf(context)) {
      spring.setValue(position);
    } else {
      spring.animateTo(position);
    }
  }

  void finish(int index, {bool commit = true}) {
    if (dragPosition case final finger?) {
      spring.setValue((spring.value + finger) / 2);
    }
    setState(() {
      dragPosition = null;
      pressedTab = null;
    });
    aim(index.toDouble());
    if (commit) widget.onTap(index);
  }

  @override
  void didUpdateWidget(_AndroidGlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active && pressedTab == null) {
      aim(widget.active.toDouble());
    }
  }

  @override
  void dispose() {
    spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final media = MediaQuery.of(context);
      final colors = Theme.of(context).colorScheme;
      final width = constraints.maxWidth;
      // The iPhone reference has a 1080 × 186 capsule on a 1206 px screen.
      final scale = widget.scale;
      final count = widget.tabs.length;
      final screenWidth = width * scale;
      final barHeight = (screenWidth * 186 / 1206).clamp(48.0, 64.0) / scale;
      final iconSize = (screenWidth * 80 / 1206).clamp(20.0, 28.0) / scale;
      final barWidth = math.min(
        width,
        math.max(width * phoneChromeWidthFraction, count * 48.0 / scale),
      );
      final margin = (width - barWidth) / 2;
      // Screen-space refraction does not track the outer TwoScale transform.
      final quality = scale != 1 ? GlassQuality.minimal : GlassQuality.premium;
      final inset = math.min(
        width * 32 / 1206,
        math.max(0.0, (barWidth - count * 48 / scale) / 2),
      );
      final slot = (barWidth - 2 * inset) / count;
      final pressed = pressedTab != null;
      final selected = (dragPosition?.round() ?? pressedTab ?? widget.active)
          .clamp(0, count - 1);
      void drag(double x) {
        final position = (x / slot - .5).clamp(0.0, count - 1.0);
        setState(() {
          pressedTab = position.round();
          dragPosition = position;
        });
        aim(position);
      }

      final spread = slot * .11;
      final lensInset = pressed && !media.disableAnimations ? -3.0 : 4.0;
      final duration = media.disableAnimations
          ? Duration.zero
          : TwoMotion.conceal;
      final radius = BorderRadius.circular(barHeight / 2);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          margin,
          0,
          margin,
          margin + media.viewPadding.bottom,
        ),
        child: SizedBox(
          height: barHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: AdaptiveGlass(
                  shape: LiquidRoundedRectangle(borderRadius: barHeight / 2),
                  quality: quality,
                  settings: const LiquidGlassSettings(
                    glassColor: Color(0x260a3c60),
                    blur: 4,
                    thickness: 12,
                    rimLight: .52,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: colors.primary.withValues(alpha: .46),
                      ),
                    ),
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: spring,
                builder: (_, child) {
                  final finger = dragPosition;
                  final center = finger == null
                      ? spring.value
                      : (spring.value + finger) / 2;
                  // The leading edge follows the finger while the trailing edge catches up.
                  final stretch = finger == null || media.disableAnimations
                      ? 0.0
                      : ((finger - spring.value).abs() * slot / 2).clamp(
                          0.0,
                          slot * .26,
                        );
                  return Positioned(
                    left: inset + center * slot + 2 - spread - stretch,
                    width: slot - 4 + 2 * (spread + stretch),
                    top: -3,
                    bottom: -3,
                    child: AnimatedPadding(
                      duration: duration,
                      curve: TwoMotion.curve,
                      padding: EdgeInsets.symmetric(
                        vertical: lensInset + 3,
                        horizontal: pressed && !media.disableAnimations
                            ? 0
                            : spread,
                      ),
                      child: child,
                    ),
                  );
                },
                child: SizedBox.expand(
                  key: const ValueKey('android-tab-lens'),
                  child: AnimatedContainer(
                    duration: duration,
                    decoration: BoxDecoration(
                      color: pressed
                          ? const Color(0xb51b6393)
                          : const Color(0xd900315e),
                      borderRadius: BorderRadius.circular(barHeight),
                      border: Border.all(
                        color: pressed
                            ? colors.primary.withValues(alpha: .65)
                            : Colors.transparent,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                left: inset,
                right: inset,
                child: Listener(
                  onPointerCancel: (_) {
                    if (dragPosition != null) {
                      finish(widget.active, commit: false);
                    }
                  },
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    onHorizontalDragStart: (event) =>
                        drag(event.localPosition.dx),
                    onHorizontalDragUpdate: (event) =>
                        drag(event.localPosition.dx),
                    onHorizontalDragEnd: (_) {
                      if (dragPosition case final position?) {
                        finish(position.round().clamp(0, count - 1));
                      }
                    },
                    child: Material(
                      type: MaterialType.transparency,
                      child: Row(
                        children: [
                          for (var i = 0; i < count; i++)
                            Expanded(
                              child: Semantics(
                                selected: i == widget.active,
                                child: InkWell(
                                  borderRadius: radius,
                                  overlayColor: const WidgetStatePropertyAll(
                                    Colors.transparent,
                                  ),
                                  onTapDown: (_) {
                                    setState(() => pressedTab = i);
                                    aim(i.toDouble());
                                  },
                                  onTapCancel: () {
                                    if (dragPosition == null) {
                                      finish(widget.active, commit: false);
                                    }
                                  },
                                  onTap: () => finish(i),
                                  child: SizedBox.expand(
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              widget.icons[i],
                                              size: iconSize,
                                              color: i == selected
                                                  ? colors.onSurface
                                                  : colors.onSurfaceVariant,
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              widget.tabs[i],
                                              maxLines: 1,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: i == selected
                                                    ? colors.onSurface
                                                    : colors.onSurfaceVariant,
                                                fontWeight: i == selected
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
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
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _IPhoneSpaceLayout extends StatelessWidget {
  const _IPhoneSpaceLayout({
    required this.tabs,
    required this.icons,
    required this.active,
    required this.onTap,
    required this.child,
  });

  final List<String> tabs;
  final List<IconData> icons;
  final int active;
  final ValueChanged<int> onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final colors = Theme.of(context).colorScheme;
    const nativeTabHeight = 49.0;
    final dock = nativeTabHeight + media.viewPadding.bottom;
    final keyboard = media.viewInsets.bottom > 0;
    final bottom = math.max(dock + 6, media.viewInsets.bottom);
    final duration = keyboard || media.disableAnimations
        ? Duration.zero
        : TwoMotion.page;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (active == 1 || active == 2)
          MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(bottom: dock + 6),
            ),
            child: child,
          )
        else
          TweenAnimationBuilder<double>(
            tween: Tween(end: bottom),
            duration: duration,
            curve: TwoMotion.curve,
            child: child,
            builder: (context, offset, child) => Padding(
              // Follow expanding system insets immediately and ease back to the dock.
              padding: EdgeInsets.only(bottom: offset),
              child: child,
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: dock,
          child: IgnorePointer(
            ignoring: keyboard,
            child: AnimatedOpacity(
              opacity: keyboard ? 0 : 1,
              duration: media.disableAnimations
                  ? Duration.zero
                  : TwoMotion.reveal,
              child: MediaQuery(
                data: media.copyWith(padding: media.viewPadding),
                child: _iosBar(colors, nativeTabHeight),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _iosBar(ColorScheme colors, double height) {
    final symbols = [
      'house',
      'bubble.left',
      'sparkles',
      if (tabs.length == 5) 'person.badge.shield.checkmark',
      'gearshape',
    ];
    return NativeGlassNavBar(
      currentIndex: active,
      onTap: onTap,
      tintColor: colors.primary,
      tabs: [
        for (var i = 0; i < tabs.length; i++)
          NativeGlassNavBarItem(label: tabs[i], symbol: symbols[i]),
      ],
      fallback: CupertinoTabBar(
        height: height,
        currentIndex: active,
        onTap: onTap,
        activeColor: colors.primary,
        inactiveColor: colors.onSurfaceVariant,
        backgroundColor: colors.surfaceContainer.withValues(alpha: .85),
        items: [
          for (var i = 0; i < tabs.length; i++)
            BottomNavigationBarItem(
              icon: Icon(icons[i]),
              activeIcon: Icon(icons[i], color: colors.onSurface),
              label: tabs[i],
            ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);

  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Semantics(liveRegion: true, child: Text(message!)),
    );
  }
}

class _Home extends StatelessWidget {
  const _Home({required this.model, required this.onChat});

  final TwoController model;
  final VoidCallback onChat;

  @override
  Widget build(BuildContext context) {
    final partner = model.statusFor(own: false);
    final own = model.statusFor(own: true);
    final actions = model.actions.where((action) => action.enabled);
    final latest = model.messages.take(3);
    final colors = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: model.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 16,
        ).add(EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('对方的状态'),
                const SizedBox(height: 12),
                if (partner != null) ...[
                  Text(
                    '${partner.get<String>('emoji')}  ${partner.get<String>('body')}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(_expiry(partner)),
                ] else
                  const Text('对方还没有设置状态。'),
              ],
            ),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 8,
            ),
            title: const Text('我的状态'),
            subtitle: Text(
              own == null
                  ? '尚未设置'
                  : '${own.get<String>('emoji')} ${own.get<String>('body')}',
            ),
            trailing: TextButton(
              onPressed: model.busy
                  ? null
                  : () => editTwoStatus(context, model),
              child: const Text('编辑'),
            ),
          ),
          const Divider(),
          const SizedBox(height: 12),
          Text('快捷互动', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (actions.isEmpty) const Text('在设置中启用想用的快捷互动。'),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 540 ? 4 : 2;
              final width =
                  (constraints.maxWidth - 8 * (columns - 1)) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in actions)
                    SizedBox(
                      width: width,
                      child: OutlinedButton(
                        onPressed: model.busy
                            ? null
                            : () => model.send(
                                'quick',
                                '${item.emoji} ${item.label}',
                              ),
                        child: Tooltip(
                          message: '${item.emoji} ${item.label}',
                          excludeFromSemantics: true,
                          child: Text(
                            '${item.emoji}  ${item.label}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('最近消息', style: Theme.of(context).textTheme.titleLarge),
            trailing: TextButton(onPressed: onChat, child: const Text('打开聊天')),
          ),
          if (latest.isEmpty) const Text('你们还没有发送消息。'),
          for (final item in latest)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                item.get<String>('body'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                item.get<String>('sender') == model.userId ? '我' : '对方',
              ),
              onTap: onChat,
            ),
        ],
      ),
    );
  }
}

String _expiry(RecordModel status) {
  final end = DateTime.tryParse(status.get<String>('expires_at'))?.toLocal();
  if (end == null) return '不自动过期';
  return '${end.month}月${end.day}日 ${_time(end)} 过期';
}

String _time(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

Future<void> editTwoStatus(BuildContext context, TwoController model) async {
  final compact = MediaQuery.sizeOf(context).shortestSide < 280;
  final existing = model.statusFor(own: true);
  final emoji = TextEditingController(
    text: existing?.get<String>('emoji') ?? '😊',
  );
  final detail = TextEditingController(
    text: existing?.get<String>('body') ?? '',
  );
  var hours = 8;
  try {
    final accepted = await TwoMotion.picker<bool>(
      context,
      title: '设置状态',
      editor: true,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DraftInput(
              model: model,
              target: 'status',
              editor: detail,
              hint: '状态',
              compact: compact,
              prefix: PressMotion(
                child: IconButton(
                  tooltip: '选择状态 Emoji',
                  style: composerActionStyle(context, compact: compact),
                  onPressed: () async {
                    final value = await TwoMotion.picker<String>(
                      context,
                      title: '状态 Emoji',
                      builder: (_) => EmojiChoices(
                        recent: const [],
                        selected: null,
                        compact: compact,
                      ),
                    );
                    if (context.mounted && value != null && value.isNotEmpty) {
                      update(() => emoji.text = value);
                    }
                  },
                  icon: EmojiGlyph(emoji: emoji.text, size: 22),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final value = await TwoMotion.picker<int>(
                        context,
                        title: '状态有效期',
                        builder: (picker) => Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final h in [2, 8, 24, 0])
                              SizedBox(
                                width: compact ? 60 : 130,
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                  ),
                                  onPressed: () => Navigator.pop(picker, h),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      h == 0 ? '不过期' : '$h 小时',
                                      maxLines: 1,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                      if (context.mounted && value != null) {
                        update(() => hours = value);
                      }
                    },
                    child: Text(
                      hours == 0 ? '不过期' : '$hours 小时',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                PressMotion(
                  child: Tooltip(
                    message: '保存状态',
                    child: FilledButton(
                      style: compact
                          ? FilledButton.styleFrom(
                              minimumSize: const Size(36, 36),
                              padding: EdgeInsets.zero,
                            )
                          : null,
                      onPressed: () {
                        if (detail.text.trim().isEmpty ||
                            emoji.text.trim().isEmpty) {
                          return;
                        }
                        Navigator.pop(dialog, true);
                      },
                      child: compact
                          ? const Icon(Icons.check)
                          : const Text('保存状态'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (context.mounted && accepted == true) {
      await model.saveStatus(emoji.text.trim(), detail.text.trim(), hours);
    }
  } finally {
    // Dialog content may still be mounted for its exit transition.
    Future<void>.delayed(TwoMotion.exit, () {
      emoji.dispose();
      detail.dispose();
    });
  }
}

class _Settings extends StatelessWidget {
  const _Settings({required this.model});

  final TwoController model;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(
        20,
      ).add(EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)),
      children: [
        TwoPreferences(model: model),
        Text('账号', style: Theme.of(context).textTheme.titleLarge),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(model.user?.get<String>('email') ?? ''),
        ),
        const Divider(),
        const SizedBox(height: 16),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('清空 AI 对话'),
          onTap: () => resetAi(context, model),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('手动同步'),
          onTap: model.refresh,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('解除绑定'),
          onTap: model.busy ? null : () => _close(context),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('退出登录'),
          onTap: model.busy ? null : model.signOut,
        ),
      ],
    );
  }

  Future<void> _close(BuildContext context) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('解除绑定？'),
        content: const Text('两人都将失去旧空间和聊天记录的访问权限。再次绑定会创建新空间。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('解除绑定'),
          ),
        ],
      ),
    );
    if (context.mounted && accepted == true) await model.closeSpace();
  }
}
