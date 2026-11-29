import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pocketbase/pocketbase.dart';
import 'attachment_io.dart'
    if (dart.library.js_interop) 'attachment_web.dart'
    as attachments;

import 'two_ai_pages.dart';
import 'two_controller.dart';
import 'two_emoji.dart';
import 'two_motion.dart';
import 'two_phone_chrome.dart';
import 'message_time.dart';
import 'image_preview.dart';
import 'attachment_folder_picker.dart';
import 'two_voice.dart';

class ChatPanel extends StatefulWidget {
  const ChatPanel({
    super.key,
    required this.model,
    required this.active,
    this.watch = false,
    this.floating = false,
  });
  final TwoController model;
  final bool active;
  final bool watch;
  final bool floating;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  final composer = TextEditingController();
  final scroll = ScrollController();
  final viewport = GlobalKey();
  final controlsKey = GlobalKey();
  late final playback = VoicePlaybackController(model);
  final bubbles = <String, GlobalKey>{};
  RecordModel? reply;
  Timer? readTimer;
  bool foreground = true;
  bool below = false;
  String leading = '';
  bool loaded = false;
  final entered = <String>{};
  final incoming = <String>{};
  int arrivals = 0;
  String sentCursor = '';
  TwoController get model => widget.model;

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(ChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) unawaited(playback.stop());
  }

  Widget voiceButton() => VoiceRecordButton(
    owner: model.userId,
    space: model.space,
    active: widget.active && !model.busy,
    compact: widget.watch,
    floating: widget.floating,
    controlsKey: controlsKey,
    beforeRecord: playback.stop,
    onRecorded: (file) async {
      final accepted = await model.send(
        'voice',
        '[语音]',
        replyTo: reply?.id,
        attachment: file,
      );
      if (!accepted) {
        await attachments.removeAttachment(file);
        if (mounted) TwoMotion.toast(context, '语音未能加入待发，请重试', error: true);
      } else if (mounted) {
        setState(() => reply = null);
        _latest();
      }
    },
  );

  @override
  void initState() {
    super.initState();
    foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(_scrolled);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) readTimer?.cancel();
    if (foreground) _checkAfterFrame();
  }

  void _scrolled() {
    if (!scroll.hasClients || !widget.active) return;
    final away = scroll.offset > 80;
    if (below != away) {
      setState(() {
        below = away;
        if (!away) arrivals = 0;
      });
    }
    if (scroll.position.extentAfter < 48 &&
        model.hasMore &&
        !model.loadingOlder) {
      unawaited(model.olderMessages());
    }
    _checkAfterFrame();
  }

  Rect? _rect(GlobalKey key) {
    final render = key.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) {
      return null;
    }
    return Rect.fromPoints(
      render.localToGlobal(Offset.zero),
      render.localToGlobal(render.size.bottomRight(Offset.zero)),
    );
  }

  Rect? _visibleViewport() {
    final area = _rect(viewport);
    if (!widget.floating || area == null) return area;
    final controls = _rect(controlsKey);
    if (controls == null || controls.top >= area.bottom) return area;
    if (controls.top <= area.top) return null;
    return Rect.fromLTRB(area.left, area.top, area.right, controls.top);
  }

  void _checkAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !foreground || !widget.active || !model.online) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      final area = _visibleViewport();
      if (area == null) return;
      for (final row in model.messages) {
        final cursor = row.get<String>('cursor');
        if (cursor.isEmpty || cursor.compareTo(model.readCursor) <= 0) break;
        if (row.get<String>('sender') == model.userId ||
            row.get<bool>('recalled')) {
          continue;
        }
        final key = bubbles[_identity(row)];
        final rect = key == null ? null : _rect(key);
        if (rect == null || !rect.overlaps(area)) continue;
        if (cursor == sentCursor) return;
        readTimer?.cancel();
        readTimer = Timer(const Duration(milliseconds: 250), () async {
          if (!mounted ||
              !foreground ||
              !widget.active ||
              ModalRoute.of(context)?.isCurrent == false) {
            return;
          }
          final current = key == null ? null : _rect(key);
          final bounds = _visibleViewport();
          if (current == null || bounds == null || !current.overlaps(bounds)) {
            return;
          }
          sentCursor = cursor;
          await model.chatChange('read', row.id);
          if (!mounted) return;
          if (model.readCursor.compareTo(cursor) < 0) sentCursor = '';
        });
        return;
      }
      readTimer?.cancel();
    });
  }

  void _preservePosition(List<RecordModel> messages) {
    final next = messages.firstOrNull?.id ?? '';
    if (next == leading) return;
    final previous = leading;
    leading = next;
    if (previous.isEmpty || !below || !scroll.hasClients) return;
    final added = messages.indexWhere((item) => item.id == previous);
    if (added > 0) arrivals += added;
    final area = _visibleViewport();
    if (area == null) return;
    for (final message in messages) {
      final key = bubbles[_identity(message)];
      final before = key == null ? null : _rect(key);
      if (key == null || before == null || !before.overlaps(area)) continue;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !scroll.hasClients) return;
        final after = _rect(key);
        if (after == null) return;
        final target = scroll.offset + before.top - after.top;
        scroll.jumpTo(target.clamp(0, scroll.position.maxScrollExtent));
      });
      break;
    }
  }

  Future<void> _send() async {
    if (submitting) return;
    final draft = composer.text;
    final quoted = reply;
    submitting = true;
    final accepted = await model.send('text', draft, replyTo: quoted?.id);
    submitting = false;
    if (!mounted) return;
    if (accepted) {
      if (composer.text == draft) composer.clear();
      setState(() {
        if (reply == quoted) reply = null;
        sendFailed = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _latest();
      });
    } else if (draft.trim().isNotEmpty) {
      setState(() => sendFailed = true);
    }
  }

  void _latest() {
    if (!scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      unawaited(
        scroll.animateTo(0, duration: TwoMotion.page, curve: TwoMotion.curve),
      );
    }
  }

  Future<void> _composeWatch() async {
    final accepted = await TwoMotion.picker<bool>(
      context,
      title: '写消息',
      editor: true,
      builder: (dialog) => DraftInput(
        model: model,
        target: 'message',
        editor: composer,
        hint: '消息',
        compact: true,
        trailing: IconButton.filled(
          tooltip: '发送',
          style: composerActionStyle(context, compact: true),
          onPressed: () => Navigator.pop(dialog, true),
          icon: const Icon(Icons.arrow_upward_rounded, size: 20),
        ),
      ),
    );
    if (mounted && accepted == true) await _send();
  }

  Future<void> _menu(RecordModel row) async {
    final anchor = bubbles[row.id];
    final choice = await TwoMotion.picker<String>(
      context,
      title: '消息操作',
      anchor: anchor == null ? null : _rect(anchor),
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (action, label) in [
            ('reply', '引用'),
            ('react', 'Emoji 回复'),
            if (row.get<String>('sender') == model.userId) ('recall', '撤回'),
          ])
            TextButton(
              onPressed: () => Navigator.pop(menu, action),
              child: Text(label),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'reply') {
      setState(() => reply = row);
      if (widget.watch) unawaited(_composeWatch());
    } else if (choice == 'recall') {
      final okay = await TwoMotion.picker<bool>(
        context,
        title: '撤回消息',
        builder: (dialog) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('撤回这条消息？'),
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('撤回'),
            ),
          ],
        ),
      );
      if (mounted && okay == true) await model.chatChange('recall', row.id);
    } else {
      final owner = model.userId;
      final scope = model.space;
      final recent = await _readRecent(owner);
      if (!mounted || owner != model.userId || scope != model.space) return;
      final mine =
          _reactions(
                row,
              ).where((r) => r['owner'] == owner).firstOrNull?['emoji']
              as String?;
      final emoji = await TwoMotion.picker<String>(
        context,
        title: 'Emoji 回复',
        anchor: anchor == null ? null : _rect(anchor),
        builder: (dialog) =>
            EmojiChoices(recent: recent, selected: mine, compact: widget.watch),
      );
      if (!mounted ||
          emoji == null ||
          owner != model.userId ||
          scope != model.space) {
        return;
      }
      unawaited(HapticFeedback.selectionClick());
      if (await model.chatChange('react', row.id, emoji) &&
          emoji.isNotEmpty &&
          mounted &&
          owner == model.userId) {
        try {
          await model.storage.write(
            key: 'two.emoji.$owner',
            value: jsonEncode({emoji, ...recent}.take(12).toList()),
          );
        } catch (_) {
          // The response is already saved even if local storage is unavailable.
        }
      }
    }
  }

  Future<List<String>> _readRecent(String owner) async {
    try {
      final stored = await model.storage.read(key: 'two.emoji.$owner');
      return stored == null
          ? const []
          : (jsonDecode(stored) as List).whereType<String>().take(12).toList();
    } catch (_) {
      return const [];
    }
  }

  List<Map> _reactions(RecordModel row) =>
      (row.data['reactions'] as List? ?? const []).whereType<Map>().toList();

  String _identity(RecordModel row) {
    final local = row.get<String>('client_message_id');
    return row.get<String>('sender') == model.userId && local.isNotEmpty
        ? local
        : row.id;
  }

  bool sendFailed = false;
  bool submitting = false;
  bool choosingFile = false;
  final savingFiles = <String>{};

  Future<void> _previewImage(RecordModel row) async {
    final room = model.space;
    try {
      final token = await model.api.files.getToken();
      final url = model.api.files.getURL(
        row,
        row.get<String>('attachment'),
        token: token,
      );
      if (!mounted || room != model.space) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder<void>(
          opaque: false,
          transitionDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : TwoMotion.enter,
          reverseTransitionDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : TwoMotion.exit,
          pageBuilder: (_, _, _) => ImagePreview(
            image: Image.network(
              url.toString(),
              fit: BoxFit.contain,
              loadingBuilder: (_, child, progress) => progress == null
                  ? child
                  : const Center(child: CircularProgressIndicator()),
              errorBuilder: (_, _, _) => const Center(
                child: Text(
                  '图片无法显示，请保存后查看',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
          transitionsBuilder: (_, animation, _, child) => FadeTransition(
            opacity: animation.drive(CurveTween(curve: TwoMotion.fade)),
            child: child,
          ),
        ),
      );
    } catch (_) {
      if (mounted) TwoMotion.toast(context, '无法打开图片，请重试', error: true);
    }
  }

  Future<void> _attach() async {
    if (choosingFile) return;
    final owner = model.userId;
    final space = model.space;
    setState(() => choosingFile = true);
    try {
      final file = await attachments.pickAttachment(newRequestId());
      if (!mounted ||
          file == null ||
          owner != model.userId ||
          space != model.space) {
        if (file != null) await attachments.removeAttachment(file);
        return;
      }
      final accepted = await model.send(
        'attachment',
        file['attachment_name'] as String,
        attachment: file,
        replyTo: reply?.id,
      );
      if (!accepted) {
        await attachments.removeAttachment(file);
        throw StateError('Cannot queue attachment');
      }
      if (mounted) setState(() => reply = null);
    } catch (_) {
      if (mounted) {
        TwoMotion.toast(context, '附件未能加入待发，请重试', error: true);
      }
    } finally {
      if (mounted) setState(() => choosingFile = false);
    }
  }

  Future<void> _saveAttachment(RecordModel row) async {
    if (savingFiles.contains(row.id)) return;
    final owner = model.userId;
    final space = model.space;
    setState(() => savingFiles.add(row.id));
    try {
      final saved = await attachments.saveAttachment(
        () async {
          if (!mounted || owner != model.userId || space != model.space) {
            throw StateError('Space changed');
          }
          final token = await model.api.files.getToken();
          if (!mounted || owner != model.userId || space != model.space) {
            throw StateError('Space changed');
          }
          return model.api.files.getURL(
            row,
            row.get<String>('attachment'),
            token: token,
            download: true,
          );
        },
        row.get<String>('attachment_name'),
        selectDirectory: () async {
          if (!mounted) return null;
          return selectAttachmentDirectory(
            context,
            row.get<String>('attachment_name'),
          );
        },
      );
      if (saved && mounted) {
        TwoMotion.toast(context, kIsWeb ? '已开始下载' : '已保存');
      }
    } catch (_) {
      if (mounted) TwoMotion.toast(context, '保存失败，请重试', error: true);
    } finally {
      if (mounted) setState(() => savingFiles.remove(row.id));
    }
  }

  Widget _bubble(RecordModel row, {Map<String, dynamic>? pending}) {
    final queuedAt = pending?['queued_at'] as int?;
    final sentAt = queuedAt != null
        ? DateTime.fromMicrosecondsSinceEpoch(queuedAt)
        : DateTime.tryParse(row.get<String>('sent_at')) ??
              DateTime.tryParse(row.get<String>('created'));
    final mine = row.get<String>('sender') == model.userId;
    final recalled = row.get<bool>('recalled');
    final waiting = pending != null && pending['failed'] != true;
    final failed = pending?['failed'] == true;
    final cursor = row.get<String>('cursor');
    final read =
        mine && cursor.isNotEmpty && model.partnerRead.compareTo(cursor) >= 0;
    final reactions = _reactions(row);
    final groups = <String, int>{};
    for (final item in reactions) {
      final emoji = item['emoji'] as String;
      groups.update(emoji, (count) => count + 1, ifAbsent: () => 1);
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final bubbleWidth =
        MediaQuery.sizeOf(context).width * (widget.watch ? .68 : .78);
    final ownEmoji = reactions
        .where((item) => item['owner'] == model.userId)
        .firstOrNull?['emoji'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        key: bubbles.putIfAbsent(_identity(row), GlobalKey.new),
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: bubbleWidth.clamp(0, 460)),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              CallbackShortcuts(
                bindings: {
                  if (!recalled && pending == null)
                    const SingleActivator(
                      LogicalKeyboardKey.f10,
                      shift: true,
                    ): () =>
                        _menu(row),
                },
                child: BubbleSurface(
                  color: mine
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.surfaceContainerHigh,
                  pending: waiting,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onLongPress: recalled || pending != null
                        ? null
                        : () => _menu(row),
                    onTap: failed ? () => model.retry(_identity(row)) : null,
                    child: Padding(
                      padding: EdgeInsets.all(widget.watch ? 8 : 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (model.quoteFor(row).isNotEmpty)
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                color: colors.surfaceContainer,
                              ),
                              child: Text(
                                model.quoteFor(row),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall,
                              ),
                            ),
                          if (!recalled && row.get<String>('kind') == 'voice')
                            LoadingShimmer(
                              pending: waiting,
                              child: VoiceMessageButton(
                                row: row,
                                playback: playback,
                                pending:
                                    pending != null ||
                                    row.get<bool>('attachment_expired'),
                              ),
                            )
                          else
                            LoadingShimmer(
                              pending: waiting,
                              child: Text(row.get<String>('body')),
                            ),
                          if (row.get<bool>('attachment_expired'))
                            Text('附件已过期', style: theme.textTheme.labelSmall),
                          if (!recalled &&
                              row.get<String>('kind') != 'voice' &&
                              pending == null &&
                              row.get<String>('attachment').isNotEmpty &&
                              !row.get<bool>('attachment_expired'))
                            Wrap(
                              spacing: widget.watch ? 4 : 0,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (RegExp(
                                  r'\.(jpe?g|png|gif|webp|bmp|heic|heif|avif)$',
                                  caseSensitive: false,
                                ).hasMatch(row.get<String>('attachment_name')))
                                  TextButton(
                                    onPressed: () => _previewImage(row),
                                    style: widget.watch
                                        ? TextButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            minimumSize: const Size(48, 48),
                                          )
                                        : null,
                                    child: const Text('预览'),
                                  ),
                                if (widget.watch)
                                  TextButton(
                                    onPressed: savingFiles.contains(row.id)
                                        ? null
                                        : () => _saveAttachment(row),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      minimumSize: const Size(48, 48),
                                    ),
                                    child: Text(
                                      savingFiles.contains(row.id)
                                          ? '保存中'
                                          : '保存',
                                    ),
                                  )
                                else
                                  TextButton.icon(
                                    onPressed: savingFiles.contains(row.id)
                                        ? null
                                        : () => _saveAttachment(row),
                                    icon: const Icon(
                                      Icons.download_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      savingFiles.contains(row.id)
                                          ? '正在保存…'
                                          : '保存',
                                    ),
                                  ),
                              ],
                            ),
                          if (pending != null)
                            Text(
                              failed ? '发送失败 · 轻触重试' : '待发送',
                              style: theme.textTheme.labelSmall,
                            ),
                          AnimatedSwitcher(
                            switchInCurve: TwoMotion.fade,
                            switchOutCurve: TwoMotion.fade,
                            duration: reduce
                                ? const Duration(milliseconds: 80)
                                : TwoMotion.reveal,
                            reverseDuration: reduce
                                ? const Duration(milliseconds: 80)
                                : TwoMotion.conceal,
                            transitionBuilder: (child, motion) {
                              final fade = FadeTransition(
                                opacity: motion,
                                child: child,
                              );
                              return fade;
                            },
                            child: groups.isEmpty
                                ? const SizedBox.shrink()
                                : Wrap(
                                    key: ValueKey(groups.toString()),
                                    spacing: 4,
                                    children: [
                                      for (final entry in groups.entries)
                                        ConstrainedBox(
                                          constraints: BoxConstraints(
                                            minHeight: widget.watch ? 48 : 34,
                                            minWidth: widget.watch ? 48 : 36,
                                          ),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            onTap:
                                                ownEmoji == entry.key &&
                                                    !model.busy
                                                ? () => model.chatChange(
                                                    'react',
                                                    row.id,
                                                    '',
                                                  )
                                                : null,
                                            child: Container(
                                              margin: const EdgeInsets.only(
                                                top: 5,
                                                bottom: 3,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 9,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                color: colors.primary,
                                              ),
                                              child: DefaultTextStyle.merge(
                                                style: TextStyle(
                                                  color: colors.onPrimary,
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    EmojiGlyph(
                                                      emoji: entry.key,
                                                    ),
                                                    if (entry.value > 1)
                                                      Text(' ${entry.value}'),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (sentAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    messageTime(sentAt, DateTime.now()),
                    style: TextStyle(
                      fontSize: widget.watch ? 9 : 10,
                      height: 1.1,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (read && !recalled)
                const Text('已读', style: TextStyle(fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final messages = model.messages;
    final previous = leading;
    if (loaded && previous.isNotEmpty) {
      final additions = messages.indexWhere(
        (message) => message.id == previous,
      );
      if (additions > 0) {
        incoming.addAll(messages.take(additions).map(_identity));
      }
    } else if (loaded && previous.isEmpty && messages.isNotEmpty) {
      incoming.addAll(messages.map(_identity));
    }
    loaded |= model.chatLoaded;
    _preservePosition(messages);
    _checkAfterFrame();
    final pending = model.pending.toList().reversed.toList();
    final pendingIds = pending
        .map((item) => item['client_message_id'] as String)
        .toSet();
    final confirmed = messages
        .where((row) => !pendingIds.contains(_identity(row)))
        .toList();
    final draftReply = reply;
    final safeReply =
        draftReply != null &&
            model.messageBody(draftReply.id) != null &&
            !messages.any(
              (row) => row.id == draftReply.id && row.get<bool>('recalled'),
            )
        ? draftReply
        : null;
    if (reply != safeReply) reply = safeReply;
    Widget history(BuildContext context) => SizedBox.expand(
      key: viewport,
      child: WatchHistoryEdge(
        enabled:
            widget.watch &&
            widget.active &&
            (messages.isNotEmpty || pending.isNotEmpty),
        child: !model.chatLoaded && messages.isEmpty && pending.isEmpty
            ? model.online
                  ? const LoadingContent(label: '正在读取消息')
                  : Center(
                      child: TextButton(
                        onPressed: model.refresh,
                        child: const Text('重试连接'),
                      ),
                    )
            : messages.isEmpty && pending.isEmpty
            ? const Center(child: Text('还没有消息。'))
            : ListView.builder(
                controller: scroll,
                keyboardDismissBehavior:
                    !kIsWeb &&
                        !widget.watch &&
                        (Theme.of(context).platform == TargetPlatform.iOS ||
                            Theme.of(context).platform ==
                                TargetPlatform.android)
                    ? ScrollViewKeyboardDismissBehavior.onDrag
                    : ScrollViewKeyboardDismissBehavior.manual,
                reverse: true,
                findChildIndexCallback: (key) {
                  if (key is! ValueKey<String>) return null;
                  final waiting = pending.indexWhere(
                    (item) => item['client_message_id'] == key.value,
                  );
                  if (waiting >= 0) return waiting;
                  final index = confirmed.indexWhere(
                    (item) => _identity(item) == key.value,
                  );
                  return index < 0 ? null : pending.length + index;
                },
                padding: EdgeInsets.fromLTRB(
                  widget.watch ? 3 : 16,
                  widget.watch ? 4 : 0,
                  widget.watch ? 3 : 16,
                  widget.floating
                      ? MediaQuery.paddingOf(context).bottom
                      : (widget.watch ? 4 : 0),
                ),
                itemCount:
                    pending.length + confirmed.length + (model.hasMore ? 1 : 0),
                itemBuilder: (context, index) {
                  if (index < pending.length) {
                    final item = pending[index];
                    final id = item['client_message_id'] as String;
                    return BubbleArrival(
                      key: ValueKey(id),
                      animate: entered.add(id),
                      child: _bubble(
                        RecordModel.fromJson({
                          ...item,
                          'id': id,
                          'sender': model.userId,
                        }),
                        pending: item,
                      ),
                    );
                  }
                  index -= pending.length;
                  if (index < confirmed.length) {
                    final row = confirmed[index];
                    final id = _identity(row);
                    return BubbleArrival(
                      key: ValueKey(id),
                      animate: incoming.remove(id) && entered.add(id),
                      child: _bubble(row),
                    );
                  }
                  return model.loadingOlder
                      ? const LoadingContent(label: '正在读取历史')
                      : TextButton(
                          onPressed: model.olderMessages,
                          child: const Text('加载更早的消息'),
                        );
                },
              ),
      ),
    );
    final controls = Column(
      key: controlsKey,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (arrivals > 0)
          TextButton(onPressed: _latest, child: Text('$arrivals 条新消息')),
        if (sendFailed)
          Text('未能保存待发消息，请重试', style: Theme.of(context).textTheme.labelSmall),
        if (safeReply != null && !widget.watch)
          Row(
            children: [
              Expanded(
                child: Text(
                  '回复 ${safeReply.get<String>('body')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: '取消回复',
                onPressed: () => setState(() => reply = null),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        if (widget.watch)
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                voiceButton(),
                const SizedBox(width: 6),
                PressMotion(
                  enabled: !model.busy,
                  child: FilledButton(
                    style:
                        composerActionStyle(
                          context,
                          compact: true,
                          width: 72,
                        ).copyWith(
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 10),
                          ),
                          textStyle: const WidgetStatePropertyAll(
                            TextStyle(fontSize: 13),
                          ),
                        ),
                    onPressed: model.busy ? null : _composeWatch,
                    child: const Text('写消息'),
                  ),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: widget.floating
                ? const EdgeInsets.symmetric(vertical: 8)
                : const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: DraftInput(
              model: model,
              target: 'message',
              editor: composer,
              hint: '写消息',
              active: widget.active,
              floating: widget.floating,
              prefix: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  voiceButton(),
                  const SizedBox(width: 8),
                  widget.floating
                      ? ComposerGlass(
                          child: IconButton(
                            tooltip: '发送附件',
                            style: composerActionStyle(context, floating: true),
                            onPressed: choosingFile ? null : _attach,
                            icon: const Icon(Icons.attach_file, size: 20),
                          ),
                        )
                      : IconButton(
                          tooltip: '发送附件',
                          style: composerActionStyle(context),
                          onPressed: choosingFile ? null : _attach,
                          icon: const Icon(Icons.attach_file, size: 20),
                        ),
                ],
              ),
              trailing: PressMotion(
                enabled: !model.busy,
                child: widget.floating
                    ? ComposerGlass(
                        child: IconButton(
                          tooltip: '发送',
                          style: composerActionStyle(context, floating: true),
                          onPressed: model.busy ? null : _send,
                          icon: const Icon(Icons.arrow_upward_rounded),
                        ),
                      )
                    : FilledButton(
                        style: composerActionStyle(context).copyWith(
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 16),
                          ),
                        ),
                        onPressed: model.busy ? null : _send,
                        child: const Text('发送'),
                      ),
              ),
            ),
          ),
      ],
    );
    return widget.floating
        ? FloatingComposer(history: history, composer: controls)
        : Column(
            children: [
              Expanded(child: Builder(builder: history)),
              controls,
            ],
          );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    readTimer?.cancel();
    scroll.dispose();
    composer.dispose();
    playback.dispose();
    super.dispose();
  }
}
