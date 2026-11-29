import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'probe_client.dart';

void main() => runApp(const TwoProbeApp());

class TwoProbeApp extends StatelessWidget {
  const TwoProbeApp({super.key});

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xff007aff);
    return MaterialApp(
      title: 'TWO 设备验证',
      theme: ThemeData(colorSchemeSeed: blue),
      darkTheme: ThemeData(colorSchemeSeed: blue, brightness: Brightness.dark),
      home: const ProbePage(),
    );
  }
}

class ProbePage extends StatefulWidget {
  const ProbePage({super.key});

  @override
  State<ProbePage> createState() => _ProbePageState();
}

class _ProbePageState extends State<ProbePage> {
  static const _channel = MethodChannel('two/device');
  static const _client = ProbeClient();

  late final _device = _readDevice();
  bool _busy = false;
  String? _status;
  ProbeMessage? _message;

  Future<({bool isWatch, String details})> _readDevice() async {
    try {
      final info = await _channel.invokeMapMethod<String, Object?>(
        'getDeviceInfo',
      );
      final isRound = info?['isRound'] == true;
      final reportsWatch = info?['isWatch'] == true;
      final isWatch = isRound || reportsWatch;
      final details =
          '${info?['model']} · API ${info?['api']}\n${info?['abis']}';
      debugPrint('TWO watchFeature=$reportsWatch round=$isRound $details');
      return (isWatch: isWatch, details: details);
    } on PlatformException catch (error) {
      debugPrint('TWO Android device info error: ${error.code}');
      return (isWatch: false, details: '读取 Android 设备信息失败');
    } on MissingPluginException {
      return (isWatch: false, details: 'Android 设备信息不可用');
    }
  }

  Future<void> _exchange({required bool send}) async {
    setState(() {
      _busy = true;
      _status = send ? '正在发送…' : '正在读取…';
      _message = null;
    });

    ProbeMessage? message;
    String status;
    try {
      message = await _client.exchange(send: send);
      status = message == null ? '还没有测试消息' : (send ? '已发送' : '已读取');
    } on ProbeFailure catch (error) {
      status = error.message;
    } on TimeoutException {
      status = '请求超时，请检查网络后重试';
    } on HandshakeException {
      status = 'HTTPS 握手失败';
    } on SocketException {
      status = '无法连接测试接口，请检查网络';
    } on FormatException {
      status = '测试接口返回了无法识别的数据';
    } on HttpException {
      status = 'HTTPS 请求失败，请重试';
    }
    debugPrint('TWO ${send ? 'POST' : 'GET'} $status');
    if (!mounted) return;
    setState(() {
      _message = message;
      _status = status;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder(
          future: _device,
          builder: (context, snapshot) {
            final device = snapshot.data;
            if (device == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return LayoutBuilder(
              builder: (context, constraints) {
                final watch = device.isWatch;
                final padding = watch
                    ? EdgeInsets.symmetric(
                        horizontal: constraints.maxWidth * .16,
                        vertical: constraints.maxHeight * .16,
                      )
                    : const EdgeInsets.all(24);
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Padding(
                      padding: padding,
                      child: SingleChildScrollView(
                        child: SizedBox(
                          width: math.min(
                            constraints.maxWidth - padding.horizontal,
                            480 - padding.horizontal,
                          ),
                          child: Column(
                            crossAxisAlignment: watch
                                ? CrossAxisAlignment.center
                                : CrossAxisAlignment.start,
                            children: [
                              Text(
                                watch ? '手表布局' : 'TWO 设备验证 · 手机布局',
                                style: watch
                                    ? Theme.of(context).textTheme.titleMedium
                                    : Theme.of(context).textTheme.headlineSmall,
                                textAlign: watch ? TextAlign.center : null,
                              ),
                              SizedBox(height: watch ? 8 : 16),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => _exchange(send: watch),
                                child: Text(watch ? '发送测试消息' : '读取测试消息'),
                              ),
                              if (_status case final status?)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(status),
                                  ),
                                ),
                              if (_message case final message?) ...[
                                Text(message.text),
                                SelectableText(
                                  message.id,
                                  textAlign: watch ? TextAlign.center : null,
                                ),
                              ],
                              const SizedBox(height: 8),
                              Text(
                                device.details,
                                style: Theme.of(context).textTheme.bodySmall,
                                textAlign: watch ? TextAlign.center : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
