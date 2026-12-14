/// sdvx.in 的 O.N.G.E.K.I. 谱面图层。
///
/// 它不提供整图，而是一首歌三张同尺寸的 webp：底色、音符、判定线，
/// 叠起来就是谱面。曲库里的 `chartLink` 已经带了目录、id 与难度后缀
/// （`01/01029exp`、LUNATIC 是 `luna/01061luna`），所以这里不用再抓索引。
library;

const String sdvxHost = 'https://sdvx.in';

class ChartLayers {
  const ChartLayers({
    required this.background,
    required this.notes,
    required this.barline,
    required this.viewer,
    required this.sdvxId,
    required this.suffix,
  });

  final String background;
  final String notes;
  final String barline;

  /// 网页版查看器，图层加载不出来时的退路。
  final String viewer;

  final String sdvxId;
  final String suffix;

  List<String> get stacked => [background, barline, notes];
}

/// `01/01029exp` → 三层 URL。格式不认识时返回 null。
ChartLayers? chartLayersFor(String? chartLink, {String host = sdvxHost}) {
  if (chartLink == null) return null;
  final parts = chartLink.trim().split('/');
  if (parts.length != 2) return null;
  final dir = parts[0];
  final leaf = parts[1];
  if (dir.isEmpty || leaf.length < 6) return null;

  // 后缀长度不一样：LUNATIC 是 `luna`（4 位），其余是 3 位。
  // 必须先匹配长的，否则 `01061luna` 会被切成 id=01061l + una。
  String? suffix;
  for (final candidate in _knownSuffixes) {
    if (leaf.endsWith(candidate) && leaf.length > candidate.length) {
      suffix = candidate;
      break;
    }
  }
  if (suffix == null) return null;
  final id = leaf.substring(0, leaf.length - suffix.length);
  if (id.isEmpty) return null;

  return ChartLayers(
    background: '$host/ongeki/$dir/bg/${id}bg.webp',
    notes: '$host/ongeki/$dir/obj/data$id$suffix.webp',
    barline: '$host/ongeki/$dir/bg/${id}bar.webp',
    viewer: '$host/ongeki/_/viewer.php?id=$id&diff=$suffix',
    sdvxId: id,
    suffix: suffix,
  );
}

/// 难度在 sdvx.in 里的后缀，长后缀必须排在前面。
const List<String> _knownSuffixes = [
  'luna',
  'na2',
  'bsc',
  'adv',
  'exp',
  'mst',
];
