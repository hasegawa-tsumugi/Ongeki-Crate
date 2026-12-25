import 'dart:math' as math;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'bar_fusion.dart';
import 'bar_morph.dart';
import 'screen_corner.dart';

/// 三个主页签。顺序即底部胶囊里从左到右的顺序。
enum AppTab { home, tools, profile }

/// 玻璃描边的羽化半径。底栏两条玻璃共用，也是「提示胶囊」等比缩的基准。
///
/// 库的默认值 `Highlight.standard` 是 width 0.5dp / blurRadius 0.25dp ——
/// 那是「一根发丝」的量级，真机上是一条很硬的亮线。这里把羽化放宽到 1dp，
/// 宽度和亮度都不动：描边不会变粗变亮，只是边缘散开、和玻璃融在一起。
///
/// 公开而不是私有：提示胶囊只有 40dp 高，同样 1dp 的羽化在它身上占的比例
/// 比 64dp 的按键大一半，看着就不再是同一块玻璃了 —— 那边按高度等比缩这个
/// 值（见 `glass_hint.dart` 的 `hintRim`），而不是另抄一个魔数。
const double barRimBlur = 1.0;

/// 底栏两条玻璃（tab 面板 + 右侧圆钮）共用的描边。
///
/// 顶层函数而不是每次 build 现造闭包：`DrawBackdrop` 按标识比较
/// `HighlightGetter`，每帧一个新闭包会一直走「高光变了」那条重绘路径。
Highlight barRim() => Highlight.standard.copyWith(blurRadius: barRimBlur);

/// 圆钮里的图标尺寸 —— **原版比例**，随栏高缩放。
///
/// 原版是 28dp 图标配 64dp 栏（`BottomTabsContent.kt` 的
/// `Box(Modifier.size(28f.dp))`），比例 0.4375。栏高改成固定 55dp 之后
/// 仍然是同一个比例，图标才不会在更大的栏里显得缩水。
///
/// 2026-11-29 用户要求几处玻璃「大小材质效果一致」，所以底栏搜索钮、
/// 搜索态两侧的两颗、详情页的返回钮都读这一个函数。
double glassCircleIconSizeOf(BuildContext context) =>
    LiquidGlassBar.heightOf(context) * .4375;

extension AppTabInfo on AppTab {
  String get label => switch (this) {
        AppTab.home => '主页',
        AppTab.tools => '工具',
        AppTab.profile => '我的',
      };

  /// **一律用实心字形**（2026-11-29 用户要求「三个按键改为实心的」）。
  ///
  /// 以前未选中是 `*_outlined`、选中才换实心，切换时字形会跳；现在两边
  /// 同一个图标，选中与否只由玻璃胶囊（库的 accent 层）表达 —— 图标不再
  /// 承担状态指示，这也是参考 App 的做法。
  IconData get icon => switch (this) {
        AppTab.home => Icons.home_rounded,
        AppTab.tools => Icons.widgets_rounded,
        AppTab.profile => Icons.person_rounded,
      };
}

/// 一枚圆形玻璃按键：主页底栏的搜索钮、搜索态两侧的两颗、详情页的返回钮
/// 共用同一个实现。
///
/// **必须是同一份实现**：用户 2026-11-29 要求详情页返回钮与主页底栏「大小
/// 材质效果一致」。尺寸取 [LiquidGlassBar.barHeight]、描边取 [barRim]、表面色
/// 取 `LiquidGlassTheme.of(context).container`、图标取 [glassCircleIconSize]，
/// 全是常量/主题值，三处不会各漂一份。
///
/// 调用方负责把它画在 `BackdropLayer` 的**兄弟**层：玻璃折的是它下面的内容，
/// 画进捕获层里就等于折自己。
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.backdrop,
    required this.onPressed,
    this.color,
    this.iconOpacity = 1.0,
    this.onLongPress,
    this.onPointerDown,
  });

  /// 此刻画什么图标；`null` = 不画（放大镜已经交给栏顶层那颗漂浮的了）。
  final IconData? icon;

  /// 图标可见度（搜索态右钮的筛选图标要晚于玻璃淡入，见 `filterInkOf`）。
  ///
  /// 只作用在**图标**上：玻璃的按压与形变完全交给库，与返回钮一模一样。
  final double iconOpacity;

  /// 读屏标签（`Semantics.label`）。
  final String label;

  final Backdrop backdrop;
  final VoidCallback onPressed;

  /// 图标颜色，默认跟随主题墨色（深色白 / 浅色黑）。
  final Color? color;

  /// 长按回调，带按下的屏幕坐标 —— 搜索态九宫格用它把手指「交接」给主页
  /// 底栏（见 `app.dart` 的 `_startHandoff`）。
  final ValueChanged<Offset>? onLongPress;

  /// 报告按下的指针 id，同样只给九宫格的交接用。
  final ValueChanged<int>? onPointerDown;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink =
        color ?? (dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000));

    // 直径 = 55dp（[LiquidGlassBar.heightOf]），圆角由 `Capsule`
    // 取高度的一半 ⇒ 正圆。
    final h = LiquidGlassBar.heightOf(context);
    Widget button = LiquidButton(
      onPressed: onPressed,
      backdrop: backdrop,
      // LiquidButton 只做「模糊 + 提亮 + 折射」，**不铺表面**；压在白卡片上
      // 不显式给 surfaceColor 就只剩一圈描边。三处玻璃取同一份主题色。
      surfaceColor: LiquidGlassTheme.of(context).container,
      height: h,
      padding: EdgeInsets.zero,
      isInteractive: !MediaQuery.disableAnimationsOf(context),
      highlight: barRim,
      child: SizedBox(
        width: h,
        height: h,
        child: Center(
          // 图标交叉淡化：底栏那颗钮在主页态是放大镜、搜索态是筛选滑块，
          // 是**同一块玻璃的两个身份**。图标硬换会在小圆里闪一下，
          // 玻璃本身一动不动 —— 零零改动，换的只有内容层。
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: child),
            child: icon == null
                ? const SizedBox.shrink(key: ValueKey<String>('no-icon'))
                : Icon(
                    icon,
                    // 靠字形自身做 key：同一个 IconData 不会触发切换。
                    key: ValueKey<int>(icon!.codePoint),
                    size: glassCircleIconSizeOf(context),
                    color: ink.withValues(alpha: iconOpacity),
                  ),
          ),
        ),
      ),
    );

    // 长按与指针 id 只在需要时套：多包一层 GestureDetector 会让
    // LiquidButton 自己的按压手势多打一次竞技场，没必要。
    if (onPointerDown != null) {
      button = Listener(
        onPointerDown: (event) => onPointerDown!(event.pointer),
        child: button,
      );
    }
    if (onLongPress != null) {
      button = GestureDetector(
        onLongPressStart: (details) => onLongPress!(details.globalPosition),
        child: button,
      );
    }
    return Semantics(label: label, button: true, child: button);
  }
}

