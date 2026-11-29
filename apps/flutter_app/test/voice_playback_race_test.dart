import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:two_probe/two_controller.dart';
import 'package:two_probe/two_voice.dart';

Future<void> waitForFiles(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Timed out waiting for voice cache files');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test(
    'stale A load cannot delete the current A cache after A to B to A',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'two-voice-race-check-',
      );
      const platform = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform, (_) async => root.path);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final arrivals = List.generate(3, (_) => Completer<void>());
      final finish = List.generate(3, (_) => Completer<void>());
      final requested = <String>[];
      server.listen((request) async {
        if (request.uri.path == '/api/files/token') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({'token': 'fixture'}));
          await request.response.close();
          return;
        }
        final index = requested.length;
        requested.add(request.uri.pathSegments.last);
        request.response
          ..headers.contentType = ContentType('audio', 'wav')
          ..bufferOutput = false
          ..contentLength = 2
          ..add([1]);
        await request.response.flush();
        arrivals[index].complete();
        await finish[index].future;
        request.response.add([2]);
        await request.response.close();
      });
      final model = TwoController(
        PocketBase('http://127.0.0.1:${server.port}'),
        const FlutterSecureStorage(),
      );
      model.api.authStore.save(
        'eyJhbGciOiJIUzI1NiJ9.eyJleHAiOjQwNzA5MDg4MDB9.fixture',
        RecordModel.fromJson({'id': 'aaaaaaaaaaaaaaa'}),
      );
      model.space = 'bbbbbbbbbbbbbbb';
      final playback = VoicePlaybackController(model);
      final cache = Directory(
        '${root.path}/voice/${model.userId}/${model.space}',
      );
      List<File> files() =>
          cache.existsSync() ? cache.listSync().whereType<File>().toList() : [];
      RecordModel voice(String id, String name) => RecordModel.fromJson({
        'id': id,
        'collectionId': 'messagescol0001',
        'kind': 'voice',
        'attachment': name,
        'attachment_name': name,
      });
      final a = voice('ccccccccccccccc', 'a.wav');
      final b = voice('ddddddddddddddd', 'b.wav');
      final pending = <Future<void>>[];
      var disposed = false;
      try {
        final firstA = playback.toggle(a);
        pending.add(firstA);
        await arrivals[0].future.timeout(const Duration(seconds: 5));
        await waitForFiles(() => files().length == 1);
        final oldA = files().single;

        pending.add(playback.toggle(b));
        await arrivals[1].future.timeout(const Duration(seconds: 5));
        await waitForFiles(() => files().length == 2);

        pending.add(playback.toggle(a));
        await arrivals[2].future.timeout(const Duration(seconds: 5));
        await waitForFiles(() => files().length == 3);
        expect(requested, ['a.wav', 'b.wav', 'a.wav']);
        final newA = files().singleWhere(
          (file) =>
              file.uri.pathSegments.last.startsWith('${a.id}-') &&
              file.path != oldA.path,
        );
        final pendingB = files().singleWhere(
          (file) => file.uri.pathSegments.last.startsWith('${b.id}-'),
        );

        finish[0].complete();
        await firstA;
        expect(oldA.existsSync(), isFalse);
        expect(newA.existsSync(), isTrue);
        expect(pendingB.existsSync(), isTrue);
        expect(playback.id, a.id);
        expect(playback.loading, isTrue);

        // Complete the remaining downloads only after disposal, before any decoder starts.
        playback.dispose();
        disposed = true;
        finish[1].complete();
        finish[2].complete();
        await Future.wait(pending);
        expect(files(), isEmpty);
        expect(model.notice, isNull);
      } finally {
        if (!disposed) playback.dispose();
        for (final gate in finish) {
          if (!gate.isCompleted) gate.complete();
        }
        await Future.wait(pending);
        await server.close(force: true);
        model.dispose();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(platform, null);
        if (!root.absolute.uri.toString().startsWith(
              Directory.systemTemp.absolute.uri.toString(),
            ) ||
            !root.path
                .split(Platform.pathSeparator)
                .last
                .startsWith('two-voice-race-check-')) {
          throw StateError('Unsafe test cleanup');
        }
        await root.delete(recursive: true);
      }
    },
  );
}
