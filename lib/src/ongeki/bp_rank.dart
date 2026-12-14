/// 来自 build/il/full.cs 的 BpRankTableRecord 表（1033–1059 行）。
///
/// 下标就是 [BpRankIDEnum] 的 EnumValue，也是官方段位图
/// `assets/ongeki_rank/badge_XX.png` 的编号；第五列 AnimationState
/// 决定旗面 `UI_CMN_Signage_UserRank_BG_0X`，由 `ANM_SWH_UserBP_00`
/// 的 `_bpBase.patternNumber` 使用。
const List<String> bpRankNames = <String>[
  '新入生',
  '十级',
  '九级',
  '八级',
  '七级',
  '六级',
  '五级',
  '四级',
  '三级',
  '二级',
  '一级',
  '初段',
  '二段',
  '三段',
  '四段',
  '五段',
  '六段',
  '七段',
  '八段',
  '九段',
  '十段',
  '奏伝',
  '奏華',
  '奏夢',
  '奏星',
];

/// 每档的 BATTLE POINT 下限，与表里的 Lower 一列一致。
const List<int> bpRankLowers = <int>[
  0,
  200,
  500,
  1000,
  1500,
  2000,
  2500,
  3000,
  3500,
  4000,
  4500,
  5000,
  6000,
  7000,
  8000,
  9000,
  10000,
  11000,
  12000,
  13000,
  14000,
  15000,
  17000,
  19000,
  20000,
];

/// 0..24；BP 缺失或非法时返回 null。
int? bpRankIndex(num? battlePoint) {
  if (battlePoint == null || !battlePoint.isFinite || battlePoint < 0) {
    return null;
  }
  var index = 0;
  for (var i = 0; i < bpRankLowers.length; i++) {
    if (battlePoint >= bpRankLowers[i]) index = i;
  }
  return index;
}

/// 段位文字。官方图缺失时作为回退与无障碍标签使用。
String? bpRank(num? battlePoint) {
  final index = bpRankIndex(battlePoint);
  return index == null ? null : bpRankNames[index];
}
