import 'dart:ui' as ui;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Rect;
import 'package:songquery_flutter/src/bar_fusion.dart';
import 'package:songquery_flutter/src/bar_morph.dart';

/// 胶囊与右侧钮**全程分离**（2026-12-01 按视频定）。
///
/// ## 口径变更
///
/// 11-29 用户点名要过「融球（液桥）」，那时这个文件守的是「脖子够不够粗」。
/// 12-01 用户看了两段 iOS 26 录屏后改口：「按视频：去掉融球」。视频逐帧量过
/// —— 左块与胶囊最接近的一帧（按住膨胀峰值 f029）间隙只剩 15px
/// （≈4dp @390dp 屏），两者**仍然是分离的**，中间一条清晰黑缝，全程没有液桥。
///
/// 所以现在守的是反面：任何进度下两块都不能连起来。
///
/// ## 为什么用 `liquidFusionOutline` 而不是截图
///
/// Skia 下 `isRuntimeShaderSupported == false`，截图走 `_PlainFusion`
/// （纯 CPU 轮廓 + 表面色），没有折射也没有 rim —— 玻璃在纯色背景上几乎
/// 不可见。`liquidFusionOutline()` 就是合成器那条路径 clip 模糊用的那份
/// 轮廓，量它才准。
void main() {
  /// 真实几何：390dp 屏，栏宽 343.2（两侧各 6% 边距），高 52，
  /// 钮贴右端，胶囊右沿离钮 `gapOf`（屏宽 2.5% = 9.75dp）。
  const h = 52.0;
  const gap = 9.75;
  const barW = 343.2;
  const btnLeft = barW - h;
  const btnRight = btnLeft + h;
  const cell = h + gap;
  const fieldFull = barW - cell * 2;

  /// 胶囊在这一帧的矩形 —— 必须和 `search_bar.dart` 里一字不差。
  ///
  /// 右沿钉在钮侧、**不往钮里探**（overlap 恒 0）；成形前宽高相等（正圆
  /// 鼓包），成形后高度封顶、只拉长。不做最小宽度兜底。
  Rect capsuleRect(double t) {
    final width = fieldFull * fieldGrow(t);
    final fieldLeft = btnLeft - gap - width;
    final shape = fusionCapsuleShape(
      right: fieldLeft + width,
      width: width,
      barHeight: h,
    );
    return Rect.fromLTRB(shape.left, shape.top, shape.right, shape.bottom);
  }

  ui.Path outlineAt(double t) {
    final width = fieldFull * fieldGrow(t);
    return liquidFusionOutline(
      [
        if (width > .5) LiquidBlob(capsuleRect(t)),
        const LiquidBlob(Rect.fromLTRB(btnLeft, 0, btnRight, h)),
      ],
      smoothing: fusionSmoothingRest,
      devicePixelRatio: 1,
    );
  }

  /// 间隙中点这一列有多少填充（0 = 完全断开）。
  ///
  /// 只有在胶囊比间隙宽很多时这个数才有意义；胶囊还没长过间隙时不作判据。
  double fillAtGap({required ui.Path outline, required double atY}) {
    const x = btnLeft - gap / 2;
    return outline.contains(ui.Offset(x, atY)) ? 1 : 0;
  }

  test('任何进度下两块玻璃都不相连', () {
    var checked = 0;
    for (var i = 0; i <= 100; i++) {
      final t = i / 100;
      final width = fieldFull * fieldGrow(t);
      // 胶囊还没长过间隙时，间隙里本来就不该有东西 —— 先跳过。
      if (width <= gap + 2) continue;
      final outline = outlineAt(t);
      // 纵向取三处：栏中、栏高 1/4、3/4。液桥会从中间先连上。
      for (final y in <double>[h / 2, h * .25, h * .75]) {
        expect(fillAtGap(outline: outline, atY: y), 0,
            reason: 't=${t.toStringAsFixed(2)}（胶囊宽 '
                '${width.toStringAsFixed(1)}dp，间隙 $gap dp）'
                ' 在 y=${y.toStringAsFixed(1)} 处连上了 —— 融球应该已经删掉');
      }
      checked++;
    }
    expect(checked, greaterThan(50), reason: '有效采样太少，用例在守空气');
  });

  test('胶囊形状：成形前是正圆，成形后高度封顶', () {
    // 宽 < 栏高 → 宽高相等，圆角被夹到半边长 = 正圆。
    final drop = fusionCapsuleShape(right: 200, width: 30, barHeight: h);
    expect(drop.right - drop.left, closeTo(30, 1e-9));
    expect(drop.bottom - drop.top, closeTo(30, 1e-9),
        reason: '成形前必须宽高相等，否则是竖条而不是「正在冒头的水珠」');
    // 垂直居中。
    expect(drop.top, closeTo((h - 30) / 2, 1e-9));

    // 宽 > 栏高 → 高度封顶在栏高，只拉长。
    final pill = fusionCapsuleShape(right: 200, width: 180, barHeight: h);
    expect(pill.bottom - pill.top, closeTo(h, 1e-9));
    expect(pill.left, closeTo(200 - 180, 1e-9), reason: '右沿钉死，只往左长');

    // 宽度 0 → 退化成一个点（调用方不该建这个 blob）。
    final zero = fusionCapsuleShape(right: 200, width: 0, barHeight: h);
    expect(zero.left, closeTo(200, 1e-9));
    expect(zero.bottom - zero.top, closeTo(0, 1e-9));
  });

  test('按压形变：等比鼓 4dp、中心不动，跟手倾 + 拉伸', () {
    // 2026-12-02 用户：「按键所有的包括效果手感都参考 0.1.3 beta9」。
    // beta9 是库的 `LiquidButton`，它的按压形变来自 `LiquidPressDeformation`：
    // 等比鼓 `1 + 4/栏高`，再加跟手倾斜与沿拖动方向的拉伸。
    //
    // 期望值全部写字面量：52dp 的钮按住到底 = 52 × (1 + 4/52) = 56dp。
    const base = Rect.fromLTWH(0, 0, 63, 63);
    expect(pressDeformRect(base, progress: 0), base,
        reason: 'progress=0 必须精确等于原矩形');

    final peak = pressDeformRect(base, progress: 1);
    expect(peak.width, closeTo(67, 1e-9), reason: '等比鼓 4dp（63 + 4）');
    expect(peak.height, closeTo(67, 1e-9), reason: '宽高同比，不是压扁');
    expect(peak.center.dx, closeTo(base.center.dx, 1e-9),
        reason: '按住不动时中心不动');
    expect(peak.center.dy, closeTo(base.center.dy, 1e-9));

    // 中间量单调。
    var prev = base.width;
    for (var a = 0.0; a <= 1.0; a += .05) {
      final r = pressDeformRect(base, progress: a);
      expect(r.width, greaterThanOrEqualTo(prev - 1e-9));
      prev = r.width;
    }

    // 跟手：往右拖 → 整体右移，且横向被拉长一点（纵向不变）。
    final drag = pressDeformRect(base,
        progress: 1, travel: const Offset(40, 0));
    expect(drag.center.dx, greaterThan(peak.center.dx),
        reason: '玻璃应该朝手指倾');
    expect(drag.width, greaterThan(peak.width),
        reason: '沿拖动方向被拉伸');
    expect(drag.height, closeTo(peak.height, 1e-6),
        reason: '横向拖动不该改高度');

    // 倾斜有上界：位移永远小于 min 边（`tanh` 的作用）。
    final far = pressDeformRect(base,
        progress: 1, travel: const Offset(4000, 0));
    expect(far.center.dx - base.center.dx, lessThan(base.width));
  });
}
