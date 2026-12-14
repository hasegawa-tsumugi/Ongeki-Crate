import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:material_ui/material_ui.dart';

import 'bar_fusion.dart';
import 'bar_morph.dart';
import 'bottom_bar.dart';

/// 搜索态底栏的三块玻璃同高，直接沿用底栏的 [LiquidGlassBar.heightOf]。
///
/// 参考图里搜索栏和主页底栏是同一个高度（圆钮直径 = 胶囊高度 = 栏高），
/// 所以两边走同一个函数，不各算一次。
///
/// 2026-12-02 起栏高由 `heightOf` 给出（固定 55dp），所以这里也走函数。
double searchBarHeightOf(BuildContext context) =>
    LiquidGlassBar.heightOf(context);

/// 中段搜索胶囊与两侧圆钮的间隙，跟底栏同源。
double searchBarGapOf(BuildContext context) => LiquidGlassBar.gapOf(context);

/// 聚焦态（键盘弹起）时的左右外边距 —— **24dp，与常态同一个安全边距**。
///
/// 2026-12-02 用户给的规范：「输入状态下的搜索栏在两侧无按键时，与边框的
/// 距离仍需保持 **24dp** 的安全边距」。
///
/// 之前这里复用 [LiquidGlassBar.gapOf]（那时它等于按钮高度的 50%），
/// 理由是参考图里「胶囊到屏幕边」与「胶囊到 ×」几乎相等。但现在两者是
/// **不同的量**：屏幕边距 24dp、玻璃间隔 12dp —— 边距必须大于间隔，
/// 否则整条栏会贴到屏幕上。所以聚焦态改回取屏幕边距。
double focusedInsetOf(BuildContext context) => LiquidGlassBar.insetOf(context);

/// 搜索态底栏：左「回主页」圆钮 + 中间搜索胶囊 + 右「关闭」圆钮。
///
/// 与 [LiquidGlassBar] 是同一套液态玻璃（同一个 `fluid_glass`、同一条描边、
/// 同一个 backdrop），只是把三格 tab 换成了图片里的三段式。**没有麦克风**：
/// 用户明确不要，胶囊右侧那个位置直接留空。
///
/// 两种形态，跟参考图一一对应：
///
/// * **未聚焦**（参考图第二张）：左圆钮 + 胶囊 + 右 ×，左右外边距和主页底栏
///   同一个值（屏宽 6%），中间三段之间的间隙统一。
/// * **聚焦着**（参考图第三张，点开胶囊、键盘弹起）：左圆钮整颗让位，胶囊
///   从屏幕左边一直长到 × 跟前；整条栏往外撑到「边距 = 间隙」，三处留白相等。
///
/// ## 它现在**常驻**，不只是搜索态（2026-11-29）
///
/// 用户要求「在 beta9 的版式上添加动画、不改材质」。主页态本来就有右侧那颗
/// 搜索圆钮，而搜索态在同一位置是一颗筛选圆钮 —— 如果两条栏各自画一颗，交叉
/// 淡化时描边会叠成双线，而且按压态会在切换那一刻断掉。所以那颗钮统一归这
/// 条栏所有：主页态它只露一颗钮（[morph] = 0，九宫格透明、胶囊宽度为零），
/// 搜索态它整条露出来。**同一颗 widget 从头活到尾**，位置/材质/按压全连续。
class LiquidSearchBar extends StatefulWidget {
  const LiquidSearchBar({
    super.key,
    required this.backdrop,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onHome,
    required this.onHomeHold,
    required this.onHoldPointer,
    required this.onFilter,
    required this.onSearch,
    required this.keyboardInset,
    this.morph,
    this.panelPress,
    this.panelPressPos,
    this.panelOffset,
    this.leftDeformOut,
    this.expandOut,
  });

  /// 左块**内容**要用的按压形变（玻璃与内容必须同一份）。
  ///
  /// 玻璃在本文件画、内容在 `bottom_bar.dart` 画，所以由本文件算好发出去，
  /// 那边套同一个 `Transform` —— 否则按下去会变成「玻璃在内容周围涨开」，
  /// 而 beta9（`LiquidButton` + `_GlassTransform`）是整棵子树一起缩。
  final ValueNotifier<PressDeform>? leftDeformOut;

  /// 聚焦让位的进度（0 = 全露，1 = 整块让位），**由宿主提供、两条栏共用**。
  ///
  /// 不给就退回本文件自己的 `_expandCtl`（单测/预览场景）。两条栏各持一个
  /// 控制器时 ticker 起跑会差几十毫秒，过渡中间玻璃与内容裁切对不上。
  final AnimationController? expandOut;

  /// 主页态面板的按压进度（来自 `LiquidBottomTabs`）。左块在主页态就是
  /// 那块面板，玻璃由本文件画，所以要按同一条 `16dp / 宽度` 规则鼓。
  final ValueNotifier<double>? panelPress;

  /// tab 发布的面板局部坐标；底层玻璃不使用它绘制按压光。
  final ValueNotifier<Offset>? panelPressPos;

  /// 拖 tab 胶囊到边时面板的 4dp 横移（`LiquidGlassBar` 那边从库拿到）。
  ///
  /// 玻璃得跟着让位，否则内容在动、玻璃钉死 —— beta9 里这两样在同一个
  /// 图层变换里，天然同步。
  final ValueNotifier<double>? panelOffset;

  final Backdrop backdrop;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  /// 左侧九宫格：点一下回到主页（并退出搜索）。
  final VoidCallback onHome;

  /// 左侧九宫格被**长按**时回调，参数是按下的屏幕坐标。
  ///
  /// 用户 2026-11-29 的要求：长按这颗键 = 直接回主页，而且手指不停，
  /// 落地就是主页底栏的按压态，可以继续横向拖动选页签；松手也不回搜索态。
  /// 所以这里只报一个坐标，剩下「回主页 + 把指针交接给底栏」由宿主完成。
  final ValueChanged<Offset> onHomeHold;

  /// 九宫格按下时报告指针 id。
  ///
  /// `LongPressStartDetails` 里没有指针 id，而交接需要知道「是哪一根手指」——
  /// 宿主靠这个 id 在全局监听里跟踪同一根手指的后续移动与抬起。
  final ValueChanged<int> onHoldPointer;

  /// 右侧钮在**搜索态**的行为：打开筛选与排序面板（原来是「关闭搜索」的 ×）。
  ///
  /// 退出搜索改由左侧九宫格负责 —— 那颗本来就是「回主页」，两条路径合并之后
  /// 右侧这个位置留给了更常用的筛选（2026-11-29 用户要求）。
  final VoidCallback onFilter;

  /// 右侧钮在**主页态**的行为：进入搜索。
  ///
  /// 与 [onFilter] 是同一颗玻璃、同一个位置的两个身份，靠 [morph] 分派。
  final VoidCallback onSearch;

  /// 界面进度：`0` = 主页态（只露右侧那颗钮），`1` = 搜索态整条。
  ///
  /// 传 [BarMorph] 而不是一个 `double`：本组件自己订阅它（和 [focusNode]
  /// 合成一条监听），宿主就不必每帧重建整屏。动画本身在 `bar_morph.dart`
  /// 的弹簧里，这里只负责「按进度把几何摆出来」。
  final BarMorph? morph;

  /// 键盘高度，**必须由宿主在上层 context 里取好再传进来**。
  ///
  /// `Scaffold` 会把 body 里的 `viewInsets` 抹成 0（`scaffold.dart` 的
  /// `removeBottomInset`），在这里读永远是 0；而 `View.of(context)` 虽然能
  /// 读到真值，却不构成依赖 —— 键盘一变 widget 不会重建，`bottom` 就停在
  /// 旧值上。宿主在 Scaffold 之上读 `MediaQuery.viewInsetsOf`，既是真值
  /// 又会让这一层跟着重建。
  final double keyboardInset;

  /// 底边距。
  ///
  /// 键盘弹出时 **Scaffold 已经把 body 抬到键盘上方**（`viewInsets` 在 body
  /// 里被 remove 掉了，见 `scaffold.dart` 的 `removeBottomInset`），所以这里
  /// 只需要留一条缝，不能再加一遍键盘高度 —— 那会凭空多空出一截。
  static double bottomOf(BuildContext context, double keyboardInset) {
    if (keyboardInset > 0) return 10;
    return LiquidGlassBar.bottomOf(context);
  }

  /// 列表底部避让：底栏顶边再往上 16dp。
  static double clearanceOf(BuildContext context, double keyboardInset) =>
      bottomOf(context, keyboardInset) + searchBarHeightOf(context) + 16;

  @override
  State<LiquidSearchBar> createState() => _LiquidSearchBarState();
}

