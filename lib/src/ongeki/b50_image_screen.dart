/// B50 分享图：生成 → 在 App 内查看 → 存相册 / 分享出去。
///
/// 三个副作用都做成可替换的顶层变量（和 `jacketBytesLoader` 同一个套路）：
/// 渲染要真实图层、保存要系统相册、分享要平台通道，单元测试里都跑不了。
library;

import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../glass_hint.dart';
import '../theme.dart';
import 'b50_poster.dart';
import 'geki_model.dart';
import 'rating.dart';

typedef PosterRenderer = Future<Uint8List> Function(
  BuildContext context,
  GekiBest best,
  String stamp, {
  void Function(int done, int total)? onJackets,
});
typedef PosterSaver = Future<void> Function(Uint8List bytes, String name);
typedef PosterSharer = Future<void> Function(
    Uint8List bytes, String name, String text);

/// 默认实现：屏幕外排版 + `toImage`。见 `b50_poster.dart`。
@visibleForTesting
PosterRenderer b50PosterRenderer = _renderPoster;

/// 默认实现：写进 `Pictures/Ongeki Crate/`。
@visibleForTesting
PosterSaver b50PosterSaver = _saveToGallery;

/// 默认实现：系统分享面板，带走 PNG 与一段文字。
@visibleForTesting
PosterSharer b50PosterSharer = _sharePng;

Future<Uint8List> _renderPoster(
  BuildContext context,
  GekiBest best,
  String stamp, {
  void Function(int done, int total)? onJackets,
}) =>
    captureB50Poster(context, best, stamp: stamp, onJackets: onJackets);

Future<void> _saveToGallery(Uint8List bytes, String name) async {
  if (!await Gal.hasPermission(toAlbum: true) &&
      !await Gal.requestPermission(toAlbum: true)) {
    throw StateError('没有存储权限');
  }
  await Gal.putImageBytes(bytes, album: 'Ongeki Crate', name: name);
}

Future<void> _sharePng(Uint8List bytes, String name, String text) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: 'image/png', name: '$name.png')],
    text: text,
    subject: 'ONGEKI B50',
  ));
}

class B50ImageScreen extends StatefulWidget {
  const B50ImageScreen({super.key, required this.best});

  final GekiBest best;

  @override
  State<B50ImageScreen> createState() => _B50ImageScreenState();
}

class _B50ImageScreenState extends State<B50ImageScreen> {
  Uint8List? _bytes;
  String? _error;
  bool _busy = false;
  bool _saving = false;
  bool _sharing = false;

  /// 生成中的阶段提示。取曲绘要下载上百张，光转圈不给字会让人以为卡死。
  String? _stage;

  /// 生成时刻固定一次：长图页脚的日期和相册文件名必须是同一时间。
  late final DateTime _at = DateTime.now();

  String get _stamp =>
      '${_at.year}-${_two(_at.month)}-${_two(_at.day)} '
      '${_two(_at.hour)}:${_two(_at.minute)}';

  String get _name =>
      'ongeki-b50-${_at.year}${_two(_at.month)}${_two(_at.day)}'
      '-${_two(_at.hour)}${_two(_at.minute)}';

  static String _two(int value) => value.toString().padLeft(2, '0');

  @override
  void initState() {
    super.initState();
    _generate();
  }

  Future<void> _generate() async {
    setState(() {
      _busy = true;
      _error = null;
      _stage = null;
    });
    try {
      final bytes = await b50PosterRenderer(
        context,
        widget.best,
        _stamp,
        onJackets: (done, total) {
          if (!mounted) return;
          final text = done >= total ? null : '正在准备曲绘 $done / $total';
          if (text == _stage) return;
          setState(() => _stage = text);
        },
      );
      if (!mounted) return;
      setState(() => _bytes = bytes);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '生成失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final bytes = _bytes;
    if (bytes == null || _saving) return;
    setState(() => _saving = true);
    glassHint.show('正在保存…');
    try {
      await b50PosterSaver(bytes, _name);
      glassHint.show('已保存到相册');
    } catch (error) {
      glassHint.show(error is StateError ? error.message : '保存失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    final bytes = _bytes;
    if (bytes == null || _sharing) return;
    setState(() => _sharing = true);
    try {
      await b50PosterSharer(bytes, _name, _shareText(widget.best));
    } catch (error) {
      glassHint.show('分享失败');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  static String _shareText(GekiBest best) {
    final rating = best.shown ?? best.calc;
    final who = best.player.isEmpty ? 'ONGEKI' : best.player;
    return '$who 的 ONGEKI B50'
        '${rating == null ? '' : ' · Rating ${formatRating(rating)}'}'
        ' · ${best.versionLabel}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF15111C),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 12, 6),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'B50 分享图',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _RoundButton(
                      semantics: '关闭',
                      icon: Icons.close,
                      onTap: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(child: _body(context)),
              _actions(context),
            ],
          ),
        ),
      );

  Widget _body(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '长图没生成出来',
                style: TextStyle(color: Colors.white, fontSize: 14),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFB4ADC2), fontSize: 12),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const ValueKey('b50-retry-button'),
                onPressed: _generate,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final bytes = _bytes;
    if (bytes == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(height: 12),
            Text(
              _stage ?? '正在生成长图…',
              key: const ValueKey('b50-stage'),
              style: const TextStyle(color: Color(0xFFB4ADC2), fontSize: 12),
            ),
          ],
        ),
      );
    }
    // 按屏宽铺满、可上下拖、可双指放大。1872 像素宽的长图直接 fit 进一屏会缩成
    // 手指宽的一条，字全看不清 —— 长图的价值就是逐行读，不是看缩略图。
    // `constrained: false` 时 InteractiveViewer 不强制压到父约束里，纵向拖动才有
    // 意义（否则子节点永远和视口一样高，拖不动）。
    return InteractiveViewer(
      constrained: false,
      minScale: 1,
      maxScale: 4,
      boundaryMargin: const EdgeInsets.symmetric(vertical: 24),
      child: Image.memory(
        bytes,
        key: const ValueKey('b50-poster-image'),
        width: MediaQuery.sizeOf(context).width,
        fit: BoxFit.fitWidth,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final ready = _bytes != null && !_busy;
    final style = FilledButton.styleFrom(
      backgroundColor: AppPalette.magenta,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(46),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        children: [
          Text(
            _error == null && _bytes != null ? '上下拖动查看 · 双指放大' : '',
            style: const TextStyle(color: Color(0xFF7C7488), fontSize: 11),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('b50-save-button'),
                  style: style,
                  onPressed: ready && !_saving ? _save : null,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Icon(Icons.download_rounded, size: 18),
                  label: Text(_saving ? '保存中…' : '保存到相册'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const ValueKey('b50-share-button'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: ready && !_sharing ? _share : null,
                  icon: _sharing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share, size: 18),
                  label: Text(_sharing ? '分享中…' : '分享'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 黑底上的圆形图标钮。和曲绘查看器右上角那两枚同一观感。
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.semantics,
    required this.icon,
    required this.onTap,
  });

  final String semantics;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: semantics,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0x66000000),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
        ),
      );
}
