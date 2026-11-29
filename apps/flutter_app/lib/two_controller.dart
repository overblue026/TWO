import 'notifications_native.dart'
    if (dart.library.js_interop) 'notifications_web.dart'
    as notifications;
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:http/http.dart' as http;
import 'attachment_io.dart'
    if (dart.library.js_interop) 'attachment_web.dart'
    as attachments;

const twoApiUrl = String.fromEnvironment(
  'TWO_API_URL',
  defaultValue: 'https://api.two.example.invalid',
);

class QuickAction {
  const QuickAction(this.emoji, this.label, [this.enabled = true]);

  final String emoji;
  final String label;
  final bool enabled;

  Map<String, dynamic> toJson() => {
    'emoji': emoji,
    'label': label,
    'enabled': enabled,
  };
}

const defaultActions = [
  QuickAction('👀', '在干嘛？'),
  QuickAction('🥱', '我好累'),
  QuickAction('🫂', '想要抱抱'),
  QuickAction('💭', '想到你了'),
];

class TwoController extends ChangeNotifier {
  TwoController(this.api, this.storage);

  static Future<TwoController> open() async {
    const storage = FlutterSecureStorage();
    final auth = AsyncAuthStore(
      initial: await storage.read(key: 'two.auth'),
      save: (data) => storage.write(key: 'two.auth', value: data),
      clear: () => storage.delete(key: 'two.auth'),
    );
    final model = TwoController(
      PocketBase(twoApiUrl, authStore: auth),
      storage,
    );
    model.uiScale =
        (double.tryParse(await storage.read(key: 'two.scale') ?? '') ?? 1)
            .clamp(.8, 1.2);
    return model;
  }

  final PocketBase api;
  final FlutterSecureStorage storage;
  final Map<String, RecordModel> _messages = {};
  final Set<String> _unavailable = {};
  List<RecordModel>? _sorted;
  int? _revision;
  int? _chatEpoch;
  int get chatEpoch => _chatEpoch ?? 0;
  String readCursor = '';
  String partnerRead = '';
  String unreadPreview = '';
  int unread = 0;
  bool isAdmin = false;
  bool aiEnabled = false;
  bool aiThinking = false;
  bool aiSearch = false;
  double uiScale = 1;
  bool notificationsEnabled = false;
  bool notificationReady = false;
  bool offerNotifications = false;
  bool get usesIOSNotifications =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get supportsDeviceNotifications =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      usesIOSNotifications;
  String _notificationOwner = '';
  String _notificationSession = '';
  bool _settingNotifications = false;

  void previewScale(double value) {
    uiScale = value.clamp(.8, 1.2);
    _notify();
  }

  Future<void> saveScale(double value) async {
    try {
      await storage.write(
        key: 'two.scale',
        value: value.clamp(.8, 1.2).toString(),
      );
    } catch (_) {
      report('缩放保存失败', error: true);
    }
  }

  Future<bool> setNotifications(bool enabled) async {
    if (!supportsDeviceNotifications || _settingNotifications) return false;
    final owner = userId;
    final room = space;
    if (owner.isEmpty || room.isEmpty) return false;
    _settingNotifications = true;
    final accepted = await notifications
        .configureNotifications(
          enabled: enabled,
          request: true,
          url: api.baseURL,
          token: api.authStore.token,
          space: room,
          read: readCursor,
        )
        .whenComplete(() => _settingNotifications = false);
    if (owner != userId || room != space) return false;
    offerNotifications = false;
    notificationsEnabled = enabled;
    notificationReady = enabled && accepted;
    _notificationSession = accepted ? _notificationStamp : '';
    try {
      await storage.write(key: 'two.notifications.$owner', value: '$enabled');
    } catch (_) {}
    _notify();
    return accepted;
  }

  Future<bool> testNotifications() async =>
      await setNotifications(true) && await notifications.testNotification();

  String get _notificationStamp =>
      '$userId/$space/$notificationsEnabled/${api.authStore.token}'
      '${usesIOSNotifications ? '/$readCursor' : ''}';

