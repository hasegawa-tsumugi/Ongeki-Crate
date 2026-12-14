import 'dart:convert';
import 'dart:io';

import 'package:fluid_glass/fluid_glass.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songquery_flutter/src/app.dart';
import 'package:songquery_flutter/src/bottom_bar.dart';
import 'package:songquery_flutter/src/domain.dart';
import 'package:songquery_flutter/src/screens.dart';
import 'package:songquery_flutter/src/search_bar.dart';
import 'package:songquery_flutter/src/theme.dart';

import 'fixtures/tab_clip.dart';

/// 搜索态底栏：左九宫格（点=回主页、长按=回主页并继续拖 tab）、中搜索胶囊、
/// 右「筛选与排序」（2026-11-29 起，原来是退出搜索的 ×）。
///
/// 图片参考里胶囊右侧还有个麦克风，用户明确不要，所以这里同时用
/// 组件层（找不到麦克风图标）和源码层（文件里没有 Icons.mic）两道断言守住。
void main() {
  late Dataset data;

  setUpAll(() async {
    final json = jsonDecode(
      await File('assets/songs-demo.json').readAsString(),
    );
    data = Dataset.fromJson(json);
  });

  /// 小曲库：断言条数时不用去数一千多首。
  Dataset tiny() => Dataset(const [
        Song(id: '1', title: 'Alpha', genre: 'A', charts: []),
        Song(id: '2', title: 'Beta', genre: 'B', charts: []),
      ]);

  Widget host(Dataset? dataset) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme('official'),
        home: HomeScreen(
          dataset: dataset,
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

  /// 底栏此刻已经退回主页态。
  ///
  /// 2026-11-29 起 `LiquidSearchBar` **常驻**（右侧那颗圆钮归它所有 —— 形变
  /// 期间必须是同一个 element，否则按压态会断、图标会硬闪）。所以「退出
  /// 搜索」不再等于「搜索栏不在树上」，而是「它只剩那颗圆钮」：胶囊和
  /// 九宫格都不建，三格面板回来。
  void expectHomeBar(WidgetTester tester) {
    // 2026-12-01：右块宽度改成「从一颗圆长到满胶囊」，所以主页态它**仍然
    // 在树上**（宽度 = 一颗钮 = 右边那颗圆形放大镜钮）。判据从「不建」
    // 改成「退到只剩一颗钮的宽度」。
    final field = find.byKey(const ValueKey('search-field'));
    if (field.evaluate().isNotEmpty) {
      final w = tester.getRect(field).width;
      expect(w, lessThanOrEqualTo(LiquidGlassBar.barHeight + .5),
          reason: '搜索胶囊没退干净（还宽着 ${w.toStringAsFixed(1)}dp）');
    }
    expect(find.byKey(const ValueKey('search-home')), findsNothing,
        reason: '九宫格没退干净');
    expect(find.byType(LiquidBottomTabs), findsOneWidget,
        reason: '三格面板没回来');
  }

  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pump(); // 起帧：ticker 的第一帧 elapsed 恒为 0
    await tester.pump(const Duration(milliseconds: 600)); // 等底栏形变停稳
    await tester.pump();
    await tester.pump();
  }

  /// 曲图会走真实网络、失败后排队重试定时器；卸载才能把它们取消掉。
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  testWidgets('点搜索键：底栏换成三段式，先不弹键盘', (tester) async {
    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);

    // 两条栏现在**都常驻**（形变需要同一颗圆钮贯穿两态）。主页那条在
    // morph = 1 时不再整块消失：左圆里显示的就是面板第一格的内容，只是
    // 被裁到一颗圆宽（见 `fixtures/tab_clip.dart`）。
    expect(find.byType(LiquidGlassBar), findsOneWidget);
    expectTabsClippedToCircle(tester);
    expect(find.byType(LiquidSearchBar), findsOneWidget);
    expect(find.byKey(const ValueKey('search-home')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-field')), findsOneWidget);
    // 右侧不再是 ×：2026-11-29 起是「筛选与排序」。
    expect(find.byKey(const ValueKey('search-button')), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing,
        reason: '退出搜索改由左侧九宫格负责，右侧那颗换成了筛选');

    // 麦克风不做，连图标都不该出现在树里。
    expect(find.byIcon(Icons.mic), findsNothing);
    expect(find.byIcon(Icons.mic_none), findsNothing);
    expect(find.byIcon(Icons.mic_off), findsNothing);

    // 参考图第二张是「还没点进输入框」的样子：三段式摆在那儿，不抢焦点。
    // 键盘由点胶囊来要 —— 见下一条用例。
    final field =
        tester.widget<TextField>(find.byKey(const ValueKey('search-input')));
    expect(field.focusNode, isNotNull);
    expect(field.focusNode!.hasFocus, isFalse);
    await unmount(tester);
  });

  testWidgets('点胶囊：左侧圆钮让位，胶囊吃满左端、整条栏往外撑开', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);

    final resting = tester.getRect(find.byType(LiquidSearchBar));
    expect(resting.left, closeTo(LiquidGlassBar.insetOf(
        tester.element(find.byType(LiquidSearchBar))), .01));

    await tester.tap(find.byKey(const ValueKey('search-input')));
    await tester.pump();
    // AnimatedPositioned 200ms，等它走完再量。
    await tester.pump(const Duration(milliseconds: 260));

    final expanded = tester.getRect(find.byType(LiquidSearchBar));
    // 左上角那颗九宫格整颗下线（参考图第三张里没有它）。
    expect(find.byKey(const ValueKey('search-home')), findsNothing);
    // 2026-12-02 用户给的规范：「输入状态下的搜索栏在两侧无按键时，与边框
    // 的距离仍需保持 24dp 的安全边距」。所以聚焦态边距 = 常态边距，
    // 整条栏**位置不变**，只是左侧那颗圆钮让位、胶囊吃满左端。
    //
    // 之前这里断言「往外撑到间隙那个值」—— 那时屏边距与玻璃间隔被当成
    // 同一个量；现在两者分开了（边距 24 / 间隔 12），边距恒为 24。
    final ctx = tester.element(find.byType(LiquidSearchBar));
    final gap = LiquidGlassBar.gapOf(ctx);
    final inset = LiquidGlassBar.insetOf(ctx);
    expect(inset, 24.0);
    expect(gap, 12.0);
    expect(expanded.left, closeTo(inset, .01), reason: '聚焦态左边距仍是 24dp');
    expect(390 - expanded.right, closeTo(inset, .01), reason: '右边对称');
    expect(expanded.left, closeTo(resting.left, .01),
        reason: '边距恒定，聚焦不改变整条栏的位置');

    // 胶囊左沿顶到边距上，右沿离右侧圆钮还有一个间隙；圆钮仍在最右。
    final field = tester.getRect(find.byKey(const ValueKey('search-field')));
    final right = tester.getRect(find.byKey(const ValueKey('search-button')));
    expect(field.left, closeTo(expanded.left, .01));
    expect(right.left - field.right, closeTo(gap, .01));
    expect(right.right, closeTo(expanded.right, .01));
    await unmount(tester);
  });

  testWidgets('搜索栏与底栏同一套几何：外边距、高度、正圆', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);

    final ctx = tester.element(find.byType(LiquidSearchBar));
    final inset = LiquidGlassBar.insetOf(ctx);
    final height = LiquidGlassBar.heightOf(ctx);
    final bar = tester.getRect(find.byType(LiquidSearchBar));
    // 和主页底栏同一个外边距（R 角同心）—— 两态之间切换时两端不会横跳。
    expect(bar.left, closeTo(inset, .01));
    expect(bar.right, closeTo(390 - inset, .01));
    expect(bar.height, closeTo(height, .01),
        reason: '和底栏同高，玻璃规格才是同一套');

    final grid = tester.getRect(find.byKey(const ValueKey('search-home')));
    final right = tester.getRect(find.byKey(const ValueKey('search-button')));
    final field = tester.getRect(find.byKey(const ValueKey('search-field')));
    // 正圆：等宽内容 + 零内边距。三处玻璃（含详情页返回钮）共用
    // `GlassCircleButton`，所以尺寸必然一致。
    //
    // 九宫格的玻璃**自成一份融合体**（不再和胶囊同一块），宽度由
    // `gridWidthOf` 从三格面板 185.25dp 匀速收到 52dp；这个 key 落在
    // **内容层**上，内容层尺寸恒为 52×52，不跟着玻璃收窄。
    expect(grid.width, closeTo(height, .01),
        reason: '收窄到底就是一颗 52dp 的正圆');
    expect(grid.height, closeTo(height, .01));
    expect(right.width, closeTo(height, .01));
    expect(right.height, closeTo(height, .01));
    // 三段从左到右，中间那截占满剩下的宽度，间隙两处相等。
    //
    // 容差 .05 而不是 .01：弹簧有一点残余摆动，600ms 时进度是 0.9995 而不是
    // 精确 1，胶囊因此短 0.07dp —— 落到间隙上就是 0.01dp 的偏差。判的是版式，
    // 不该被这点收敛尾巴卡住。
    expect(field.left - grid.right,
        closeTo(LiquidGlassBar.gapOf(ctx), .05));
    expect(right.left - field.right,
        closeTo(LiquidGlassBar.gapOf(ctx), .05));
    expect(right.right, closeTo(bar.right, .01));
    // 落定位：九宫格贴住左边距。
    expect(grid.left, closeTo(bar.left, .01),
        reason: '拉满之后九宫格应该正好落在左边距上');
    await unmount(tester);
  });

  testWidgets('键盘弹起时搜索栏跟着上移，不会被键盘盖住', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);

    final before = tester.getRect(find.byType(LiquidSearchBar));
    expect(before.bottom, lessThan(844));

    // 键盘占掉 300dp：Scaffold 会把 body 抬上去，搜索栏跟着走。
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    // AnimatedPositioned 走 200ms：底边距从「底栏那一档」收到 10dp，量之前
    // 必须把这 200ms 走完，否则量到的是动画中途的位置。
    await tester.pump(const Duration(milliseconds: 260));

    expect(find.byType(LiquidSearchBar), findsOneWidget,
        reason: '搜索态不能像普通底栏那样一见键盘就藏起来');
    final after = tester.getRect(find.byType(LiquidSearchBar));
    expect(after.top, lessThan(before.top));
    // 底边落在键盘上方 10dp 的缝里，不是压在键盘上。
    expect(after.bottom, closeTo(844 - 300 - 10, .5));
    await unmount(tester);
  });

  testWidgets('打字就实时过滤列表，不用点任何确认键', (tester) async {
    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    expect(find.byType(SongCardView), findsNWidgets(2));

    await openSearch(tester);
    await tester.enterText(
        find.byKey(const ValueKey('search-input')), 'Alpha');
    await tester.pump();

    expect(find.byType(SongCardView), findsOneWidget);
    expect(
        tester.widget<SongCardView>(find.byType(SongCardView)).song.title,
        'Alpha');
    await unmount(tester);
  });

  testWidgets('九宫格清空关键词并退回底栏', (tester) async {
    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);
    await tester.enterText(
        find.byKey(const ValueKey('search-input')), 'Beta');
    await tester.pump();
    expect(find.byType(SongCardView), findsOneWidget);

    // 打字会把焦点拿到胶囊上，九宫格在聚焦态是下线的（参考图第三张）。
    // 真机上收键盘靠「滚一下列表」或系统返回，这里直接 unfocus。
    tester
        .widget<TextField>(find.byKey(const ValueKey('search-input')))
        .focusNode!
        .unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));

    await tester.tap(find.byKey(const ValueKey('search-home')));
    await tester.pump(); // 起帧：ticker 的第一帧 elapsed 恒为 0
    await tester.pump(const Duration(milliseconds: 600)); // 等底栏形变停稳
    await tester.pump();
    await tester.pump();

    expectHomeBar(tester);
    expect(find.byType(LiquidGlassBar), findsOneWidget);
    // 关键词清掉、结果恢复成整库。
    expect(find.byType(SongCardView), findsNWidgets(2));
    await openSearch(tester);
    expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('search-input')))
            .controller!
            .text,
        isEmpty);
    await unmount(tester);
  });

  testWidgets('九宫格回到主页：退出搜索并让列表回到顶部', (tester) async {
    await tester.pumpWidget(host(data));
    await tester.pump();
    await openSearch(tester);
    await tester.enterText(
        find.byKey(const ValueKey('search-input')), '几何练习');
    await tester.pump();
    // 打完字把键盘收起来（真机上滑一下列表就收），九宫格才会回到栏上。
    tester
        .widget<TextField>(find.byKey(const ValueKey('search-input')))
        .focusNode!
        .unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.byKey(const ValueKey('search-home')), findsOneWidget);

    final list =
        tester.widget<ListView>(find.byKey(const PageStorageKey('song-list')));
    list.controller!.jumpTo(600);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('search-home')));
    await tester.pump(); // 起帧：ticker 的第一帧 elapsed 恒为 0
    await tester.pump(const Duration(milliseconds: 600)); // 等底栏形变停稳
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expectHomeBar(tester);
    expect(find.byType(LiquidGlassBar), findsOneWidget);
    // 动画走完，列表回到顶部。
    expect(list.controller!.offset, lessThan(1));
    await unmount(tester);
  });

  testWidgets('系统返回键先退出搜索态，而不是退出应用', (tester) async {
    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);
    expect(find.byType(LiquidSearchBar), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump(); // 起帧：ticker 的第一帧 elapsed 恒为 0
    await tester.pump(const Duration(milliseconds: 600)); // 等底栏形变停稳

    expectHomeBar(tester);
    expect(find.byType(LiquidGlassBar), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget, reason: '不该把应用关掉');
    await unmount(tester);
  });

  testWidgets('右侧筛选钮打开半屏面板，关掉之后列表上不再有筛选入口', (tester) async {
    await tester.pumpWidget(host(data));
    await tester.pump();
    await openSearch(tester);

    // 列表首项那个筛选卡已经删掉了（2026-11-29）：进来只看得见结果。
    expect(find.textContaining('结果 1112 首'), findsNothing);
    expect(find.text('清空全部筛选'), findsNothing);
    expect(find.byType(DropdownButtonFormField<TabGroup>), findsNothing);
    expect(find.byType(SongCardView), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pumpAndSettle();

    // 面板里是原来那份「筛选排序」，一件不少。
    expect(find.text('筛选与排序'), findsOneWidget);
    expect(find.text('清空全部筛选'), findsOneWidget);
    expect(find.text('重置排序'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<TabGroup>), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<TabSort>), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<RivalScore>), findsOneWidget);

    // 「完成」收起面板；搜索态还在，底栏没变。
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('清空全部筛选'), findsNothing);
    expect(find.byType(LiquidSearchBar), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('筛选只变色、不加对勾', (tester) async {
    await tester.pumpWidget(host(data));
    await tester.pump();
    await openSearch(tester);
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pumpAndSettle();

    final chips = tester.widgetList<FilterChip>(find.byType(FilterChip));
    expect(chips, isNotEmpty);
    for (final chip in chips) {
      expect(chip.showCheckmark, isFalse,
          reason: '选中只靠底色区分，勾会占掉标签位置、让 chip 变宽');
    }
    await unmount(tester);
  });

  testWidgets('筛空时面板里能改回来，结果跟着回来', (tester) async {
    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pumpAndSettle();

    // 只勾一个跟两首都不沾边的等级 → 0 首。
    // 面板很长，「等级」那一段在下面，得先滚过去 —— 懒构建的 ListView 里
    // 没进视口的 chip 根本不在树上。
    await tester.dragUntilVisible(
        find.widgetWithText(FilterChip, '15'),
        find.byKey(const ValueKey('filter-sheet')),
        const Offset(0, -220));
    await tester.pumpAndSettle();
    // 直接调 onSelected 而不是 tap：'15' 这一格贴着视口边缘，tap 容易落空，
    // 测的就不是筛选逻辑了。
    tester
        .widget<FilterChip>(find.widgetWithText(FilterChip, '15'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    // 面板开着，列表仍在下面重建：空态文案已经在那儿。
    expect(find.text('没有符合筛选条件的曲目'), findsOneWidget);

    // 刚才为了够到 '15' 把列表滚下去了，往回滚到顶部再点「清空全部筛选」——
    // 懒构建的列表里，滚出视口的按钮连 element 都没有。
    await tester.dragUntilVisible(find.text('清空全部筛选'),
        find.byKey(const ValueKey('filter-sheet')), const Offset(0, 220));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空全部筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byType(SongCardView), findsNWidgets(2));
    await unmount(tester);
  });

  testWidgets('输入框失焦后，点输入框 / 点空白 / 点放大镜都能重新聚焦', (tester) async {
    // 必须固定成手机视口：这条用例按「胶囊左沿往右 8dp」取点，默认的
    // 800×600 桌面视口下栏宽 736，取出来的位置和其他用例不可比。
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);

    final node = tester
        .widget<TextField>(find.byKey(const ValueKey('search-input')))
        .focusNode!;
    expect(node.hasFocus, isFalse, reason: '进搜索态不抢焦点，键盘不自己弹');

    // 输入框**不能**待在 LiquidButton 的子树里：`onPressed == null` 时库的
    // `ControlFocus` 会给整棵子树套 `IgnorePointer(ignoring: true)`，指针事件
    // 一个都进不来（2026-11-28「搜索无法二次点击」的根因）。玻璃只当背景。
    expect(
        find.descendant(
            of: find.byType(LiquidButton),
            matching: find.byKey(const ValueKey('search-input'))),
        findsNothing,
        reason: '输入框放进玻璃按钮里会被 IgnorePointer 挡死');

    // 用户把键盘收起来（系统返回 / 点到别处）之后焦点没了。
    node.unfocus();
    await tester.pump();
    expect(node.hasFocus, isFalse);

    // 1) 点文字区
    await tester.tap(find.byKey(const ValueKey('search-input')));
    await tester.pump();
    expect(node.hasFocus, isTrue, reason: '胶囊不能是一块点不进去的玻璃');

    node.unfocus();
    await tester.pump();
    // 2) 点胶囊左侧内边距（放大镜左边那一截空白）
    final capsule = tester.getRect(find.byKey(const ValueKey('search-field')));
    await tester.tapAt(Offset(capsule.left + 8, capsule.center.dy));
    await tester.pump();
    expect(node.hasFocus, isTrue, reason: '空白处也算输入区');

    node.unfocus();
    await tester.pump();
    // 3) 点放大镜：`Icon` 底下的 RichText 命中自己却没人处理，要单独挂手势。
    //
    // 2026-12-01 起屏幕上不止一颗放大镜（框里一颗、右侧钮一颗、过渡中还有
    // 一颗漂浮的），所以要**取框里那颗**，不能靠 `find.byIcon` 拿第一个。
    final inField = find.descendant(
      of: find.byKey(const ValueKey('search-field')),
      matching: find.byIcon(Icons.search_rounded),
    );
    expect(inField, findsWidgets, reason: '框里必须有放大镜（它是热区）');
    await tester.tapAt(tester.getRect(inField.first).center);
    await tester.pump();
    expect(node.hasFocus, isTrue, reason: '点放大镜也该进输入框');

    await unmount(tester);
  });

  testWidgets('九宫格退出搜索后再点搜索键：回到三段式，胶囊照样点得进', (tester) async {
    await tester.pumpWidget(host(tiny()));
    await tester.pump();
    await openSearch(tester);
    // 先打字（会把焦点要到胶囊上）→ 收键盘让九宫格回来，再点它回主页。
    await tester.enterText(
        find.byKey(const ValueKey('search-input')), 'A');
    await tester.pump();
    tester
        .widget<TextField>(find.byKey(const ValueKey('search-input')))
        .focusNode!
        .unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));

    await tester.tap(find.byKey(const ValueKey('search-home')));
    await tester.pumpAndSettle();
    expectHomeBar(tester);

    await openSearch(tester);
    expect(find.byType(LiquidSearchBar), findsOneWidget);
    expect(find.byKey(const ValueKey('search-home')), findsOneWidget);

    final node = tester
        .widget<TextField>(find.byKey(const ValueKey('search-input')))
        .focusNode!;
    expect(node.hasFocus, isFalse, reason: '重新进搜索态也是先不聚焦');
    await tester.tap(find.byKey(const ValueKey('search-input')));
    await tester.pump();
    expect(node.hasFocus, isTrue, reason: '第二次也要点得进（不是只弹一次）');
    await unmount(tester);
  });

  testWidgets('长按九宫格：回主页并把手指交给底栏，能直接拖到别的页签', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(data));
    await tester.pump();
    await openSearch(tester);
    expect(find.byKey(const ValueKey('search-home')), findsOneWidget);

    final grid = tester
        .getRect(find.byKey(const ValueKey('search-home')))
        .center;
    // 真手指按在九宫格上：按住 600ms 让长按成立（Flutter 默认 500ms），
    // 中间不能抬手。
    final finger = await tester.startGesture(grid);
    await tester.pump(const Duration(milliseconds: 600));

    // 长按一成立就回主页：搜索栏整条让位，底栏出现。
    expectHomeBar(tester);
    expect(find.byType(LiquidGlassBar), findsOneWidget);

    // 手指没抬、继续往右拖 —— 交接成功的话胶囊会跟着手指走，松手落在「工具」。
    final tools =
        tester.getCenter(find.byKey(const ValueKey('tab-tools')).first);
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(Offset((tools.dx - grid.dx) / 10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 100));
    // 拖到一半：胶囊已经离开第一格（跟手），但页签要等松手才提交 ——
    // 这是库的口径（`_onDragStopped` 里才 `onTabSelected`）。
    expectHomeBar(tester);

    await finger.up();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ToolsPlaceholderScreen), findsOneWidget,
        reason: '松手落在「工具」页 —— 这就是「长按回主界面可以直接拖动」');
    // 松手之后停在主页底栏，不退回搜索态。
    expectHomeBar(tester);
    expect(find.byType(LiquidGlassBar), findsOneWidget);
    await unmount(tester);
  });

  test('搜索栏源码里没有任何麦克风按钮', () {
    final src = File('lib/src/search_bar.dart').readAsStringSync();
    expect(RegExp(r'Icons\.mic').hasMatch(src), isFalse,
        reason: '用户明确不要麦克风按键及其相关功能');
  });
}
