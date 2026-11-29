import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:two_probe/attachment_io.dart' as attachments;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  test('voice files stage, stream, release, and guard private paths', () async {
    final root = await Directory.systemTemp.createTemp('two-voice-io-check-');
    final support = Directory('${root.path}/support')..createSync();
    final temporary = Directory('${root.path}/temporary')..createSync();
    const platform = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platform, (call) async {
          return call.method == 'getApplicationSupportDirectory'
              ? support.path
              : temporary.path;
        });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const bytes = [1, 8, 5, 3, 2, 0];
    server.listen((request) async {
      request.response.statusCode = request.uri.path == '/good' ? 200 : 404;
      if (request.response.statusCode == 200) {
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
      }
      await request.response.close();
    });
    try {
      final path = await attachments.voiceRecordingPath('voice-check', 'm4a');
      await File(path).writeAsBytes(bytes);
      await expectLater(
        attachments.stageVoiceRecording('voice-check', path, 'm4a'),
        throwsStateError,
      );
      await File(path).writeAsBytes(List<int>.filled(300, 1));
      final row = await attachments.stageVoiceRecording(
        'voice-check',
        path,
        'm4a',
      );
      expect(row['attachment_name'], 'voice-check.m4a');
      expect(row['attachment_path'], path);
      await attachments.discardVoiceRecording(path);
      expect(await File(path).exists(), isFalse);
      await expectLater(
        attachments.stageVoiceRecording('voice-check', path, 'm4a'),
        throwsStateError,
      );
      await expectLater(
        attachments.voiceRecordingPath('voice-check', '../wav'),
        throwsArgumentError,
      );
      final unrelated = File('${support.path}/unrelated.txt');
      await unrelated.writeAsString('keep');
      await attachments.discardVoiceRecording(
        '${support.path}/attachments/../unrelated.txt',
      );
      expect(await unrelated.readAsString(), 'keep');
      final url = Uri.parse('http://127.0.0.1:${server.port}/good');
      final playback = await attachments.voicePlaybackSource(
        url,
        'owner',
        'space',
        'voice-check',
        'wav',
      );
      expect(await File(playback).readAsBytes(), bytes);
      expect(playback.endsWith('/owner/space/voice-check.wav'), isTrue);
      await attachments.releaseVoicePlayback(playback);
      expect(await File(playback).exists(), isFalse);
      await attachments.releaseVoicePlayback(unrelated.path);
      expect(await unrelated.exists(), isTrue);
      await expectLater(
        attachments.voicePlaybackSource(
          url.replace(path: '/missing'),
          'owner',
          'space',
          'voice-check',
          'wav',
        ),
        throwsStateError,
      );
      expect(await File(playback).exists(), isFalse);
    } finally {
      await server.close(force: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform, null);
      if (!root.absolute.uri.toString().startsWith(
            Directory.systemTemp.absolute.uri.toString(),
          ) ||
          !root.path
              .split(Platform.pathSeparator)
              .last
              .startsWith('two-voice-io-check-')) {
        throw StateError('Unsafe test cleanup');
      }
      await root.delete(recursive: true);
    }
  });
}