  Future<void> _syncNotifications() async {
    if (!supportsDeviceNotifications || _settingNotifications) return;
    final owner = userId;
    if (_notificationOwner != owner) {
      _notificationOwner = owner;
      notificationsEnabled = false;
      try {
        final preference = await storage.read(key: 'two.notifications.$owner');
        if (owner != userId) return;
        notificationsEnabled = preference == 'true';
        offerNotifications = preference == null && owner.isNotEmpty;
      } catch (_) {}
      _notify();
    }
    final stamp = _notificationStamp;
    if (_notificationSession == stamp) return;
    _notificationSession = stamp;
    final accepted = await notifications.configureNotifications(
      enabled: notificationsEnabled && space.isNotEmpty,
      request: false,
      url: api.baseURL,
      token: api.authStore.token,
      space: space,
      read: readCursor,
    );
    if (stamp != _notificationStamp) return;
    if (!accepted) _notificationSession = '';
    final ready = accepted && notificationsEnabled && space.isNotEmpty;
    if (notificationReady != ready) {
      notificationReady = ready;
      _notify();
    }
  }

  Future<void> resumeNotifications() {
    _notificationSession = '';
    return _syncNotifications();
  }

  bool loadingOlder = false;
  int feedbackVersion = 0;
  String feedback = '';
  bool feedbackError = false;
  List<QuickAction> _actions = defaultActions;
  var _pending = <Map<String, dynamic>>[];
  Future<void> _tail = Future.value();
  Timer? _poll;
  Timer? _debounce;
  Timer? _expiry;
  String _subscribed = '';
  bool _closed = false;

  bool busy = false;
  bool online = false;
  bool spaceConfirmed = false;
  bool hasMore = false;
  String? notice;
  String? inviteCode;
  String space = '';
  List<RecordModel> statuses = [];

  RecordModel? get user => api.authStore.record;
  String get userId => user?.id ?? '';
  String get _outboxPrefix => 'two.outbox.$userId.';
  Iterable<Map<String, dynamic>> get pending => _pending;
  bool get chatLoaded => _revision != null;
  List<RecordModel> get messages => _sorted ??= _messages.values.toList()
    ..sort((a, b) {
      final byTime = b
          .get<String>('created')
          .compareTo(a.get<String>('created'));
      return byTime != 0 ? byTime : b.id.compareTo(a.id);
    });

  List<QuickAction> get actions => _actions;

  void report(String value, {bool error = false}) {
    feedback = value;
    feedbackError = error;
    feedbackVersion++;
    _notify();
  }

  RecordModel? statusFor({required bool own}) {
    for (final status in statuses) {
      if ((status.get<String>('owner') == userId) != own) continue;
      final expiry = DateTime.tryParse(status.get<String>('expires_at'));
      if (expiry == null || expiry.isAfter(DateTime.now())) return status;
    }
    return null;
  }

  String? messageBody(String id) => _messages[id]?.get<String>('body');

  String quoteFor(RecordModel row) {
    final id = row.get<String>('reply_to');
    if (_unavailable.contains(id)) return '';
    return messageBody(id) ?? row.get<String>('quoted_body');
  }

