import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:two_probe/two_controller.dart';

const _owner = 'aaaaaaaaaaaaaaa';
const _space = 'bbbbbbbbbbbbbbb';
const _token = 'eyJhbGciOiJIUzI1NiJ9.eyJleHAiOjQwNzA5MDg4MDB9.fixture';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reset replaces loaded history and drops an old offline outbox before sending',
    () async {
      final old = _queued('old-pending', epoch: 1);
      FlutterSecureStorage.setMockInitialValues({
        'two.epoch.$_owner/$_space': '1',
        'two.outbox.$_owner.old-pending': jsonEncode(old),
      });
      final fixture = _ChatServer()
        ..epoch = 1
        ..items = [_message('old-message', 'old history')];
      final controller = fixture.controller();
      addTearDown(controller.dispose);
      await controller.refresh();
      expect(controller.messages.single.get<String>('body'), 'old history');
      expect(controller.pending.single['client_message_id'], 'old-pending');
      expect(fixture.posts, isNotEmpty);

      fixture
        ..epoch = 2
        ..revision = fixture.revision + 1
        ..items = [_message('new-message', 'after clear')];
      fixture.events.clear();
      fixture.posts.clear();
      await controller.refresh();

      expect(controller.chatEpoch, 2);
      expect(controller.messages.map((row) => row.id), ['new-message']);
      expect(controller.pending, isEmpty);
      expect(fixture.posts, isEmpty);
      expect(fixture.events, ['user', 'chat:2']);
      expect(
        await const FlutterSecureStorage().read(
          key: 'two.outbox.$_owner.old-pending',
        ),
        isNull,
      );
    },
  );

  test(
    'first sync to a cleared space removes both legacy and epoch-zero queued messages',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        'two.outbox.$_owner.legacy': jsonEncode(_queued('legacy')),
        'two.outbox.$_owner.zero': jsonEncode(_queued('zero', epoch: 0)),
      });
      final fixture = _ChatServer()
        ..epoch = 4
        ..items = [_message('current', 'current history')];
      final controller = fixture.controller();
      addTearDown(controller.dispose);
      await controller.refresh();

      expect(controller.chatEpoch, 4);
      expect(controller.messages.single.id, 'current');
      expect(controller.pending, isEmpty);
      expect(fixture.posts, isEmpty);
      expect(fixture.events, ['user', 'chat:4']);
      final saved = await const FlutterSecureStorage().readAll();
      expect(saved.keys.where((key) => key.startsWith('two.outbox.')), isEmpty);
      expect(saved['two.epoch.$_owner/$_space'], '4');
    },
  );

  for (final kind in ['text', 'voice']) {
    test(
      '$kind preserves its original sent_at and ID through failed uploads and retry',
      () async {
        FlutterSecureStorage.setMockInitialValues({});
        Directory? files;
        if (kind == 'voice') {
          files = await Directory.systemTemp.createTemp('two-sync-test-');
          Directory('${files.path}/attachments').createSync();
          File(
            '${files.path}/attachments/voice.m4a',
          ).writeAsBytesSync([0, 1, 2, 3]);
          const channel = MethodChannel('plugins.flutter.io/path_provider');
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (_) async => files!.path);
          addTearDown(() {
            messenger.setMockMethodCallHandler(channel, null);
            assert(
              files!.absolute.path.startsWith(
                Directory.systemTemp.absolute.path,
              ),
            );
            assert(files!.path.contains('two-sync-test-'));
            files!.deleteSync(recursive: true);
          });
        }
        final fixture = _ChatServer();
        final controller = fixture.controller();
        addTearDown(controller.dispose);
        await controller.refresh();
        fixture.events.clear();
        final accepted = await controller.send(
          kind,
          kind == 'voice' ? '[语音]' : 'offline message',
          attachment: kind == 'voice'
              ? {
                  'attachment_id': 'voice-request',
                  'attachment_name': 'voice.m4a',
                  'attachment_path': '${files!.path}/attachments/voice.m4a',
                  'voice_duration_ms': 1500,
                  'voice_waveform': '[0.2,0.5]',
                }
              : null,
        );
        expect(accepted, isTrue);
        await controller.refresh();
        expect(controller.pending, hasLength(1));
        final queued = Map<String, dynamic>.from(controller.pending.single);
        final sentAt = queued['sent_at'] as String;
        final requestId = queued['client_message_id'] as String;
        expect(DateTime.tryParse(sentAt), isNotNull);
        expect(fixture.posts.length, greaterThanOrEqualTo(2));

        fixture.rejectSends = false;
        await controller.retry(requestId);

        expect(controller.pending, isEmpty, reason: fixture.posts.toString());
        expect(controller.messages.single.get<String>('sent_at'), sentAt);
        for (final attempt in fixture.posts) {
          expect(attempt['sent_at'], sentAt);
          expect(attempt['client_message_id'], requestId);
          expect('${attempt['chat_epoch']}', '0');
        }
        for (var i = 0; i < fixture.events.length; i++) {
          if (fixture.events[i] == 'post') {
            expect(fixture.events[i - 1], 'chat:0');
          }
        }
      },
    );
  }
}

