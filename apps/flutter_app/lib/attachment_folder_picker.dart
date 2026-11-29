import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'two_motion.dart';
import 'watch_space.dart' show RoundWatchFrame;

Future<String?> selectAttachmentDirectory(BuildContext context, String name) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<String>(
        transitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : TwoMotion.enter,
        reverseTransitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : TwoMotion.exit,
        pageBuilder: (_, _, _) => AttachmentFolderPicker(name: name),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation.drive(CurveTween(curve: TwoMotion.fade)),
          child: child,
        ),
      ),
    );

class AttachmentFolderPicker extends StatefulWidget {
  const AttachmentFolderPicker({super.key, required this.name});
  final String name;

  @override
  State<AttachmentFolderPicker> createState() => _AttachmentFolderPickerState();
}

class _AttachmentFolderPickerState extends State<AttachmentFolderPicker> {
  String directory = '';
  Future<List<String>> folders = Future.value(const ['Download', 'Documents']);
  final scroll = ScrollController();

  void open(String path) {
    setState(() {
      directory = path;
      folders = path.isEmpty
          ? Future.value(const ['Download', 'Documents'])
          : const MethodChannel('two/device')
                .invokeListMethod<String>('listAttachmentFolders', {
                  'directory': path,
                })
                .then((names) => names ?? []);
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void back() {
    if (directory.isEmpty) {
      Navigator.pop(context);
    } else {
      final parts = directory.split('/')..removeWhere((part) => part.isEmpty);
      parts.removeLast();
      open(parts.isEmpty ? '' : '${parts.join('/')}/');
    }
  }

  Future<void> newFolder() async {
    var input = '';
    final name = await TwoMotion.picker<String>(
      context,
      title: '新建文件夹',
      editor: true,
      builder: (dialog) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            onChanged: (value) => input = value,
            autofocus: true,
            maxLength: 80,
            decoration: const InputDecoration(hintText: '文件夹名称'),
          ),
          TextButton(
            onPressed: () {
              final value = input.trim();
              if (value.isEmpty ||
                  value == '.' ||
                  value == '..' ||
                  RegExp(r'[/\\\x00]').hasMatch(value)) {
                TwoMotion.toast(dialog, '请输入有效的文件夹名称', error: true);
                return;
              }
              Navigator.pop(dialog, value);
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (mounted && name != null) open('$directory$name/');
  }

  @override
  Widget build(BuildContext context) {
    final label = directory
        .replaceFirst('Download/', '下载/')
        .replaceFirst('Documents/', '文档/');
    final list = PopScope(
      canPop: directory.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: ListView(
        controller: scroll,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: directory.isEmpty ? '取消保存' : '上一级',
                onPressed: back,
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
              ),
              Expanded(
                child: Text(
                  directory.isEmpty ? '保存位置' : label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              widget.name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
          FutureBuilder<List<String>>(
            future: folders,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () => open(directory),
                  child: const Text('重试读取文件夹'),
                );
              }
              if (!snapshot.hasData) {
                return const SizedBox(
                  height: 48,
                  child: Center(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final folder in snapshot.data!)
                    TextButton.icon(
                      onPressed: () => open('$directory$folder/'),
                      icon: const Icon(Icons.folder_outlined, size: 18),
                      label: Text(
                        directory.isEmpty
                            ? (folder == 'Download' ? '下载' : '文档')
                            : folder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                      ),
                    ),
                ],
              );
            },
          ),
          if (directory.isNotEmpty) ...[
            TextButton.icon(
              onPressed: newFolder,
              style: TextButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
              icon: const Icon(Icons.create_new_folder_outlined, size: 18),
              label: const Text('新建文件夹'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, directory),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
              child: const Text('保存到此处'),
            ),
          ],
        ],
      ),
    );
    return Scaffold(
      body: MediaQuery.sizeOf(context).shortestSide < 280
          ? RoundWatchFrame(room: true, child: list)
          : SafeArea(
              child: Padding(padding: const EdgeInsets.all(16), child: list),
            ),
    );
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }
}