  void start() {
    if (!api.authStore.isValid) api.authStore.clear();
    if (usesIOSNotifications && userId.isEmpty) unawaited(_syncNotifications());
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      if (user != null) refresh();
    });
    refresh();
  }

  Future<void> _run(Future<void> Function() job, {bool visible = true}) {
    final next = _tail.then((_) async {
      if (_closed) return;
      if (visible) {
        busy = true;
        notice = null;
        _notify();
      }
      try {
        await job();
      } on ClientException catch (error) {
        if (error.statusCode == 0 || error.statusCode >= 500) online = false;
        if (visible) {
          notice ??= switch (error.statusCode) {
            0 => '暂时无法连接，请检查网络。',
            400 => '请求未通过，请检查输入后再试。',
            401 => '登录已失效，请重新登录。',
            404 => '这条记录已无法访问。',
            _ => '操作未完成，请稍后再试。',
          };
        }
      } on TimeoutException {
        online = false;
        if (visible) notice = '连接超时，请检查网络后重试。';
      } catch (_) {
        if (visible) notice = '操作未完成，请稍后再试。';
      } finally {
        busy = false;
        if (visible && space.isNotEmpty && notice != null) {
          report(notice!, error: true);
        } else {
          _notify();
        }
      }
    });
    _tail = next;
    return next;
  }

  Future<void> signIn(String identity, String password) => _run(() async {
    try {
      await api
          .collection('users')
          .authWithPassword(identity.trim().toLowerCase(), password);
    } on ClientException catch (error) {
      if (error.statusCode == 400) notice = '邮箱、用户名或密码不正确。';
      rethrow;
    }
    await _reconcile();
  });

  Future<void> resetPassword(String email) => _run(() async {
    await api.collection('users').requestPasswordReset(email.trim());
    notice = '请求已提交。请查看注册邮箱。';
  });

  Future<void> setUsername(String username) async {
    final owner = userId;
    final result = await featureRequest(
      'profile',
      body: {'username': username.trim().toLowerCase()},
    );
    if (userId != owner || user == null) return;
    api.authStore.save(
      api.authStore.token,
      RecordModel.fromJson({...user!.toJson(), 'username': result['username']}),
    );
    _notify();
  }

  Future<void> signOut() => _run(_clearSession);

  Future<void> issueInvite() => _run(() async {
    final response = await _post('invites', {});
    inviteCode = response['code'] as String;
  });

  Future<void> redeem(String code) => _run(() async {
    try {
      await _post('invites/redeem', {'code': code.trim()});
    } on ClientException catch (error) {
      if (error.statusCode == 400) notice = '邀请码不可用，请重新确认。';
      rethrow;
    }
    await _reconcile();
  });

  Future<void> closeSpace() {
    final current = space;
    return _run(() async {
      await _post('spaces/close', {'space': current});
      await _reconcile();
    });
  }

  Future<void> saveStatus(String emoji, String body, int hours) {
    final current = space;
    return _run(() async {
      await _post('status', {
        'space': current,
        'emoji': emoji,
        'body': body,
        'hours': hours,
      });
      report('状态已保存');
      await _reconcile();
    });
  }

  Future<bool> chatChange(String action, String id, [String? emoji]) async {
    final current = space;
    var saved = false;
    await _run(() async {
      if (current.isEmpty || current != space) return;
      await _post('chat/$action', {
        'space': current,
        'message': id,
        'emoji': ?emoji,
      });
      saved = true;
      if (action == 'recall') report('消息已撤回');
      await _loadMessages();
    }, visible: action != 'read');
    return saved;
  }

  Future<Map<String, dynamic>> featureRequest(
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic> query = const {},
  }) async {
    final scope = (userId, space);
    final request = api.send<dynamic>(
      '/api/two/$path',
      method: body == null ? 'GET' : 'POST',
      query: {
        if (body == null && scope.$2.isNotEmpty) 'space': scope.$2,
        ...query,
      },
      body: body ?? const {},
    );
    final result = path == 'admin/messages/export'
        ? await request
        : await request.timeout(
            Duration(
              seconds: path == 'ai/chat' || path == 'admin/test-ai' ? 100 : 30,
            ),
          );
    if (scope != (userId, space)) throw StateError('Session has changed');
    return result is Map<String, dynamic> ? result : {};
  }

  Future<Map<String, dynamic>> askAi(
    String text, {
    required String requestId,
    bool thinking = false,
    bool search = false,
  }) => featureRequest(
    'ai/chat',
    body: {
      'space': space,
      'text': text,
      'requestId': requestId,
      'thinking': thinking,
      'search': search,
    },
  );

  Future<void> _loadFeatures() async {
    try {
      _applyFeatures(await featureRequest('features'));
    } on ClientException catch (error) {
      if (error.statusCode != 404) rethrow;
    }
  }

  void _applyFeatures(Map result) {
    isAdmin = result['admin'] == true;
    aiEnabled = result['aiEnabled'] == true;
    aiThinking = result['aiThinking'] == true;
    aiSearch = result['aiSearch'] == true;
    unawaited(_syncNotifications());
    final items = result['actions'] as List;
    if (items.length == 4) {
      _actions = [
        for (final item in items)
          QuickAction(item['emoji'] as String, item['label'] as String),
      ];
    }
  }

  Future<bool> send(
    String kind,
    String text, {
    String? replyTo,
    Map<String, dynamic>? attachment,
  }) async {
    final accepted = Completer<bool>();
    final quick = kind == 'quick';
    final body = text.trim();
    final expectedUser = userId;
    final expectedSpace = space;
    final work = _run(() async {
      if (expectedUser.isEmpty ||
          expectedSpace.isEmpty ||
          body.isEmpty ||
          expectedUser != userId ||
          expectedSpace != space) {
        return;
      }
      final item = <String, dynamic>{
        'space': space,
        'client_message_id': attachment?['attachment_id'] ?? newRequestId(),
        'kind': kind,
        'chat_epoch': chatEpoch,
        'body': body,
        'reply_to': ?replyTo,
        'queued_at': DateTime.now().microsecondsSinceEpoch,
        'sent_at': DateTime.now().toUtc().toIso8601String(),
        ...?attachment,
      };
      await _writePending(item);
      _pending = [..._pending, item];
      accepted.complete(true);
      if (quick) {
        report('已加入待发');
      } else {
        _notify();
      }
      try {
        await _reconcile();
      } on ClientException catch (error) {
        if (error.statusCode != 0) rethrow;
        online = false;
      }
    }, visible: quick);
    unawaited(
      work.whenComplete(() {
        if (!accepted.isCompleted) accepted.complete(false);
      }),
    );
    return accepted.future;
  }

  Future<void> retry(String id) => _run(() async {
    for (final item in _pending) {
      if (item['client_message_id'] == id) {
        item['failed'] = false;
        await _writePending(item);
      }
    }
    await _reconcile();
  }, visible: false);

  Future<void> refresh() =>
      _run(_reconcile, visible: user != null && !spaceConfirmed);

  Future<void> olderMessages() => _run(() async {
    if (loadingOlder || !hasMore || messages.isEmpty) return;
    loadingOlder = true;
    _notify();
    try {
      final current = await _confirmSpace();
      if (current.isNotEmpty && messages.isNotEmpty) {
        await _loadMessages(before: messages.last);
      }
    } finally {
      loadingOlder = false;
    }
  }, visible: false);

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final result = await api
        .send<dynamic>('/api/two/$path', method: 'POST', body: body)
        .timeout(const Duration(seconds: 10));
    return result is Map<String, dynamic> ? result : {};
  }

  Future<void> _reconcile() async {
    if (userId.isEmpty) return;
    if (!api.authStore.isValid) {
      await _clearSession();
      return;
    }
    try {
      final current = await _confirmSpace();
      if (current.isNotEmpty) {
        await _loadMessages();
        await _flush();
      } else {
        await _loadFeatures();
      }
      await _subscribe();
    } on ClientException catch (error) {
      if (error.statusCode == 401) await _clearSession();
      if (error.statusCode == 404 && userId.isNotEmpty) await _confirmSpace();
      rethrow;
    }
  }

  Future<String> _confirmSpace() async {
    final started = DateTime.now().microsecondsSinceEpoch;
    final RecordModel fresh;
    try {
      fresh = await api
          .collection('users')
          .getOne(userId)
          .timeout(const Duration(seconds: 8));
    } on ClientException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 404) {
        await _clearSession();
      }
      rethrow;
    }
    final current = fresh.get<String>('space');
    final wasOnline = online;
    online = true;
    final changed = !spaceConfirmed || space != current;
    spaceConfirmed = true;
    if (changed) {
      space = current;
      inviteCode = null;
      _messages.clear();
      _clearChat();
      _pending = [];
      statuses = [];
      hasMore = false;
    }
    api.authStore.save(api.authStore.token, fresh);
    if (changed) _notify();
    if (wasOnline && !changed) return current;
    final saved = await storage.readAll();
    _chatEpoch = int.tryParse(saved['two.epoch.$userId/$current'] ?? '');
    final valid = <Map<String, dynamic>>[];
    for (final entry in saved.entries.where(
      (entry) => entry.key.startsWith(_outboxPrefix),
    )) {
      final item = jsonDecode(entry.value) as Map<String, dynamic>;
      if (current.isNotEmpty && item['space'] == current) {
        valid.add(item);
      } else if ((item['queued_at'] as int) < started) {
        await attachments.removeAttachment(item);
        await storage.delete(key: entry.key);
      }
    }
    _pending = valid
      ..sort(
        (a, b) => (a['queued_at'] as int).compareTo(b['queued_at'] as int),
      );
    return current;
  }

  String _entryKey(Map<String, dynamic> item) =>
      '$_outboxPrefix${item['client_message_id']}';

  Future<void> _writePending(Map<String, dynamic> item) =>
      storage.write(key: _entryKey(item), value: jsonEncode(item));

  Future<void> _flush() async {
    for (final item in _pending.toList()) {
      if (item['failed'] == true) continue;
      item.putIfAbsent(
        'sent_at',
        () => DateTime.fromMicrosecondsSinceEpoch(
          item['queued_at'] as int,
          isUtc: true,
        ).toIso8601String(),
      );
      try {
        final body = {...item}
          ..remove('failed')
          ..remove('queued_at')
          ..remove('attachment_data');
        final encoded = item['attachment_data'] as String?;
        final result =
            item['attachment_path'] != null || item['attachment_blob'] != null
            ? await attachments.uploadAttachment(api, item)
            : encoded == null
            ? await _post('messages', body)
            : await api
                  .send<Map<String, dynamic>>(
                    '/api/two/messages',
                    method: 'POST',
                    body: body,
                    files: [
                      http.MultipartFile.fromBytes(
                        'attachment',
                        base64Decode(encoded),
                        filename: item['body'] as String,
                      ),
                    ],
                  )
                  .timeout(const Duration(minutes: 2));
        final record = RecordModel.fromJson(result);
        if (record.get<String>('kind') != 'reaction') {
          _messages[record.id] = record;
          _sorted = null;
        }
        await storage.delete(key: _entryKey(item));
        await attachments.removeAttachment(item);
        _pending.remove(item);
        if (item['kind'] == 'quick') {
          report('已发送');
        } else {
          _notify();
        }
      } on ClientException catch (error) {
        if (error.statusCode == 409 &&
            '${error.response['message']}'.startsWith('Chat was reset')) {
          await _loadMessages();
          return;
        }
        if (error.statusCode != 400) rethrow;
        await _writePending({...item, 'failed': true});
        item['failed'] = true;
        if (item['kind'] == 'quick') {
          report('发送失败，可重试', error: true);
        } else {
          _notify();
        }
      }
    }
  }

  Future<void> _loadMessages({RecordModel? before}) async {
    final initial = before == null && _revision == null;
    if (before == null) await _syncNotifications();
    Map<String, dynamic> result;
    do {
      result = await featureRequest(
        'chat',
        query: {
          if (before != null) 'before': before.get<String>('cursor'),
          if (before == null && _revision != null) 'since': _revision,
          if (_chatEpoch != null) 'epoch': _chatEpoch,
        },
      ).timeout(const Duration(seconds: 8));
      final items = result['items'] as List;
      if (result['space'] != space) throw StateError('Space has changed');
      final epoch = (result['epoch'] as num?)?.toInt() ?? 0;
      if (result['reset'] == true ||
          (_chatEpoch == null && epoch > 0) ||
          (_chatEpoch != null && _chatEpoch != epoch)) {
        _messages.clear();
        _sorted = null;
        _unavailable.clear();
        hasMore = false;
        for (final item in _pending.toList()) {
          if (item['chat_epoch'] == epoch) continue;
          await attachments.removeAttachment(item);
          await storage.delete(key: _entryKey(item));
          _pending.remove(item);
        }
      }
      _chatEpoch = epoch;
      await storage.write(key: 'two.epoch.$userId/$space', value: '$epoch');
      for (final raw in items) {
        final item = RecordModel.fromJson(
          Map<String, dynamic>.from(raw as Map),
        );
        if (notificationsEnabled &&
            !initial &&
            before == null &&
            !_messages.containsKey(item.id) &&
            item.get<String>('sender') != userId &&
            !item.get<bool>('hidden') &&
            !item.get<bool>('recalled')) {
          unawaited(
            notifications.showMessage(item.id, item.get<String>('body')),
          );
        }
        if (item.get<bool>('hidden')) {
          _messages.remove(item.id);
        } else {
          _messages[item.id] = item;
        }
        if (item.get<bool>('hidden') || item.get<bool>('recalled')) {
          _unavailable.add(item.id);
        } else {
          _unavailable.remove(item.id);
        }
      }
      if (items.isNotEmpty) _sorted = null;
      readCursor = result['read'] as String;
      partnerRead = result['partnerRead'] as String;
      unread = (result['unread'] as num).toInt();
      unreadPreview = result['preview'] as String;
      _applyFeatures(result['features'] as Map);
      _applyStatuses(result['statuses'] as List);
      if (before == null) _revision = (result['revision'] as num).toInt();
      if (before != null || initial) {
        hasMore = result['more'] == true;
        break;
      }
    } while (result['more'] == true);
  }

  void _applyStatuses(List rows) {
    statuses = [
      for (final row in rows)
        RecordModel.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
    _expiry?.cancel();
    final now = DateTime.now();
    final future =
        statuses
            .map((row) => DateTime.tryParse(row.get<String>('expires_at')))
            .whereType<DateTime>()
            .where((date) => date.isAfter(now))
            .toList()
          ..sort();
    if (future.isNotEmpty) {
      _expiry = Timer(future.first.difference(now), _notify);
    }
  }

  void _clearChat() {
    _revision = null;
    _chatEpoch = null;
    _sorted = null;
    _unavailable.clear();
    _expiry?.cancel();
    readCursor = partnerRead = unreadPreview = '';
    unread = 0;
    _actions = defaultActions;
    isAdmin = aiEnabled = false;
    aiThinking = aiSearch = false;
  }

  Future<void> _subscribe() async {
    final current = '$userId/$space';
    if (_subscribed == current) return;
    if (_subscribed.isNotEmpty) await api.realtime.unsubscribe();
    _subscribed = current;
    try {
      const wait = Duration(seconds: 5);
      await api.realtime
          .subscribe('PB_CONNECT', (_) => _schedule())
          .timeout(wait);
      await api
          .collection('users')
          .subscribe(userId, (_) => _schedule())
          .timeout(wait);
      if (space.isNotEmpty) {
        await api
            .collection('spaces')
            .subscribe(space, (_) => _schedule())
            .timeout(wait);
      }
      await api
          .collection('statuses')
          .subscribe('*', (_) => _schedule())
          .timeout(wait);
    } catch (_) {
      _subscribed = '';
      await api.realtime.unsubscribe();
    }
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), refresh);
  }

  Future<void> _clearSession() async {
    _subscribed = '';
    notificationsEnabled = false;
    notificationReady = offerNotifications = false;
    _notificationSession = '';
    _notificationOwner = '';
    if (supportsDeviceNotifications) {
      await notifications.configureNotifications(
        enabled: false,
        request: false,
        url: api.baseURL,
        token: '',
        space: '',
      );
    }
    _debounce?.cancel();
    api.authStore.clear();
    space = '';
    spaceConfirmed = false;
    statuses = [];
    _messages.clear();
    _clearChat();
    _pending = [];
    inviteCode = null;
    online = false;
    await api.realtime.unsubscribe();
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _poll?.cancel();
    _debounce?.cancel();
    _expiry?.cancel();
    unawaited(api.realtime.unsubscribe());
    super.dispose();
  }
}

String newRequestId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