/// 底部导航：左侧一颗液态玻璃胶囊（三页签、可拖拽选择），右侧独立圆钮（搜索）。
///
/// **这里不再有手写的玻璃。**
///
/// 整个组件直接由 [`fluid_glass`] 提供 —— 它是 Kyant0/AndroidLiquidGlass
/// （也就是参考 App 用的那个库）的 Flutter 移植，声明「refraction, dispersion,
/// highlight and shadow maths are carried over from the original AGSL and
/// Kotlin sources unchanged」。所以下面这些全部由库给出，而不是本文件近似：
///
/// * 三层结构：面板 `vibrancy + blur(2dp) + lens(24dp, 24dp)`、
///   隐藏的 accent 副本（被选中胶囊放大并染色）、选中胶囊
///   `lens(10dp×p, 14dp×p, chromaticAberration: true)`；
/// * 交互：按压膨胀 78/56、拖拽跟手（DampedDragAnimation 同一组弹簧）、
///   速度挤压拉伸、面板 4dp 侧倾、跟手高光 InteractiveHighlight；
/// * 画序：shadow → backdrop → surface → content → highlight → inner shadow；
/// * 几何：面板高 [barHeight]、内边距 4dp、行高 = 高 − 8dp、三格等分；
///   面板**宽度**由本文件定死（[tabsWidthOf]，屏宽 47.5%、靠左），不交给
///   `Expanded` 铺满 —— 库只负责把给它的宽度三等分；
/// * 表面色：`0xFFFAFAFA` / `0xFF121212` @ 40%（库的 `LiquidGlassColors` 默认，
///   与参考 App 一致）。
///
/// 只有两处不吃库的默认值，都是用户点名要的、且都作用在左右两条玻璃上：
/// 面板模糊 8dp → 2dp（补丁在 `third_party/fluid_glass`，与右侧圆钮的
/// `blur(2)` 对齐），描边羽化 0.25dp → [_rimBlur]（本文件 `_rim`）。
///
/// 曾经的实现是本文件里逐参数手抄一遍（约 800 行），结果是"看着像、实际不像"：
/// 折射在真机上不生效、高光没有法线调制、选中态没有 accent 副本。既然上游库
/// 已有逐行对应的 Flutter 移植，就没有理由再自己近似一遍。
///
/// **调用方必须先把这个组件要折射的内容包进 `BackdropLayer`**，并把同一个
/// `LayerBackdrop` 传进来 —— 玻璃折的是"它下面的东西"，没法凭空造。
///
/// ## 它现在只画左边那块三格面板（2026-11-29）
///
/// 右侧那颗搜索/筛选圆钮挪进了 `LiquidSearchBar`（那边本来就有一模一样的
/// 一颗）。原因是动画：用户要求「只添加动画、不改材质」，而两颗玻璃在同一个
/// 位置交叉淡化 = 描边叠成双线。挪过去之后**从头到尾只有一颗圆钮**，主页态
/// 和搜索态都是同一个 widget、同一个位置、同一份材质，按压态不会在切换时
/// 断掉，也就不用为「交接」编任何动画。
class LiquidGlassBar extends StatefulWidget {
  const LiquidGlassBar({
    super.key,
    required this.current,
    required this.onTab,
    required this.backdrop,
    this.morph,
    this.pressProgressOut,
    this.leftDeform,
    this.panelOffsetOut,
    this.pressPositionOut,
    this.focusNode,
    this.expandOut,
  });

  final AppTab current;
  final ValueChanged<AppTab> onTab;

  /// 面板内容的按压形变 —— 由 `search_bar.dart` 算好（它知道左块此刻是
  /// 面板还是钮、该用哪条规则）。
  ///
  /// 为什么内容也要变形：beta9 的按键是库的 `LiquidButton`，形变走
  /// `layerBlock` → `_GlassTransform`，而后者是 `RenderProxyBox`，
  /// `paint` 时用 `pushTransform` 包住**整棵子树**（玻璃 + 图标 + 文字）。
  /// 所以按下去是整块一起鼓，不是玻璃在内容周围独自涨开。
  ///
  /// 我们的玻璃画在 `search_bar.dart`、内容画在这里，两边必须用同一份
  /// 形变参数才不会错位，所以从外面传进来。
  final ValueListenable<PressDeform>? leftDeform;

  /// 「拖到边」时面板给的那 4dp 横移，交给外面画玻璃用。
  ///
  /// 库里的 `_panelLayerBlock` 会把这 4dp 加到面板图层上，但我们的面板玻璃
  /// 是 `search_bar.dart` 画的 —— 不交出去的话内容在让位、玻璃钉着不动。
  final ValueNotifier<double>? panelOffsetOut;

  /// 面板这次按压落在哪儿（面板坐标），交给玻璃画光用。
  final ValueNotifier<Offset>? pressPositionOut;

