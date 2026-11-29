import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:unicode_emojis/unicode_emojis.dart'
    show Category, Emoji, UnicodeEmojis;

import 'two_motion.dart';

class EmojiChoices extends StatefulWidget {
  const EmojiChoices({
    super.key,
    required this.recent,
    required this.selected,
    required this.compact,
  });

  final List<String> recent;
  final String? selected;
  final bool compact;

  @override
  State<EmojiChoices> createState() => _EmojiChoicesState();
}

class _EmojiChoicesState extends State<EmojiChoices> {
  static const defaults = ['❤️', '👍', '😊', '😂', '🫂', '😢', '😮', '🌙'];
  static final groups = <Category, List<Emoji>>{};
  Category? category;
  bool expanded = false;

  void expand() {
    if (groups.isEmpty) {
      for (final emoji in UnicodeEmojis.allEmojis) {
        (groups[emoji.category] ??= []).addAll([
          emoji,
          ...?emoji.skinVariations,
        ]);
      }
    }
    setState(() {
      category ??= groups.keys.first;
      expanded = !expanded;
    });
  }

  Widget choice(String emoji, [String? name]) {
    final selected = emoji == widget.selected;
    return IconButton(
      tooltip: selected ? '取消回应 $emoji' : '回应 $emoji',
      isSelected: selected,
      padding: EdgeInsets.zero,
      onPressed: () => Navigator.pop(context, selected ? '' : emoji),
      icon: EmojiGlyph(emoji: emoji, name: name, size: 22),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = math.max(2, constraints.maxWidth ~/ 48);
      final values = {...widget.recent, ...defaults}.take(columns - 1);
      final reduce = MediaQuery.disableAnimationsOf(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final emoji in values) choice(emoji),
              IconButton(
                tooltip: expanded ? '收起全部 Emoji' : '展开全部 Emoji',
                onPressed: expand,
                icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              ),
            ],
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : TwoMotion.reveal,
            reverseDuration: reduce ? Duration.zero : TwoMotion.conceal,
            alignment: Alignment.topCenter,
            child: !expanded
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      DropdownButton<Category>(
                        isExpanded: true,
                        value: category,
                        items: [
                          for (final id in groups.keys)
                            DropdownMenuItem(
                              value: id,
                              child: Text(switch (id.name.toLowerCase()) {
                                'smileysandemotion' || 'smileysemotion' => '表情',
                                'peopleandbody' || 'peoplebody' => '人物',
                                'animalsandnature' ||
                                'animalsnature' => '动物和自然',
                                'foodanddrink' || 'fooddrink' => '食物和饮品',
                                'travelandplaces' || 'travelplaces' => '旅行和地点',
                                'activities' => '活动',
                                'objects' => '物品',
                                'symbols' => '符号',
                                'flags' => '旗帜',
                                _ => id.name,
                              }, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (value) => setState(() => category = value),
                      ),
                      SizedBox(
                        height: widget.compact ? 52 : 200,
                        child: GridView.builder(
                          key: ValueKey(category),
                          primary: false,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisExtent: 48,
                              ),
                          itemCount: groups[category]!.length,
                          itemBuilder: (_, index) {
                            final emoji = groups[category]![index];
                            return choice(emoji.emoji, emoji.name);
                          },
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

class EmojiGlyph extends StatelessWidget {
  const EmojiGlyph({super.key, required this.emoji, this.name, this.size});
  static final _glyphs = <String, Future<bool?>>{};
  static const _channel = MethodChannel('two/device');
  final String emoji;
  final String? name;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final glyph = Text(emoji, style: TextStyle(fontSize: size));
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return glyph;
    return FutureBuilder(
      future: _glyphs.putIfAbsent(
        emoji,
        () => _channel
            .invokeMethod<bool>('hasGlyph', emoji)
            .catchError((Object _) => null),
      ),
      builder: (_, result) => result.data == false
          ? Tooltip(
              message: name ?? emoji,
              child: Text(
                name ?? 'Emoji',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 9),
              ),
            )
          : glyph,
    );
  }
}
