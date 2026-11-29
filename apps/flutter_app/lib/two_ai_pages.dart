import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pocketbase/pocketbase.dart';

import 'two_controller.dart';
import 'two_motion.dart';
import 'two_phone_chrome.dart';
import 'attachment_folder_picker.dart';
import 'attachment_io.dart'
    if (dart.library.js_interop) 'attachment_web.dart'
    as attachments;

double composerVisualHeight(BuildContext context, {bool compact = false}) =>
    (MediaQuery.textScalerOf(context).scale(compact ? 13 : 16) * 1.25 +
            (compact ? 12 : 16))
        .clamp(compact ? 36.0 : 48.0, double.infinity);

ButtonStyle composerActionStyle(
  BuildContext context, {
  bool compact = false,
  bool floating = false,
  double? width,
}) {
  final colors = Theme.of(context).colorScheme;
  final height = composerVisualHeight(context, compact: compact);
  return ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(width ?? height, height)),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    tapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    shape: const WidgetStatePropertyAll(StadiumBorder()),
    animationDuration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 80 : 150,
    ),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (floating) return Colors.transparent;
      if (states.contains(WidgetState.pressed)) return colors.primary;
      return compact || states.contains(WidgetState.selected)
          ? colors.primaryContainer
          : colors.surfaceContainer;
    }),
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return Theme.of(context).disabledColor;
      }
      if (!floating && states.contains(WidgetState.pressed)) {
        return colors.onPrimary;
      }
      return !floating && (compact || states.contains(WidgetState.selected))
          ? colors.onPrimaryContainer
          : colors.primary;
    }),
    side: WidgetStateProperty.resolveWith(
      (states) => floating
          ? BorderSide.none
          : BorderSide(
              color:
                  states.contains(WidgetState.selected) ||
                      states.contains(WidgetState.pressed)
                  ? colors.primary
                  : colors.outline.withValues(alpha: .45),
            ),
    ),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  );
}

InputDecoration composerInputDecoration(
  BuildContext context,
  InputDecoration decoration, {
  bool compact = false,
  bool floating = false,
}) {
  final colors = Theme.of(context).colorScheme;
  final height = composerVisualHeight(context, compact: compact);
  final lineHeight =
      MediaQuery.textScalerOf(context).scale(compact ? 13 : 16) * 1.25;
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(height / 2),
    borderSide: BorderSide(color: colors.outline.withValues(alpha: .45)),
  );
  final styled = decoration.copyWith(
    hintMaxLines: 1,
    constraints: BoxConstraints(minHeight: height),
    filled: true,
    fillColor: colors.surfaceContainer,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(color: colors.primary),
    ),
    contentPadding: EdgeInsets.symmetric(
      horizontal: compact ? 8 : 14,
      vertical: (height - lineHeight) / 2,
    ),
  );
  return floating ? ComposerGlass.input(styled, colors.primary) : styled;
}

class DraftInput extends StatefulWidget {
  const DraftInput({
    super.key,
    required this.model,
    required this.target,
    required this.editor,
    required this.hint,
    this.compact = false,
    this.active = true,
    this.floating = false,
    this.prefix,
    this.trailing,
  });

  final TwoController model;
  final String target;
  final TextEditingController editor;
  final String hint;
  final bool compact;
  final bool active;
  final bool floating;
  final Widget? prefix;
  final Widget? trailing;

  @override
  State<DraftInput> createState() => _DraftInputState();
}

class _DraftInputState extends State<DraftInput> {
  int request = 0;
  bool loading = false;
  List<String> items = const [];
  late String draft;

  @override
  void initState() {
    super.initState();
    draft = widget.editor.text;
    widget.editor.addListener(edit);
  }