  /// 搜索框的焦点：**聚焦时整块左块让位**。
  ///
  /// 2026-12-03 用户：「点击搜索后应该去掉主页按键 按键位置也不准」。
  ///
  /// 根因是两处用了不同的宽度：`search_bar.dart` 知道聚焦状态、把玻璃宽度
  /// 算成 0（`final gridW = expanded ? 0.0 : gridWidthOf(...)`），而这里
  /// 只按 morph 进度算 —— t=1 时 `gridWidthOf` 仍是 55dp。于是玻璃没了、
  /// **面板第一格的内容还露着 55dp**：一个房子图标 + 文字叠在搜索框上，
  /// 看起来就是「主页按键没去掉」和「位置不准」。
  ///
  /// 让它直接听同一个 `FocusNode`，两边就不会再各算一套。
  final FocusNode? focusNode;

  /// 聚焦让位进度，**与 `search_bar.dart` 那块玻璃共用同一个控制器**。
  ///
  /// 不传就退回本组件自己的 `_focusCtl`（单测场景）。两边各持一个 ticker 时
  /// 起跑差几十毫秒，过渡中间会出现「玻璃已收、内容还满宽」。
  final AnimationController? expandOut;

  /// 按压进度出口（0→1，会过冲）。
  ///
  /// 面板玻璃由 `search_bar.dart` 的 `FusionBody` 画，所以库里的
  /// `1 + 16dp / width` 那套放大**没有对象可作用** —— 不把进度传出去，
  /// 主页态按 tab 时内容在鼓、玻璃一动不动，边缘就和内容错开了
  /// （2026-12-02 用户说的「效果和 app 内不一致」）。
  final ValueNotifier<double>? pressProgressOut;

  /// 界面进度源：`0` = 主页底栏，`1` = 已让位给搜索栏。
  ///
  /// 传 [BarMorph] 而不是一个 `double`：本组件自己 `AnimatedBuilder` 它，
  /// 只把**已有的**三格子树塞进 `Opacity` 的 `child` 里 —— 每帧只改一个
  /// 图层 alpha，不重建 `LiquidBottomTabs`。三格页签的图标、文字、选中胶囊
  /// 全都不参与逐帧 build。
  ///
  /// 不传就是「永远停在主页态」（单独挂这个组件的测试场景）。
  final BarMorph? morph;

  /// 页面内容被捕获进来的那个 backdrop（`BackdropLayer` 用的同一个实例）。
  final LayerBackdrop backdrop;

  /// 面板高（= 右侧圆钮直径 = 搜索栏高度）。
  ///
  /// **2026-12-02 起 = 64dp，按原版抄的**。此前是 52dp（按 11-28 的 iPhone
  /// 截图比例折算的）。用户要求按 `com.kyant.backdrop.catalog` 1:1 复刻它的
  /// tab 栏，而原版 `LiquidBottomTabs` 的几何是：
  ///
  /// ```
  /// Row(height = 64.dp, fillMaxWidth, padding(4.dp))   ← 面板
  ///   内容行高 = 64 − 4×2 = 56dp
  /// ```
  ///
  /// 原版 `LiquidBottomTabs` 的栏高基准（未缩放时）。
  ///
  /// **它不再是实际高度** —— 实际高度由 [heightOf] 给出（固定 55dp，
  /// 2026-12-02 用户给的参数规范）。这个常量只剩两个用途：
  ///
  /// 1. 图标/字号的比例基准：原版是 28dp 图标 / 12sp 文字配 64dp 栏，
  ///    换算成比例 0.4375 / 0.1875，实际渲染时乘以当前栏高；
  /// 2. 原版那个 56dp 内容行与 `pressedScale = 78/56` 的来源说明。
  ///
  /// 别的地方要栏高，一律用 [heightOf]。
  static const double barHeight = 64.0;

  /// Tab 栏（三格面板）的**固定长度**。
  ///
  /// 2026-12-02 用户先给 249dp，当天改口为 **182dp**。三格等分，每格
  /// `(182 − 4×2) / 3` ≈ **58dp** —— 仍高于 48dp 的触控目标下限。
  ///
  /// 固定长度的含义：面板不再随屏宽伸缩。430dp 的屏上它右侧会留
  /// **145dp** 空白，390dp 的屏上留 105dp，都不去填补 —— 面板与右钮各自
  /// 锚在自己那一侧，中间的空隙是设计上的留白，不是漏掉的距离。
  static const double tabBarWidth = 182.0;

  static double _width(BuildContext context) =>
      MediaQuery.sizeOf(context).width;

  /// 所有按键（圆钮 / 搜索胶囊 / Tab 栏）的统一高度 = **55dp 固定值**。
  ///
  /// 2026-12-02 用户给的参数规范：「所有按键统一高度为 55dp」。此前是按
  /// 屏幕长边 7% 算（390×900 的屏出 63dp，780 的屏出 54.6dp）——
  /// 那个口径随屏幕变化，同一套设计在不同机型上高矮不一。改成定值之后，
  /// 任何屏幕、任何 dpr 下按键都是 55dp，间距与比例才真正一致。
  ///
  /// 仍然保留「用 dp 不用 px」：dp 本身跟着 `devicePixelRatio` 缩放，
  /// 所以 55dp 在任何 dpr 下占的**物理尺寸**相同 —— 这就是「适配屏幕像素」。
  ///
  /// 相关比例（沿用原版 `64dp 栏 → 28dp 图标 / 12sp 文字`）：
  ///
  /// ```
  /// 图标 = 55 × 28/64 = 24.06dp      字号 = 55 × 12/64 = 10.3sp
  /// 第一格图标下移 = 55 × 0.117 = 6.4dp
  /// ```
  static const diameter = 55.0;
  static double heightOf(BuildContext context) => diameter;

  /// 按钮圆角 = 自身高度的 50% ⇒ 正圆。玻璃的 `Capsule` 就是按高/2 取圆角，
  /// 所以这条自动满足，不需要单独传。
  static double radiusOf(BuildContext context) => heightOf(context) / 2;

