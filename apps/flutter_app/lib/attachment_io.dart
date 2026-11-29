import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pocketbase/pocketbase.dart';

bool voiceAacContainerSupported() => true;

Future<bool> voicePermission({bool request = false}) async => false;

Future<void> setVoiceAwake(bool enabled) async {
  try {
    await const MethodChannel('two/device').invokeMethod('voiceAwake', enabled);
  } catch (_) {}
}

Future<String> voiceRecordingPath(String id, String extension) async {
  if (!const ['m4a', 'wav'].contains(extension)) {
    throw ArgumentError.value(extension, 'extension');
  }
  final directory = Directory(
    '${(await getApplicationSupportDirectory()).path}/attachments',
  );
  await directory.create(recursive: true);
  return '${directory.path}/$id.$extension';
}

Future<Map<String, dynamic>> stageVoiceRecording(
  String id,
  String path,
  String extension,
) async {
  final file = File(path);
  if (!await file.exists() || await file.length() < 256) {
    throw StateError('录音文件没有有效音频，请重试');
  }
  return {
    'attachment_id': id,
    'attachment_name': '$id.$extension',
    'attachment_path': path,
  };
}

Future<void> discardVoiceRecording(String path) async {
  final directory = Directory(
    '${(await getApplicationSupportDirectory()).path}/attachments',
  ).absolute.uri;
  final file = File(path).absolute;
  if (!file.uri.normalizePath().toString().startsWith(directory.toString())) {
    return;
  }
  if (await file.exists()) await file.delete();
}

Future<String> voicePlaybackSource(
  Uri source,
  String owner,
  String space,
  String id,
  String extension,
) async {
  if (!const ['m4a', 'wav'].contains(extension)) {
    throw ArgumentError.value(extension, 'extension');
  }
  final directory = Directory(
    '${(await getTemporaryDirectory()).path}/voice/$owner/$space',
  );
  await directory.create(recursive: true);
  final file = File('${directory.path}/$id.$extension');
  final client = http.Client();
  try {
    final response = await client.send(http.Request('GET', source));
    if (response.statusCode != 200) throw StateError('语音未能加载，请重试');
    await response.stream.pipe(file.openWrite());
    return file.path;
  } catch (_) {
    if (await file.exists()) await file.delete();
    rethrow;
  } finally {
    client.close();
  }
}

Future<void> releaseVoicePlayback(String path) async {
  final directory = Directory(
    '${(await getTemporaryDirectory()).path}/voice',
  ).absolute.uri;
  final file = File(path).absolute;
  if (!file.uri.normalizePath().toString().startsWith(directory.toString())) {
    return;
  }
  if (await file.exists()) await file.delete();
}

Future<Map<String, dynamic>?> pickAttachment(String id) async {
  final file = await FilePicker.pickFile(type: FileType.any);
  if (file == null) return null;
  final directory = Directory(
    '${(await getApplicationSupportDirectory()).path}/attachments',
  );
  await directory.create(recursive: true);
  final target = File('${directory.path}/$id');
  try {
    await file.readAsByteStream().cast<List<int>>().pipe(target.openWrite());
    return {
      'attachment_id': id,
      'attachment_name': file.name,
      'attachment_path': target.path,
    };
  } catch (_) {
    if (await target.exists()) await target.delete();
    rethrow;
  }
}

Future<Map<String, dynamic>> uploadAttachment(
  PocketBase api,
  Map<String, dynamic> item,
) async => api.send<Map<String, dynamic>>(
  '/api/two/messages',
  method: 'POST',
  body: {
    for (final key in [
      'space',
      'client_message_id',
      'kind',
      'body',
      'reply_to',
      'sent_at',
      'chat_epoch',
      'voice_duration_ms',
      'voice_waveform',
    ])
      if (item[key] != null)
        key: key == 'voice_waveform' && item[key] is! String
            ? jsonEncode(item[key])
            : item[key],
  },
  files: [
    await http.MultipartFile.fromPath(
      'attachment',
      item['attachment_path'] as String,
      filename: item['attachment_name'] as String,
    ),
  ],
);

Future<void> removeAttachment(Map<String, dynamic> item) async {
  final path = item['attachment_path'] as String?;
  if (path == null) return;
  final directory =
      '${(await getApplicationSupportDirectory()).path}/attachments/';
  if (!path.startsWith(directory)) return;
  final file = File(path);
  if (await file.exists()) await file.delete();
}

Future<bool> saveAttachment(
  Future<Uri> Function() source,
  String name, {
  Future<String?> Function()? selectDirectory,
}) async {
  const channel = MethodChannel('two/device');
  if (Platform.isAndroid) {
    String? destination;
    String? directory;
    try {
      destination = await channel.invokeMethod<String>(
        'chooseAttachmentDestination',
        {'name': name},
      );
    } on PlatformException catch (error) {
      if (error.code != 'file_picker_unavailable' || selectDirectory == null) {
        rethrow;
      }
      directory = await selectDirectory();
    }
    if (destination == null && directory == null) return false;
    try {
      final url = await source();
      return await channel.invokeMethod<bool>('saveAttachment', {
            'url': url.toString(),
            'name': name,
            'destination': ?destination,
            'directory': ?directory,
          }) ??
          false;
    } catch (_) {
      if (destination != null) {
        await channel.invokeMethod<void>('discardAttachmentDestination');
      }
      rethrow;
    }
  }
  if (Platform.isIOS) {
    final url = await source();
    return await channel.invokeMethod<bool>('saveAttachment', {
          'url': url.toString(),
          'name': name,
        }) ??
        false;
  }
  throw UnsupportedError('当前平台尚未提供下载入口');
}