  @override
  void didUpdateWidget(DraftInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editor != widget.editor) {
      oldWidget.editor.removeListener(edit);
      draft = widget.editor.text;
      widget.editor.addListener(edit);
      reset();
    }
    if (!widget.active && oldWidget.active) reset();
  }

  void reset() {
    request++;
    loading = false;
    items = const [];
  }

  void edit() {
    if (draft == widget.editor.text) return;
    draft = widget.editor.text;
    if (loading || items.isNotEmpty) setState(reset);
  }

  Future<void> suggest() async {
    if (widget.compact) FocusManager.instance.primaryFocus?.unfocus();
    if (loading || items.isNotEmpty) {
      setState(reset);
      return;
    }
    final id = ++request;
    setState(() => loading = true);
    try {
      final result = await widget.model.featureRequest(
        'ai/suggest',
        body: {
          'space': widget.model.space,
          'target': widget.target,
          'text': draft,
        },
      );
      if (!mounted || request != id) return;
      setState(
        () => items = (result['items'] as List).whereType<String>().toList(),
      );
      if (items.isEmpty) TwoMotion.toast(context, '暂无建议');
    } catch (_) {
      if (mounted && request == id) {
        TwoMotion.toast(context, '生成建议失败', error: true);
      }
    } finally {
      if (mounted && request == id) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final showAi =
        widget.target != 'status' && widget.model.aiEnabled && widget.active;
    Widget surface(Widget child) =>
        widget.floating ? ComposerGlass(child: child) : child;
    final decoration = InputDecoration(
      hintText: widget.hint,
      counterText: '',
      constraints: const BoxConstraints(minHeight: 0),
      isDense: true,
      contentPadding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 8 : 14,
        vertical: 10,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          switchInCurve: TwoMotion.fade,
          switchOutCurve: TwoMotion.fade,
          duration: reduce
              ? const Duration(milliseconds: 80)
              : TwoMotion.reveal,
          reverseDuration: reduce
              ? const Duration(milliseconds: 80)
              : TwoMotion.conceal,
          transitionBuilder: (child, animation) {
            final fade = FadeTransition(opacity: animation, child: child);
            return reduce
                ? fade
                : SizeTransition(sizeFactor: animation, child: fade);
          },
          child:
              !showAi ||
                  items.isEmpty ||
                  (widget.compact &&
                      MediaQuery.viewInsetsOf(context).bottom > 0)
              ? const SizedBox.shrink()
              : Padding(
                  key: const ValueKey('draft-suggestions'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    height: widget.compact ? 48 : 40,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        final text = items[i];
                        return _DraftSuggestion(
                          key: ValueKey((i, text)),
                          text: text,
                          compact: widget.compact,
                          onUse: () {
                            setState(reset);
                            widget.editor.value = TextEditingValue(
                              text: text,
                              selection: TextSelection.collapsed(
                                offset: text.length,
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (showAi) ...[
              surface(
                IconButton(
                  tooltip: 'AI 建议',
                  isSelected: loading || items.isNotEmpty,
                  style: composerActionStyle(
                    context,
                    compact: widget.compact,
                    floating: widget.floating,
                  ),
                  onPressed: suggest,
                  icon: loading
                      ? SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            value: reduce ? .6 : null,
                          ),
                        )
                      : Icon(Icons.auto_awesome_outlined, size: 20),
                ),
              ),
              SizedBox(width: widget.compact ? 4 : 8),
            ],
            if (widget.prefix != null) ...[
              widget.prefix!,
              SizedBox(width: widget.compact ? 4 : 8),
            ],
            Expanded(
              child: surface(
                TextField(
                  controller: widget.editor,
                  style: TextStyle(
                    fontSize: widget.compact ? 13 : 16,
                    height: 1.25,
                  ),
                  textAlignVertical: TextAlignVertical.center,
                  maxLength: widget.target == 'status' ? 80 : 2000,
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => null,
                  minLines: 1,
                  maxLines: widget.compact
                      ? 1
                      : widget.target == 'status'
                      ? 2
                      : 4,
                  decoration: composerInputDecoration(
                    context,
                    decoration,
                    compact: widget.compact,
                    floating: widget.floating,
                  ),
                ),
              ),
            ),
            if (widget.trailing != null) ...[
              SizedBox(width: widget.compact ? 4 : 8),
              widget.trailing!,
            ],
          ],
        ),
      ],
    );
  }

  @override
  void dispose() {
    widget.editor.removeListener(edit);
    super.dispose();
  }
}

class _DraftSuggestion extends StatefulWidget {
  const _DraftSuggestion({
    super.key,
    required this.text,
    required this.compact,
    required this.onUse,
  });

  final String text;
  final bool compact;
  final VoidCallback onUse;

  @override
  State<_DraftSuggestion> createState() => _DraftSuggestionState();
}

class _DraftSuggestionState extends State<_DraftSuggestion> {
  final tag = Object();

  void _preview() {
    final box = context.findRenderObject() as RenderBox;
    final navigator = Navigator.of(context, rootNavigator: true);
    final overlay = navigator.overlay!.context.findRenderObject() as RenderBox;
    final anchor = Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    );
    TwoMotion.picker<void>(
      context,
      title: '完整建议',
      anchor: anchor,
      morphTag: tag,
      builder: (dialog) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.text, key: const ValueKey('full-draft-suggestion')),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('关闭'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = widget.compact ? 130.0 : 220.0;
    final padding = widget.compact ? 8.0 : 12.0;
    final style = Theme.of(context).textTheme.labelLarge;
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width - 2 * padding);
    final truncated = painter.didExceedMaxLines;
    painter.dispose();
    final chip = ComposerGlass(
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          textStyle: style,
          visualDensity: VisualDensity.standard,
          padding: EdgeInsets.symmetric(horizontal: padding),
          side: BorderSide.none,
        ),
        onPressed: widget.onUse,
        onLongPress: truncated ? _preview : null,
        child: Text(widget.text, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: !truncated
          ? chip
          : CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.f10, shift: true):
                    _preview,
              },
              child: MediaQuery.disableAnimationsOf(context)
                  ? chip
                  : TwoMotion.anchoredHero(tag, chip),
            ),
    );
  }
}

