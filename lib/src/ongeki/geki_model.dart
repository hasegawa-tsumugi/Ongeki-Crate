/// 服务器中立的 O.N.G.E.K.I. 成绩类型 —— 出图、文字、统计都只认这一层。
///
/// 加一家新服时只需要把它的响应转成 [GekiChart]，展示层不用动。
library;

import 'music_db.dart';
import 'rating.dart';
import 'versions.dart';

/// 服务器中立的一条逐曲成绩。
///
/// 各家的响应形状差得远（私服 `UserMusicDetail`、官服网页表格、导入的 JSON），
/// 但归纳到这几个字段就够了。`musicId` 与 `title` 至少要有其一：
/// 私服给编号不给曲名，官服给曲名不给编号。
class GekiRecord {
  const GekiRecord({
    this.musicId,
    this.title = '',
    required this.diff,
    required this.score,
    this.bestScore = 0,
    this.platinum = 0,
    this.platinumMax = 0,
    this.stars = 0,
    this.fc = false,
    this.ab = false,
    this.fb = false,
  });

  /// 游戏内部编号；官服那条链路拿不到。
  final int? musicId;

  final String title;

  /// 游戏难度 id：0-3，10 = LUNATIC。
  final int diff;

  final int score;

  /// 历史最高技术分。私服的 `techScoreMax` 本身就是最高分，两值相同。
  final int bestScore;

  final int platinum;
  final int platinumMax;

  /// 现货星数；0 时由 [platinum] / [platinumMax] 折算。
  final int stars;

  final bool fc;
  final bool ab;
  final bool fb;

  /// 真正的星数：优先服务端直接给的，其次按白金分比值折算。
  int get effectiveStars => stars > 0 ? stars : starsOf(platinum, platinumMax);
}

/// 机台上传的 rating 名单里的一格。
///
/// `userGeneralDataList` 的 `new_rating_base_*` 是机台自己切好的三框名单，
/// 每格形如 `musicId:diff:techScore:platinumScoreMax:star`。它既是「该不该算
/// 这首歌」的唯一权威（机台已排除下架谱、已按当时的定数算完），也是缺 lamp
/// 字段时唯一能拿到机台分数的来源。
class MachineChartSlot {
  const MachineChartSlot({
    required this.musicId,
    required this.diff,
    this.score = 0,
    this.platinumMax = 0,
    this.stars = 0,
  });

  final int musicId;

  /// 游戏难度 id：0-3，10 = LUNATIC。
  final int diff;

  /// 机台记的最高技术分。
  final int score;

  final int platinumMax;

  /// 白金分星数（机台填 0 多半是这服没回白金分）。
  final int stars;

  /// 名单里的同一条谱。
  String get key => '$musicId:$diff';
}

/// 机台在 `userGeneralDataList` 里切好的三段名单。
class MachineRatingBase {
  const MachineRatingBase({
    this.best = const [],
    this.newBest = const [],
    this.platinum = const [],
  });

  /// `new_rating_base_best`：旧曲框 50 格。
  final List<MachineChartSlot> best;

  /// `new_rating_base_new_best`：新曲框（机台最多填 10 格）。
  final List<MachineChartSlot> newBest;

  /// `new_rating_base_p_score`：白金分框 50 格。
  final List<MachineChartSlot> platinum;

  bool get isEmpty => best.isEmpty && newBest.isEmpty && platinum.isEmpty;

  /// 两框加起来出现过的所有 `mid:diff`。
  Set<String> get keys => {
        for (final slot in [...best, ...newBest, ...platinum]) slot.key,
      };

  static const empty = MachineRatingBase();
}

class GekiChart {
  GekiChart({
    required this.musicId,
    required this.diff,
    required this.title,
    required this.score,
    this.constValue,
    this.bestScore = 0,
    this.fc = false,
    this.ab = false,
    this.fb = false,
    this.stars = 0,
    this.platinum = 0,
    this.bonus = false,
    this.removed = false,
    this.rate,
    this.ps,
  });

  final int musicId;

  /// 游戏难度 id：0-3，10 = LUNATIC。
  final int diff;

  final String title;

  /// 技术分（已按 1,010,000 截断）。
  final int score;

  /// 定数；null 表示未知谱面（不计入 rating）。
  final double? constValue;

  /// 这张谱的历史最高分，分数标记按它算。
  final int bestScore;

  final bool fc;
  final bool ab;
  final bool fb;

  /// 白金分星数（6 = 彩虹，当 5 算）。
  final int stars;

  final int platinum;

  /// BONUS TRACK：显示但不计分。
  final bool bonus;

