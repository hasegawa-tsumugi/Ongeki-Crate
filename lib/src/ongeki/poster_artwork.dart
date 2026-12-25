/// 海报里的曲绘：`musicId` → 曲库文件名 → 字节 → 解码后的位图。
///
/// 私服的 `musicId` 是游戏内部编号，和曲库的 `id`（520100 那种）没有算术关系，
/// 所以只能靠**曲名**对：音击曲名来自 `assets/ongeki_music_ids.json`，曲绘文件名
/// 来自随包曲库 `assets/songs-2026.10.15.json`。两边都用 [ongekiNorm] 折叠后比，
/// 实测 1306 首能对上 1115 首（85.4%）—— 剩下的画「?」占位，不影响出图。
///
/// 位图在截图前一次性解码好再交给 [RawImage]：`Image` 系列控件是异步解码的，
/// 屏幕外那棵树只活两帧，等不到解码完成，截出来就是一片空白。
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show DefaultCacheManager;

import '../repository.dart' show jacketBases;
import 'geki_model.dart';
import 'music_db.dart' show ongekiNorm;

/// 取一张曲绘的原始字节。null 表示没取到（画占位）。
typedef PosterJacketLoader = Future<Uint8List?> Function(String artwork);

/// 默认实现：和界面上 `_Jacket` 同一份磁盘缓存、同三条镜像。
///
/// 缓存命中时不发请求，所以第二次出图基本不用等。
Future<Uint8List?> loadPosterJacketBytes(String artwork) async {
  final cache = DefaultCacheManager();
  for (final base in jacketBases) {
    try {
      final file = await cache.getSingleFile('$base$artwork', key: artwork);
      final bytes = await file.readAsBytes();
      if (bytes.isNotEmpty) return bytes;
    } catch (_) {
      // 换下一条镜像，全挂就当没有。
    }
  }
  return null;
}

/// 可替换只为测试 —— 真实实现要网络和磁盘。
@visibleForTesting
PosterJacketLoader posterJacketLoader = loadPosterJacketBytes;

/// `musicId` → 曲绘文件名。两条资源都随包，只解析一次。
@visibleForTesting
Future<Map<int, String>> posterArtworkIndex() async {
  final cached = _indexCache;
  if (cached != null) return cached;
  return _indexPending ??= _buildIndex();
}

Map<int, String>? _indexCache;
Future<Map<int, String>>? _indexPending;

Future<Map<int, String>> _buildIndex() async {
  try {
    final library = jsonDecode(
      await rootBundle.loadString('assets/songs-2026.10.15.json'),
    );
    final byTitle = <String, String>{};
    for (final item in (library['songs'] as List)) {
      if (item is! Map) continue;
      final title = item['title'];
      final artwork = item['artwork'];
      if (title is String && artwork is String && artwork.isNotEmpty) {
        byTitle[ongekiNorm(title)] = artwork;
      }
    }
    final ids = jsonDecode(
      await rootBundle.loadString('assets/ongeki_music_ids.json'),
    );
    final out = <int, String>{};
    (ids as Map).forEach((key, value) {
      final musicId = int.tryParse('$key');
      if (musicId == null || value is! Map) return;
      final name = value['name'];
      if (name is! String) return;
      final artwork = byTitle[ongekiNorm(name)];
      if (artwork != null) out[musicId] = artwork;
    });
    return _indexCache = out;
  } catch (_) {
    // 资源读不到（例如测试环境没挂 assets）：当作全都没有，画占位。
    return _indexCache = const {};
  }
}

/// 解码后的曲绘缓存（按曲绘文件名）。第二次出图基本不用再解码。
///
/// 一张 124² 的 RGBA 位图约 61KB，一整套 B50 约 110 张 = 6.7MB —— 比重新解码
/// 一次（还要等磁盘/网络）划算得多。上限 [_cacheCap]，超了按 LRU 丢，
/// **正在这次出图里用到的绝不丢**。
final Map<String, ui.Image> _decoded = <String, ui.Image>{};
const int _cacheCap = 256;

/// 清缓存（测试用；真机上没必要，进程退出自然释放）。
@visibleForTesting
void clearPosterJacketCache() {
  for (final image in _decoded.values) {
    image.dispose();
  }
  _decoded.clear();
}

void _evictBeyondCap(Set<String> keep) {
  if (_decoded.length <= _cacheCap) return;
  for (final key in _decoded.keys.toList()) {
    if (_decoded.length <= _cacheCap) break;
    if (keep.contains(key)) continue;
    _decoded.remove(key)?.dispose();
  }
}

