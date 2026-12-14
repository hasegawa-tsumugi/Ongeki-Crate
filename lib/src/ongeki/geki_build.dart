/// 把「一堆逐曲成绩」重建成 O.N.G.E.K.I. 的 B50 三框。
///
/// 私服查分只给逐曲记录，不给服务端已经切好的 New10 / Best50 / P50，
/// 所以这里按图上的规则自己分框：
///   New 10  = 加入版本 = 当前版本（1.60 的 client 只算 1.60 加的谱），按 TS rate 取前 10
///   Best 50 = 其余版本（< 当前版本），按 TS rate 取前 50
///   P 分 50 = 全部谱，按白金分 rate 取前 50
/// BONUS TRACK 与定数未知的谱不进框（它们不计分）。
///
/// 曲名/定数有两条路：私服只给游戏内部 `musicId`，要靠
/// [OngekiMusicIds]（AquaDX `all-music.json`）换成曲名与定数；
/// 官服给的是曲名，直接对定数表。两边最后都落到 [GekiRecord]。
library;

import '../domain.dart';
import '../score/score_model.dart';
import 'geki_model.dart';
import 'music_db.dart';
import 'music_ids.dart';
import 'rating.dart';
import 'versions.dart';

/// 曲库 id 前四位 → Song。
///
/// 曲库 id 是 6 位（`520100` = 曲目 5201 + 章节后缀）。这条链路只在
/// 「服务端 musicId 恰好等于曲库前缀」的服上有效 —— 真正的私服不是这样，
/// 所以它现在只作为 [OngekiMusicIds] 查不到时的兜底。
Map<String, Song> buildLibraryIndex(Dataset dataset) {
  final index = <String, Song>{};
  for (final song in dataset.songs) {
    if (song.id.length < 4) continue;
    index.putIfAbsent(song.id.substring(0, 4), () => song);
  }
  return index;
}

/// 取 id 前四位。兼容 `5201`、`5201.0`、`#5201` 这几种脏形态。
String normalizeMusicId(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';
  if (digits.length >= 4) return digits.substring(0, 4);
  return digits.padLeft(4, '0');
}

class GekiBuildResult {
  const GekiBuildResult({
    required this.best,
    required this.unmatched,
    required this.withoutLamp,
    this.withoutConst = 0,
    this.removed = 0,
    this.baseMissing = 0,
    this.total = 0,
  });

  final GekiBest best;

  /// 连曲名都查不出来的条数 —— 这才是真正的数据缺口。
  final int unmatched;

  /// 服务端没给 FC/AB/FB 标记的条数 —— 这些谱的 rate 会偏低。
  final int withoutLamp;

  /// 曲名查到了但没有定数的条数。多数是 LUNATIC 0（宴难度）与 BONUS，
  /// 这两类本来就不进 rating，不算错误。
  final int withoutConst;

  /// 已下架（otoge-db `deleted`）因而不计分的条数。机台同样不算它们。
  final int removed;

  /// 机台名单里有、但服务端逐曲明细里没有的格数。
  final int baseMissing;

  /// 参与计算的成绩总条数（含未匹配的）。
  final int total;
}

/// 一条成绩落到哪个池子、定数取哪个值，都记在 [GekiChart] 上。
class _Resolved {
  _Resolved(this.chart, {this.version = 0, this.title = ''});

  final GekiChart chart;
  final int version;
  final String title;
}

