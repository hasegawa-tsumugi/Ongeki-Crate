/// 曲库版本标签 → 公开版原创版本标志。
///
/// `assets/ongeki_logos/` 下是公开快照自绘的纯色文字占位图，不复刻官方 Logo。
/// 键必须与 `assets/songs-demo.json` 里的 `releaseTag` 逐字一致（含大小写与点号）。
library;

/// `releaseTag` 原文 → 资源相对路径（相对 assets 根）。
///
/// 键必须与 `assets/songs-*.json` 里的 `releaseTag` 逐字一致（含大小写与点号）。
const Map<String, String> releaseLogoAssets = <String, String>{
  'ONGEKI': 'assets/ongeki_logos/ongeki.webp',
  'ONGEKI Plus': 'assets/ongeki_logos/ongeki_plus.png',
  'RED': 'assets/ongeki_logos/red.png',
  'RED Plus': 'assets/ongeki_logos/red_plus.png',
  'SUMMER': 'assets/ongeki_logos/summer.png',
  'SUMMER Plus': 'assets/ongeki_logos/summer_plus.png',
  'bright': 'assets/ongeki_logos/bright.png',
  'bright MEMORY Act.1': 'assets/ongeki_logos/bright_memory_act1.png',
  'bright MEMORY Act.2': 'assets/ongeki_logos/bright_memory_act2.png',
  'bright MEMORY Act.3': 'assets/ongeki_logos/bright_memory_act3.png',
  'Re:Fresh': 'assets/ongeki_logos/refresh.png',
  'Re:Fresh Act.2': 'assets/ongeki_logos/refresh_act2.png',
};

/// 取版本标签对应的 logo；未知标签返回 null（调用方退回文字显示）。
String? releaseLogoAsset(String? releaseTag) {
  if (releaseTag == null) return null;
  return releaseLogoAssets[releaseTag.trim()];
}

/// 带 Act 编号的竖版图需要更高的显示高度，编号在 72dp 下会太小。
const Set<String> stackedReleaseTags = <String>{
  'bright MEMORY Act.1',
  'bright MEMORY Act.2',
  'bright MEMORY Act.3',
  'Re:Fresh Act.2',
};

/// 版本 logo 的基础显示高度（dp，字号倍率另乘）。
double releaseLogoBaseHeight(String? releaseTag) =>
    stackedReleaseTags.contains(releaseTag?.trim()) ? 96 : 72;