  /// 左右**安全边距** = **24dp 固定**（2026-12-02 用户给的参数规范）。
  ///
  /// 「所有按键的安全边距统一为 24dp」—— 屏幕边缘到最外层玻璃一律 24dp，
  /// 主页态、搜索态、输入态都一样。
  ///
  /// 注：这与之前「与屏幕 R 角同心」（`R − h/2`）恰好几乎重合 ——
  /// R 角兜底 51dp、按钮 55dp ⇒ 同心解 23.5dp，与 24dp 只差 0.5dp。
  /// 现在取定值 24dp，同心关系靠这个数值自然维持，不再读 [ScreenCorner]。
  static double insetOf(BuildContext context) => 24.0;

  /// 底边距 = **24dp 固定**，四周统一。
  ///
  /// 但还要避开系统导航区（三键导航的安全区有 48dp），所以取较大者 ——
  /// 否则玻璃会被导航栏压住。
  static double bottomOf(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    return math.max(insetOf(context), safe + 8);
  }

  /// 玻璃与玻璃之间的**间隔** = **12dp 固定**（2026-12-02 用户给的规范）。
  ///
  /// 「搜索状态下的搜索按键不设固定长度，而是使其与左右两侧按键各保持
  /// 12dp 的间隔」—— 所以它只用于**相邻两块玻璃**之间，不是屏幕边距：
  ///
  /// * 搜索态三段式之间的两条缝（左钮↔胶囊、胶囊↔右钮）；
  /// * 面板内容裁切的右边界（不让 tab 文字探进钮的范围）。
  ///
  /// **主页态的面板↔右钮之间不用它**：面板固定 182dp 贴左、右钮贴右，
  /// 中间剩余空白随屏宽变化（390 屏是 105dp），不做约束。
  ///
  /// 曾经是「按钮高度的 50%」（55dp 钮 ⇒ 27.5dp 缝），2026-12-02 用户
  /// 改成定值 12dp。
  static double gapOf(BuildContext context) => 12.0;

  /// 三格 tab 面板的宽度 —— **固定 182dp**（2026-12-02 用户给的规范）。
  ///
  /// 三格等分，每格 `(182 − 4×2) / 3` ≈ **58dp**。
  ///
  /// 主页态布局（390dp 屏，栏内坐标）：
  ///
  /// ```
  ///   24 ┌───182───┐                  ┌─55─┐ 24
  ///   面板 0..182          剩余 105dp  钮 287..342
  /// ```
  ///
  /// 面板贴左、右钮贴右，两者之间的空白**不约束**（用户确认：「中间留空白」）。
  ///
  /// ⚠️ **窄屏兜底是占位实现**：屏宽不足时（320dp 屏只有 193dp 可用）
  /// 面板按可用宽度压缩，不做重叠保护之外的处理。压缩后的外观（是否换
  /// 图标尺寸、是否减少格数、是否换成占位按键）**等用户给具体样式后再改**。
  static double tabsWidthOf(BuildContext context) {
    final bar = _width(context) - insetOf(context) * 2;
    // 给右侧那颗钮 + 一条安全距让位，剩下的才归面板。
    final available = bar - heightOf(context) - insetOf(context);
    return math.min(tabBarWidth, math.max(0.0, available));
  }

  /// 给滚动列表留的底部避让：底栏顶边再往上 16dp。
  static double clearance(BuildContext context) =>
      bottomOf(context) + heightOf(context) + 16;

  @override
  @override
  State<LiquidGlassBar> createState() => _LiquidGlassBarState();
}

