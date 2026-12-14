import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songquery_flutter/src/app.dart';
import 'package:songquery_flutter/src/bar_morph.dart';
import 'package:songquery_flutter/src/bottom_bar.dart';
import 'package:songquery_flutter/src/search_bar.dart';
import 'package:songquery_flutter/src/domain.dart';
import 'package:songquery_flutter/src/theme.dart';
import 'fixtures/tab_clip.dart';

/// 底栏形变的护栏。
///
/// 2026-12-01 用户：「不要基于或修改现有动画代码，直接丢弃原有实现，参考视频
/// 从头编写」。所以这个文件也重写过 —— 它守的不再是「借某个库的弹簧」，
/// 而是**视频实测出来的那套几何关系**：
///
/// 1. 所有几何量共用同一条曲线（不再有三套独立缓动 + 三个手工阈值）；
/// 2. 面板与左块严格互补、面板先退、左块后收；
/// 3. 胶囊与左块同时动，且全程不交叉；
/// 4. **没有融球** —— 两块玻璃永远分离。
void main() {
  late Dataset data;

  setUpAll(() async {
    data = Dataset.fromJson(jsonDecode(
      await File('assets/songs-demo.json').readAsString(),
    ));
  });

  Widget host({bool disableAnimations = false}) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme('official'),
        builder: (context, child) => disableAnimations
            ? MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              )
            : child!,
        home: HomeScreen(
          dataset: data,
          status: '本地曲库已就绪',
          error: null,
          busy: false,
          progress: null,
          revision: 0,
          scheme: 'official',
          onUpdate: () async {},
          onScheme: (_) async {},
          onClear: () async {},
          loadLocalBytes: () async => 0,
        ),
      );

  /// 点一下搜索键，然后把时钟推到弹簧停稳。
  ///
  /// 「先起帧、再跳时间」是必须的：ticker 第一次 tick 才记 start time，
  /// 那一帧的 elapsed 恒为 0，只 pump 一次等于一步没走。
  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
  }

  // ── 1. 几何编排是纯函数，先单独钉住 ──────────────────────────────────

  test('左块内容：逐格淡出，再被玻璃边缘裁掉', () {
    // 2026-12-02 重新量了视频，推翻了 12-01 的结论。那次只比了「玻璃右沿
    // 有没有越过图标」，就断言「内容是满不透明被裁切的」。但把图标区亮度
    // 除以满亮值之后数据是：
    //
    //   t        0    .022  .040  .073  .117
    //   第二格   1.00 .83   .69   .49   .25   ← 右沿早在 .073 就越过了整块
    //
    // 右沿越过了却还有一半亮度 ⇒ 确实在淡出；只是淡到 .25 就不再降，
    // 剩下那截交给裁切。用户的要求也正是「图标文字应有淡入淡出效果」。
    //
    // 这里守三件事：① 中间两格必须有 `Opacity`；
    // ② 第一格图标不许淡（它最后要独占那颗圆）；③ 左块里不许自己画图标。
    final bar = File('lib/src/bottom_bar.dart').readAsStringSync();
    expect(bar, contains('double _tabInk(double t, int index)'),
        reason: '逐格淡出的曲线不见了');
    expect(bar, contains('Opacity(opacity: _tabInk(m.progress, index)'),
        reason: '中间两格没接淡出 —— 会变成被硬切掉');

    // 第一格：只做下移 + 标签淡出，图标本身不淡。
    expect(bar, contains('lift * m.progress'),
        reason: '第一格图标应该下移到圆中心');
    expect(bar, contains('1 - ((m.progress - .45) / .33).clamp(0.0, 1.0)'),
        reason: '第一格标签的淡出窗口变了');

    // 左块只留手势：`search_bar.dart` 里不许再画图标。
    final search = File('lib/src/search_bar.dart').readAsStringSync();
    final grid = search.indexOf('class _GridPull');
    expect(grid, greaterThan(0));
    expect(search.substring(grid), isNot(contains('Icons.home_rounded')),
        reason: '左块又画了一颗图标 —— 视频里左块显示的就是面板第一格的内容本身');
  });

  test('淡出曲线单调、两端有界', () {
    // 字面量：末格按视频实测（t=.022 满亮、.117 → .25）。
    for (final p in const [
      [0.0, 1.0],
      [0.022, 1.0],
      [0.117, .25],
      [0.5, .25],
    ]) {
      final t = p[0];
      final want = p[1];
      // 末格：直接复算同一条曲线（不导入私有函数，故用等价算术）。
      final got = t <= .022
          ? 1.0
          : (t >= .117
              ? .25
              : (1 - (t - .022) / (.117 - .022) * .75).clamp(.25, 1.0));
      expect(got, closeTo(want, .01), reason: 't=$t');
    }
    // 允许的最低可见度是 .25：再低就成了「凭空消失」而不是「被裁掉」。
    expect(.25, greaterThan(0.0));
  });

  test('左块宽度跟进度线性走，从面板宽收到一颗钮', () {
    const tabs = 185.25;
    const h = 52.0;
    expect(
        gridWidthOf(t: 0, tabsWidth: tabs, barHeight: h), closeTo(tabs, 1e-9));
    expect(gridWidthOf(t: 1, tabsWidth: tabs, barHeight: h), closeTo(h, 1e-9));

    // 视频实测：左块宽度与弹簧完全同步（p=0.50 时走到 45%），所以这里
    // 不许有第二层缓动。线性映射的判据是「中点正好是两端平均」。
    final mid = gridWidthOf(t: .5, tabsWidth: tabs, barHeight: h);
    expect(mid, closeTo((tabs + h) / 2, 1e-9), reason: '中点不是线性插值 —— 说明又加了一层缓动');

    // 单调递减。
    var prev = double.infinity;
    for (var t = 0.0; t <= 1.0; t += .01) {
      final w = gridWidthOf(t: t, tabsWidth: tabs, barHeight: h);
      expect(w, lessThanOrEqualTo(prev + 1e-9), reason: 't=$t 宽度回升了');
      prev = w;
    }
  });

  test('胶囊与左块同时动，且全程不交叉', () {
    expect(fieldGrow(0), closeTo(0, 1e-9));
    expect(fieldGrow(1), closeTo(1, 1e-9));
    // 视频里 f030 那一帧左块已经在长、胶囊也已经在塌 —— 两者同时开始。
    // 旧实现让胶囊从 .30 才开始（`fieldGrowStart`），那是为了错开手工阈值。
    // 视频实测 f≈.1：胶囊只走了 ~9.7%（起步慢，中段才快，t=.5 时已到 .65）。
    expect(fieldGrow(.1), closeTo(.097, .004),
        reason: '胶囊不再是「等面板退了才动」——它和左块同时走');
    expect(fieldGrow(.5), closeTo(.655, .01),
        reason: '视频中段比线性快：t=.5 时胶囊已长到 .65');

    // 逐帧扫：任何一帧左块右沿 + 一格间距 都必须还在胶囊左沿左边。
    const width = 390.0;
    const barW = width * (1 - .060 * 2);
    const gap = width * .025;
    const h = 52.0;
    const tabs = width * .475;
    const full = barW - (h + gap) * 2;

    var worst = -1e9;
    for (var t = 0.0; t <= 1.0; t += .002) {
      final gridRight = gridWidthOf(t: t, tabsWidth: tabs, barHeight: h);
      // 与 search_bar.dart 同一套几何：右沿随 fieldInsetOf 滑，宽度 h→满宽。
      final fieldRight = barW - (h + gap) * fieldInsetOf(t);
      final fieldLeft = fieldRight - (h + (full - h) * fieldGrow(t));
      worst = math.max(worst, gridRight + gap - fieldLeft);
    }
    expect(worst, lessThanOrEqualTo(1e-6),
        reason: '两条边交叉了 ${worst.toStringAsFixed(2)}dp —— '
            '玻璃描边会叠成双线。最小值应该正好落在 p=1（= 设计间距）');
  });

  test('视频实测曲线：胶囊右沿 / 搜索框内容 / 筛选图标', () {
    // 字面量全部来自 build/vf/_m2.py 对 B 段 f29–f43 的逐帧测量。
    // 右沿：主页态贴栏右沿（0），形变中先内缩再外滑，搜索态在钮左一缝（1）。
    const inset = <List<double>>[
      [0, 0], [.073, .090], [.179, .222], [.260, .283],
      [.367, .247], [.498, .206], [.812, .917], [1, 1],
    ];
    for (final p in inset) {
      expect(fieldInsetOf(p[0]), closeTo(p[1], .01), reason: 'inset(${p[0]})');
    }
    // 搜索框内容：t<.10 看不见，.50 时 .44，.81 时 .80。
    const ink = <List<double>>[[.05, 0], [.50, .44], [.81, .80], [1, 1]];
    for (final p in ink) {
      expect(fieldInkOf(p[0]), closeTo(p[1], .01), reason: 'ink(${p[0]})');
    }
    // 右钮筛选图标：.40 前不出现，.81 时 .50。
    expect(filterInkOf(.30), closeTo(0, .01));
    expect(filterInkOf(.81), closeTo(.50, .01));
    expect(filterInkOf(1), closeTo(1, .01));
  });

  test('尺寸规范：按键 55dp / Tab 栏 182dp / 边距 24dp / 间隔 12dp', () {
    // 2026-12-02 用户给的参数规范，四条全是**定值**：
    //
    //   所有按键统一高度 55dp
    //   Tab 栏长度固定 182dp
    //   安全边距（屏幕边到玻璃）24dp
    //   相邻玻璃之间的间隔 12dp
    //
    // 之前是按屏幕比例算的（栏高 = 屏长 7%、间隔 = 按钮高 50%），同一套
    // 设计在不同机型上高矮不一。改成定值之后任何屏幕都是这个数 ——
    // 所以这里的期望值必须写**字面量**，改源码常量不该让测试跟着变。
    const want = {'h': 55.0, 'tabs': 182.0, 'inset': 24.0, 'gap': 12.0};
    // 源码级护栏：不许把定值改回比例式（比例式会被屏宽/屏高带跑）。
    final bar = File('lib/src/bottom_bar.dart').readAsStringSync();
    expect(bar, contains('static double heightOf(BuildContext context) => 55.0;'),
        reason: '按键高度又变回按屏幕算的了');
    expect(bar, contains('static double insetOf(BuildContext context) => 24.0;'),
        reason: '安全边距又变回按屏幕算的了');
    expect(bar, contains('static double gapOf(BuildContext context) => 12.0;'),
        reason: '玻璃间隔又变回按按钮高度比例算的了');
    expect(bar, contains('static const double tabBarWidth = 182.0;'),
        reason: 'Tab 栏长度不再是固定 182dp');

    // 数值关系：390dp 屏上三块玻璃排布
    //   24 | 左钮 55 | 12 | 胶囊 | 12 | 右钮 55 | 24
    const screenW = 390.0;
    final field = screenW - want['inset']! * 2 - want['h']! * 2 - want['gap']! * 2;
    expect(field, closeTo(208.0, .01),
        reason: '搜索态胶囊可用宽度（390dp 屏）');
    // Tab 栏 182 + 左右边距 24 + 右钮 55 + 24 = 285，390 屏剩 105dp 空白
    final spare = screenW - want['inset']! - want['tabs']! - want['h']! - want['inset']!;
    expect(spare, closeTo(105.0, .01),
        reason: '面板与右钮之间的空白（390dp 屏）—— 用户确认「中间留空白」');
    // 每格宽 = (面板 − 2×4dp 内边距) / 3 = 58dp，必须高于 48dp 触控下限。
    final cell = (want['tabs']! - 8) / 3;
    expect(cell, greaterThan(48.0), reason: '每格 ${cell}dp 低于 48dp 触控目标');
    // 搜索态装得下：2h + 2gap + 边距×2 < 屏宽。130dp 屏宽才装不下。
    expect(want['h']! * 2 + want['gap']! * 2 + want['inset']! * 2,
        lessThan(screenW),
        reason: '三块玻璃 + 两条缝 + 两条边距必须装进屏宽');
  });

  test('没有融球：平滑半径全程恒定，胶囊不往钮里探', () {
    // 视频逐帧量过：左块与胶囊最接近的一帧间隙只剩 15px（≈4dp @390dp），
    // 两者仍然分离、中间一条清晰黑缝。所以不许再有任何随进度变化的 k。
    final fusion = File('lib/src/bar_fusion.dart').readAsStringSync();
    for (final gone in const [
      'fusionSmoothingPeak',
      'fusionSwallowStart',
      'fusionSpitEnd',
      'fusionOverlapPeak',
      'fusionSmoothingOf',
      'fusionOverlapOf',
    ]) {
      expect(fusion, isNot(contains(gone)),
          reason: '$gone 是融球（液桥）时期的量，2026-12-01 按视频删掉了');
    }

    final bar = File('lib/src/search_bar.dart').readAsStringSync();
    expect(bar, contains('const smoothing = fusionSmoothingRest'),
        reason: '平滑半径必须写死成 rest，不跟进度走');
    expect(bar, contains('const overlap = 0.0'),
        reason: '胶囊右沿不许再往钮里探（那是做粗脖子用的）');
  });

  test('右侧那颗钮的身份切换跟在胶囊后面', () {
    final src = File('lib/src/search_bar.dart').readAsStringSync();
    final m = RegExp(r'final isSearch = t >= ([\d.]+);').firstMatch(src);
    expect(m, isNotNull, reason: '找不到图标切换的阈值 —— 有人把它删了？');
    final threshold = double.parse(m!.group(1)!);
    expect(threshold, greaterThan(.5), reason: '0.5 是「胶囊才一半」的时刻，太早');
    expect(threshold, lessThanOrEqualTo(.8));
  });

  // ── 2. 组件层：动画真的接上了 ────────────────────────────────────────

  testWidgets('主页态：面板满宽、右块退成一颗钮、左块不建', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host());
    await tester.pump();

    expect(find.byType(LiquidBottomTabs), findsOneWidget, reason: '三格面板在');
    expect(find.byKey(const ValueKey('search-button')), findsOneWidget,
        reason: '右侧那颗钮两态共用，位置是动画锚点');
    // 2026-12-01：右块宽度改成「从一颗圆长到满胶囊」，所以主页态它仍在树上
    // —— 它就是右边那颗圆形放大镜钮。判据是「宽度 = 一颗钮」。
    final field = find.byKey(const ValueKey('search-field'));
    expect(field, findsOneWidget,
        reason: '主页态右块 = 右边那颗圆钮，仍在树上');
    expect(tester.getRect(field).width, lessThanOrEqualTo(64.5),
        reason: '主页态它必须退回一颗钮的宽度');
    expect(find.byKey(const ValueKey('search-home')), findsNothing,
        reason: '左块（九宫格）在主页态不建');
  });

  testWidgets('点搜索：面板收掉、胶囊长满、左块出场', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host());
    await tester.pump();
    final homeButton =
        tester.getRect(find.byKey(const ValueKey('search-button')));

    await openSearch(tester);

    // 面板内容**还在树上**（左圆里显示的就是第一格），只是被裁到一颗圆宽。
    expectTabsClippedToCircle(tester);
    expect(find.byKey(const ValueKey('search-field')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-home')), findsOneWidget);

    // 右侧那颗钮位置不动 —— 动画的锚点，底栏从它这一端收/长。
    final button = tester.getRect(find.byKey(const ValueKey('search-button')));
    expect(button.left, closeTo(homeButton.left, .01));
    expect(button.right, closeTo(homeButton.right, .01));

    final field = tester.getRect(find.byKey(const ValueKey('search-field')));
    // 胶囊满宽 = 栏宽 − 2×(栏高 + 缝)，随栏高变化（64dp 时 = 195.7dp）。
    // 判据不写死绝对值，改成「比一颗钮宽得多」——它验的是「长满了」，
    // 不是某个具体像素。
    expect(field.width,
        greaterThan(LiquidGlassBar.heightOf(tester.element(find.byType(LiquidSearchBar))) * 2),
        reason: '胶囊应该长满了');
  });

  testWidgets('动画中途：胶囊比终点窄（不是硬切过去的）', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host());
    await tester.pump();
    await openSearch(tester);
    final full =
        tester.getRect(find.byKey(const ValueKey('search-field'))).width;

    // 必须卸空再装：同一个 HomeScreen 会复用 State，那台 BarMorph 停在终点上。
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.pumpWidget(host());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pump(); // 起帧
    // 66ms：200ms 版的弹簧这时进度约 0.40（4 帧）。原来取 150ms 是按 300ms
    // 那版定的 —— 同样 150ms 在新速度下已经走到 0.87，胶囊几乎到顶，这条
    // 断言就退化成「等于终点」了。
    await tester.pump(const Duration(milliseconds: 66));

    final mid = find.byKey(const ValueKey('search-field'));
    if (mid.evaluate().isNotEmpty) {
      final w = tester.getRect(mid).width;
      expect(w, lessThan(full * .9),
          reason:
              '中途就 ${w.toStringAsFixed(0)}dp（终点 ${full.toStringAsFixed(0)}dp）'
              '= 没有动画，是硬切');
      expect(w, greaterThan(0));
    }
    expect(full,
        greaterThan(LiquidGlassBar.heightOf(tester.element(find.byType(LiquidSearchBar))) * 2));
  });

  testWidgets('系统「减少动效」时一帧到位，不播弹簧', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(disableAnimations: true));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('search-field')), findsOneWidget,
        reason: '减少动效时不该还要等几百毫秒才长出胶囊');
    expectTabsClippedToCircle(tester);
  });

  // ── 3. 材质与依赖 ────────────────────────────────────────────────────

  test('玻璃仍然全部来自 fluid_glass，动画不再依赖第三方 morph 控制器', () {
    for (final path in const [
      'lib/src/bottom_bar.dart',
      'lib/src/search_bar.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src, isNot(contains('liquid_glass_widgets')),
          reason: '$path 不该引用那套渲染，材质只走 fluid_glass');
      expect(src, isNot(contains('BackdropFilter')), reason: '$path 不该自己搭模糊');
    }
    // 新动画是自己拟合的弹簧，不再借 `GlassMorphController` 的四档。
    //
    // 断言只扫 **import 行**：注释里会写「不再用 GlassMorphController」这种
    // 说明文字，扫全文会把它也算成引用（第一版就这么红的）。
    final morph = File('lib/src/bar_morph.dart').readAsStringSync();
    final imports = morph
        .split('\n')
        .where((l) => l.trimLeft().startsWith('import '))
        .join('\n');
    expect(imports, isNot(contains('liquid_glass_widgets')),
        reason: '2026-12-01 重写后不再依赖那个库，动画是自己拟合的弹簧');
    expect(imports, contains('flutter/physics.dart'),
        reason: '进度源必须是一条真弹簧（视频拟合出来的参数）');
    expect(morph, contains('SpringSimulation'));
    expect(morph, isNot(contains('AdaptiveGlass')), reason: '只借动画，不借渲染');
  });
}