class _LiquidSearchBarState extends State<LiquidSearchBar>
    with TickerProviderStateMixin {
  /// 两颗圆钮的按压驱动 —— **直接用库的 `InteractiveHighlight`**。
  ///
  /// ## 为什么不再自研一套
  ///
  /// 2026-12-02 用户：「返回按键的效果是对的 其他的是错的」。返回键是
  /// `GlassCircleButton` → `LiquidButton`，它的按压由 `InteractiveHighlight`
  /// 负责，包含**三样**东西，我之前只复刻了第三样：
  ///
  /// 1. **无 slop 手势**（`wrapGestures` → `DragInspector`）：按下即响应，
  ///    且松手时位置用 `SpringOffset` **弹回**，不是瞬间归零。
  /// 2. 形变参数（`pressProgress` + `offset`），与 `LiquidButton` 同一组：
  ///    等比鼓 4dp、`spring(0.5, 300)` 会过冲、跟手倾斜/拉伸。
  ///
  /// 光**走** `wrapOverlay`，外面套一层同半径的 `ClipRRect` 裁成圆（它按
  /// 矩形画，`LiquidButton` 是靠外层 `DrawBackdrop(shape: Capsule)` 裁的，
  /// 我们的玻璃是 `LiquidFusion` 画的、没有那层 shape）。形变的 `Transform`
  /// 包在光**外面**，于是光和玻璃一起鼓 —— 与返回键的 `_GlassTransform`
  /// 包整棵子树完全同构。
  ///
  /// 所以两颗钮各持一个 `InteractiveHighlight`：玻璃 blob 读它的
  /// `pressProgress`/`offset`，手势与高光交给它自己挂 —— 和返回键同源。
  late final InteractiveHighlight _leftHl =
      InteractiveHighlight(vsync: this);
  late final InteractiveHighlight _rightHl =
      InteractiveHighlight(vsync: this);

  /// 中间那颗搜索胶囊的按压源。
  ///
  /// 2026-12-03 用户：「搜索栏也没有高光和拖动效果」。之前这颗胶囊**根本没
  /// 有按压源** —— 既没有 `wrapOverlay`（光）也没有 `wrapGestures`（跟手），
  /// 按下去只有 `TextField` 拿到焦点，玻璃一动不动。
  ///
  /// 与左右两颗钮同一套：`InteractiveHighlight` 负责无 slop 手势 + 回弹，
  /// 玻璃读它的 `pressProgress` / `offset` 自己鼓。
  late final InteractiveHighlight _fieldHl =
      InteractiveHighlight(vsync: this);

  /// 「聚焦让位」的过渡进度：0 = 普通搜索态，1 = 输入态。
  ///
  /// 2026-12-03 用户：「搜索栏在输入状态返回的时候动画不流畅」。
  ///
  /// 原来 `expanded` 直接取 `focusNode.hasFocus`（二值），内部几何一帧内
  /// 全跳：胶囊宽 208 → 275、左块 55 → 0、内容位置跟着跳。而**外边距**
  /// 走的是 `AnimatedPositioned`（200ms easeOutCubic）—— 于是边缘在平滑
  /// 移动、里面的东西已经瞬移了，读起来就是「卡」。
  ///
  /// 现在内部几何也用这个控制器插值，时长与曲线和 `AnimatedPositioned`
  /// 保持一致，两边同一条曲线就不会错位。
  late final AnimationController _expandCtl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 0,
  );

  /// 让位进度真正的来源：宿主给了就用它，否则用自己的。
  AnimationController get _expandSource => widget.expandOut ?? _expandCtl;

  /// 左块此刻的形状。
  ///
  /// 主页态是**面板**（用 `16dp/宽度` 只缩放），搜索态是**按钮**
  /// （用 `4dp/高度` + 跟手倾斜/拉伸）。`0 < t < 1` 的形变途中不鼓。
  LiquidBlob _leftBlob({
    required double t,
    required double gridW,
    required double h,
  }) {
    final base = Rect.fromLTWH(0, 0, gridW, h);
    // 「正在形变」= 真的在两块形状之间，**不是**「t 严格小于 1」。
    //
    // 2026-12-03 实测：`morph.jumpTo(1)` 之后弹簧会回落一点点，t 停在
    // **0.999945** 而不是 1.0。原来那条 `t < 1` 于是把「搜索态静止」判成
    // 「形变途中」，直接返回不鼓的 base —— 按左圆钮、按右钮全都没反应，
    // 而进度本身是好的（日志里 progress 从 0.035 一路涨到 0.126 又继续，
    // 只是形状一直是 55.0）。
    //
    // 容差取 0.001：t 只会因为弹簧余振落在 1 的附近，真正的形变过程横跨
    // 0.01..0.99，这一条不会误伤。
    const double settle = .001;
    final bool morphing = t > .01 && t < 1 - settle;
    if (morphing) return LiquidBlob(base);
    // 搜索态：一颗钮。
    if (t >= 1 - settle) {
      return LiquidBlob(pressDeformRect(
        base,
        progress: _leftHl.pressProgress,
        travel: _leftHl.offset,
      ));
    }
    // 主页态：整块面板。按压进度来自库（它没有自己的玻璃可以作用，
    // 于是把数交出来，由这里按同一条规律鼓）。
    final p = widget.panelPress?.value ?? 0.0;
    // 拖到边时整块面板横向让位 4dp（beta9 的 `_panelLayerBlock` 里那条
    // `translationX = _panelOffset`）。用 `pressDeformOf().apply` 之后
    // 再整块平移，缩放的圆心不跟着跑。
    final rect = pressDeformRect(
      base,
      progress: p,
      // `swellPixels` 除以的是 h，所以传 `16 × h / 宽度` 才等于 `16/宽度`。
      swellPixels: gridW > 0 ? 16 * h / gridW : 0,
      // 面板层只缩放，不倾斜、不拉伸（原版就是这样）。
    );
    final double give = widget.panelOffset?.value ?? 0;
    return LiquidBlob(give == 0 ? rect : rect.translate(give, 0));
  }

  /// 左块**内容**要用的形变（玻璃与内容必须同一份，见 beta9 的
  /// `_GlassTransform`）。
  ///
  /// 玻璃在这里画（`_leftBlob`），内容在 `bottom_bar.dart` 画，所以把这个
  /// 值发出去，由那边套 `Transform`。
  ///
  /// 为什么用「字段 + 监听回调」而不是在 `build` 里直接算：
  /// `bottom_bar` 需要它，但这一层在 `build` 里写 notifier 会触发
  /// 「build 期间 markNeedsBuild」断言。几何存成普通字段（`build` 里更新、
  /// 不通知），正真推送放在按压源的通知回调里 —— 那时不在 build 期间。
  final ValueNotifier<PressDeform> _leftDeform =
      ValueNotifier(PressDeform.none);

  /// 真正的出口：有外部 notifier 就写它，否则写自己那份（单测场景）。
  ValueNotifier<PressDeform> get _leftDeformSink =>
      widget.leftDeformOut ?? _leftDeform;

  // 最近一次 build 算出的几何（只写字段，不通知）。
  //
  // 只留两件：`_gH` 当「已经布局过一次」的哨兵，`_gT` 当拿不到 morph 时的
  // 兜底进度。宽度不再缓存 —— `_syncLeftDeform` 现在现算（见那里的说明）。
  double _gH = 0;
  double _gT = 0;

  /// 几何真正要用的让位进度（0 = 全露，1 = 整颗让位）。
  ///
  /// **只是读值**。2026-12-04 真机：主页态左边那颗玻璃整块不见了、内容
  /// （主页/工具）却还在 —— 只有「玻璃读到 1、内容读到 0」能解释。起因是
  /// 这里和 `bottom_bar.dart` 各持一份「连续两帧没变就判卡住」的计数器，谁
  /// 先归位谁先跳，同一帧两边就分了家。
  ///
  /// 检测现在只有一份，在 `HomeScreen`（它持有控制器）：卡住由那边把值摆到
  /// 目标，两个消费者读到的永远是同一个数。
  double _effectiveExpand({required bool focused, required double t}) {
    // 「主页态 + 没聚焦」= 让位进度必须是 0，这一条不看控制器。
    //
    // 控制器被 ticker 静默卡在 1 的时候，玻璃会按 `182 × (1 − 1) = 0` 整块
    // 不画，而用户明明就在主页 —— 2026-12-04 真机那张「左边只剩一颗玻璃
    // 球」就是这种帧。状态本来就自相矛盾，直接以「看得见的状态」为准。
    if (!focused && t <= .001) return 0.0;
    return _expandSource.value.clamp(0.0, 1.0);
  }

  /// 焦点变了：把 `_expandCtl` 推向目标值，几何随之逐帧过渡。
  ///
  /// 不用 `animateTo` 的默认曲线（linear），跟 `AnimatedPositioned` 用同一条
  /// `easeOutCubic`；`reverseDuration` 也显式给上，返程才不会用另一条曲线。
  void _syncExpand() {
    // 宿主给了共用控制器时由宿主驱动（它在同一个 `FocusNode` 上挂着监听），
    // 这里再 animateTo 一次是两条线，没必要。
    if (widget.expandOut != null) return;
    final double target = widget.focusNode.hasFocus ? 1.0 : 0.0;
    // **不能只看 value**：聚焦动画刚启动时 value 仍是 0，此时失焦
    // （target=0）会被这个短路吃掉 —— 旧的 animateTo(1) 继续跑到底，
    // `expand` 最后落在 1.0，左块永远回不来。2026-12-03 实测。
    if (_expandCtl.value == target && !_expandCtl.isAnimating) return;
    _expandCtl.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  /// 面板的 4dp 让位变了 —— 玻璃要重画。
  ///
  /// 这个数只有「拖着胶囊顶到两端」时才非零，直接 `setState` 让整条搜索栏
  /// 重建一帧是可以接受的：那种帧本来就少，而且 `FusionBody` 的绘制不在这
  /// 一层重建（它靠 `repaint` 通知）。
  void _onPanelOffsetChanged() {
    if (mounted) setState(() {});
  }

  void _syncLeftDeform() {
    // 几何**现算**，不用 `_g*` 那份缓存。
    //
    // 这几个 `_g*` 字段是在 `build` 里写的，而所有监听器（按压、morph）都在
    // **build 之前**触发：`jumpTo(0)` 通知时 `_gT` 还是旧的 1，等这一帧 build
    // 把 `_gT` 改成 0 之后没有人再算一次 —— 左块内容于是停在「搜索态按钮」
    // 那份形变上，反过来也一样。2026-12-04 实测：主页点一下 tab 再进搜索，
    // `leftDeform.scaleX` 一直是 1.088（面板按压），内容被放大了却还按面板
    // 中心缩放，图标偏出圆心。
    if (!mounted || _gH <= 0) return;
    final double t = widget.morph?.progress ?? _gT;
    final double h = searchBarHeightOf(context);
    final double gridW = gridWidthOf(
          t: t,
          tabsWidth: LiquidGlassBar.tabsWidthOf(context),
          barHeight: h,
        ) *
        (1 - _expandSource.value);
    // 与 `_leftBlob` 同一条「是否真的在形变途中」的判据。
    //
    // 原来这里写的是 `t < 1`，于是 `morph.jumpTo(1)` 之后弹簧回落到的
    // **0.999945** 被当成「形变途中」，内容层永远拿到 `PressDeform.none`：
    // 搜索态按住左圆钮，玻璃鼓了、图标坐着不动 —— 用户读作「拖动没效果」。
    // 2026-12-04 实测：按住左钮 blob 55→59.5，而内容层矩阵仍是单位阵。
    const double settle = .001;
    if (gridW <= 0 || h <= 0 || (t > .01 && t < 1 - settle)) {
      _leftDeformSink.value = PressDeform.none;
      return;
    }
    final size = Size(gridW, h);
    if (t >= 1 - settle) {
      // 搜索态：一颗钮 —— 按钮规则（4dp/高度 + 跟手倾斜拉伸）。
      _leftDeformSink.value = pressDeformOf(
        size,
        progress: _leftHl.pressProgress,
        travel: _leftHl.offset,
      );
      return;
    }
    // 主页态：整块面板 —— 面板规则（16dp/宽度，只缩放不倾斜）。
    _leftDeformSink.value = pressDeformOf(
      size,
      progress: widget.panelPress?.value ?? 0,
      swellPixels: 16 * h / gridW,
    );
  }

  /// 左钮按压是否曾经在搜索态成立过。
  ///
  /// 用来判断「morph 回到主页」是不是一次需要**主动收掉**按压的交接。
  bool _leftPressSeen = false;

  /// morph 回到主页时，替被摘掉的 `_GridPull` 收掉按压。
  ///
  /// 长按交接在 `app.dart` 里是 `_morph.jumpTo(0)`：同一帧 `hasIcon` 变假，
  /// `_GridPull`（它才是 `_leftHl` 的手势宿主）被 `SizedBox.shrink` 换掉，
  /// 里面那个 `DragInspector` 从此收不到抬起事件 —— `_leftHl` 会永久停在
  /// `pressProgress ≈ 1`。用户看到的就是「长按回主页后再回来，左钮还是一颗
  /// 按压态的圆」：55dp 的玻璃被鼓成 59dp，外面还挂着半径 82.5dp 的按压光。
  ///
  /// 这里在 morph 落回主页那一帧补一次 `handleUp()`，让弹簧正常回落。
  /// 普通点按退出搜索时按压早已抬起，再补一次是无害的（幂等）。
  void _syncLeftHighlight() {
    final t = widget.morph?.progress ?? 0;
    if (t > .01) {
      _leftPressSeen = true;
    } else if (_leftPressSeen) {
      _leftPressSeen = false;
      if (_leftHl.pressProgress != 0) _leftHl.handleUp();
    }
    // morph 每变一次，左块的身份/尺寸都跟着变 —— 内容层那份形变必须重算，
    // 否则会停在上一形态的规则上（见 `_syncLeftDeform` 的说明）。
    _syncLeftDeform();
  }

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_syncExpand);
    _syncExpand();
    _leftHl.addListener(_syncLeftDeform);
    _expandSource.addListener(_syncLeftDeform);
    widget.panelPress?.addListener(_syncLeftDeform);
    widget.panelOffset?.addListener(_onPanelOffsetChanged);
    widget.morph?.addListener(_syncLeftHighlight);
    _syncLeftHighlight();
  }

  @override
  void didUpdateWidget(covariant LiquidSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.panelPress != widget.panelPress) {
      oldWidget.panelPress?.removeListener(_syncLeftDeform);
      widget.panelPress?.addListener(_syncLeftDeform);
      _syncLeftDeform();
    }
    if (oldWidget.panelOffset != widget.panelOffset) {
      oldWidget.panelOffset?.removeListener(_onPanelOffsetChanged);
      widget.panelOffset?.addListener(_onPanelOffsetChanged);
    }
    // FocusNode 换了就要重挂监听。
    //
    // 2026-12-03：少了这一段，`expand` 会永久卡在旧值 —— 测试每次
    // `pumpWidget` 都换一个新 FocusNode，旧监听还挂在旧节点上，失焦收不到
    // → `expand` 留在 1 → `gridW = 55 × (1 − 1) = 0` → 左圆钮压根不建，
    // 「九宫格回到主页」那几条用例全红。
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_syncExpand);
      widget.focusNode.addListener(_syncExpand);
      _syncExpand();
    }
    // 共用让位源换了，监听也要搬过去。
    if (oldWidget.expandOut != widget.expandOut) {
      oldWidget.expandOut?.removeListener(_syncLeftDeform);
      _expandSource.addListener(_syncLeftDeform);
      _syncLeftDeform();
    }
    // morph 换了就要把「回主页收按压」的监听一起搬过去。
    if (oldWidget.morph != widget.morph) {
      oldWidget.morph?.removeListener(_syncLeftHighlight);
      widget.morph?.addListener(_syncLeftHighlight);
      _syncLeftHighlight();
    }
  }

  @override
  void dispose() {
    _leftHl.removeListener(_syncLeftDeform);
    _expandSource.removeListener(_syncLeftDeform);
    widget.panelPress?.removeListener(_syncLeftDeform);
    widget.morph?.removeListener(_syncLeftHighlight);
    _leftDeform.dispose();
    widget.focusNode.removeListener(_syncExpand);
    _expandCtl.dispose();
    _fieldHl.dispose();
    _leftHl.dispose();
    _rightHl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final backdrop = widget.backdrop;
    final controller = widget.controller;
    final focusNode = widget.focusNode;
    final morph = widget.morph;
    final keyboardInset = widget.keyboardInset;
    final onChanged = widget.onChanged;
    final onHome = widget.onHome;
    final onHomeHold = widget.onHomeHold;
    final onHoldPointer = widget.onHoldPointer;
    final onFilter = widget.onFilter;
    final onSearch = widget.onSearch;

    final padding = MediaQuery.viewPaddingOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final gap = searchBarGapOf(context);
    // 表面色必须显式给：玻璃**不铺表面**（铺表面的是 `LiquidBottomTabs`
    // 那一层）。压在白色卡片上时一块白玻璃折射出来的还是白的，整条栏只剩
    // 一圈描边 —— 实拍就是「看不见」。这里取主题里那份 container
    // （浅色 0xFFFAFAFA@40% / 深色 0xFF121212@40%），和 tab 面板完全同色。
    final surface = LiquidGlassTheme.of(context).container;

    // 两条来源合成一帧：焦点（聚焦态要撑满）与 morph（主页态 ⇄ 搜索态）。
    // 单独订阅而不是让宿主包一层 AnimatedBuilder —— 那样每帧重建的是整屏，
    // 这里只重建这一条 52dp 高的栏。
    return ListenableBuilder(
      listenable: Listenable.merge([
        focusNode,
        _expandSource,
        morph ?? const AlwaysStoppedAnimation<double>(0),
      ]),
      builder: (context, _) {
        // 图标什么时候换：**快到终点才换**。0.5 太早 —— 胶囊那时才走到一半，
        // 右边那颗钮已经变成筛选，眼睛会读到「还没长完就先换了身份」。
        // 0.7 对应打开弹簧的 ~180ms，胶囊已经压满，换图标像是「抽出来之后
        // 顺手换个面」。
        final t = morph?.progress ?? 0.0;
        final isSearch = t >= .7;
        // 二值：热区与它相关，不能渐隐（渐隐会有半透明可点区域）。
        final bool expanded = focusNode.hasFocus;
        // 插值：几何用它，聚焦/失焦都走 200ms easeOutCubic。
        // **只读共用值**：卡住归位由 `HomeScreen` 那一份检测负责，这里不再
        // 自己判断，否则玻璃和内容会读到两个数。
        final double expand = _effectiveExpand(focused: expanded, t: t);
        final edge = expanded
            ? focusedInsetOf(context)
            : LiquidGlassBar.insetOf(context);
        // 平滑半径**恒定**：两块玻璃全程分离，不融合。
        //
        // 视频逐帧量过：左块与胶囊最接近的一帧（按住膨胀峰值）间隙只剩
        // 15px（≈4dp @390dp），两者仍然是分离的，中间一条清晰黑缝 ——
        // 全程没有任何液桥。2026-12-01 用户看过录屏后定「按视频：去掉融球」。
        const smoothing = fusionSmoothingRest;
        // 胶囊右沿不再往钮里探（那是为了把脖子做粗才有的量）。
        const overlap = 0.0;

        return AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          left: padding.left + edge,
          right: padding.right + edge,
          bottom: LiquidSearchBar.bottomOf(context, keyboardInset),
          height: searchBarHeightOf(context),
          // 同上：按压会画到面板外，Stack 一溢出就裁剪。
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // 底栏是固定高度，不跟系统字号放大；放大到 1.3 倍以外文字会把
              // 行高撑破，所以在这里夹一道而不是让布局溢出。
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: LayoutBuilder(builder: (context, box) {
                  final h = searchBarHeightOf(context);
                  // 三格面板的宽度 —— 左边那块玻璃的**起点宽度**。两者必须
                  // 取同一个值，否则 t=0 那一帧它和面板对不齐，「面板收成钮」
                  // 就露馅了（差 1dp 也能看见两条右沿）。
                  final tabsWidth = LiquidGlassBar.tabsWidthOf(context);
                  // 一条栏 = 左边一格（九宫格，聚焦时让掉）+ 间隔 + 胶囊 +
                  // 间隔 + 右边一格（那颗圆钮）。胶囊的「满宽」就是扣掉
                  // 左边那格（如果还在）和右边那格之后剩下的宽度。
                  final cell = h + gap;
                  // 左块让开的位置。聚焦途中**逐帧收**，不是一帧跳没。
                  final double lead = cell * (1 - expand);
                  final fieldFull = math.max(0.0, box.maxWidth - lead - cell);
                  // 聚焦时胶囊直接占满（左侧九宫格整颗让位，见类注释）；
                  // 非聚焦时按 morph 从右侧生长。
                  final double grow = ui.lerpDouble(
                        fieldGrow(t),
                        1.0,
                        expand,
                      ) ??
                      1.0;
                  // 右沿**会滑**（第五轮，见 `bar_morph.dart` 的 `fieldInsetOf`）：
                  // 搜索态在钮左边一个缝处，收回主页态时一路滑到栏右沿、
                  // 和右钮重合成**一颗圆**。旧实现把右沿钉死，收到最窄也是
                  // 钮旁边的第二颗圆 —— 视频里主页态右边只有一颗。
                  final double inset = ui.lerpDouble(
                        fieldInsetOf(t),
                        1.0,
                        expand,
                      ) ??
                      1.0;
                  final fieldRight = box.maxWidth - (h + gap) * inset;
                  final btnLeft = box.maxWidth - h;
                  // 右块的宽度：**从一颗圆长到满胶囊**，不是从 0 长起。
                  //
                  // 视频实测：搜索态右边那颗是 169px 的圆（宽=高），主页态是
                  // 665/169 那条整栏胶囊的另一端 —— 208px 的圆。所以这条量
                  // 全程都是「有宽度的圆角形状」，最窄也不是零：
                  //
                  //   宽度 = h + (fieldFull - h) * grow
                  //
                  // 上一版写成 `fieldFull * grow`，grow=0 时宽度是 0 ——
                  // 于是 t=.15 那里渲染出一个「极窄的蛋」，左右各一条描边，
                  // 正是 2026-12-01 用户说「效果完全不对」的原因之一。
                  final fieldWidth = h + (fieldFull - h) * grow;
                  final fieldLeft = fieldRight - fieldWidth;
                  // ── 左侧那块：**三格面板收窄成的一颗钮**（2026-11-29 第七轮）
                  //
                  // 用户纠正的原话：「左侧不是融合，应该是四个方块的按键和长
                  // tab 栏的转换，和搜索栏融合没有关系」。所以它跟胶囊之间
                  // 没有任何几何关系 —— 不进融合体、不连、不被拖，只跟左边那
                  // 三格面板交接：位置钉在栏内左沿，宽度从面板宽匀速收到一颗
                  // 圆，不透明度和面板严格互补（见 `bar_morph.dart`）。
                  //
                  // 它的**右沿**必须让开胶囊左沿一格间距；这条由
                  // `test/grid_pull_test.dart` 逐屏宽、逐进度扫着守。
                  // 左块的可见宽度：聚焦时收到 0，逐帧过渡。
                  final double gridW = gridWidthOf(
                        t: t,
                        tabsWidth: tabsWidth,
                        barHeight: h,
                      ) *
                      (1 - expand);
                  // 记下左块这一帧的几何，给 `_syncLeftDeform` 算形变用
                  // （内容画在 `bottom_bar.dart`，两边要取同一个值）。
                  // 只写字段不通知 —— build 里推 notifier 会触发
                  // 「build 期间 markNeedsBuild」断言。
                  _gH = h;
                  _gT = t;
                  // 左块现在是**唯一**一块玻璃（面板不画玻璃了，见
                  // `bottom_bar.dart` 的 `drawGlass: false`），所以它不能再
                  // 跟着面板淡出 —— 那会在前 34% 里露出一块半透明的玻璃。
                  // 只剩聚焦态整颗让位。
                  final double gridInk = 1 - expand;
                  // 左块只留手势，不画图标：内容由面板第一格裁切呈现（见下面
                  // `bar-grid-content` 那段）。`t > .01` 表示主页态不建 —— 那
                  // 时整条都是面板，点击该落到「主页」页签上，不是回主页。
                  final showGridHit = !expanded && t > .01;
                  // 透明度接近 0 时不建：一块 alpha 0.02 的玻璃照样会折一次
                  // backdrop、画一圈 rim，压在还没淡完的面板上等于给它蒙一层
                  // 雾。门槛取 .02（肉眼不可见），下面再乘进 `Opacity`，所以
                  // 跨过门槛那一帧看不出接缝。
                  final hasGrid = gridW > .5 && gridInk > .02;
                  // 内容层比玻璃晚一步：玻璃还没出现时不该有热区，否则可以在
                  // 「玻璃已现、内容还没进来」那 40ms 里点到一个看不见的按钮。
                  // 热区**不看 `gridW`**：它随 `expand` 线性缩到 0，动画期间
                  // 会把「该有点的地方」判成没有。可见性交给玻璃自己的宽度
                  // （`gridW` 到 0 时玻璃自然看不见），热区只看有没有让位。
                  final bool hasIcon = showGridHit;
                  // 右块**恒存在**（最少是一颗圆）。
                  final hasField = fieldWidth > .5;
                  // 胶囊是否与右钮**完全重合**（主页态）。重合时只画一颗，
                  // 见下面 blobs 里的说明。
                  final capsuleUnderButton = fieldWidth <= h + .5 &&
                      (fieldRight - (btnLeft + h)).abs() < .5;

                  // ── 放大镜的**唯一**那份（2026-11-30 用户定：「同一颗滑进去」）
                  //
                  // 屏幕上永远只有一颗放大镜，它的横坐标由两个端点插值而来：
                  //   起点 = 右侧钮的圆心（主页态、以及胶囊还没长出来时它就
                  //          待在那儿，和原来那颗钮的图标**一像素不差**）；
                  //   终点 = 胶囊左沿 + 16 内边距 + 半个图标（搜索态框里那颗）。
                  // 插值权重取「胶囊有多宽 / 一颗钮」，所以胶囊长到一颗钮宽时
                  // 它刚好离开钮：读作「这一颗从钮里被抽出来、跟着胶囊左沿走」，
                  // 而不是「两颗图标错峰淡入淡出」。
                  //
                  // 这也是 iOS 那个动作的真实几何：胶囊左沿一路往左，放大镜
                  // 始终贴在左沿内侧 27dp 处 —— 反过来（钉死在最终位置、让胶囊
                  // 从它右边长出来）会读成「图标原地不动、玻璃从旁边冒出来」。
                  const travelIconSize = 22.0;
                  // 右沿现在会滑（`fieldInsetOf`），所以起点不能再写死成钮心：
                  // 胶囊还是一颗圆时，放大镜就居中在这颗圆里（主页态与钮心重合）。
                  final fieldIconX = fieldLeft + 16 + travelIconSize / 2;
                  final circleIconX = fieldLeft + fieldWidth / 2;
                  // 0 = 还是一颗圆，1 = 已经长成胶囊。
                  final travel = ((fieldWidth - h) / h).clamp(0.0, 1.0);
                  final travelX =
                      circleIconX + (fieldIconX - circleIconX) * travel;

                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // ── 左侧那块玻璃：三格面板收窄成的钮 ──
                      //
                      // **它是独立的一层，不跟着胶囊进融合体**（2026-11-29
                      // 第七轮用户纠正：「左侧不是融合……和搜索栏融合没有
                      // 关系」）。理由不是「合并会连上」—— `smoothing` 在它
                      // 出场的那段已经降下来了，几何上其实连不上。理由是
                      // **两条动画线不该共用一条曲线**：融合体的 k 是为
                      // 「胶囊 ⇄ 右侧钮」调的（峰值 30、随那条弹簧走），这块
                      // 玻璃的节奏来自面板的收窄（窗口 [0, .40]），完全另一
                      // 回事。共处一个融合体，它就白白继承一个给别人的 k ——
                      // 单块形状会被向外胖 `k/4`，而那个量还会随另一条动画
                      // 变化，护栏也就没法分别守两条曲线。
                      //
                      // 单独一份融合体、只有一块 blob：smooth-min 不参与，
                      // 形状原样（`grid_fusion_test.dart` 量的就是这个）。
                      //
                      // 形状就是「宽度在收的圆角矩形」：宽 = 栏高时圆角被夹到
                      // 半边长，正好是一颗正圆，和原来那颗钮一模一样。
                      //
                      // ## 每一个 child 都必须带 key（2026-11-29 踩的坑）
                      //
                      // `Stack` 是 `MultiChildRenderObjectWidget`，它复用
                      // element 走的是 `updateChildren` 的「按 index + 类型」
                      // 匹配 —— 中间段没有 key 的 element 会被**直接丢掉重建**。
                      // 这一层是在「面板淡出之后」才出现的（`hasGrid` 从 false
                      // 变 true），一插进来就把后面的 `Positioned.fill` 顶到
                      // index 1，`Positioned` 和 `Positioned` 类型相同 ⇒ 它被
                      // 「更新」成这一层，真正的融合体、以及再往后的 `Row`
                      // 全部**重挂**。
                      //
                      // 重挂 `Row` 就是重挂 `TextField`：`EditableText` 的输入
                      // 连接只在**焦点变化**时打开，重挂之后 `hasFocus` 已经是
                      // true，`_didChangeFocus` 不再触发 ⇒「点得到、光标不闪、
                      // 打字没反应」，`testTextInput.hasAnyClients` 恒 false，
                      // 一条异常都没有。触发点还特别刁：聚焦会让 `expanded`
                      // 变 true、`hasGrid` 又变回 false，正好在焦点变化那一帧
                      // 再抽掉这一层 —— 一次点击就踩中。
                      //
                      // 所以：四个 child 全挂固定的 key（让匹配按 key 走，不按
                      // index），并且这一层**永远占位**（不建玻璃时给一个
                      // `SizedBox.shrink`），children 数量恒定。
                      Positioned(
                        key: const ValueKey('bar-grid-glass'),
                        left: 0,
                        top: 0,
                        width: gridW,
                        height: h,
                        child: !hasGrid
                            ? const SizedBox.shrink()
                            : IgnorePointer(
                                child: Opacity(
                                  key: const ValueKey('search-home-glass'),
                                  opacity: gridInk,
                                  // 玻璃形状要跟着按压走（`pressBloatRect`），
                                  // 而整条栏只订阅 focus/morph —— 不在这里
                                  // 单独订阅的话，手指按下去只有图标会缩，
                                  // 玻璃一动不动（2026-11-30 实测：diff 只
                                  // 在图标那 46×47 像素里）。
                                  child: AnimatedBuilder(
                                    // 两个按压源都要听：搜索态是 `_press`（自己
                                    // 接的手势），主页态是 `panelPress`（库的
                                    // tab 拖拽动画）。只听一个的话，另一个状
                                    // 态下玻璃就不动。
                                    animation: Listenable.merge([
                                      _leftHl,
                                      widget.panelPress,
                                      widget.panelOffset,
                                    ]),
                                    builder: (context, _) => FusionBody(
                                      backdrop: backdrop,
                                      surfaceColor: surface,
                                      // 单块 blob 时 smooth-min 不参与，这个值
                                      // 只是「没有融合」的声明，不是可调参数。
                                      smoothing: fusionSmoothingRest,
                                      // 高光交给 `InteractiveHighlight`
                                      // 自己画，这里只要玻璃。
                                      repaint: _leftHl,
                                      blobs: [
                                        // 左块在两个身份之间切换，**按压规则
                                        // 也跟着换** —— 这是原版 app 里的两条
                                        // 不同规律，不是同一个：
                                        //
                                        // * **主页态**（`gridW` = 面板宽 182）：
                                        //   它就是 tab 面板本身，用面板那条
                                        //   `scale = 1 + 16dp / width`（只缩放、
                                        //   不倾斜不拉伸）。进度来自库的
                                        //   `pressProgressOut`。
                                        // * **搜索态**（`gridW` = 55 一颗钮）：
                                        //   它是一颗按钮，用按钮那条
                                        //   `1 + 4dp / height` + 跟手倾斜/拉伸。
                                        //
                                        // ⚠️ 两者不能混用：搜索态按面板公式算，
                                        // `16 * h / gridW` 会退化成 16dp
                                        // （1.29 倍），实测鼓到 73.6dp，比原版
                                        // 按钮整整大一圈。
                                        //
                                        // 收窄途中（0 < t < 1）不鼓：那时它是条
                                        // 正在变形的玻璃，鼓起来会和面板/胶囊
                                        // 同时占位。
                                        _leftBlob(t: t, gridW: gridW, h: h),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      // 融合玻璃：**胶囊与右侧那颗钮是同一块**，铺在整个栏
                      // 底下（内容在它上面）。
                      //
                      // 这是 2026-11-29 用户点名要的「融球效果」：过渡中
                      // `smoothing` 鼓起来，两块之间长出一条脖子（液桥），
                      // 落定后回到 10，脖子断成两块独立玻璃。参数与库里
                      // `LiquidButton` 完全一致（blur 2 / refraction 12+24 /
                      // saturation 1.25 / 同一份 surfaceColor），所以这不是
                      // 换材质，是同一块玻璃换了个形状。
                      //
                      // **它只画玻璃，不装内容**，内容另起一层 `Row` 叠上去 ——
                      // 这个分层不能被「优化」掉：`LiquidFusion` 会因着色器
                      // 加载、设备档位、可视范围测量整棵重建，把 `TextField`
                      // 挂进它的子树会让 `EditableText` 反复重挂。
                      Positioned.fill(
                        // 固定 key：见上一条注释 —— 没有 key 的话，前一层
                        // 一插进来它就会被顶到 index 1，跟 `Positioned` 类型
                        // 相同而被「更新」，`Row` 跟着重挂、输入连接全丢。
                        key: const ValueKey('bar-fusion'),
                        // **必须 IgnorePointer**：`LiquidFusion` 内部是
                        // `CustomPaint` + `DrawBackdrop`，它们会参与命中
                        // 测试并铺满整条栏 —— 不包的话胶囊里「点空白进输入
                        // 框」那层热区一次都收不到（2026-11-29 实测：
                        // 加了打印，一次都没触发）。
                        child: IgnorePointer(
                          // 同左侧那块：形状要跟按压走，而整条栏不订阅
                          // `_press`（订阅了就会每帧重建 `Row` 里的
                          // `TextField`）。这层只重建玻璃。
                          child: AnimatedBuilder(
                            animation: Listenable.merge([_fieldHl, _rightHl]),
                            builder: (context, _) => LiquidFusion(
                              backdrop: backdrop,
                              // 输入态离左右屏边 24dp、离键盘 10dp。只使用这份
                              // 已知安全余量，不沿用 AnimatedPositioned 移动前的
                              // limit，保证绘制区域与 shader 的 bounds 同步。
                              paintLimit: expanded || expand > 0 || keyboardInset > 0
                                  ? Rect.fromLTRB(
                                      -edge, -10, box.maxWidth + edge, h + 10)
                                  : null,
                              surfaceColor: surface,
                              smoothing: smoothing,
                              repaint: _rightHl,
                              blobs: [
                                // ⚠️ **重合时只画一颗**：主页态 `fieldWidth`
                                // 就是 `h`、右沿又贴着栏右沿（`fieldInsetOf(0)
                                // = 0`），所以胶囊那颗圆与右钮那颗圆**完全
                                // 重合**。两颗同位置同尺寸的 blob 会被融合的
                                // smooth-min 合成一颗更大更暗的圆 —— 2026-12-02
                                // 真机截图里右边出现过一颗直径约 86dp 的暗球，
                                // 就是它。重合时只留右钮那颗。
                                if (hasField && !capsuleUnderButton)
                                  // 形状由 `fusionCapsuleShape` 算：成形前是正圆
                                  // （正在冒头的水珠），成形后是胶囊。右沿钉在
                                  // 钮那一侧（再往钮里探 overlap），只往左长。
                                  //
                                  // 三件都不能少，否则「刚出现」那段就难看：
                                  // 不做最小宽度兜底（会钉住不动）、高度要跟着
                                  // 边长（否则是 52dp 高的竖条）、圆角不能被夹成
                                  // 直边（否则左端是方块）。
                                  _capsule(
                                      right: fieldLeft + fieldWidth + overlap,
                                      width: fieldWidth + overlap,
                                      barHeight: h,
                                      press: _fieldHl),
                                LiquidBlob(pressDeformRect(
                                  Rect.fromLTWH(btnLeft, 0, h, h),
                                  // 搜**任何时候都能鼓**。旧实现写了
                                  // `isCapsule ? 0.0 : ...`，那是缝只有 9.75dp、
                                  // 鼓胀 1.32 倍（每边 8.3dp）时代的顾虑 ——
                                  // 现在缝 12dp、鼓胀 4dp（每边 2dp），鼓完还剩
                                  // 10dp，不会贴到一起。留着那条限制的结果是
                                  // 「搜索态按筛选钮，玻璃纹丝不动」。
                                  //
                                  // 而且必须按所有权取进度：整条栏只有一份
                                  // `_press`，直接读 `progress` 的话按左钮时
                                  // 这颗也会跟着鼓。
                                  progress: _rightHl.pressProgress,
                                  travel: _rightHl.offset,
                                )),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // 胶囊与右钮都按**绝对位置**摆：右沿会滑（见 `inset`），
                      // 不能再用 Row + Spacer 钉在钮旁边。
                      Positioned.fill(
                        key: const ValueKey('bar-row'),
                        child: Stack(clipBehavior: Clip.none, children: [
                        Positioned(
                          key: const ValueKey('bar-field-slot'),
                          left: fieldLeft,
                          top: 0,
                          width: fieldWidth,
                          height: h,
                          child: !hasField
                              ? const SizedBox.shrink()
                              : _SearchField(
                              key: const ValueKey('search-field'),
                              controller: controller,
                              focusNode: focusNode,
                              onChanged: onChanged,
                              ink: ink,
                              // 内容按**满宽**排版，超出胶囊的那部分被
                              // `ClipRect` 裁掉：这样输入框不会在生长途中
                              // 被挤成一条缝再撑开。
                              //
                              // 满宽必须用 `fieldMax`（已经扣掉九宫格那一格），
                              // 不是 `fieldFull`（没扣）。差这 20dp 会让内容
                              // 排版比胶囊实际宽度窄，右端露出空白。
                              contentWidth: fieldFull,
                              press: _fieldHl,
                              width: fieldWidth,
                              // 内容可见度：只做淡入淡出，不做模糊（材质只
                              // 由 `fluid_glass` 给，见 `_SearchField.build`）。
                              // 视频实测：提示文字在 t<.10 已看不见，
                              // 形变过半才 .44（见 `fieldInkOf`）。
                              presence: ui.lerpDouble(
                                    fieldInkOf(t),
                                    1.0,
                                    expand,
                                  ) ??
                                  1.0,
                            ),
                        ),
                        // 右侧这颗是**从头到尾同一颗**：主页态是搜索键，
                        // 搜索态是筛选键，图标交叉淡化、位置一动不动。
                        Positioned(
                          left: btnLeft,
                          top: 0,
                          width: h,
                          height: h,
                          child: _FusionCircle(
                            key: const ValueKey('search-button'),
                            label: isSearch ? '筛选与排序' : '搜索与筛选',
                            // 主页态画放大镜、搜索态画滤镜 —— **这颗钮自己画**。
                            //
                            // 2026-12-01 改回「钮自己画」：之前把它挪到栏顶层
                            // 一颗漂浮图标上（「同一颗滑进去」），但主页态
                            // 胶囊还是满宽时那颗漂浮图标会停在钮心、把钮本身
                            // 留成一颗**空圆**，截图里一眼就是错。
                            // 视频里主页态的右边就是一颗实心放大镜钮。
                            icon: isSearch
                                ? Icons.tune_rounded
                                : Icons.search_rounded,
                            color: ink,
                            press: _rightHl,
                            center: Offset(btnLeft + h / 2, h / 2),
                            // 形变一开始，钮上的放大镜就交给漂浮那颗（它跟着
                            // 圆心走，圆心已不在钮心）：否则小进度帧里是两颗
                            // 放大镜。主页态静止（t≈0）由钮自己画。
                            iconOpacity: isSearch
                                ? filterInkOf(t)
                                : (t > .005 ? 0.0 : 1.0),
                            onPressed: isSearch ? onFilter : onSearch,
                          ),
                        ),
                        ]),
                      ),
                      // 左侧那颗钮的**手势层**。
                      //
                      // ## 这里不再画图标（2026-12-01 第五轮修正）
                      //
                      // 上一轮在这里另画了一颗 `Icons.home_rounded`、并让面板
                      // 第一格的图标在形变一开始就隐藏 —— 用户当场看出来：
                      // 「为什么你把按键和图标改了，不要改」。视频里左块显示的
                      // 根本不是第二颗图标：**它就是面板第一格的内容本身**，
                      // 随着玻璃收窄被裁掉（B 段 f36 里「图库 / 精选集」两格
                      // 都在，只是右沿被裁；f42 收成一颗圆时只剩第一格）。
                      //
                      // 所以内容完全交给 `bottom_bar.dart` 那一层去裁，这里只留
                      // 手势：点击回主页、长按交接。热区恒为一格、位置不随玻璃
                      // 变 —— 长按交接那一刻手指还按着，热区跟变就把长按 cancel
                      // 掉了。
                      //
                      // **位置恒定 + 固定 key**：`Stack` 的 child 数量恒定，删掉
                      // 哪一层都不会让后面的 `Row` 移位重挂（输入连接会断）。
                      Positioned(
                        key: const ValueKey('bar-grid-content'),
                        left: 0,
                        top: 0,
                        width: h,
                        height: h,
                        child: !hasIcon
                            ? const SizedBox.shrink()
                            : _GridPull(
                                key: const ValueKey('search-home'),
                                ink: ink,
                                label: '回到主页',
                                press: _leftHl,
                                center: Offset(h / 2, h / 2),
                                onPressed: onHome,
                                onLongPress: onHomeHold,
                                onPointerDown: onHoldPointer,
                              ),
                      ),
                      // ── 那颗放大镜（全屏**唯一**的一颗）──
                      //
                      // 画在最上层、永远占位：`Stack` 的 child 数量恒定 + 固定
                      // key（理由见上面「每一个 child 都必须带 key」那段）。
                      //
                      // `IgnorePointer`：它压在钮和输入框之上，手势必须穿过去
                      // —— 主页态落到钮上（进搜索），搜索态落到胶囊的热区上
                      // （进输入框）。原来框里那颗自己挂了 `GestureDetector`，
                      // 现在由底下那层兜底，效果一样。
                      Positioned(
                        key: const ValueKey('bar-travel-icon'),
                        left: travelX - travelIconSize / 2,
                        top: (h - travelIconSize) / 2,
                        width: travelIconSize,
                        height: travelIconSize,
                        // 这颗只在**过渡中**出现：两端由各自的所有者画
                        // （主页态/搜索态都是右边那颗钮自己画放大镜或滤镜），
                        // 只有中间那段「胶囊正在从钮里抽出来」需要一颗跟着
                        // 胶囊左沿走的放大镜。两端各淡出，避免两颗同框。
                        child: IgnorePointer(
                          child: AnimatedBuilder(
                            animation: Listenable.merge(
                                [_leftHl, _rightHl, widget.panelPress]),
                            builder: (context, child) {
                              // **只在搜索态淡出**：主页态那颗由右边的钮自己
                              // 画（实心放大镜），搜索态那颗由 `_SearchField`
                              // 画（框里左端）。中间整段由这颗跟着胶囊走。
                              //
                              // 一开始按 `travel` 两端淡出，结果 `travel` 一旦
                              // 到 1 就再也不回落（胶囊宽度 > 一颗钮），
                              // t=.45–.90 整段放大镜都消失了。改用 `presence`
                              // （内容可见度 = `fieldGrow`）的反向，只在
                              // 落定那一小段退场。
                              final presence =
                                  (1 - presence01(fieldWidth, h, fieldFull))
                                      .clamp(0.0, 1.0);
                              if (presence <= .01 || t <= .005) {
                                return const SizedBox(width: travelIconSize);
                              }
                              // 图标**不缩**：beta9 的 `LiquidButton` 里动的
                              // 只有玻璃，图标坐着不动。这里以前还留着 6%
                              // 缩放（换融合体时代替玻璃鼓胀的替代品），
                              // 玻璃自己会鼓之后就成了两套反馈叠在一起。
                              return Opacity(opacity: presence, child: child);
                            },
                            child: Icon(
                              Icons.search_rounded,
                              size: travelIconSize,
                              color: ink,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 搜索胶囊**的内容**：放大镜 + 输入框。
///
/// ## 这里已经没有玻璃了（2026-11-29）
///
/// 胶囊的玻璃归融合体（`FusionBody`，见 `bar_fusion.dart`）—— 它要和右侧那颗
/// 钮连成一块，`LiquidButton` 各画各的画不出液桥。所以这一层只负责**内容**：
/// 放大镜、输入框、以及「点空白也进输入框」的那张热区。
///
/// 历史教训仍然有效，别把 `TextField` 塞回任何「既是玻璃又是按钮」的组件里：
/// `LiquidButton` 在 `onPressed == null` 时，库的 `ControlFocus` 会给整棵子树
/// 套一层 `IgnorePointer(ignoring: true)`
/// （`third_party/fluid_glass/lib/src/internal/control_focus.dart`），指针
/// 事件根本到不了输入框 —— 用户 2026-11-28 报的「搜索无法二次点击」就是那一处。
class _SearchField extends StatelessWidget {
  const _SearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.ink,
    required this.contentWidth,
    required this.presence,
    required this.press,
    required this.width,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final Color ink;

  /// 内容排版用的宽度（= 胶囊长满时的宽度）。
  ///
  /// 胶囊在生长途中比这个窄，多出来的部分由 `ClipRect` 裁掉 —— 见 build 里
  /// 那条注释。聚焦态胶囊本来就是满宽，这里等于自身宽度。
  final double contentWidth;

  /// 内容可见度 0→1（= `fieldGrow`）。胶囊长满才完全可见。
  final double presence;

  /// 这颗胶囊的按压源（光 + 跟手形变）。
  final InteractiveHighlight press;

  /// 胶囊此刻的实际宽度（dp）。形变原点取它的中心。
  final double width;

  @override
  Widget build(BuildContext context) {
    // 字体从主题派生：ThemeData 是「Official + [MPLUS1p, MiSans] 兜底」，
    // 只写 fontFamily 会把汉字兜底丢掉，中文变成一排方块。
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    // 内容按**满宽**排版，超出胶囊右边的那截裁掉。胶囊生长途中宽度可能
    // 只有 100dp，而「放大镜 + 输入框 + 左右各 16dp」最少要两百多 dp ——
    // 直接塞进窄约束里，文字会先被挤成一条缝再撑开，`Row` 还会飙溢出条。
    Widget content = OverflowBox(
      alignment: Alignment.centerLeft,
      minWidth: contentWidth,
      maxWidth: contentWidth,
      child: SizedBox(
        height: searchBarHeightOf(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            // 框里那颗放大镜：**自己画、自己挂手势**。
            //
            // 过渡中屏幕上跟随的那颗在栏顶层（`bar-travel-icon`），到这儿
            // 会淡出交棒；落定之后这颗必须真的存在 —— 「点放大镜也进输入框」
            // 是用户点名要过的行为，只留一个 22dp 空槽就没有热区了。
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: focusNode.requestFocus,
              child: Icon(Icons.search_rounded, size: 22, color: ink),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('search-input'),
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                textInputAction: TextInputAction.search,
                textAlignVertical: TextAlignVertical.center,
                cursorColor: ink,
                cursorWidth: 2,
                // 输入框自带的内边距会把光标顶偏，这里全部归零，靠胶囊的
                // padding 控制左右位置。
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '搜索',
                  hintStyle: base.copyWith(
                    color: ink.withValues(alpha: .55),
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                style: base.copyWith(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
    // 淡出只在过渡中生效。落定态（presence = 1）直接返回原树 —— 搜索态
    // 每敲一个字都多走一遍 saveLayer 是白花钱。
    //
    // ⚠️ 这里**只做透明度**，不做模糊。2026-11-30 用户明确：「我没有让你改
    // 材质，我只让你改动画」。`ImageFilter.blur` 是手写的质感层（库不提供），
    // 已经撤掉；玻璃的模糊/折射/高光一律只由 `fluid_glass` 给。
    if (presence < .995) {
      content = Opacity(opacity: presence, child: content);
    }
    Widget body = Stack(
      fit: StackFit.expand,
      children: [
        // 第一层：空白处（含放大镜左侧那 16dp）点一下也进输入框。
        // 必须垫在内容**下面**：`behavior: opaque` 盖在输入框上会把光标
        // 定位、拖动选区这些手势一起吞掉。
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: focusNode.requestFocus,
          ),
        ),
        // 第二层：真正的内容，自己处理点击与光标。
        ClipRect(
          // 淡出要包在 `ClipRect` **里面**：`Opacity` 会把整层合成，
          // 溢出胶囊边缘的那截「满宽排版」内容不能再漏出来。
          child: content,
        ),
      ],
    );

    // ── 按压：光 + 跟手形变 ──────────────────────────────────────────
    //
    // 2026-12-03 用户：「搜索栏也没有高光和拖动效果」。这颗胶囊此前**没有
    // 任何按压源**，按下去只有 `TextField` 拿到焦点，玻璃一动不动。
    //
    // 与左右两颗钮同一套（`_FusionCircle` / `_GridPull`）：
    //   ① `ClipRRect` 把光裁成胶囊形 —— 库的 `wrapOverlay` 铺的是直角矩形；
    //   ② `wrapOverlay` 画光（内容层、玻璃之上，亮得实）；
    //   ③ `Transform` 包在光**外面**，光和内容一起鼓；
    //   ④ 手势留在最外，命中链与按钮同构。
    //
    // `DragInspector` 用 `translucent`、且**不传 `onTap`**：点击与光标仍归
    // 内层的 `GestureDetector` / `TextField`，这里只驱动光效与形变。
    final double h = searchBarHeightOf(context);

    // 胶囊只画指尖光，不铺满白色底光 —— 但「面积」要跟一颗圆钮一致。
    //
    // 参考软件里底光是 `0.08p` 的整块加色光，那是按**方形按键**定的。这颗
    // 胶囊有 208dp 宽，同样的 alpha 铺满就是一块灰板（2026-12-03 用户：
    // 按下去像一颗灰椭圆）。按 `短边 / 长边` 折算，光的面积才和圆钮一样多，
    // 而不是按宽度成正比地多亮三倍。
    final double flat = (h / math.max(width, h)).clamp(0.0, 1.0);

    Widget visual = ClipRRect(
      borderRadius: BorderRadius.circular(h / 2),
      child: press.wrapOverlay(child: body, flatAlphaScale: flat),
    );
    visual = AnimatedBuilder(
      animation: press,
      builder: (BuildContext context, Widget? child) {
        final PressDeform deform = pressDeformOf(
          Size(width, h),
          progress: press.pressProgress,
          travel: press.offset,
        );
        return Transform(
          alignment: Alignment.center,
          transform: deform.matrix,
          // 视觉形变，不参与命中测试：光标定位不该被矩阵带偏。
          transformHitTests: false,
          child: child,
        );
      },
      child: visual,
    );

    return press.wrapGestures(child: visual);
  }
}

/// 左侧那颗钮的**手势层** —— 玻璃在它自己的那一层（宽度在收），内容由面板
/// 那一层裁切呈现，这里只有热区。
///
/// 尺寸恒为一格（`h × h`）：**热区不跟着玻璃收**。跟着变的话，长按交接那
/// 一刻手指还按着、盒子却在动，长按会被自己 cancel 掉。
class _GridPull extends StatefulWidget {
  const _GridPull({
    super.key,
    required this.ink,
    required this.label,
    required this.press,
    required this.center,
    required this.onPressed,
    this.onLongPress,
    this.onPointerDown,
  });

  final Color ink;
  final String label;

  /// 按压源：和右侧那颗钮同一份（融合体的 `pressSource`）。
  final InteractiveHighlight press;

  /// 圆心在融合体坐标系里的位置。
  final Offset center;

  final VoidCallback onPressed;
  final ValueChanged<Offset>? onLongPress;
  final ValueChanged<int>? onPointerDown;

  @override
  State<_GridPull> createState() => _GridPullState();
}

class _GridPullState extends State<_GridPull> {
  /// 这一次按压里长按是否已经成立。
  ///
  /// `DragInspector.onTap` 是 Compose 语义：**不管手指按多久、飘多远，
  /// 只要在元素上抬起就算一次点击**。而长按已经做过交接（回主页 + 把手指
  /// 交给底栏），松手时不能再补一次点击 —— 否则「长按」会同时触发两个动作
  /// （2026-12-02 实测：长按后 taps 从 1 变 2）。
  bool _longPressed = false;

  @override
  Widget build(BuildContext context) {
    // 空盒子只为了铺满一格、接住指针 —— 画面上的图标由面板第一格提供。
    Widget content = const SizedBox.expand();

    // 光裁成圆 + 跟着玻璃一起鼓，手势留在**变换外面**（同 `_FusionCircle`：
    // 命中的节点链要与返回键同构）。
    final h = searchBarHeightOf(context);
    // 光**回到这里**（2026-12-03 用户：「光效又消失了」）。
    //
    // 上一版把光交给融合体的着色器（`FusionPressSource`），理由是「画在内容
    // 层会盖住玻璃」。但那一层光被折射和 rim 一起冲淡，真机上几乎看不见。
    // beta9 就是这么画的：`DrawBackdrop(child: wrapOverlay(内容))` —— 光贴在
    // 玻璃表面之上、加色混合，亮得很实。
    //
    // 裁剪必须用 `ClipRRect` 而不是 `ClipPath`：`ClipPath` 连命中测试一起裁
    // （2026-12-02「搜索按键没反应」就是它），而这里是 h×h 的正圆，`ClipRRect`
    // 裁不出东西、命中和盒子一致。
    Widget visual = ClipRRect(
      borderRadius: BorderRadius.circular(h / 2),
      // 圆钮是 1:1，底光按参考软件的 0.08p 原样铺（上一版误把这个范围也
      // 关成了 0，按钮就只剩一圈很淡的径向光）。
      child: widget.press.wrapOverlay(child: content),
    );
    visual = AnimatedBuilder(
      animation: widget.press,
      builder: (context, child) {
        final deform = pressDeformOf(
          Size(h, h),
          progress: widget.press.pressProgress,
          travel: widget.press.offset,
        );
        return Transform(
          alignment: Alignment.center,
          transform: deform.matrix,
          transformHitTests: false,
          child: child,
        );
      },
      child: visual,
    );

    content = widget.press.wrapGestures(
      child: visual,
      // 长按已经接管过这一下，松手不再算点击。
      onTap: () {
        if (_longPressed) {
          _longPressed = false;
          return;
        }
        widget.onPressed();
      },
    );

    // **只有长按与指针 id 需要自己接**（长按交接要把手指交给底栏）。
    //
    // `DragInspector` 不进手势竞技场，所以长按识别器不会被它抢走；这里
    // 只补它没有的那两件事。`onLongPressStart` 时先收掉按压态 —— 长按一旦
    // 成立就不再是一次按压，手指随后被交给底栏。
    content = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        _longPressed = false;
        widget.onPointerDown?.call(event.pointer);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: widget.onLongPress == null
            ? null
            : (details) {
                _longPressed = true;
                // **不要 `handleUp()`**。
                //
                // 2026-12-03 用户：「主页按键长按没反应」。原来长按一成立就
                // 主动收掉按压态，紧接着交接把左钮换成底栏 —— 于是整段长按
                // 期间屏幕上没有任何按压反馈，读作「按了没反应」。
                //
                // 用户的期望是「触摸在范围内也要有按压效果，但要切回主页」：
                // 效果留在 `_leftHl` 上继续亮，交接照常发生；手指移出范围时
                // `onInsideChanged` 会把它熄灭（见 `InteractiveHighlight`）。
                widget.onLongPress!(details.globalPosition);
              },
        child: content,
      ),
    );

    return Semantics(label: widget.label, button: true, child: content);
  }
}

/// 融合体里那颗圆钮的**内容**：图标 + 手势 + 按压反馈。
///
/// 玻璃不在这里 —— 它和胶囊是同一块（`FusionBody` 的第二个 blob）。这一层
/// 只做三件事：
///
/// * 点击（`GestureDetector`，`opaque` 才能接住整颗 52dp）；
/// * 按压：往 [FusionPress] 报「按在哪、按多深」，融合体会因此把光洒到整个
///   身体上、连脖子一起亮起来 —— 这是 `LiquidFusion` 的 `press` 本来就有的
///   能力，也是从 `LiquidButton` 换过来之后**唯一**需要自己补回的东西；
/// * 图标缩 6%：`LiquidButton` 内置的按压膨胀它不提供，这里读同一个 progress。
class _FusionCircle extends StatefulWidget {
  const _FusionCircle({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.press,
    required this.center,
    required this.onPressed,
    this.iconOpacity = 1.0,
  });

  /// 图标整体可见度（视频里筛选图标晚于玻璃淡入，见 `filterInkOf`）。
  final double iconOpacity;

  /// 读屏标签（`Semantics.label`）。
  final String label;

  /// 此刻这颗钮上画什么图标；`null` = 不画（放大镜已经滑进胶囊了）。
  final IconData? icon;
  final Color color;
  final InteractiveHighlight press;

  /// 圆心在融合体坐标系里的位置。
  final Offset center;

  final VoidCallback onPressed;

  @override
  State<_FusionCircle> createState() => _FusionCircleState();
}

class _FusionCircleState extends State<_FusionCircle> {
  @override
  Widget build(BuildContext context) {
    final h = searchBarHeightOf(context);
    // 图标**跟着玻璃一起变形** —— 和返回键（`LiquidButton`）完全一致。
    //
    // `LiquidButton` 的形变走 `layerBlock` → `_GlassTransform`，后者是
    // `RenderProxyBox`，`paint` 时用 `pushTransform` 包住**整棵子树**
    // （玻璃 + 图标）。所以按下去是「整颗按钮被按了一下」。
    Widget content = Center(
      // 图标交叉淡化：同一块玻璃的两个身份。硬换会在小圆里闪一下，
      // 玻璃本身一动不动 —— 换的只有内容层这一个图标。
      //
      // 放大镜不在这套里：它在栏顶层滑进胶囊（`bar-travel-icon`），
      // 所以主页态这里就是空的，等 `isSearch` 翻面才把滤镜淡进来。
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: widget.icon == null
            ? const SizedBox.shrink(key: ValueKey<String>('no-icon'))
            : Icon(
                widget.icon,
                // 靠字形自身做 key：同一个 IconData 不会触发切换。
                key: ValueKey<int>(widget.icon!.codePoint),
                size: glassCircleIconSizeOf(context),
                color: widget.color.withValues(alpha: widget.iconOpacity),
              ),
      ),
    );

    // 形变包**整块视觉**（高光 + 图标），手势留在外面。
    //
    // 返回键（`LiquidButton`）的形变走 `layerBlock` → `_GlassTransform`：
    // 那是**绘制层**的变换，`paint` 时 `pushTransform` 包住整棵子树的效果，
    // 但命中测试完全不经手 —— 手指永远按在布局盒上。之前这里只包了图标，
    // 按下去玻璃鼓 4dp、光还停在 55dp 的盒子里，边缘多出 4dp「没亮的玻璃」。
    //
    // `ClipRRect` 放在变换**里面**：光在 55dp 盒子里裁成圆，再整体缩放，
    // 圆的半径也等比放大 ⇒ 始终贴着鼓开后的玻璃边缘。
    //
    // ⚠️ **手势层必须在变换外面**（与 beta9 一致）。`transformHitTests: false`
    // 理论上已经让命中不经变换，但那仍是「让一个变换节点夹在手势和指针之间」；
    // 返回键那边根本没有这层节点。用户 2026-12-02 报「搜索按键没反应」之后，
    // 这里退回「手势在最外、变换只包画面」的形态 —— 命中的节点链与返回键同构。
    //
    // 同理 `Transform` 必须**常挂**，不能「静止时返回 child」：那样按下/松手
    // 就是一次子树换父，`DragInspector` 会被销毁重建，正在按的这根手指的
    // pointer route 一起没了 —— 松手事件收不到，玻璃停在鼓开状态。
    // 光回到内容层，理由同 `_FusionCircle`：只在这一格内、加色叠加。
    Widget visual = ClipRRect(
      borderRadius: BorderRadius.circular(h / 2),
      // 圆钮是 1:1，底光按参考软件的 0.08p 原样铺（上一版误把这个范围也
      // 关成了 0，按钮就只剩一圈很淡的径向光）。
      child: widget.press.wrapOverlay(child: content),
    );
    visual = AnimatedBuilder(
      animation: widget.press,
      builder: (context, child) {
        final deform = pressDeformOf(
          Size(h, h),
          progress: widget.press.pressProgress,
          travel: widget.press.offset,
        );
        return Transform(
          alignment: Alignment.center,
          transform: deform.matrix,
          // 视觉形变，不参与命中测试（同 `bottom_bar.dart` 那处）。
          transformHitTests: false,
          child: child,
        );
      },
      child: visual,
    );

    content = widget.press.wrapGestures(
      child: visual,
      onTap: widget.onPressed,
    );

    return Semantics(label: widget.label, button: true, child: content);
  }
}

/// 把 `fusionCapsuleShape` 的结果包成一个 `LiquidBlob`。
LiquidBlob _capsule({
  required double right,
  required double width,
  required double barHeight,
  required InteractiveHighlight press,
}) {
  final s =
      fusionCapsuleShape(right: right, width: width, barHeight: barHeight);
  return LiquidBlob(pressDeformRect(
    Rect.fromLTRB(s.left, s.top, s.right, s.bottom),
    progress: press.pressProgress,
    travel: press.offset,
  ));
}

/// 漂浮放大镜的「退场」权重：0 = 全程显示，1 = 已经交还给两端。
///
/// 只在**胶囊已经长满**那一小段退场 —— 那时框里自己画的那颗已经淡进来了。
double presence01(double fieldWidth, double h, double fieldFull) {
  if (fieldFull <= h) return 0;
  final u = ((fieldWidth - h) / (fieldFull - h)).clamp(0.0, 1.0);
  // 0.85 之后才开始让位，避免中途那颗突然消失。
  return ((u - .85) / .15).clamp(0.0, 1.0);
}
