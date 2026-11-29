import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'two_controller.dart';
import 'two_motion.dart';

String get _permissionHelp =>
    kIsWeb ? '请在浏览器站点设置中允许通知' : '请在系统的 TWO 通知设置中允许新消息';

Future<void> promptMessageNotifications(
  BuildContext context,
  TwoController model,
) => TwoMotion.picker<void>(
  context,
  title: '消息通知',
  builder: (dialog) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        model.usesIOSNotifications ? '允许 TWO 在 iOS 后台刷新时提醒新消息？' : '接收对方的新消息提醒？',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: () async {
          final allowed = model.setNotifications(true);
          Navigator.pop(dialog);
          if (!await allowed && context.mounted) {
            TwoMotion.toast(context, _permissionHelp, error: true);
          }
        },
        child: const Text('开启通知'),
      ),
      TextButton(
        onPressed: () {
          model.setNotifications(false);
          Navigator.pop(dialog);
        },
        child: const Text('暂不开启'),
      ),
    ],
  ),
);

class TwoPreferences extends StatefulWidget {
  const TwoPreferences({super.key, required this.model});
  final TwoController model;
  @override
  State<TwoPreferences> createState() => _TwoPreferencesState();
}

class _TwoPreferencesState extends State<TwoPreferences> {
  late final package = PackageInfo.fromPlatform();
  Map<String, dynamic>? values;
  bool saving = false;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await widget.model.featureRequest('preferences');
      if (mounted) {
        setState(() {
          values = result;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> email(bool value) async {
    setState(() => saving = true);
    try {
      final result = await widget.model.featureRequest(
        'preferences',
        body: {'email': value},
      );
      if (mounted) {
        setState(() => values = result);
        TwoMotion.toast(context, '邮件通知已${value ? '开启' : '关闭'}');
      }
    } catch (_) {
      if (mounted) TwoMotion.toast(context, '设置失败，请重试', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> username() async {
    final input = TextEditingController(
      text: widget.model.user?.get<String>('username') ?? '',
    );
    var pending = false;
    String? error;
    try {
      await TwoMotion.picker<void>(
        context,
        title: '登录用户名',
        editor: true,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, update) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: input,
                autofocus: true,
                maxLength: 32,
                autocorrect: false,
                textCapitalization: TextCapitalization.none,
                decoration: InputDecoration(
                  hintText: '3–32 位字母、数字或下划线',
                  errorText: error,
                ),
              ),
              const SizedBox(height: 8),
              const Text('设置后可用用户名或邮箱登录。'),
              const SizedBox(height: 8),
              PressMotion(
                enabled: !pending,
                child: FilledButton(
                  onPressed: pending
                      ? null
                      : () async {
                          final value = input.text.trim().toLowerCase();
                          if (!RegExp(
                            r'^(?=.*[a-z])[a-z0-9_]{3,32}$',
                          ).hasMatch(value)) {
                            update(() => error = '需含字母，仅限 3–32 位字母、数字、下划线');
                            return;
                          }
                          update(() {
                            pending = true;
                            error = null;
                          });
                          try {
                            await widget.model.setUsername(value);
                            if (dialog.mounted) Navigator.pop(dialog);
                            if (mounted) TwoMotion.toast(context, '登录用户名已保存');
                          } catch (_) {
                            if (dialog.mounted) {
                              update(() {
                                pending = false;
                                error = '保存失败，该用户名可能已被使用';
                              });
                            }
                          }
                        },
                  child: Text(pending ? '保存中' : '保存'),
                ),
              ),
            ],
          ),
        ),
      );
    } finally {
      Future<void>.delayed(TwoMotion.exit, input.dispose);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('登录用户名'),
          subtitle: Text(
            widget.model.user?.get<String>('username').isNotEmpty == true
                ? widget.model.user!.get<String>('username')
                : '未设置',
          ),
          trailing: const Icon(Icons.edit_outlined, size: 20),
          onTap: username,
        ),
        FutureBuilder<PackageInfo>(
          future: package,
          builder: (context, snapshot) => ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('版本'),
            subtitle: Text(
              snapshot.hasData
                  ? '${snapshot.data!.version} (${snapshot.data!.buildNumber})'
                  : snapshot.hasError
                  ? '版本暂时无法读取'
                  : '正在读取版本',
            ),
          ),
        ),
        if (widget.model.supportsDeviceNotifications) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('消息通知'),
            subtitle: Text(
              widget.model.notificationsEnabled &&
                      !widget.model.notificationReady
                  ? _permissionHelp
                  : kIsWeb
                  ? '网页打开时接收提醒'
                  : widget.model.usesIOSNotifications
                  ? '随 iOS 后台刷新检查，提醒可能延迟'
                  : '接收对方的新消息',
            ),
            value: widget.model.notificationsEnabled,
            onChanged: (value) async {
              if (!await widget.model.setNotifications(value) &&
                  context.mounted) {
                TwoMotion.toast(context, _permissionHelp, error: true);
              }
            },
          ),
          TextButton(
            onPressed: () async {
              final ok = await widget.model.testNotifications();
              if (context.mounted) {
                TwoMotion.toast(
                  context,
                  ok ? '已发出测试通知' : _permissionHelp,
                  error: !ok,
                );
              }
            },
            child: const Text('测试通知'),
          ),
        ],
        if (values != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('邮件通知'),
            subtitle: Text(
              values!['emailAvailable'] == true
                  ? '对方停止发送满两分钟后，汇总发送到本账号邮箱'
                  : '邮件服务尚未配置',
            ),
            value: values!['email'] == true,
            onChanged: saving || values!['emailAvailable'] != true
                ? null
                : email,
          )
        else if (failed)
          TextButton(onPressed: load, child: const Text('重试加载通知设置'))
        else
          const LoadingContent(label: '读取邮件设置'),
        Text('界面缩放 ${(widget.model.uiScale * 100).round()}%'),
        Slider(
          value: widget.model.uiScale,
          min: .8,
          max: 1.2,
          divisions: 8,
          label: '${(widget.model.uiScale * 100).round()}%',
          onChanged: widget.model.previewScale,
          onChangeEnd: widget.model.saveScale,
        ),
        TextButton(
          onPressed: () {
            widget.model.previewScale(1);
            widget.model.saveScale(1);
          },
          child: const Text('恢复默认大小'),
        ),
      ],
    ),
  );
}

class TwoScale extends StatelessWidget {
  const TwoScale({super.key, required this.model, required this.child});
  final TwoController model;
  final Widget child;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    child: child,
    builder: (context, child) {
      final scale = model.uiScale;
      final media = MediaQuery.of(context);
      return OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: media.size.width / scale,
        maxWidth: media.size.width / scale,
        minHeight: media.size.height / scale,
        maxHeight: media.size.height / scale,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          child: MediaQuery(
            data: media.copyWith(
              size: media.size / scale,
              devicePixelRatio: media.devicePixelRatio * scale,
              padding: media.padding / scale,
              viewPadding: media.viewPadding / scale,
              viewInsets: media.viewInsets / scale,
              systemGestureInsets: media.systemGestureInsets / scale,
            ),
            child: child!,
          ),
        ),
      );
    },
  );
}