/// 一张海报里所有曲绘。同一张曲绘被两条谱面引用时共用同一个 [ui.Image]。
class PosterJackets {
  PosterJackets._(this._byChart, this._unique, {this.owned = true});

  /// `chart.key`（`musicId:diff`）→ 位图。
  final Map<String, ui.Image> _byChart;
  final Set<ui.Image> _unique;

  /// 位图是否归自己所有。缓存里的那张不归 —— 下一张海报还要用，
  /// 这里 dispose 掉会让第二次生成画出「已释放的图片」。
  final bool owned;

  /// 没有任何曲绘时用这个，省掉一次加载。
  ///
  /// 用可变集合：`dispose()` 会清空它们，`const {}` 会抛
  /// 「Cannot change an unmodifiable set」。
  factory PosterJackets.none() =>
      PosterJackets._(<String, ui.Image>{}, <ui.Image>{});

  /// 测试用：直接给「chart.key → 位图」。
  ///
  /// 这里**接管**这些位图的生命周期 —— 调用方把图交出来之后不要再自己 dispose。
  factory PosterJackets.fromImages(Map<String, ui.Image> byChart) =>
      PosterJackets._(Map.of(byChart), byChart.values.toSet());

  ui.Image? imageFor(GekiChart chart) => _byChart[chart.key];

  /// 有曲绘的谱面数，页脚用来提示「多少张没找到图」。
  int get count => _byChart.length;

  bool get isEmpty => _byChart.isEmpty;

  void dispose() {
    if (owned) {
      for (final image in _unique) {
        image.dispose();
      }
    }
    _unique.clear();
    _byChart.clear();
  }
}

/// 把 [best] 里所有谱面的曲绘取下来并解码成位图。
///
/// - 按曲绘文件名去重，最多同时取 [workers] 张；
/// - 整轮有 [budget] 预算，超时就用手上已经拿到的（宁可少几张图，不能让
///   「生成长图」一直转圈）；
/// - 任何一张失败都只是少一张图，不抛异常。
Future<PosterJackets> loadPosterJackets(
  GekiBest best, {
  PosterJacketLoader? loader,
  Duration budget = const Duration(seconds: 10),
  int workers = 6,
  int decodeWidth = 124,
  void Function(int done, int total)? onProgress,
}) async {
  final index = await posterArtworkIndex();
  final fetch = loader ?? posterJacketLoader;
  final charts = <GekiChart>[
    ...best.new10,
    ...best.best50,
    ...best.plat50,
    ...best.recent10,
  ];
  final wanted = <GekiChart, String>{
    for (final chart in charts)
      if (index[chart.musicId] case final artwork?) chart: artwork,
  };
  if (wanted.isEmpty) return PosterJackets.none();

  final unique = wanted.values.toSet().toList();
  final decoded = <String, ui.Image>{};
  var settled = 0;
  onProgress?.call(0, unique.length);
  final deadline = DateTime.now().add(budget);
  var cursor = 0;

  Future<void> worker() async {
    while (true) {
      final at = cursor++;
      if (at >= unique.length) return;
      if (DateTime.now().isAfter(deadline)) return;
      final artwork = unique[at];
      final cached = _decoded[artwork];
      if (cached != null) {
        decoded[artwork] = cached;
        onProgress?.call(++settled, unique.length);
        continue;
      }
      try {
        final bytes = await fetch(artwork).timeout(const Duration(seconds: 5));
        if (bytes != null && bytes.isNotEmpty) {
          final image = await _decode(bytes, decodeWidth);
          if (image != null) {
            decoded[artwork] = image;
            _decoded[artwork] = image;
          }
        }
      } catch (_) {
        // 这一张没有就算了。
      } finally {
        // 成功失败都算「这一张处理完了」——进度条不能因为缺图卡住不动。
        onProgress?.call(++settled, unique.length);
      }
    }
  }

  await Future.wait([for (var i = 0; i < workers; i++) worker()]);

  _evictBeyondCap(decoded.keys.toSet());

  final byChart = <String, ui.Image>{};
  wanted.forEach((chart, artwork) {
    final image = decoded[artwork];
    if (image != null) byChart[chart.key] = image;
  });
  // 位图在缓存里，不归这张海报所有。
  return PosterJackets._(byChart, byChart.values.toSet(), owned: false);
}

Future<ui.Image?> _decode(Uint8List bytes, int width) async {
  ui.Codec? codec;
  try {
    codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
  }
}
