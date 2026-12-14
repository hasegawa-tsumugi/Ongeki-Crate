import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'player_appearance.dart';
import 'player_card.dart';

class PlayerAppearanceEditor extends StatefulWidget {
  const PlayerAppearanceEditor(
      {super.key,
      required this.store,
      this.avatar = false,
      this.pickAvatar = pickPlayerAvatar});
  final PlayerAppearanceStore store;
  final bool avatar;
  final Future<Uint8List?> Function() pickAvatar;
  @override
  State<PlayerAppearanceEditor> createState() => _PlayerAppearanceEditorState();
}

class _PlayerAppearanceEditorState extends State<PlayerAppearanceEditor> {
  late final _title = TextEditingController(text: widget.store.value.title);
  late int? _plate = widget.store.value.plate;
  Uint8List? _bytes;
  bool _remove = false;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await widget.pickAvatar();
      if (mounted && bytes != null) {
        setState(() {
          _bytes = bytes;
          _remove = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = '无法读取图片，请重新选择。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.save(
          title: _title.text,
          plate: _plate,
          avatarBytes: _bytes,
          removeAvatar: _remove);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = '保存失败，请确认图片有效后重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.avatar ? '编辑头像' : '编辑称号'),
        content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.avatar) ...[
                  Center(
                      child: SizedBox(
                          width: 112,
                          height: 112,
                          child: PlayerAvatar(
                              path: _remove
                                  ? null
                                  : widget.store.value.avatarPath,
                              bytes: _bytes))),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                      onPressed: _busy ? null : _pick,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('选择图片')),
                  TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                                _remove = true;
                                _bytes = null;
                              }),
                      child: const Text('移除头像')),
                  const Text('仅保存在本机，点击保存后生效。'),
                ] else ...[
                  TextField(
                      controller: _title,
                      onChanged: (_) => setState(() {}),
                      enabled: !_busy,
                      maxLength: 60,
                      decoration: const InputDecoration(
                          labelText: '称号文字', hintText: '留空即不显示文字')),
                  const SizedBox(height: 12),
                  const Text('称号底板'),
                  TextButton(
                      onPressed:
                          _busy ? null : () => setState(() => _plate = null),
                      child: Text(_plate == null ? '✓ 无底板' : '无底板')),
                  for (var i = 0; i < playerTitleAssets.length; i++)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: OutlinedButton(
                          key: ValueKey('title-option-$i'),
                          onPressed:
                              _busy ? null : () => setState(() => _plate = i),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('${_plate == i ? '✓ ' : ''}底板 ${i + 1}'),
                            SizedBox(
                                width: double.infinity,
                                height: 30,
                                child:
                                    PlayerTitle(text: _title.text, plate: i)),
                          ]),
                        )),
                ],
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ],
            ))),
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('取消')),
          FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? '处理中…' : '保存')),
        ],
      );
}