/// 按 Re:Fresh（或旧版）规则从逐曲记录重建 B50。
///
/// [machineBase] 是机台自己写进档案的 `new_rating_base_*` 名单。有它就信它：
/// 成员、名次、名额都照机台，不再自己挑（机台已排除下架谱、已用当时的定数）。
/// 没有它才退回「按 rate 排序 + 排除下架谱」的本地推算。
GekiBuildResult buildGekiBest({
  required List<GekiRecord> records,
  required Dataset dataset,
  required OngekiMusicDb db,
  OngekiMusicIds? musicIds,
  required String server,
  String player = '',
  int? client,
  int? shown,
  bool? refresh,
  bool hasLampData = false,
  MachineRatingBase? machineBase,
  bool includeRemoved = false,
}) {
  final refreshRules = refresh ?? isRefreshClient(client);
  final currentVersion = client == null ? null : family(client);
  final library = buildLibraryIndex(dataset);

  final newPool = <GekiChart>[];
  final bestPool = <GekiChart>[];
  final platPool = <GekiChart>[];
  final byKey = <String, GekiChart>{};
  var unmatched = 0;
  var withoutLamp = 0;
  var withoutConst = 0;
  var removed = 0;

  for (final record in records) {
    final resolved = _resolve(
      record: record,
      db: db,
      musicIds: musicIds,
      library: library,
      client: client,
    );
    if (resolved == null) {
      unmatched++;
      continue;
    }
    if (!hasLampData && !record.fc && !record.ab && !record.fb) withoutLamp++;

    final chart = resolved.chart;
    if (chart.removed && !includeRemoved) {
      removed++;
      continue;
    }
    if (!chart.known) {
      // BONUS TRACK 与 LUNATIC 0 本来就不计分，只统计「有曲名却没定数」的。
      if (!chart.bonus) withoutConst++;
      continue;
    }

    if (refreshRules) {
      chart.rate = tsRate(
        chart.constValue!,
        record.score,
        bestScore: chart.bestScore,
        fc: chart.fc,
        ab: chart.ab,
        fb: chart.fb,
      );
      chart.ps = psRate(chart.constValue!, chart.stars);
    } else {
      chart.rate = oldRate(chart.constValue!, record.score);
    }
    byKey[chart.key] = chart;

    // 新曲窗口 = 当前版本（或其家族）新增的谱；没拿到 client 版本时按
    // 「>= Re:Fresh」退化处理，这也是私服最常见的情况。
    final isNew = refreshRules && _isNew(resolved.version, currentVersion, client);
    if (isNew) {
      newPool.add(chart);
    } else {
      bestPool.add(chart);
    }
    if (refreshRules) platPool.add(chart);
  }

  int byRate(GekiChart a, GekiChart b) => (b.rate ?? 0).compareTo(a.rate ?? 0);
  int byPlatinum(GekiChart a, GekiChart b) => (b.ps ?? 0).compareTo(a.ps ?? 0);

  newPool.sort(byRate);
  bestPool.sort(byRate);
  platPool.sort(byPlatinum);

  final best = GekiBest(
    server: server,
    player: player,
    client: client,
    shown: shown,
    refresh: refreshRules,
  );

  var baseMissing = 0;
  final base = machineBase;
  if (base != null && !base.isEmpty) {
    // 名单模式：机台给什么就是什么。P 框的星数也按机台记的，缺了才用明细折算。
    List<GekiChart> frameOf(
      List<MachineChartSlot> slots, {
      bool platinum = false,
    }) {
      final out = <GekiChart>[];
      for (final slot in slots) {
        final chart = byKey[slot.key];
        if (chart == null) {
          baseMissing++;
          continue;
        }
        if (!platinum) {
          out.add(chart);
          continue;
        }
        final stars = slot.stars > 0 ? slot.stars : chart.stars;
        out.add(chart.withStars(stars));
      }
      return out;
    }

    best
      ..new10 = frameOf(base.newBest)
      ..best50 = frameOf(base.best)
      ..plat50 = refreshRules ? frameOf(base.platinum, platinum: true) : const [];
  } else {
    best
      ..new10 = newPool.take(10).toList()
      ..best50 = bestPool.take(50).toList()
      ..plat50 = refreshRules ? platPool.take(50).toList() : const [];
  }

  return GekiBuildResult(
    best: best,
    unmatched: unmatched,
    withoutLamp: withoutLamp,
    withoutConst: withoutConst,
    removed: removed,
    baseMissing: baseMissing,
    total: records.length,
  );
}

/// 一条记录 → 曲名 + 定数 + 版本。
_Resolved? _resolve({
  required GekiRecord record,
  required OngekiMusicDb db,
  required OngekiMusicIds? musicIds,
  required Map<String, Song> library,
  required int? client,
}) {
  final diffId = record.diff == lunaticDiff
      ? lunaticDiff
      : record.diff.clamp(0, 3);
  final index = diffIndex(diffId);
  final isLunatic = diffId == lunaticDiff;

  // 一、游戏内部 musicId → all-music 的曲名/作者/版本/各难度定数。
  final ref = musicIds?[record.musicId];
  // 二、兜底：musicId 前四位 == 曲库 id 前四位（老服 / 导入数据）。
  final song = ref == null && record.musicId != null
      ? library[normalizeMusicId(record.musicId!.toString())]
      : null;

  final title = ref?.title ?? (record.title.isNotEmpty ? record.title : song?.title);
  if (title == null || title.isEmpty) return null;

  final entry = db.match(
    title,
    artist: ref?.composer ?? song?.artist,
    lunatic: isLunatic,
  );

  // 定数：以游戏侧 `notes.lv` 为准，它是机台算 rating 时真正用的那一份；
  // otoge-db 只在游戏侧缺值时补（新曲有时先上表、后补 all-music）。
  // 实测机台名单：notes 口径 45/50 吻合、otoge 只 38/50，两处倒挂正好落在
  // 两源不一致的 ツムギボシ（13.7/13.8）与 WakeUP（12.6/12.5）。
  final constValue = ref?.levelAt(index) ?? entry?.constOf(diffId, client);

  // 已从街机下架的谱不计分 —— 机台的名单里同样没有它们（うまぴょい伝説
  // MASTER 1,004,315 本该排第 5，机台三个 base 里一个都没有它）。
  final removed = entry != null && entry.removedConst(diffId) != null;

  final version = entry?.version ?? ref?.version ?? 0;
  final chart = GekiChart(
    musicId: record.musicId ?? 0,
    diff: diffId,
    title: entry?.title ?? title,
    score: clampScore(record.score),
    constValue: constValue,
    bestScore: clampScore(record.bestScore > record.score
        ? record.bestScore
        : record.score),
    fc: record.fc,
    ab: record.ab,
    fb: record.fb,
    stars: record.effectiveStars,
    platinum: record.platinum,
    bonus: entry?.bonus ?? false,
    removed: removed,
  );
  return _Resolved(chart, version: version, title: title);
}