  /// 已从街机下架：机台不给它算 rating，所以这里也不入框。
  final bool removed;

  /// TS rate，千分位。
  int? rate;

  /// 白金分 rate，千分位。
  int? ps;

  bool get known => constValue != null && !bonus;

  /// 与 [MachineChartSlot.key] 同一口径，用来对上机台名单。
  String get key => '$musicId:$diff';

  /// 只换星数的副本（P 框用机台记的星数，但同一个 chart 也出现在 TS 框里）。
  GekiChart withStars(int newStars) => GekiChart(
        musicId: musicId,
        diff: diff,
        title: title,
        score: score,
        constValue: constValue,
        bestScore: bestScore,
        fc: fc,
        ab: ab,
        fb: fb,
        stars: newStars,
        platinum: platinum,
        bonus: bonus,
        removed: removed,
        rate: rate,
        ps: constValue == null ? ps : psRate(constValue!, newStars),
      );

  String get diffName => ongekiDiffShort[diffIndex(diff)];

  String get rank => rankOf(score);

  String get lamp {
    final best = score > bestScore ? score : bestScore;
    if (ab && best >= ongekiMaxScore) return 'AB+';
    if (ab) return 'AB';
    if (fc) return 'FC';
    return '';
  }

  /// 卡片上显示的那个千分值：白金分框看 ps，其余看 rate。
  int? valueFor({required bool platinumFrame}) => platinumFrame ? ps : rate;
}

class FrameStat {
  const FrameStat({
    required this.count,
    required this.sum,
    required this.average,
    required this.contrib,
  });

  /// 计入的谱面数。
  final int count;

  /// 合计，千分位。
  final int sum;

  /// 平均，千分位。
  final int average;

  /// 这一段给档位 rating 加了多少（sum ÷ 50）。
  final int contrib;
}

class GekiBest {
  GekiBest({
    required this.server,
    required this.player,
    this.client,
    this.shown,
    this.refresh = true,
    this.showPlatinum = true,
    this.suppliedStats,
  });

  /// 数据来源标识：`aqua` / `munet` / `rin` / `official`。
  final String server;

  final String player;

  /// 客户端版本码（151 = 1.51）；null 表示未知，按最新规则算。
  final int? client;

  /// 服务端自己显示的 rating，千分位。
  int? shown;

  final bool refresh;

  bool showPlatinum;

  /// 站方已按自己的口径算好的各框合计（如 Otogame 的 N10 只取 3 首）；
  /// 提供后不再按本地 50 格规则重算。
  final Map<String, FrameStat>? suppliedStats;

  bool get externallyRated => suppliedStats != null;

  List<GekiChart> new10 = [];
  List<GekiChart> best50 = [];
  List<GekiChart> plat50 = [];
  List<GekiChart> recent10 = [];

  String get versionLabel => client == null
      ? (refresh ? 'Re:Fresh' : 'bright MEMORY')
      : versionName(client);

  /// 定数未知或 BONUS 的谱面 —— 它们没算进 rating，界面要提示。
  List<GekiChart> get unknown => [new10, best50, plat50, recent10]
      .expand((frame) => frame)
      .where((chart) => !chart.known)
      .toList();

  /// 按图上的规则自己算出来的档位 rating；旧版规则还没确认，返回 null。
  int? get calc {
    if (!refresh || externallyRated) return null;
    return refreshTotal(
      new10.where((c) => c.known).map((c) => c.rate ?? 0),
      best50.where((c) => c.known).map((c) => c.rate ?? 0),
      plat50.where((c) => c.known).map((c) => c.ps ?? 0),
    );
  }

  /// 服务端显示值与自算值的差（千分位）。不一致通常意味着服务端还在用旧规则。
  int? get delta {
    final computed = calc;
    final actual = shown;
    if (computed == null || actual == null) return null;
    return computed - actual;
  }

  Map<String, FrameStat> frameStats() {
    if (suppliedStats case final supplied?) return supplied;
    FrameStat statOf(List<GekiChart> charts, bool platinum) {
      final values = charts
          .where((c) => c.known)
          .map((c) => (platinum ? c.ps : c.rate) ?? 0)
          .toList();
      final sum = values.fold<int>(0, (a, b) => a + b);
      final count = values.length;
      return FrameStat(
        count: count,
        sum: sum,
        average: count == 0 ? 0 : sum ~/ count,
        contrib: sum ~/ 50,
      );
    }

    return {
      'new': statOf(new10, false),
      'best': statOf(best50, false),
      'plat': statOf(plat50, true),
    };
  }
}
