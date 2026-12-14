/// O.N.G.E.K.I. rating 数学。
///
/// 全部用「千分位整数」（1 分 = 1000）计算。游戏里每一档都是截断而不是
/// 四舍五入，用浮点累加会差出 1 分，所以这里一次浮点运算都不做。
///
/// Re:Fresh（1.50+）单曲 TS rate =
///   分数项（定数 + 分段线性偏移）
///   + 分数标记（SS +0.1 / SSS +0.2 / SSS+ +0.3）
///   + FULL BELL +0.05
///   + 通关标记（FC +0.1 / AB +0.3 / AB+ +0.35）
/// 单曲 PS rate = 星数(0..5) × 定数² / 1000。
/// bright MEMORY 及更早（≤1.45）只用分数项，封顶 定数+2.000。
library;

/// 理论值上限。服务端会把理论值谱面存成 1,010,001 / 1,010,002，
/// 拿到任何分数都要先 [clampScore]。
const int ongekiMaxScore = 1010000;

/// 每张卡都按这个上限截断，否则理论值谱面会多算分。
int clampScore(int score) =>
    score < 0 ? 0 : (score > ongekiMaxScore ? ongekiMaxScore : score);

const List<(int, int)> _refreshPoints = [
  (1010000, 2000),
  (1007500, 1750),
  (1000000, 1250),
  (990000, 750),
  (970000, 0),
  (900000, -4000),
  (800000, -6000),
];

const List<(int, int)> _oldPoints = [
  (1007500, 2000),
  (1000000, 1500),
  (970000, 0),
  (900000, -4000),
];

const List<(int, String)> rankBorders = [
  (1007500, 'SSS+'),
  (1000000, 'SSS'),
  (990000, 'SS'),
  (970000, 'S'),
  (940000, 'AAA'),
  (900000, 'AA'),
  (850000, 'A'),
  (800000, 'BBB'),
  (750000, 'BB'),
  (700000, 'B'),
  (500000, 'C'),
  (0, 'D'),
];

/// 向下取整除法。
///
/// Dart 的 `~/` 是向零截断，而游戏的截断在负数时是向 -∞ —— 这段分段表里
/// `hv - lv` 全是负数，用 `~/` 会在每个分数段边界上差 1 分。
int _floorDiv(int a, int b) {
  final q = a ~/ b;
  return (a % b != 0 && a < 0) ? q - 1 : q;
}

/// 定数（如 14.7）→ 千分位（14700）。
int constK(double value) => (value * 1000).round();

int? _interp(List<(int, int)> points, int c, int score) {
  final top = points.first;
  if (score >= top.$1) return c + top.$2;
  for (var i = 0; i + 1 < points.length; i++) {
    final hi = points[i].$1;
    final hv = points[i].$2;
    final lo = points[i + 1].$1;
    final lv = points[i + 1].$2;
    if (score >= lo && score < hi) {
      return c + lv + _floorDiv((hv - lv) * (score - lo), hi - lo);
    }
  }
  return null;
}

/// Re:Fresh 分数项，千分位，截断。
int scorePart(double constValue, int score) {
  final c = constK(constValue);
  final v = _interp(_refreshPoints, c, score);
  if (v != null) return v < 0 ? 0 : v;
  if (score < 500000) return 0;
  // 800,000 → 定数-6.000，500,000 → 0，与定数无关（图上的斜率）。
  final low = _floorDiv((c - 6000) * (score - 500000), 300000);
  return low < 0 ? 0 : low;
}

/// 分数标记。按「历史最高分」算，不是本次用来算 rate 的那个分 ——
/// 这两个在服务端是两个独立字段，混用会算少。
int scoreMarkBonus(int bestScore) {
  if (bestScore >= 1007500) return 300;
  if (bestScore >= 1000000) return 200;
  if (bestScore >= 990000) return 100;
  return 0;
}

/// 通关标记：AB+ 必须是「AB 且打到 1,010,000」。
int lampBonus({
  required bool fc,
  required bool ab,
  required int bestScore,
}) {
  if (ab && bestScore >= ongekiMaxScore) return 350;
  if (ab) return 300;
  if (fc) return 100;
  return 0;
}

/// Re:Fresh 单曲 rate（New / Best 框），千分位。
///
/// [bestScore] 是这张谱历史最高技术分，缺省时等于 [score]。
int tsRate(
  double constValue,
  int score, {
  int? bestScore,
  bool fc = false,
  bool ab = false,
  bool fb = false,
}) {
  final best = score > (bestScore ?? 0) ? score : (bestScore ?? 0);
  return scorePart(constValue, score) +
      scoreMarkBonus(best) +
      (fb ? 50 : 0) +
      lampBonus(fc: fc, ab: ab, bestScore: best);
}

/// Re:Fresh 白金分 rate，千分位。彩虹星（6）当 5 算。
int psRate(double constValue, int stars) {
  final s = stars.clamp(0, 5);
  final c10 = (constValue * 10).round();
  return (s * c10 * c10) ~/ 100;
}

/// 白金分 → 星数：94/95/96/97/98% 依次给 1..5 星，94% 以下 0 星。
int starsOf(int platinum, int platinumMax) {
  if (platinumMax <= 0) return 0;
  final pct = platinum * 100 / platinumMax;
  const borders = [(98, 5), (97, 4), (96, 3), (95, 2), (94, 1)];
  for (final (border, star) in borders) {
    if (pct >= border) return star;
  }
  return 0;
}

/// bright MEMORY（≤1.45）单曲 rate，千分位。
int oldRate(double constValue, int score) {
  final c = constK(constValue);
  final v = _interp(_oldPoints, c, score);
  if (v != null) return v < 0 ? 0 : v;
  // 900,000 以下保持 AA 段斜率（每 175 分 -0.01），不落到负。
  final low = c - 4000 - _floorDiv((900000 - score) * 10 + 174, 175);
  return low < 0 ? 0 : low;
}

/// 档位 rating：三段各自求和后除以 50，千分位截断。
int refreshTotal(
  Iterable<int> new10,
  Iterable<int> best50,
  Iterable<int> plat50,
) {
  var sum = 0;
  for (final value in new10) {
    sum += value;
  }
  for (final value in best50) {
    sum += value;
  }
  for (final value in plat50) {
    sum += value;
  }
  return _floorDiv(sum, 50);
}

/// 技术分 → 评级（SSS+ / SSS / … / D）。
String rankOf(int score) {
  for (final (border, name) in rankBorders) {
    if (score >= border) return name;
  }
  return 'D';
}

/// 服务端只给 techScoreRank（9/10/11/12），用它反推「该档最低分」当分数标记的输入。
const Map<int, int> _rankFloor = {
  12: 1007500,
  11: 1000000,
  10: 990000,
  9: 970000,
};

int scoreFromRank(int? techRank) => _rankFloor[techRank ?? 0] ?? 0;

/// 千分位 → `21.202`（三位小数，负数带 -）。
String formatRating(int thousandths) {
  final sign = thousandths < 0 ? '-' : '';
  final abs = thousandths.abs();
  return '$sign${abs ~/ 1000}.${(abs % 1000).toString().padLeft(3, '0')}';
}

/// 千分位 → `14.700` 之外的「一位小数」写法，用于显示定数。
String formatConst(double value) => value.toStringAsFixed(1);
