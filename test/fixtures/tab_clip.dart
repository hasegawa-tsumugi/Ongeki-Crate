import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songquery_flutter/src/bottom_bar.dart';

/// 搜索态下面板内容必须收干净，且只留第一格。
///
/// ## 为什么不再是「面板不在树里」
///
/// 2026-12-01 之前，搜索态靠 `panelOpacity` 把面板内容整块淡掉（透明度到 0
/// 时连子树都不建），所以断言写的是 `find.byType(LiquidBottomTabs),
/// findsNothing`。
///
/// 那条口径是错的：视频（B 段 f36）里左块显示的就是**面板第一格的内容本身**，
/// 只是可见范围收成一格。按旧口径做出来的效果是左圆里空无一物 —— 用户
/// 2026-12-01 的原话是「为什么你把按键和图标改了，不要改」。
///
/// 所以守的是「面板一直在树上，可见宽度 ≈ 一格」。裁切边界比玻璃多留一格
/// （2026-12-02，给最后一格留出淡出的身位），所以这里按 `[h, 2h]` 判。
void expectTabsClippedToCircle(WidgetTester tester) {
  expect(
    find.byKey(const ValueKey('bar-tabs-clip')),
    findsOneWidget,
    reason: '搜索态面板内容层不见了 —— 左圆里会空无一物',
  );
  // 量的是**裁切形状**，不是布局矩形：`ClipRect` 的布局尺寸跟着整条栏走，
  // 只有 clipper 才反映「露出来多宽」。
  final ro = tester.renderObject<RenderClipRect>(
      find.byKey(const ValueKey('bar-tabs-clip')));
  final clip = ro.clipper!.getClip(ro.size);
  final ctx = tester.element(find.byKey(const ValueKey('bar-tabs-clip')));
  // 栏高不再是固定 64dp：2026-12-02 起 = 屏幕长边 7%（390×844 屏上 59.1dp）。
  // 所以判据一律用 `heightOf`，不能写字面量 64。
  final h = LiquidGlassBar.heightOf(ctx);
  expect(
    clip.width,
    lessThanOrEqualTo(h + 2),
    reason: '搜索态露出得太多（不该超过一条栏高），'
        '实际 ${clip.width.toStringAsFixed(1)}dp',
  );
  expect(
    clip.width,
    greaterThanOrEqualTo(h * .9),
    reason: '搜索态收得过窄 —— 第一格会被切掉一角，'
        '实际 ${clip.width.toStringAsFixed(1)}dp（栏高 ${h.toStringAsFixed(1)}dp）',
  );
}
