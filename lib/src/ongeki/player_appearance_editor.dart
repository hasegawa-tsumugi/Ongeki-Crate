import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../theme.dart';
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
    if (_busy) return;
    FocusScope.of(context).unfocus();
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
    if (_busy) return;
    FocusScope.of(context).unfocus();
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
      if (!mounted) return;
      setState(
          () => _error = widget.avatar ? '保存失败，请确认图片有效后重试。' : '称号保存失败，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.avatar ? '编辑头像' : '编辑称号'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Semantics(
                liveRegion: true,
                child: Text(_error!,
                    style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.error))),
        ]),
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
                        child: Semantics(
                            selected: _plate == i,
                            child: Chamfer(
                                edge: _plate == i,
                                padding: EdgeInsets.zero,
                                fill: context.controlSurface,
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                      foregroundColor: context.cardInk,
                                      padding: const EdgeInsets.all(8)),
                                  key: ValueKey('title-option-$i'),
                                  onPressed: _busy
                                      ? null
                                      : () => setState(() => _plate = i),
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                            '${_plate == i ? '✓ ' : ''}底板 ${i + 1}'),
                                        SizedBox(
                                            width: double.infinity,
                                            height: 30,
                                            child: PlayerTitle(
                                                text: _title.text, plate: i)),
                                      ]),
                                )))),
                ],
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
      ));
}
