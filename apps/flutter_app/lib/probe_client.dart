import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

typedef ProbeMessage = ({String id, String text});

class ProbeClient {
  const ProbeClient();

  static final _endpoint = Uri.tryParse(
    const String.fromEnvironment('PROBE_URL'),
  );
  static const _token = String.fromEnvironment('PROBE_TOKEN');
  static const _timeout = Duration(seconds: 12);

  Future<ProbeMessage?> exchange({required bool send}) async {
    final endpoint = _endpoint;
    if (endpoint == null ||
        endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        _token.isEmpty) {
      throw const ProbeFailure('此 APK 尚未配置测试接口');
    }

    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      return await _exchange(client, endpoint, send).timeout(_timeout);
    } finally {
      client.close(force: true);
    }
  }

  Future<ProbeMessage?> _exchange(
    HttpClient client,
    Uri endpoint,
    bool send,
  ) async {
    final method = send ? 'POST' : 'GET';
    final request = await client.openUrl(method, endpoint);
    request.followRedirects = false;
    request.headers.set('X-Two-Probe-Token', _token);
    final response = await request.close();
    debugPrint('TWO $method HTTP ${response.statusCode}');

    if (response.statusCode == HttpStatus.unauthorized) {
      throw const ProbeFailure('测试令牌无效或已过期');
    }
    if (response.statusCode != HttpStatus.ok) {
      throw ProbeFailure('测试接口返回 HTTP ${response.statusCode}');
    }

    final payload = jsonDecode(await response.transform(utf8.decoder).join());
    if (payload is Map<String, dynamic> && payload.containsKey('message')) {
      final message = payload['message'];
      if (!send && message == null) return null;
      if (message case {'id': final String id, 'text': final String text}) {
        debugPrint('TWO $method message_id=$id');
        return (id: id, text: text);
      }
    }
    throw const ProbeFailure('测试接口返回了无法识别的数据');
  }
}

class ProbeFailure implements Exception {
  const ProbeFailure(this.message);

  final String message;
}
