import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart';
import 'package:pocketbase/pocketbase.dart';

WakeLockSentinel? _voiceWakeLock;
var _voiceWakeGeneration = 0;

bool voiceAacContainerSupported() {
  try {
    return MediaRecorder.isTypeSupported('audio/mp4;codecs=mp4a') ||
        MediaRecorder.isTypeSupported('audio/mp4;codecs=mp4a.40.2');
  } catch (_) {
    return false;
  }
}

Future<bool> voicePermission({bool request = false}) async {
  try {
    final status = await window.navigator.permissions
        .query({'name': 'microphone'}.jsify()! as JSObject)
        .toDart;
    if (status.state == 'granted') return true;
    if (!request) return false;
  } catch (_) {
    if (!request) return false;
  }
  try {
    final stream = await window.navigator.mediaDevices
        .getUserMedia(MediaStreamConstraints(audio: true.toJS))
        .toDart;
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> setVoiceAwake(bool enabled) async {
  final generation = ++_voiceWakeGeneration;
  final previous = _voiceWakeLock;
  _voiceWakeLock = null;
  try {
    await previous?.release().toDart;
    if (!enabled || generation != _voiceWakeGeneration) return;
    final lock = await window.navigator.wakeLock.request('screen').toDart;
    if (generation != _voiceWakeGeneration) {
      await lock.release().toDart;
    } else {
      _voiceWakeLock = lock;
    }
  } catch (_) {}
}

Future<IDBDatabase>? _database;
Future<JSAny?> _request(IDBRequest request) {
  final result = Completer<JSAny?>();
  request.onsuccess = ((Event _) => result.complete(request.result)).toJS;
  request.onerror = ((Event _) => result.completeError(
    StateError('附件本地存储失败'),
  )).toJS;
  return result.future;
}

Future<IDBDatabase> _open() => _database ??= () async {
  final request = window.indexedDB.open('two-attachments', 1);
  request.onupgradeneeded = ((Event _) {
    (request.result as IDBDatabase).createObjectStore('files');
  }).toJS;
  return (await _request(request)) as IDBDatabase;
}();

Future<JSAny?> _file(String id, String operation, [File? file]) async {
  final db = await _open();
  final transaction = db.transaction(
    'files'.toJS,
    operation == 'get' ? 'readonly' : 'readwrite',
  );
  final done = Completer<void>();
  transaction.oncomplete = ((Event _) => done.complete()).toJS;
  transaction.onabort = ((Event _) => done.completeError(
    StateError('附件本地存储失败'),
  )).toJS;
  final store = transaction.objectStore('files');
  final request = switch (operation) {
    'get' => store.get(id.toJS),
    'put' => store.put(file!, id.toJS),
    _ => store.delete(id.toJS),
  };
  final results = await Future.wait<Object?>([_request(request), done.future]);
  return results.first as JSAny?;
}

Future<Map<String, dynamic>?> pickAttachment(String id) async {
  final result = Completer<File?>();
  final input = HTMLInputElement()..type = 'file';
  input.style.display = 'none';
  input.onchange = ((Event _) => result.complete(input.files?.item(0))).toJS;
  input.oncancel = ((Event _) => result.complete(null)).toJS;
  document.body!.append(input);
  input.click();
  try {
    final file = await result.future;
    if (file == null) return null;
    await _file(id, 'put', file);
    return {
      'attachment_id': id,
      'attachment_name': file.name,
      'attachment_blob': id,
    };
  } finally {
    input.remove();
  }
}

Future<String> voiceRecordingPath(String id, String extension) async {
  if (!const ['m4a', 'wav'].contains(extension)) {
    throw ArgumentError.value(extension, 'extension');
  }
  return '$id.$extension';
}

Future<Map<String, dynamic>> stageVoiceRecording(
  String id,
  String path,
  String extension,
) async {
  final response = await window.fetch(path.toJS).toDart;
  if (!response.ok) throw StateError('录音未能保存，请重试');
  final blob = await response.blob().toDart;
  if (blob.size == 0) throw StateError('录音文件为空，请重试');
  final name = '$id.$extension';
  final file = File(
    [blob].toJS,
    name,
    FilePropertyBag(type: extension == 'wav' ? 'audio/wav' : 'audio/mp4'),
  );
  await _file(id, 'put', file);
  URL.revokeObjectURL(path);
  return {'attachment_id': id, 'attachment_name': name, 'attachment_blob': id};
}

Future<void> discardVoiceRecording(String path) async {
  if (path.startsWith('blob:')) URL.revokeObjectURL(path);
}

Future<String> voicePlaybackSource(
  Uri source,
  String owner,
  String space,
  String id,
  String extension,
) async {
  final response = await window.fetch(source.toString().toJS).toDart;
  if (!response.ok) throw StateError('语音未能加载，请重试');
  final blob = await response.blob().toDart;
  return URL.createObjectURL(blob);
}

Future<void> releaseVoicePlayback(String path) => discardVoiceRecording(path);

Future<Map<String, dynamic>> uploadAttachment(
  PocketBase api,
  Map<String, dynamic> item,
) async {
  final file = await _file(item['attachment_blob'] as String, 'get');
  if (file == null) throw StateError('待发附件已被浏览器清理，请重新选择');
  final form = FormData();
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
  ]) {
    final value = item[key];
    if (value != null) {
      form.append(
        key,
        (key == 'voice_waveform' && value is! String
                ? jsonEncode(value)
                : value.toString())
            .toJS,
      );
    }
  }
  form.append('attachment', file, item['attachment_name'] as String);
  final result = Completer<Map<String, dynamic>>();
  final request = XMLHttpRequest()
    ..open('POST', '${api.baseURL}/api/two/messages');
  request.setRequestHeader('Authorization', api.authStore.token);
  request.onload = ((Event _) {
    try {
      final data = Map<String, dynamic>.from(
        jsonDecode(request.responseText) as Map,
      );
      if (request.status < 200 || request.status >= 300) {
        throw ClientException(statusCode: request.status, response: data);
      }
      result.complete(data);
    } catch (error, stack) {
      result.completeError(error, stack);
    }
  }).toJS;
  request.onerror = ((Event _) => result.completeError(
    ClientException(statusCode: 0),
  )).toJS;
  request.send(form);
  return result.future;
}

Future<void> removeAttachment(Map<String, dynamic> item) async {
  final id = item['attachment_blob'] as String?;
  if (id != null) await _file(id, 'delete');
}

Future<bool> saveAttachment(
  Future<Uri> Function() source,
  String name, {
  Future<String?> Function()? selectDirectory,
}) async {
  final url = await source();
  final link = HTMLAnchorElement()
    ..href = url.toString()
    ..download = name;
  document.body!.append(link);
  link.click();
  link.remove();
  return true;
}