/// [LiquidGlassBar] 的 State —— 存在的唯一理由：面板光的宽度要跟着形变走。
///
/// 面板光由库的 `wrapOverlay` 画（一块直角矩形），而面板玻璃是**我们自己**
/// 画的一块会收窄的 `FusionBody`。两边不同步就是「tab 栏光效诡异」：玻璃已经
/// 收成 55dp 的圆，光还铺着 182dp 的方块，四角从圆外露出来。
///
/// 库那边收的是 `ValueListenable<double>`（见 `LiquidBottomTabs.panelWidth`）：
/// 每帧传新值会让整棵 tab 树重建，传派生值只重建一层裁剪。
class _LiquidGlassBarState extends State<LiquidGlassBar>
    with SingleTickerProviderStateMixin {
  /// 聚焦让位的进度（0 = 全露，1 = 整块让位）。
  ///
  /// 必须和 `search_bar.dart` 那条玻璃用**同一条曲线、同一个终值**：
  /// 玻璃按 `gridWidthOf × (1 − expand)` 收窄，内容这边以前是
  /// `focused ? 0 : gridWidthOf`（二值），于是玻璃停在半让位时内容还整块
  /// 露着 —— 2026-12-04 真机（beta20）截图里「主页胶囊只剩一颗圆、右边
  /// 工具还完整显示」就是两边不同源。
  late final AnimationController _focusCtl;

  /// 让位进度的来源：宿主给了共用控制器就用它，否则用自己的（单测）。
  AnimationController get _expandSource => widget.expandOut ?? _focusCtl;

  /// 几何真正要用的让位进度 —— **只读值**，卡住检测在 `HomeScreen` 那一份
  /// （见 `search_bar.dart` 里的说明：两份计数器会让玻璃和内容分家）。
  double _effectiveExpand() {
    // 与 `search_bar.dart` 同一套判据（两边必须一像素不差）：
    // 主页态 + 没聚焦 → 让位进度就是 0，不看控制器。
    final bool focused = widget.focusNode?.hasFocus ?? false;
    final double t = widget.morph?.progress ?? 0;
    if (!focused && t <= .001) return 0.0;
    return _expandSource.value.clamp(0.0, 1.0);
  }

  /// 面板此刻的可见宽度（dp）。
  late final ValueNotifier<double> _panelWidth = ValueNotifier<double>(0);

  /// 拖到边时面板的 4dp 让位。
  late final ValueNotifier<double> _panelOffset = ValueNotifier<double>(0);

  /// 面板内容的形变矩阵（缩放 + 让位），交给库只包内容行。
  ///
  /// 不含胶囊：胶囊有它自己的 `78/56`，再叠一层缩放就是 beta9 的两倍大。
  late final ValueNotifier<Matrix4> _contentMatrix =
      ValueNotifier<Matrix4>(Matrix4.identity());

  /// 面板让位（4dp）**唯一**那份：宿主给了就用宿主的。
  ///
  /// 2026-12-04：以前有两条 —— 宿主（`HomeScreen`）那条给玻璃画位移，本
  /// State 自己这条给内容层做矩阵，而库只往自己这条里写。于是「内容跟着
  /// 让位、玻璃一动不动」，读起来就是「拖动没效果」。
  ValueNotifier<double> get _give => widget.panelOffsetOut ?? _panelOffset;

  @override
  void initState() {
    super.initState();
    _focusCtl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      // 首帧就按焦点摆到位，不该补播一次让位。
      value: (widget.focusNode?.hasFocus ?? false) ? 1 : 0,
    );
    widget.morph?.addListener(_syncPanelWidth);
    _expandSource.addListener(_syncPanelWidth);
    widget.leftDeform?.addListener(_syncContentMatrix);
    _give.addListener(_syncContentMatrix);
    widget.focusNode?.addListener(_onFocusChanged);
  }

  void _syncContentMatrix() {
    final PressDeform d = widget.leftDeform?.value ?? PressDeform.none;
    // 缩放原点必须是**可见左块的中心**，不是面板中心。
    //
    // 面板态两者重合（可见宽度 = 面板宽度），搜索态差得远：面板中心 91dp、
    // 那颗 55dp 圆的圆心 27.5dp。按面板中心放大 1.092 倍，圆里那颗房子图标
    // 会被推到 22.9dp —— 2026-12-04 实测，用户读作「按住拖动没效果」。
    //
    // 库把 contentMatrix 以元素中心（面板中心）落地，所以这里补一段
    // `(1 − S) × δ` 的前置位移，等效于把原点搬到可见块中心。
    final double panelW = LiquidGlassBar.tabsWidthOf(context);
    final double visibleW = _panelWidth.value;
    final double dx = (1 - d.scaleX) * (visibleW / 2 - panelW / 2);
    final Matrix4 m = Matrix4.identity()
      ..translateByDouble(_give.value + dx, 0, 0, 1)
      ..multiply(d.matrix);
    if (!_sameMatrix(_contentMatrix.value, m)) _contentMatrix.value = m;
  }

  static bool _sameMatrix(Matrix4 a, Matrix4 b) {
    for (var i = 0; i < 16; i++) {
      if ((a.storage[i] - b.storage[i]).abs() > 1e-6) return false;
    }
    return true;
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (widget.expandOut == null) {
      // 只有没有宿主提供的共用控制器时才自己驱动（单测/预览场景）。
      _focusCtl.animateTo(
        (widget.focusNode?.hasFocus ?? false) ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() {});
    _syncPanelWidth();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 初次同步放在这里而不是 `initState`：算宽度要读 `MediaQuery`，
    // 那在 `initState` 里是不允许的（`dependOnInheritedWidgetOfExactType`
    // 会断言）。
    _syncPanelWidth();
  }

  @override
  void didUpdateWidget(LiquidGlassBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.morph != widget.morph) {
      oldWidget.morph?.removeListener(_syncPanelWidth);
      widget.morph?.addListener(_syncPanelWidth);
      _syncPanelWidth();
    }
    if (oldWidget.expandOut != widget.expandOut) {
      oldWidget.expandOut?.removeListener(_syncPanelWidth);
      _expandSource.addListener(_syncPanelWidth);
      _syncPanelWidth();
    }
    if (oldWidget.leftDeform != widget.leftDeform) {
      oldWidget.leftDeform?.removeListener(_syncContentMatrix);
      widget.leftDeform?.addListener(_syncContentMatrix);
      _syncContentMatrix();
    }
    if (oldWidget.panelOffsetOut != widget.panelOffsetOut) {
      (oldWidget.panelOffsetOut ?? _panelOffset)
          .removeListener(_syncContentMatrix);
      _give.addListener(_syncContentMatrix);
      _syncContentMatrix();
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_onFocusChanged);
      widget.focusNode?.addListener(_onFocusChanged);
      _onFocusChanged();
    }
  }

  void _syncPanelWidth() {
    final double tabsWidth = LiquidGlassBar.tabsWidthOf(context);
    // 与玻璃同源：内容可见宽度 = 面板宽度 × (1 − 让位进度)。
    // 不再用 `focused ? 0`（二值）—— 那样玻璃停在半让位时内容还整块露着。
    final double w = gridWidthOf(
          t: widget.morph?.progress ?? 0,
          tabsWidth: tabsWidth,
          barHeight: LiquidGlassBar.heightOf(context),
        ) *
        (1 - _effectiveExpand());
    if (_panelWidth.value != w) _panelWidth.value = w;
  }

  @override
  void dispose() {
    _expandSource.removeListener(_syncPanelWidth);
    widget.morph?.removeListener(_syncPanelWidth);
    widget.leftDeform?.removeListener(_syncContentMatrix);
    widget.panelOffsetOut?.removeListener(_syncContentMatrix);
    _panelOffset.removeListener(_syncContentMatrix);
    widget.focusNode?.removeListener(_onFocusChanged);
    _panelWidth.dispose();
    _panelOffset.dispose();
    _contentMatrix.dispose();
    _focusCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final padding = MediaQuery.viewPaddingOf(context);
    final height = LiquidGlassBar.heightOf(context);
    final tabsWidth = LiquidGlassBar.tabsWidthOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 参考 App 的 tab 内容色：浅色黑、深色白。选中态的强调色由库的
    // accent 副本负责（`LiquidGlassColors.accent`），这里不自己染。
    final content = dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);

    // 面板**不改宽度、也不整块淡出**（2026-12-01 第五轮）：
    // `LiquidBottomTabs` 的行是按父宽三等分的，宽度一变就每帧重新排版、
    // 三格内容挤成一团 —— 所以宽度恒为 `tabsWidth`，可见范围靠外层
    // `_LeftClip` 按左块当前宽度裁切。

    return Positioned(
      left: LiquidGlassBar.insetOf(context) + padding.left,
      right: LiquidGlassBar.insetOf(context) + padding.right,
      bottom: LiquidGlassBar.bottomOf(context),
      height: height,
      // 玻璃的选中胶囊会画到面板外（按压时放大到 1.39 倍、带投影）。
      // Flutter 的 Stack 一见溢出就裁剪，会把圆角削平 —— 参考实现是
      // Compose 的 Box，不裁剪。
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 宽度固定、靠左。三格等分这块宽度（每格 = tabsWidth / 3），
          // 不再用 Expanded 铺满 —— 见 [tabsWidthOf] 里对参考图的量测。
          //
          // 这棵子树作为 `AnimatedBuilder` 的 `child` **只建一次**：每帧
          // 变化的只有外面那层 alpha。让位干净之后整块不建 —— 透明度到 0 的
          // 玻璃仍会折一次 widget.backdrop、仍会画一圈 rim，白白多一层合成。
          AnimatedBuilder(
            // 不给 widget.morph 时挂一条常停的动画：它永不通知，等于静态渲染。
            // `_focusCtl` 也在这里：让位途中裁切宽度要逐帧跟玻璃一起收。
            animation: Listenable.merge(<Listenable>[
              widget.morph ?? const AlwaysStoppedAnimation<double>(0),
              _expandSource,
            ]),
            // 内容树只建一次（作为 `child`），每帧变的只有外面那层裁切。
            child: SizedBox(
              width: tabsWidth,
              height: height,
              child: LiquidBottomTabs(
                selectedTabIndex: widget.current.index,
                onTabSelected: (int index) => widget.onTab(AppTab.values[index]),
                backdrop: widget.backdrop,
                tabsCount: AppTab.values.length,
                height: height,
                // 系统要求减少动效时：胶囊直接跳过去，不再弹簧/拖拽。
                isInteractive: !MediaQuery.disableAnimationsOf(context),
                // **不画玻璃**：玻璃由 `search_bar.dart` 画一块 `FusionBody`，
                // 宽度跟着进度从一颗圆长到整条胶囊 —— 与视频一致。
                // 见 `third_party/fluid_glass/PATCHES.md`。
                drawGlass: false,
                // 选中胶囊跟着形变淡出（2026-12-02）。视频里搜索态那颗 52dp
                // 左圆**只有图标**，没有内层选中底色；而且胶囊比圆宽
                // （一格 ≈ 59dp > 52dp），留着会在圆的右缘露一道切痕。
                //
                // 传 `ValueListenable` 而不是 `double`：这个值每帧都在变，
                // 用构造参数会让整棵 tab 树每帧重建，库内部只重建胶囊那层。
                pillOpacity: widget.morph?.pillInk,
                // 按压进度交给外面（面板玻璃是 `search_bar.dart` 画的，
                // 库里的 16dp 放大没有自己的玻璃可作用）。
                pressProgressOut: widget.pressProgressOut,
                // 面板光要按面板**此刻的宽度**裁轮廓，否则玻璃已经收成一颗
                // 圆、光还铺着 182×55 的直角方块（「tab 栏光效诡异」）。
                panelWidth: _panelWidth,
                // 到边让位：内部写、这里读，再转给外面画玻璃。
                panelOffsetOut: _give,
                pressPositionOut: widget.pressPositionOut,
                // 内容形变交给库，由它只包内容行 —— 不碰胶囊。
                contentMatrix: _contentMatrix,
                children: [
                  for (var i = 0; i < AppTab.values.length; i++)
                    _tab(
                      tab: AppTab.values[i],
                      index: i,
                      content: content,
                      barHeight: height,
                      morph: widget.morph,
                      onTab: widget.onTab,
                    ),
                ],
              ),
            ),
            builder: (BuildContext context, Widget? child) {
              // 内容永远按 `tabsWidth` 全宽布局、外面裁掉右边 —— 父宽一窄
              // `LiquidBottomTabs` 的三格 `Row` 就会 `RenderFlex overflowed`。
              //
              // 裁切**只负责「不溢出」**，可见度由每格的淡出负责（见
              // `_tabInk`）。2026-12-02 的对照图看得很清楚：视频里最后一格
              // 是**整体变暗、完整留在玻璃内**，不是被右沿截掉半截。
              //
              // 所以曾把边界取成「玻璃宽度 + 一格」，给最后一格留出身位。**但
              // 栏高改成 64dp 之后这条不能要了**：一格随之变成 ~90dp，搜索态
              // 裁到 `64 + 90 = 154dp` 就把第二格的图标也放了进来，面板压住
              // 搜索胶囊（2026-12-02 出图发现「工具/我的 和搜索框叠在一起」）。
              //
              // 改回 `w` 也不影响淡出：每格的淡出窗口都结束在它被裁掉之前 ——
              // 末格图标中心在 230dp，`w = 230` 时 t≈.23，而它的淡出窗口
              // `[.022, .117]` 早就跑完了；中间格同理。
              // 聚焦时左块**整块让位**：`search_bar.dart` 那边玻璃已经不画了，
              // 这里的内容也必须一起收掉，否则会露出一格图标叠在搜索框上。
              // 与玻璃同源：`search_bar.dart` 那块按
              // `gridWidthOf × (1 − expand)` 收窄，这里必须用同一个式子，
              // 否则玻璃停在半让位时内容还整块露在外面（2026-12-04 真机）。
              final double w = gridWidthOf(
                    t: widget.morph?.progress ?? 0,
                    tabsWidth: tabsWidth,
                    barHeight: height,
                  ) *
                  (1 - _effectiveExpand());
              if (w <= .5) return const SizedBox.shrink();
              // 裁切是**竖向的矩形**，不是圆角。
              //
              // 曾经为了消掉「按压时选中胶囊露直边」改成胶囊形 `ClipRRect`，
              // 结果更难看：三格内容的横向位置是钉死的，收窄时右端圆角会把
              // 「我的」图标切出一块月牙形碎片（2026-12-02 放大中间帧发现）。
              //
              // 那条直边的真正来源是选中胶囊，不是裁切形状 —— 现在胶囊跟着
              // 形变淡出（`pillOpacity`，t=.75 前归零），而 t=.75 时左块还有
              // 85dp 宽、胶囊（≈63dp）整个在里面。所以矩形裁切不再露边。
              //
              // 边界就是玻璃宽度 `w`：内容永远被玻璃轮廓包住，不会露到
              // 搜索胶囊头上。
              //
              // **按压时内容跟着玻璃一起鼓**，但变换**不在这里做**。
              //
              // 2026-12-03 用户：「tab 栏拖动效果改回 0.1.3beta9 的样式」。
              //
              // beta9 里面板的层变换（`_panelLayerBlock`：横移 4dp +
              // `1 + 16dp/宽度`）只作用在面板的 `DrawBackdrop` 那一层，
              // **选中胶囊是 `Stack` 里的兄弟，完全不受影响**，它按自己的
              // `78/56` 走。之前我们把 `Transform` 套在整条
              // `LiquidBottomTabs` 外面，胶囊于是被乘了两次
              // （1.088 × 1.39 ≈ 1.51），拖动时那颗东西明显比 beta9 大一圈、
              // 也更糊。
              //
              // 所以变换交回库里（`LiquidBottomTabs.contentMatrix`），由它只
              // 包内容行；这里只负责**裁切宽度的同步**（内容放大而裁切不动
              // 会切出直边）。
              // 玻璃收窄之后，**第一格要挪到圆心**。
              //
              // 内容永远按 `tabsWidth` 排版，第一格中心在
              // `4 + (tabsWidth - 8) / 6`（=182 宽时的 33dp）。玻璃收到一颗
              // 55dp 的圆之后圆心在 27.5dp，两者差 **5.5dp** —— 2026-12-03
              // 用户截图里那颗 home 图标明显偏右，就是这 5.5dp。
              //
              // 所以在玻璃比「两倍格中心」还窄的时候整体左移，让第一格回到
              // 圆的正中。`max(0, ...)` 保证面板还宽的时候一个像素都不动。
              final double cellCenter =
                  4 + (tabsWidth - 8) / 6; // 库内 `_inset = 4`
              final double alignShift =
                  math.max(0.0, cellCenter - w / 2);

              Widget content = OverflowBox(
                alignment: AlignmentDirectional.centerStart,
                minWidth: tabsWidth,
                maxWidth: tabsWidth,
                minHeight: height,
                maxHeight: height,
                // 本层现在压在搜索栏**之上**（玻璃在下、内容在上，见
                // `app.dart`），所以形变一开始就必须让指针穿透 —— 否则搜索
                // 态那 52dp 的圆上，点击落到「主页页签」而不是「回主页」，
                // 用户按了没反应。主页态（t≈0）自己接手势：点页签、拖胶囊。
                child: IgnorePointer(
                  ignoring: (widget.morph?.progress ?? 0) > .01,
                  child: Transform.translate(
                    // 只挪画面：热区是 `LiquidBottomTabs` 自己的，不在这棵树里。
                    offset: Offset(-alignShift, 0),
                    transformHitTests: false,
                    child: child,
                  ),
                ),
              );
              final deform = widget.leftDeform;
              if (deform == null) {
                return ClipRect(
                  // 固定 key：测试靠量它的宽度判断「搜索态只露第一格」。
                  key: const ValueKey('bar-tabs-clip'),
                  clipper: _LeftClip(w),
                  child: content,
                );
              }
              return AnimatedBuilder(
                animation: Listenable.merge(<Listenable>[deform, _give]),
                builder: (context, inner) => ClipRect(
                  key: const ValueKey('bar-tabs-clip'),
                  // 内容放大之后裁切也要放宽，否则右缘被切出一条直边。
                  clipper: _LeftClip(w * deform.value.scaleX),
                  // 内容矩阵和胶囊绘制各自已有让位；热区不再整体平移。
                  child: inner,
                ),
                child: content,
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 三格之一的图标 + 标签，带形变时的淡入淡出。
///
/// ## 为什么每格要各自淡出，而不是一刀裁掉
///
/// 逐帧量视频（B 段 f32→f42，把第二格图标区的亮度除以主页态的满亮值）：
///
/// ```
/// t        0      .022   .040   .073   .117   .26    .37    .50
/// 第二格   1.00   .83    .69    .49    .25    被裁   被裁   被裁
/// ```
///
/// t=.073 时玻璃右沿（629px）早就越过了整块图标区（到 619px），亮度却只有
/// 一半 —— 那是**淡出**，不是裁切。第一格则相反：它永远在玻璃里，整段都是
/// 满亮（119→126），只有标签在收尾时消失。
///
/// 所以：
///
/// * **第一格**：图标留着（它最后要独占那颗圆），只做下移 7dp + 标签淡出；
/// * **其余格**：图标和标签一起淡出，窗口贴着自己被裁掉的时刻。
double _tabInk(double t, int index) {
  if (index == 0) return 1;
  // 末格按视频实测（视频第二格中心 139dp ≈ 项目第三格 152dp）：t=.022 满亮、
  // .073 → .49、.117 → .25。到 .25 就不再降 —— 剩下那截交给玻璃边缘裁掉，
  // 视频里也是这样「先变淡、后被裁」，不是提前消失。
  if (index == 2) {
    if (t <= .022) return 1;
    if (t >= .117) return .25;
    return (1 - (t - .022) / (.117 - .022) * .75).clamp(.25, 1.0);
  }
  // 中间那格（项目 93dp）被右沿扫到得晚：玻璃宽 118dp（t≈.50）时它还在里面，
  // 所以窗口放到 [.30, .46]，尾巴同样留 .25。
  if (t <= .30) return 1;
  if (t >= .46) return .25;
  return (1 - (t - .30) / .16 * .75).clamp(.25, 1.0);
}

/// 一格的图标 + 标签。
///
/// **尺寸按原版比例随栏高缩放**。原版是 28dp 图标 / 12sp 文字配 64dp 栏
/// （`BottomTabsContent.kt` 的 `Box(Modifier.size(28f.dp))` +
/// `TextStyle(contentColor, 12f.sp)`），换算成比例：
///
/// * 图标 = 栏高 × **0.4375**
/// * 字号 = 栏高 × **0.1875**
///
/// 2026-12-02 栏高先改成「屏幕长边 × 7%」，再按用户参数规范定为 **55dp 定值**。
/// 图标已经跟着 `glassCircleIconSizeOf` 缩放了，**文字必须同倍缩放**——
/// 否则 63dp 的图标配 12sp 的字，一格内部完全失衡（出图确认过）。
Widget _tab({
  required AppTab tab,
  required int index,
  required Color content,
  required double barHeight,
  required BarMorph? morph,
  required ValueChanged<AppTab> onTab,
}) {
  final iconSize = barHeight * .4375;
  final fontSize = barHeight * .1875;
  final label = Text(
    tab.label,
    maxLines: 1,
    style: TextStyle(
      color: content,
      fontSize: fontSize,
      // 行高显式收紧：MPLUS1p 的行高系数约 1.7，不压会被撑成 1.7 倍字号，
      // 「图标 + 2 + 行盒」在大栏高下会顶出行高。
      height: 1.2,
      leadingDistribution: TextLeadingDistribution.even,
    ),
    // 底栏高度固定，不跟系统字号放大（它已经按栏高缩放过）。
    textScaler: TextScaler.noScaling,
  );

  Widget icon = Icon(tab.icon, size: iconSize, color: content);
  Widget text = label;

  if (morph != null) {
    if (index == 0) {
      // 第一格：图标下移到行中心，标签在 [.45, .78] 淡出。
      //
      // 下移量 = 行中心 − 图标初始中心，**按实际列高算**，不用固定比例。
      //
      // 比例写法（`barHeight * .117`）在 64dp 栏高下是对的，但列高不是
      // 线性的：图标和字号按栏高缩，而「图标↔文字」的 2dp 间距、行内
      // 4dp 内边距是定值。55dp 栏高时按比例算出 6.44dp、几何需要 7.19dp，
      // 差 0.75dp —— 图标停在偏上 3/4 格处，收成圆时不在正中。
      //
      // 列高 = 图标 + 2dp 间距 + 文字行盒（字号 × 1.2，见上面的 `height`）。
      //
      // 下移量 = `(列高 − 图标高) / 2`：列在行内居中，图标在列顶，两者中心
      // 相差半个「列高 − 图标高」。推到行中心正好是这么多。
      final columnHeight = iconSize + 2 + fontSize * 1.2;
      final lift = (columnHeight - iconSize) / 2;
      //
      // 视频 f36（t≈.50）标签还在、f30（t≈.81）已经只剩纯图标；跟着 t
      // 线性淡会在 .8 还留两成，圆里糊着一层字。
      final m = morph;
      icon = AnimatedBuilder(
        animation: m,
        builder: (context, child) => Transform.translate(
            offset: Offset(0, lift * m.progress), child: child),
        child: icon,
      );
      text = AnimatedBuilder(
        animation: m,
        builder: (context, child) => Opacity(
          opacity: 1 - ((m.progress - .45) / .33).clamp(0.0, 1.0),
          child: child,
        ),
        child: label,
      );
    } else {
      final m = morph;
      icon = AnimatedBuilder(
        animation: m,
        builder: (context, child) =>
            Opacity(opacity: _tabInk(m.progress, index), child: child),
        child: icon,
      );
      text = AnimatedBuilder(
        animation: m,
        builder: (context, child) =>
            Opacity(opacity: _tabInk(m.progress, index), child: child),
        child: label,
      );
    }
  }

  return LiquidBottomTab(
    // 页签在树里存在两份（可见行 + 被选中胶囊放大的 accent 副本），所以这个
    // key 会匹配到两个 element —— 测试里用 `.first` 取可见那一行。
    key: ValueKey('tab-${tab.name}'),
    onPressed: () => onTab(tab),
    children: [icon, text],
  );
}

/// 把内容裁到 `width` 宽、靠左 —— 底栏内容跟玻璃一起「长出来」。
///
/// 矩形而不是圆角：三格内容的横向位置是钉死的，圆角裁切会在收窄时把右端
/// 那颗图标切出月牙形碎片。选中胶囊曾经也会被矩形裁出直边，但它现在跟着
/// 形变淡出（见 `LiquidBottomTabs.pillOpacity`），所以矩形是干净的。
class _LeftClip extends CustomClipper<Rect> {
  const _LeftClip(this.width);

  /// 只裁**横向**：`0..width`。竖向一律放开。
  ///
  /// 2026-12-03 用户：「tab栏上下不应该有裁切」。原来的裁剪是
  /// `Rect.fromLTWH(0, 0, width, size.height)` —— 而面板内容在按压时会绕
  /// 中心放大 `1 + 16/宽度`（≈1.088），上下各溢出约 2.4dp，于是被这条裁掉，
  /// 图标顶和文字底出现一条直切口。
  ///
  /// 竖向本来就有余量：外层 `Positioned` 只有 55dp 高，内容溢出到玻璃之外
  /// 也看不见（玻璃自己也是 55dp 的圆角矩形），多放 12dp 足够，不会漏到
  /// 搜索胶囊头上。
  static const double _verticalGive = 12;

  final double width;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
        0,
        -_verticalGive,
        width,
        size.height + _verticalGive,
      );

  @override
  bool shouldReclip(_LeftClip old) => old.width != width;
}
