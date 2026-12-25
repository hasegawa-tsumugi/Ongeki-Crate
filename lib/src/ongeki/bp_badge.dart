/// 官方 BATTLE POINT 段位旗。
///
/// 图不是自己画的：`assets/ongeki_rank/badge_XX.png` 由官方素材
/// `UI_CMN_Signage_UserRank_BG_0X`（旗面）与 `UI_CMN_Signage_UserRank_Rank_XX`
/// （段位名）按客户端 `ANM_SWH_UserBP_00` 的叠放关系离线合成，一张图对应一档。
///
/// 旗面上那行 `BATTLE POINT` 是素材自带的，数字由游戏运行时写进下面的空槽。
/// 槽位一档一份记在 [bpBadgeNumberSlots] 里（见 `outputs/gen_badge_slots.py`）。
library;

import 'package:material_ui/material_ui.dart';

import 'bp_badge_slots.dart';
import 'bp_rank.dart';

class BpRankBadge extends StatelessWidget {
  const BpRankBadge({
    super.key,
    required this.level,
    this.width = 54,
    this.battlePoint,
  });

  /// 0..24，越界或为 null 时不渲染。
  final int? level;
  final double width;

  /// 写进旗面数字槽的 BATTLE POINT；null 时槽留空（不知道数就别瞎填）。
  final int? battlePoint;

  static String assetFor(int level) =>
      'assets/ongeki_rank/badge_${level.toString().padLeft(2, '0')}.png';

  @override
  Widget build(BuildContext context) {
    final level = this.level;
    if (level == null || level < 0 || level >= bpRankNames.length) {
      return const SizedBox.shrink();
    }
    final image = Image.asset(
      assetFor(level),
      width: width,
      fit: BoxFit.fitWidth,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      semanticLabel: 'BP 段位 ${bpRankNames[level]}',
      errorBuilder: (context, _, __) => const SizedBox.shrink(),
    );
    final size = bpBadgeSizes[level];
    final slot = bpBadgeNumberSlots[level];
    final point = battlePoint;
    if (size == null || slot == null || point == null) return image;
    final scale = width / size[0];
    return SizedBox(
      width: width,
      height: size[1] * scale,
      child: Stack(children: [
        Positioned.fill(child: image),
        Positioned(
          left: slot[0] * scale,
          top: slot[1] * scale,
          width: slot[2] * scale,
          height: slot[3] * scale,
          // 槽位是量出来的，字数一变（0 → 20000）就靠 contain 缩，不溢出。
          child: FittedBox(
            fit: BoxFit.contain,
            child: Text('$point',
                maxLines: 1,
                style: TextStyle(
                    height: 1,
                    color: const Color(0xFF2E3A3B),
                    fontWeight: FontWeight.w800,
                    fontSize: slot[3] * scale,
                    letterSpacing: -0.5)),
          ),
        ),
      ]),
    );
  }
}