Map<String, dynamic> _queued(String id, {int? epoch}) => {
  'space': _space,
  'client_message_id': id,
  'kind': 'text',
  'body': 'queued before clearing',
  'queued_at': 1000000,
  'sent_at': '2026-11-01T01:02:03.000Z',
  'chat_epoch': ?epoch,
};

Map<String, dynamic> _message(String id, String body) => {
  'id': id,
  'space': _space,
  'sender': _owner,
  'kind': 'text',
  'body': body,
  'created': '2026-11-28 00:00:00.000Z',
};

class _ChatServer {
  int epoch = 0;
  int revision = 10;
  bool rejectSends = true;
  List<Map<String, dynamic>> items = [];
  final posts = <Map<String, dynamic>>[];
  final events = <String>[];

  TwoController controller() {
    final api = _FixtureApi(MockClient(_respond));
    api.authStore.save(
      _token,
      RecordModel.fromJson({'id': _owner, 'space': _space}),
    );
    return _Controller(api, const FlutterSecureStorage());
  }

  Future<http.Response> _respond(http.Request request) async {
    final path = request.url.path;
    if (path == '/api/collections/users/records/$_owner') {
      events.add('user');
      return _json({'id': _owner, 'collectionName': 'users', 'space': _space});
    }
    if (path == '/api/two/chat') {
      events.add('chat:$epoch');
      final requested = int.tryParse(
        request.url.queryParameters['epoch'] ?? '',
      );
      return _json({
        'space': _space,
        'epoch': epoch,
        'reset': requested != null && requested != epoch,
        'revision': revision,
        'items': items,
        'more': false,
        'read': '',
        'partnerRead': '',
        'unread': 0,
        'preview': '',
        'statuses': <Object>[],
        'features': {'actions': <Object>[]},
      });
    }
    if (path == '/api/two/messages') {
      events.add('post');
      final Map<String, dynamic> body;
      if (request.headers['content-type']?.startsWith('multipart/form-data') ==
          true) {
        final payload = RegExp(
          r'name="@jsonPayload"[\s\S]*?\r\n\r\n([^\r\n]+)',
        ).firstMatch(request.body)!.group(1)!;
        body = Map<String, dynamic>.from(jsonDecode(payload) as Map);
      } else {
        body = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
      }
      posts.add(body);
      if (rejectSends) return _json({'message': 'temporary failure'}, 503);
      return _json({
        ..._message('server-message', body['body'] as String),
        ...body,
      }, 201);
    }
    throw StateError('Unexpected fixture request: ${request.method} $path');
  }

  http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );
}

class _Controller extends TwoController {
  _Controller(super.api, super.storage);
  @override
  bool get supportsDeviceNotifications => false;
}

class _FixtureApi extends PocketBase {
  _FixtureApi(http.Client client)
    : super('https://two.test', httpClientFactory: () => client);
  late final _events = _NoRealtime(this);
  @override
  RealtimeService get realtime => _events;
}

// SSE is unrelated to these HTTP reconciliation tests and opens no connection.
class _NoRealtime extends RealtimeService {
  _NoRealtime(super.client);
  @override
  Future<UnsubscribeFunc> subscribe(
    String topic,
    SubscriptionFunc listener, {
    String? expand,
    String? filter,
    String? fields,
    Map<String, dynamic> query = const {},
    Map<String, String> headers = const {},
  }) async => () async {};
  @override
  Future<void> unsubscribe([String topic = '']) async {}
}