class AiPage extends StatefulWidget {
  const AiPage({
    super.key,
    required this.model,
    this.compact = false,
    this.floating = false,
  });
  final TwoController model;
  final bool compact;
  final bool floating;
  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  final input = TextEditingController();
  final scroll = ScrollController();
  bool thinking = false;
  bool searchOnline = false;
  List<Map> turns = [];
  bool loading = true;
  bool sending = false;
  bool failed = false;
  final introduced = <String>{};
  final animated = <String>{};
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await widget.model.featureRequest('ai');
      if (mounted) {
        setState(() {
          turns = (result['items'] as List).whereType<Map>().toList()
            ..sort((a, b) {
              final time = (a['created'] as String? ?? '').compareTo(
                b['created'] as String? ?? '',
              );
              return time != 0
                  ? time
                  : (a['id'] as String? ?? '').compareTo(
                      b['id'] as String? ?? '',
                    );
            });
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) {
        setState(() => loading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && scroll.hasClients) {
            scroll.jumpTo(scroll.position.maxScrollExtent);
          }
        });
      }
    }
  }

  Future<void> send() async {
    final draft = input.text.trim();
    if (draft.isEmpty || loading || sending) return;
    final request = newRequestId();
    setState(() {
      sending = true;
      introduced.add(request);
      turns = [
        ...turns,
        {'request_id': request, 'question': draft, 'state': 'pending'},
      ];
    });
    latest();
    Map? saved;
    var errorText = '回复失败';
    try {
      saved = await widget.model.askAi(
        draft,
        requestId: request,
        thinking: thinking && widget.model.aiThinking,
        search: searchOnline && widget.model.aiSearch,
      );
      if (mounted && input.text.trim() == draft) input.clear();
    } on ClientException catch (error) {
      final message = error.response['message'];
      if (message is String &&
          (message.startsWith('豆包搜索') ||
              message.startsWith('请先配置豆包搜索') ||
              message.startsWith('深入思考达到'))) {
        errorText = message;
      }
    } catch (_) {
      // Preserve the draft in the composer so the question can be resent.
    }
    if (!mounted) return;
    setState(() {
      sending = false;
      turns = [
        for (final row in turns)
          if (row['request_id'] == request)
            saved?['state'] == null
                ? {...row, 'state': 'error', 'answer': errorText}
                : {...row, ...saved!}
          else
            row,
      ];
    });
    latest();
  }

  void latest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> compose() async {
    final accepted = await TwoMotion.picker<bool>(
      context,
      title: '问 AI',
      editor: true,
      builder: (dialog) => inputRow(() => Navigator.pop(dialog, true)),
    );
    if (mounted && accepted == true) await send();
  }

  Widget inputRow(VoidCallback onSend) => StatefulBuilder(
    builder: (context, update) => LayoutBuilder(
      builder: (context, constraints) {
        final compact = widget.compact || constraints.maxWidth < 220;
        final height = composerVisualHeight(context, compact: compact);
        final touchHeight = height < 48 ? 48.0 : height;
        final width = height;
        Widget surface(Widget child, {bool emphasized = false}) =>
            widget.floating
            ? ComposerGlass(emphasized: emphasized, child: child)
            : child;
        final colors = Theme.of(context).colorScheme;
        final decoration = InputDecoration(
          hintText: compact ? '提问' : '问 AI',
          isDense: true,
          counterText: '',
          constraints: const BoxConstraints(minHeight: 0),
          contentPadding: EdgeInsets.symmetric(
            horizontal: compact ? 5 : 12,
            vertical: 10,
          ),
        );

        Widget toggle(
          String label,
          IconData icon,
          bool active,
          VoidCallback? action,
        ) => SizedBox(
          width: width,
          height: touchHeight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: action,
            child: Center(
              child: surface(
                IconButton(
                  tooltip: action == null
                      ? '管理员尚未开启$label'
                      : '$label · ${active ? '已开启' : '已关闭'}',
                  isSelected: active,
                  onPressed: action,
                  style:
                      composerActionStyle(
                        context,
                        compact: compact,
                        floating: widget.floating,
                        width: width,
                      ).copyWith(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: widget.floating
                            ? null
                            : WidgetStateProperty.resolveWith(
                                (states) => states.contains(WidgetState.pressed)
                                    ? colors.primary
                                    : active
                                    ? colors.surface
                                    : colors.surfaceContainer,
                              ),
                        side: widget.floating
                            ? null
                            : WidgetStatePropertyAll(
                                BorderSide(
                                  color: active
                                      ? colors.primary.withValues(alpha: .92)
                                      : colors.outline.withValues(alpha: .45),
                                ),
                              ),
                      ),
                  icon: Icon(icon, size: 20),
                ),
                emphasized: active,
              ),
            ),
          ),
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            toggle(
              '深入思考',
              Icons.psychology_outlined,
              thinking && widget.model.aiThinking,
              widget.model.aiThinking
                  ? () => update(() => thinking = !thinking)
                  : null,
            ),
            SizedBox(width: compact ? 4 : 8),
            if (widget.model.aiSearch) ...[
              toggle(
                '联网搜索',
                Icons.language_outlined,
                searchOnline,
                () => update(() => searchOnline = !searchOnline),
              ),
              SizedBox(width: compact ? 4 : 8),
            ],
            Expanded(
              child: surface(
                TextField(
                  controller: input,
                  maxLength: 2000,
                  buildCounter:
                      (
                        _, {
                        required currentLength,
                        required isFocused,
                        required maxLength,
                      }) => null,
                  style: TextStyle(fontSize: compact ? 13 : 16, height: 1.25),
                  textAlignVertical: TextAlignVertical.center,
                  decoration: composerInputDecoration(
                    context,
                    decoration,
                    compact: compact,
                    floating: widget.floating,
                  ),
                ),
              ),
            ),
            SizedBox(width: compact ? 4 : 8),
            SizedBox(
              width: width,
              height: touchHeight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: loading || sending ? null : onSend,
                child: Center(
                  child: surface(
                    IconButton.filled(
                      tooltip: '发送给 AI',
                      style:
                          composerActionStyle(
                            context,
                            compact: compact,
                            floating: widget.floating,
                            width: width,
                          ).copyWith(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                      onPressed: loading || sending ? null : onSend,
                      icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget bubble(String text, {bool mine = false, bool pending = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth:
                  (MediaQuery.sizeOf(context).width *
                          (widget.compact ? .68 : .78))
                      .clamp(0, 460),
            ),
            child: BubbleSurface(
              pending: pending,
              color: mine
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.surfaceContainerHigh,
              child: Padding(
                padding: EdgeInsets.all(widget.compact ? 8 : 12),
                child: LoadingShimmer(pending: pending, child: Text(text)),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    Widget history(BuildContext context) => WatchHistoryEdge(
      enabled:
          widget.compact &&
          !loading &&
          !failed &&
          (turns.isNotEmpty || sending),
      child: loading
          ? const LoadingContent()
          : failed
          ? Center(
              child: TextButton(onPressed: load, child: const Text('重试加载')),
            )
          : RefreshIndicator(
              onRefresh: sending ? () async {} : load,
              child: ListView.builder(
                controller: scroll,
                keyboardDismissBehavior:
                    !kIsWeb &&
                        !widget.compact &&
                        (Theme.of(context).platform == TargetPlatform.iOS ||
                            Theme.of(context).platform ==
                                TargetPlatform.android)
                    ? ScrollViewKeyboardDismissBehavior.onDrag
                    : ScrollViewKeyboardDismissBehavior.manual,
                padding: EdgeInsets.all(widget.compact ? 4 : 16).add(
                  EdgeInsets.only(
                    bottom: widget.floating
                        ? MediaQuery.paddingOf(context).bottom
                        : 0,
                  ),
                ),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: turns.length,
                itemBuilder: (_, i) {
                  final row = turns[i];
                  final id = (row['request_id'] ?? row['id']) as String;
                  final pending = row['state'] == 'pending';
                  return BubbleArrival(
                    key: ValueKey(id),
                    animate: introduced.contains(id) && animated.add(id),
                    child: Column(
                      children: [
                        bubble(
                          row['question'] as String,
                          mine: true,
                          pending: pending,
                        ),
                        bubble(
                          pending
                              ? '正在回复…'
                              : (row['answer'] as String?)?.isNotEmpty == true
                              ? row['answer'] as String
                              : '回复失败',
                          pending: pending,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
    final composer = !widget.model.aiEnabled
        ? const Text('AI 尚未开启')
        : widget.compact
        ? Center(
            child: PressMotion(
              enabled: !sending,
              child: FilledButton(
                style: composerActionStyle(context, compact: true, width: 72)
                    .copyWith(
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 10),
                      ),
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(fontSize: 13),
                      ),
                    ),
                onPressed: sending ? null : compose,
                child: const Text('问 AI'),
              ),
            ),
          )
        : Padding(
            padding: widget.floating
                ? const EdgeInsets.symmetric(vertical: 8)
                : const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: inputRow(send),
          );
    return widget.floating
        ? FloatingComposer(history: history, composer: composer)
        : Column(
            children: [
              Expanded(child: Builder(builder: history)),
              composer,
            ],
          );
  }

  @override
  void dispose() {
    scroll.dispose();
    input.dispose();
    super.dispose();
  }
}

Future<void> addTwoUser(BuildContext context, TwoController model) async {
  var email = '';
  var password = '';
  var saving = false;
  String? error;
  final saved = await TwoMotion.picker<bool>(
    context,
    title: '添加用户',
    editor: true,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            readOnly: saving,
            keyboardType: TextInputType.emailAddress,
            onChanged: (value) => email = value,
            decoration: const InputDecoration(labelText: '新用户邮箱'),
          ),
          const SizedBox(height: 8),
          TextField(
            readOnly: saving,
            obscureText: true,
            onChanged: (value) => password = value,
            decoration: const InputDecoration(labelText: '初始密码（至少 8 位）'),
          ),
          if (error != null) Text(error!),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    update(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      await model.featureRequest(
                        'admin/users',
                        body: {'email': email.trim(), 'password': password},
                      );
                      if (dialog.mounted &&
                          ModalRoute.of(dialog)?.isCurrent == true) {
                        Navigator.pop(dialog, true);
                      }
                    } catch (failure) {
                      if (!context.mounted) return;
                      final message = failure is ClientException
                          ? failure.response['message']
                          : null;
                      update(() {
                        saving = false;
                        error = message is String && message.isNotEmpty
                            ? message
                            : '创建失败，请重试';
                      });
                    }
                  },
            child: Text(saving ? '正在创建…' : '创建用户'),
          ),
        ],
      ),
    ),
  );
  if (context.mounted && saved == true) {
    TwoMotion.toast(context, '用户已创建，可以用该邮箱和密码登录');
  }
}

class AdminPage extends StatefulWidget {
  const AdminPage({super.key, required this.model, this.readOnly = false});
  final TwoController model;
  final bool readOnly;
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final published = TextEditingController();
  final candidates = TextEditingController();
  final modelId = TextEditingController();
  final secret = TextEditingController();
  final searchSecret = TextEditingController();
  final hours = TextEditingController();
  final temperature = TextEditingController();
  final tokens = TextEditingController();
  final search = TextEditingController();
  Map<String, dynamic>? data;
  List<Map> messages = [];
  Map? attachmentStats;
  String? section;
  String messageType = 'all';
  int? messageEpoch;
  bool more = false,
      enabled = false,
      automatic = false,
      allowThinking = false,
      webSearch = false,
      busy = false,
      failed = false;
  @override
  void initState() {
    super.initState();
    configure();
  }

  String lines(dynamic value) => (value as List)
      .map((row) => '${row['emoji']} ${row['label']}')
      .join('\n');

  Map<String, dynamic> aiDraft() => {
    'enabled': enabled,
    'auto': automatic,
    'thinking': allowThinking,
    'search': webSearch,
    'hours': int.tryParse(hours.text),
    'model': modelId.text.trim(),
    'temperature': double.tryParse(temperature.text),
    'max_tokens': int.tryParse(tokens.text),
  };

  Future<void> configure() async {
    if (busy) return;
    try {
      final result = await widget.model.featureRequest('admin/config');
      if (!mounted) return;
      final ai = result['ai'] as Map;
      final previous = data;
      if (previous == null || published.text == lines(previous['published'])) {
        published.text = lines(result['published']);
      }
      if (previous == null ||
          candidates.text == lines(previous['candidates'])) {
        candidates.text = lines(result['candidates']);
      }
      final draft = aiDraft();
      final updateAi =
          previous == null ||
          draft.entries.every(
            (entry) => entry.value == (previous['ai'] as Map)[entry.key],
          );
      if (updateAi) {
        modelId.text = ai['model'] as String;
        hours.text = '${ai['hours']}';
        temperature.text = '${ai['temperature']}';
        tokens.text = '${ai['max_tokens']}';
      }
      setState(() {
        if (updateAi) {
          enabled = ai['enabled'] == true;
          automatic = ai['auto'] == true;
          allowThinking = ai['thinking'] == true;
          webSearch = ai['search'] == true;
        }
        data = result;
        failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  List<Map<String, String>> actions(TextEditingController field) {
    final separator = RegExp(r'[\s\u3000]+');
    return field.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) {
          final space = separator.firstMatch(line);
          return {
            'emoji': line.substring(0, space?.start),
            'label': space == null ? '' : line.substring(space.end),
          };
        })
        .toList();
  }

  Future<void> run(Future<void> Function() task, String success) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
      if (mounted && success.isNotEmpty) TwoMotion.toast(context, success);
    } on ClientException catch (error) {
      if (!mounted) return;
      final message = error.response['message'];
      TwoMotion.toast(
        context,
        message is String && message.isNotEmpty ? message : '操作失败，请检查网络或重试',
        error: true,
      );
    } catch (_) {
      if (mounted) TwoMotion.toast(context, '操作失败，请检查输入或刷新', error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(String section, String success) => run(() async {
    final value = switch (section) {
      'published' => actions(published),
      'candidates' => actions(candidates),
      _ => aiDraft(),
    };
    final result = await widget.model.featureRequest(
      'admin/config',
      body: {
        'section': section,
        'revision': data!['revision'],
        section: value,
        if (section == 'ai' && secret.text.trim().isNotEmpty)
          'key': secret.text.trim(),
        if (section == 'ai' && searchSecret.text.trim().isNotEmpty)
          'searchKey': searchSecret.text.trim(),
      },
    );
    if (!mounted) return;
    setState(() => data = {...data!, ...result, section: value});
    if (section == 'ai') {
      secret.clear();
      searchSecret.clear();
    }
    if (section == 'published') published.text = lines(value);
    if (section != 'candidates') await widget.model.refresh();
  }, success);

  Future<void> syncPublished() async {
    if (published.text.trim() != lines(data!['published'])) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('同步快速发送'),
          content: const Text('用服务器文案替换当前未保存的快速发送文案？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('同步'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    await run(() async {
      final result = await widget.model.featureRequest('admin/config');
      if (!mounted) return;
      published.text = lines(result['published']);
      setState(() => data = result);
      await widget.model.refresh();
    }, '已同步服务器文案');
  }

  Future<void> manageLocations() async {
    Future<Map<String, dynamic>> load([String after = '']) => widget.model
        .featureRequest('admin/user-locations', query: {'after': after});
    var page = load();
    final users = <Map>[];
    await TwoMotion.picker<void>(
      context,
      title: '用户位置',
      builder: (_) => StatefulBuilder(
        builder: (context, update) => FutureBuilder(
          future: page,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LoadingContent(label: '正在读取用户');
            }
            if (snapshot.hasError) {
              return TextButton(
                onPressed: () => update(
                  () => page = load(
                    users.isEmpty ? '' : users.last['id'] as String,
                  ),
                ),
                child: const Text('重试加载'),
              );
            }
            final result = snapshot.requireData;
            final ids = users.map((user) => user['id']).toSet();
            users.addAll(
              (result['items'] as List).whereType<Map>().where(
                (user) => !ids.contains(user['id']),
              ),
            );
            final next = result['next'] as String;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('用户位置', style: Theme.of(context).textTheme.titleMedium),
                for (var i = 0; i < users.length; i++)
                  ListTile(
                    title: Text(
                      users[i]['email'] as String,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      (users[i]['city'] as Map)['label'] as String,
                    ),
                    trailing: const Icon(Icons.edit_location_alt_outlined),
                    onTap: () async {
                      final city = await chooseCity(users[i]);
                      if (context.mounted && city != null) {
                        update(() => users[i] = {...users[i], 'city': city});
                      }
                    },
                  ),
                if (next.isNotEmpty)
                  TextButton(
                    onPressed: () => update(() => page = load(next)),
                    child: const Text('更多用户'),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<Map?> chooseCity(Map person) async {
    List<Map> options = [];
    String query = '';
    String? notice;
    bool searching = false;
    final choice = await TwoMotion.picker<int>(
      context,
      title: '设置城市',
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) {
          Future<void> lookup() async {
            if (query.trim().length < 2 || searching) return;
            update(() {
              searching = true;
              notice = null;
            });
            try {
              final result = await widget.model.featureRequest(
                'admin/cities',
                query: {'q': query.trim()},
              );
              if (!dialog.mounted) return;
              update(() {
                options = (result['items'] as List).whereType<Map>().toList();
                if (options.isEmpty) notice = '没有找到，试试加入省份或国家';
              });
            } catch (_) {
              if (dialog.mounted) update(() => notice = '查询失败，请重试');
            } finally {
              if (dialog.mounted) update(() => searching = false);
            }
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      readOnly: searching,
                      decoration: const InputDecoration(hintText: '搜索城市'),
                      onChanged: (value) => query = value,
                      onSubmitted: (_) => lookup(),
                    ),
                  ),
                  IconButton(
                    tooltip: '查询城市',
                    onPressed: searching ? null : lookup,
                    icon: const Icon(Icons.search),
                  ),
                ],
              ),
              if (searching) const LinearProgressIndicator(),
              if (notice != null) Text(notice!),
              for (final city in options)
                ListTile(
                  title: Text(city['label'] as String),
                  onTap: () => Navigator.pop(dialog, city['id']),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialog, 8505006),
                child: const Text('使用云南文山'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || choice == null) return null;
    Map? savedCity;
    await run(() async {
      final result = await widget.model.featureRequest(
        'admin/config',
        body: {
          'section': 'city',
          'revision': data!['revision'],
          'user': person['id'],
          'city': choice,
        },
      );
      if (!mounted) return;
      savedCity = result['city'] as Map;
      setState(
        () => data = {
          ...data!,
          ...result,
          'people': [
            for (final entry in (data!['people'] as List).whereType<Map>())
              if (entry['id'] == person['id'])
                {...entry, 'city': result['city']}
              else
                entry,
          ],
        },
      );
    }, '城市已保存');
    return savedCity;
  }

  Future<void> query({bool older = false}) async {
    final result = await widget.model.featureRequest(
      'admin/messages',
      query: {
        'q': search.text.trim(),
        'type': messageType,
        if (older && messages.isNotEmpty) 'before': messages.last['cursor'],
      },
    );
    if (!mounted) return;
    setState(() {
      messages = [
        if (older) ...messages,
        ...(result['items'] as List).whereType<Map>(),
      ];
      more = result['more'] == true;
      attachmentStats = result['stats'] as Map?;
      messageEpoch = result['epoch'] as int?;
    });
  }

  void go(String? destination) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => section = destination);
    if (destination == 'chat' && attachmentStats == null) {
      run(query, '');
    }
  }

  Future<void> exportMessages() => run(() async {
    final scope = (widget.model.userId, widget.model.space);
    final result = await widget.model.featureRequest(
      'admin/messages/export',
      body: {'space': scope.$2, 'type': messageType, 'q': search.text.trim()},
    );
    if (!mounted) return;
    final record = RecordModel.fromJson(result);
    final name = record.get<String>('attachment_name');
    final saved = await attachments.saveAttachment(
      () async {
        if (!mounted || scope != (widget.model.userId, widget.model.space)) {
          throw StateError('Space changed');
        }
        final token = await widget.model.api.files.getToken();
        if (!mounted || scope != (widget.model.userId, widget.model.space)) {
          throw StateError('Space changed');
        }
        return widget.model.api.files.getURL(
          record,
          record.get<String>('attachment'),
          token: token,
          download: true,
        );
      },
      name,
      selectDirectory: () async =>
          mounted ? selectAttachmentDirectory(context, name) : null,
    );
    if (saved && mounted) {
      TwoMotion.toast(context, kIsWeb ? '导出已开始下载' : '导出已保存');
    }
  }, '');

  Future<void> clearMessages() async {
    final scope = (widget.model.userId, widget.model.space);
    final epoch = messageEpoch;
    if (epoch == null) return;
    final first = await TwoMotion.picker<bool>(
      context,
      title: '清空当前空间聊天',
      builder: (dialog) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('清空当前空间聊天', style: Theme.of(dialog).textTheme.titleMedium),
          const SizedBox(height: 12),
          const Text('将永久删除当前空间的全部聊天和附件，并清空相关 AI 上下文。此操作释放服务器磁盘空间，无法撤销。'),
          const SizedBox(height: 8),
          const Text('如需保留记录，请先导出。其他空间不受影响。'),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('继续'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted || first != true) return;
    var confirmation = '';
    final confirmed = await TwoMotion.picker<bool>(
      context,
      title: '再次确认',
      editor: true,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('再次确认', style: Theme.of(dialog).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              autofocus: true,
              onChanged: (value) => update(() => confirmation = value),
              decoration: const InputDecoration(labelText: '请输入“清空聊天”'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: confirmation == '清空聊天'
                  ? () => Navigator.pop(dialog, true)
                  : null,
              child: const Text('永久清空'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        confirmed != true ||
        scope != (widget.model.userId, widget.model.space)) {
      return;
    }
    await run(() async {
      await widget.model.featureRequest(
        'admin/messages/clear',
        body: {'space': scope.$2, 'epoch': epoch, 'confirmation': confirmation},
      );
      if (!mounted) return;
      setState(() {
        messages = [];
        attachmentStats = null;
        messageEpoch = null;
      });
      await widget.model.refresh();
      await query();
    }, '聊天已清空，附件磁盘占用已释放');
  }

  String storageSize(num bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Widget field(
    TextEditingController controller,
    String title, {
    int lines = 1,
    bool hidden = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: controller,
      readOnly: busy,
      minLines: lines,
      maxLines: lines,
      obscureText: hidden,
      decoration: InputDecoration(labelText: title),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Center(
        child: TextButton(onPressed: configure, child: const Text('重试加载')),
      );
    }
    final current = data;
    if (current == null) return const LoadingContent();
    final usage = (current['usage'] as List).whereType<Map>();
    final unknownSizes =
        attachmentStats?['unknownAttachmentCount'] as num? ?? 0;
    final titles = {
      'chat': '聊天记录',
      'quick': '快速发送与候选库',
      'ai': 'AI 配置',
      'users': '用户与位置',
      'usage': '用量',
    };
    Widget entry(String destination, IconData icon, String description) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              leading: Icon(icon),
              title: Text(titles[destination]!),
              subtitle: Text(description),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => go(destination),
            ),
          ),
        );
    final contents = <Widget>[
      if (!widget.readOnly && section != null) ...[
        Row(
          children: [
            IconButton(
              tooltip: '返回管理分类',
              onPressed: () => go(null),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                titles[section]!,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      if (busy) ...[
        const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 12),
      ],
      if (widget.readOnly || section == null) ...[
        Text('AI ${current['ai']['enabled'] == true ? '已开启' : '已关闭'}'),
        Text(current['hasKey'] == true ? '密钥已配置' : '密钥未配置'),
        const SizedBox(height: 20),
      ],
      if (!widget.readOnly && section == null) ...[
        entry('chat', Icons.forum_outlined, '筛选、导出和清空当前空间聊天'),
        entry('quick', Icons.bolt_outlined, '编辑四条文案与候选库'),
        entry('ai', Icons.auto_awesome_outlined, '模型、深入思考与联网搜索'),
        entry('users', Icons.people_outline_rounded, '添加账号与设置每位用户的城市'),
        entry('usage', Icons.bar_chart_rounded, '查看近 30 天请求与 Token 用量'),
      ],
      if (!widget.readOnly && section == 'quick') ...[
        Text('快速发送', style: Theme.of(context).textTheme.titleMedium),
        field(published, '四条文案 · 每行 Emoji 加文字', lines: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton(
              onPressed: busy ? null : () => save('published', '四条文案已同步到服务器'),
              child: const Text('保存并下发'),
            ),
            OutlinedButton(
              onPressed: busy ? null : syncPublished,
              child: const Text('从服务器同步'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('候选库', style: Theme.of(context).textTheme.titleMedium),
        field(candidates, '至少 4 条 · 每行 Emoji 加文字', lines: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: busy ? null : () => save('candidates', '候选库已保存'),
            child: const Text('保存候选库'),
          ),
        ),
        const SizedBox(height: 16),
        for (final person
            in (current['people'] as List? ?? const []).whereType<Map>())
          if ((person['actions'] as List).isNotEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(person['email'] as String),
              subtitle: Text(lines(person['actions'])),
            ),
        const SizedBox(height: 16),
      ],
      if (!widget.readOnly && section == 'users') ...[
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonal(
            onPressed: busy ? null : () => addTwoUser(context, widget.model),
            child: const Text('添加用户'),
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy ? null : manageLocations,
            icon: const Icon(Icons.location_on_outlined),
            label: const Text('用户位置'),
          ),
        ),
      ],
      if (!widget.readOnly && section == 'ai') ...[
        SwitchListTile(
          title: const Text('允许深入思考'),
          value: allowThinking,
          onChanged: busy ? null : (v) => setState(() => allowThinking = v),
        ),
        SwitchListTile(
          title: const Text('联网搜索'),
          subtitle: Text(
            current['hasSearchKey'] == true
                ? '豆包搜索 Global 密钥已配置'
                : '请填写豆包搜索 Global API Key',
          ),
          value: webSearch,
          onChanged: busy ? null : (v) => setState(() => webSearch = v),
        ),
        field(searchSecret, '豆包搜索 Global API Key', hidden: true),
        SwitchListTile(
          title: const Text('AI 自动更新文案'),
          value: automatic,
          onChanged: busy ? null : (v) => setState(() => automatic = v),
        ),
        field(hours, '更新间隔（小时）'),
        SwitchListTile(
          title: const Text('开启 AI'),
          value: enabled,
          onChanged: busy ? null : (v) => setState(() => enabled = v),
        ),
        field(modelId, '方舟模型或推理接入点'),
        field(secret, '替换 API Key', hidden: true),
        field(temperature, '温度'),
        field(tokens, '输出 Token 上限'),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: busy ? null : () => save('ai', 'AI 配置已保存'),
              child: const Text('保存 AI 配置'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      await widget.model.featureRequest(
                        'admin/test-ai',
                        body: {},
                      );
                      final result = await widget.model.featureRequest(
                        'admin/config',
                      );
                      if (mounted) {
                        setState(
                          () => data = {...data!, 'usage': result['usage']},
                        );
                      }
                    }, '方舟连通'),
              child: const Text('测试已保存配置'),
            ),
            OutlinedButton(
              onPressed: busy || current['hasSearchKey'] != true
                  ? null
                  : () => run(() async {
                      final result = await widget.model.featureRequest(
                        'admin/test-search',
                        body: {},
                      );
                      if (context.mounted) {
                        TwoMotion.toast(
                          context,
                          '豆包搜索连通，返回 ${result['count']} 条结果',
                        );
                      }
                    }, ''),
              child: const Text('测试联网搜索'),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],

      if (!widget.readOnly && section == 'chat') ...[
        DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('语音与附件保留 7 天，过期后自动删除文件；聊天文字与语音时长继续保留。'),
                const SizedBox(height: 8),
                Text(
                  attachmentStats == null
                      ? (busy ? '正在读取有效附件占用…' : '尚未读取有效附件占用')
                      : '有效附件 ${attachmentStats!['activeAttachmentCount']} 个 · '
                            '${unknownSizes > 0 ? '至少 ' : ''}'
                            '${storageSize(attachmentStats!['activeAttachmentBytes'] as num)} 磁盘空间'
                            '${unknownSizes > 0 ? '（$unknownSizes 个文件大小未知）' : ''}',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        field(search, '搜索消息或附件名称'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final option in const {
              'all': '全部',
              'text': '文字',
              'voice': '语音',
              'attachment': '有效附件',
            }.entries)
              ChoiceChip(
                label: Text(option.value),
                selected: messageType == option.key,
                onSelected: busy
                    ? null
                    : (_) {
                        setState(() => messageType = option.key);
                        run(query, '');
                      },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: busy ? null : () => run(query, ''),
              icon: const Icon(Icons.search_rounded),
              label: const Text('查询'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : exportMessages,
              icon: const Icon(Icons.archive_outlined),
              label: const Text('导出当前筛选'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text('导出 ZIP 包含聊天 JSON 与仍有效、可访问的附件。'),
        const SizedBox(height: 16),
        if (messages.isEmpty && attachmentStats != null)
          const Text('没有符合条件的消息'),
        for (final row in messages)
          ListTile(
            title: Text(
              row['body'] as String,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                if (row['hidden'] == true) '已隐藏',
                if (row['recalled'] == true) '已撤回',
                if (row['attachment_expired'] == true) '文件已过期',
                (row['sent_at'] ?? row['created'] ?? '').toString(),
              ].where((part) => part.isNotEmpty).join(' · '),
            ),
            trailing: TextButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      await widget.model.featureRequest(
                        'chat/hide',
                        body: {
                          'space': widget.model.space,
                          'message': row['id'],
                          'hidden': row['hidden'] != true,
                        },
                      );
                      await query();
                      await widget.model.refresh();
                    }, row['hidden'] == true ? '已恢复' : '已隐藏'),
              child: Text(row['hidden'] == true ? '恢复' : '隐藏'),
            ),
          ),
        if (more)
          TextButton(
            onPressed: busy ? null : () => run(() => query(older: true), ''),
            child: const Text('更多消息'),
          ),

        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy || messageEpoch == null ? null : clearMessages,
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('清空当前空间聊天'),
          ),
        ),
      ],
      if (widget.readOnly || section == 'usage') ...[
        Text('近 30 天用量', style: Theme.of(context).textTheme.titleMedium),
        if (usage.isEmpty) const Text('暂无调用'),
        for (final row in usage)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(
              '${row['day']} · ${row['model']} · ${row['feature']}\n'
              '${row['requests']} 次 · 失败 ${row['failed']} · 输入 ${row['input']} · 输出 ${row['output']}',
            ),
          ),
      ],
    ];
    return PopScope(
      canPop: section == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && section != null) go(null);
      },
      child: RefreshIndicator(
        onRefresh: () async {
          await configure();
          if (mounted && section == 'chat') await run(query, '');
        },
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : TwoMotion.enter,
          reverseDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : TwoMotion.exit,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation.drive(CurveTween(curve: TwoMotion.fade)),
            child: child,
          ),
          child: ListView(
            key: PageStorageKey(
              'admin-${widget.readOnly ? 'watch' : section ?? 'categories'}',
            ),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(widget.readOnly ? 4 : 16).add(
              EdgeInsets.only(
                bottom: widget.readOnly
                    ? 0
                    : MediaQuery.paddingOf(context).bottom,
              ),
            ),
            children: contents,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    for (final field in [
      published,
      candidates,
      modelId,
      secret,
      searchSecret,
      hours,
      temperature,
      tokens,
      search,
    ]) {
      field.dispose();
    }
    super.dispose();
  }
}

Future<void> resetAi(BuildContext context, TwoController model) async {
  final okay = await TwoMotion.picker<bool>(
    context,
    title: '清空 AI 对话',
    builder: (dialog) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('清空本账号在当前空间的 AI 对话？'),
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('清空'),
        ),
      ],
    ),
  );
  if (!context.mounted || okay != true) return;
  try {
    await model.featureRequest('ai/reset', body: {'space': model.space});
    if (context.mounted) TwoMotion.toast(context, 'AI 对话已清空');
  } catch (_) {
    if (context.mounted) TwoMotion.toast(context, '清空失败', error: true);
  }
}