/// 新曲窗口归属。
///
/// 拿到 client 版本时严格按「当前版本」判：1.60 的客户端只把 1.60 新增的
/// 谱算新曲（1.50 的谱在那时已经算旧曲了）。拿不到版本就退回「>= Re:Fresh」。
bool _isNew(int songVersion, int? currentVersion, int? client) {
  if (songVersion <= 0) return false;
  if (currentVersion == null) return isNewSong(songVersion, client);
  return songVersion >= currentVersion;
}

/// 文字版 B50，用来在测试和分享里核对。
String renderGekiText(
  GekiBest best, {
  int bestLimit = 15,
  int platLimit = 10,
}) {
  final lines = <String>[
    '音击 · ${best.server} · ${best.versionLabel}',
    best.player.isEmpty ? '?' : best.player,
  ];
  final calc = best.calc;
  final shown = best.shown;
  if (calc == null) {
    lines.add('Rating ${shown == null ? '?' : formatRating(shown)}（旧版规则）');
  } else if (shown == null || calc == shown) {
    lines.add('Rating ${formatRating(calc)}');
  } else {
    final diff = calc - shown;
    lines.add(
      'Rating ${formatRating(shown)}'
      '（计算 ${formatRating(calc)}，${diff > 0 ? '+' : '-'}${formatRating(diff.abs())}）',
    );
  }

  final stats = best.frameStats();
  void section(String title, List<GekiChart> charts, int? limit, bool platinum,
      FrameStat stat) {
    if (charts.isEmpty) return;
    final head = stat.count == 0
        ? '── $title ──'
        : (stat.average == stat.contrib
            ? '── $title（均 +${formatRating(stat.average)}）──'
            : '── $title（均 ${formatRating(stat.average)} · '
                '+${formatRating(stat.contrib)}）──');
    lines.add(head);
    final sorted = [...charts]..sort((a, b) =>
        (b.valueFor(platinumFrame: platinum) ?? 0)
            .compareTo(a.valueFor(platinumFrame: platinum) ?? 0));
    final shownCharts = limit == null ? sorted : sorted.take(limit).toList();
    for (var i = 0; i < shownCharts.length; i++) {
      final chart = shownCharts[i];
      final value = chart.valueFor(platinumFrame: platinum);
      final constText =
          chart.constValue == null ? '?' : formatConst(chart.constValue!);
      final tail = platinum
          ? '★${chart.stars.clamp(0, 5)}'
          : '${formatScore(chart.score)} ${chart.rank}'
              '${chart.lamp.isEmpty ? '' : ' ${chart.lamp}'}';
      lines.add(
        '${(i + 1).toString().padLeft(2)}. ${chart.title} '
        '[${chart.diffName} $constText] $tail → '
        '${value == null ? '—' : formatRating(value)}',
      );
    }
    if (limit != null && sorted.length > limit) {
      lines.add('    …还有 ${sorted.length - limit} 首');
    }
  }

  section('新曲 10', best.new10, null, false, stats['new']!);
  section('旧曲 50', best.best50, bestLimit, false, stats['best']!);
  if (best.refresh) {
    section('P 分 50', best.plat50, platLimit, true, stats['plat']!);
  }
  final unknown = best.unknown;
  if (unknown.isNotEmpty) {
    lines.add('有 ${unknown.length} 张谱没有定数，没算进去');
  }
  return lines.join('\n');
}
