import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:material_ui/material_ui.dart';

/// 底栏「主页 ⇄ 搜索」形态过渡的**唯一进度源**。
///
/// 2026-12-01 用户要求：「不要基于或修改现有动画代码，直接丢弃原有实现，
/// 参考视频从头编写」。所以这里不再用 `liquid_glass_widgets` 的
/// `GlassMorphController`（那是别人按 iOS 27 morph 校准的、只有四档粗粒度），
/// 改成**直接对两段录屏做参数拟合**得出的二阶弹簧。
///
/// ## 拟合过程（`build/fit_spring.py`，两段录屏 109 帧全测）
///
/// 取「左侧那块玻璃的右沿」作为主曲线（它是唯一一个从形变第一帧到最后
/// 一帧都在单调运动的量），归一化后对二阶欠阻尼阶跃响应做最小二乘：
///
/// ```
/// ωn = 28.00 rad/s   ζ = 0.890   RMS = 0.013
/// t(ms)   实测    拟合
///   16.7  0.112   0.083
///   50.0  0.449   0.434
///   66.7  0.593   0.596
///   83.3  0.714   0.725
///  100.0  0.808   0.821
///  116.7  0.879   0.889
///  133.3  0.931   0.935
///  150.0  0.966   0.964
///  166.7  0.991   0.982
/// ```
///
/// 里程碑（实测）：p=0.25 @33ms、0.50 @56ms、0.75 @87ms、0.90 @120ms、
/// 0.99 @178ms。视频里形变**总长 150~180ms**，过冲只有 1.6%（437px 行程上
/// 7px，肉眼不可辨）。
///
/// ## 时间轴（2026-12-02 定稿）
///
/// 用户先选 300ms，随后要求**速度 ×1.5**（300ms → 200ms），并明确「改完就
/// 不要再动了」。所以只缩放时间轴、波形完全不变：ζ 仍是 0.840，
/// `ωn = 12.91 × 1.5 = 19.365`。
///
/// ⚠️ 这一项**已定稿**。以后不要为了「再顺一点」去调它 —— 要调得用户明说。
///
/// 想按时间换算是线性的：`ωn ∝ 1 / 时长`。200ms → 19.365、300ms → 12.91、
/// 视频原速 150ms → 25.8。
class BarMorph extends ChangeNotifier {
  BarMorph({required TickerProvider vsync})
      : _controller = AnimationController.unbounded(vsync: vsync) {
    _controller.addListener(_onTick);
  }

  // ── 拟合出来的动力学参数 ────────────────────────────────────────────────

  /// 固有频率（rad/s）。**定稿值**：300ms 那版的 12.91 × 1.5 = 19.365。
  ///
  /// 与时长成反比：200ms → 19.365、300ms → 12.91、视频原速 → 25.8。
  static const double _wn = 19.365;

  /// 阻尼比。视频拟合 0.890 —— 几乎临界阻尼，只有 0.2% 过冲。
  static const double _zeta = 0.840;

  static const SpringDescription _spring = SpringDescription(
    mass: 1,
    stiffness: _wn * _wn,
    damping: 2 * _zeta * _wn,
  );

  final AnimationController _controller;

  /// 0 = 主页底栏，1 = 搜索栏。
  ///
  /// 夹到 `[0, 1]`：弹簧会沿路冲过头（视频里 0.2%），几何上用不到那点过冲。
  /// 「弹」的观感来自它在路上的速度曲线，不是终点那 0.2%。
  double get progress => _controller.value.clamp(0.0, 1.0);

  /// 目标形态是否已切到搜索态（按眼睛看到的那个图标回应）。
  bool get isSearch => progress >= .5;

  /// 是否已经没有动画在跑（停在 0 或 1 上）。
  ///
  /// 只看 `isAnimating`，不夹值 —— 两端都算「静」。之前写成
  /// `value <= .001` 是把「停在主页态」和「静止」混成了一个量。
  bool get atRest => !_controller.isAnimating;

  void open() => _animateTo(1);

  void close() => _animateTo(0);

  void _animateTo(double target) {
    _controller
        .animateWith(SpringSimulation(_spring, _controller.value, target, 0));
  }

  /// 直接把进度摆到位、不发动画。
  ///
  /// 两处用到：① 首帧（进程刚起来时是主页态，不该播一次「从搜索退回」）；
  /// ② `MediaQuery.disableAnimations`（系统「减少动效」）。
  void jumpTo(double t) {
    _controller.stop();
    _controller.value = t;
    notifyListeners();
  }

  void _onTick() {
    _pillInk._changed();
    notifyListeners();
  }

  /// 选中胶囊的可见度，单独一条 [ValueListenable]。
  ///
  /// 库的 `LiquidBottomTabs.pillOpacity` 收的是 `ValueListenable` 而不是
  /// `double`：每帧传新值会让整棵 tab 树（三格内容、语义、布局）重建；传这条
  /// 派生值，库里只重建胶囊那一层。
  ///
  /// 为什么胶囊要跟着淡出：视频里搜索态那颗 52dp 左圆**只有图标**，没有内层
  /// 选中底色；而且一格胶囊（≈59dp）比这个圆宽，留着会在圆的右缘露一道切痕。
  ///
  /// 窗口 `[.45, .75]`：视频 f36（t≈.50）胶囊还在，f33（t≈.37）已经只剩图标。
  /// 直接取 `1 − progress` 会在 t=.81 还留两成 —— 圆里糊着一层浅色块。
  late final _PillInk _pillInk = _PillInk(this);
  ValueListenable<double> get pillInk => _pillInk;

  @override
  void dispose() {
    _pillInk._dispose();
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }
}

/// 把 [BarMorph] 的进度取反成「胶囊可见度」，只通知自己的听众。
///
/// 不复用 `BarMorph` 自己那条通知：那条一响，所有订阅者（搜索胶囊、左块
/// 玻璃、右钮、tab 裁切）都会重建；胶囊可见度只有选中胶囊那一层关心。
class _PillInk extends ChangeNotifier implements ValueListenable<double> {
  _PillInk(this._owner);

  final BarMorph _owner;

  @override
  double get value => (1 - ((_owner.progress - .45) / .30)).clamp(0.0, 1.0);

  void _changed() => notifyListeners();

  void _dispose() => dispose();
}

// ─── 几何编排 ───────────────────────────────────────────────────────────────
//
// 视频里所有几何量（左块宽、胶囊宽、右钮位置）**共用同一条弹簧曲线**，
// 没有任何一条自己单独的缓动。所以这里的函数全部只是「进度 → 尺寸」的
// 线性映射，曲线形状由 [BarMorph] 那一条弹簧负责。
//
// 这正是旧实现的病根：旧代码用三套独立缓动（面板匀速、胶囊 easeOutCubic、
// 图标 easeOut）加三个手工阈值（.30 / .34 / .70），各走各的时间轴 ——
// 观感像三件事在先后排队，而不是同一块液体在变形。

/// 左侧那块玻璃的宽度占「从面板宽收到一颗钮」的行程比例。
///
/// **跟进度线性**（旧实现是 [0, .70] 窗口 + 匀速，等于有意慢于弹簧）。
/// 视频里左块宽度与弹簧完全同步（实测 p=0.50 时宽度走到 45%），所以这里
/// 不做任何二次缓动。
double gridMorphOf(double t) => t.clamp(0.0, 1.0);

/// 左侧那块玻璃此刻的宽度：从 [tabsWidth]（三格面板的宽）收到 [barHeight]。
///
/// **左沿固定，右沿往右长**（进搜索时往左收）—— 与视频一致：视频里左块的
/// 左沿只在「整条栏往两边撑」时动过 24px，玻璃自身的收放全在右沿。
double gridWidthOf({
  required double t,
  required double tabsWidth,
  required double barHeight,
}) {
  if (tabsWidth <= barHeight) return barHeight;
  return tabsWidth + (barHeight - tabsWidth) * gridMorphOf(t);
}

/// 分段线性查表：`pts` 按 x 升序的 `[x, y]`，区间外取端点。
double _lerpTable(double x, List<List<double>> pts) {
  if (x <= pts.first[0]) return pts.first[1];
  if (x >= pts.last[0]) return pts.last[1];
  for (var i = 1; i < pts.length; i++) {
    if (x <= pts[i][0]) {
      final a = pts[i - 1];
      final b = pts[i];
      return a[1] + (b[1] - a[1]) * ((x - a[0]) / (b[0] - a[0]));
    }
  }
  return pts.last[1];
}

/// 搜索胶囊的生长量 0→1（宽度 = 圆 + (满宽 − 圆) × 它）。
///
/// 2026-12-01 第五轮：**不再线性**。视频 B 段 f29→f43 逐帧量胶囊宽度，
/// 归一化 `(宽 − 栏高) / (792 − 170)`，项目 t = 1 − 左块宽度进度：
///
/// ```
/// t       0     .010  .022  .040  .073  .117  .179  .260  .367  .498  .812  1
/// 视频    0     0     .008  .031  .066  .117  .186  .289  .457  .654  .830  1
/// 线性    0     .010  .022  .040  .073  .117  .179  .260  .367  .498  .812  1
/// ```
///
/// 前 .18 几乎重合；之后视频的胶囊比线性**快**长出来（t=.5 时 .654 对
/// .498，差 .16 ≈ 26dp）。旧值就是少了这一段「中段加速」。
///
/// 会不会撞上左块？不会：见 `test/grid_pull_test.dart`，逐屏宽逐帧扫着守，
/// 最小间隙在 t=1（设计缝）。
double fieldGrow(double t) => _lerpTable(t, const [
      [0, 0],
      [.010, 0],
      [.022, .008],
      [.040, .031],
      [.073, .066],
      [.117, .117],
      [.179, .186],
      [.260, .289],
      [.367, .457],
      [.498, .654],
      [.812, .830],
      [1, 1],
    ]);

/// 搜索胶囊**右沿**离「搜索态位置」的缩进，占 `钮径 + 缝` 的比例。
///
/// 2026-12-01 第五轮新增。**这是主页态右边多一颗圆的根因**：旧实现把胶囊
/// 右沿钉死在「钮左边一个缝」，收到最窄也是钮旁边的**第二颗圆**；视频里
/// 主页态右边只有**一颗**圆（B 段 f42 的 209px），胶囊一边缩、一边往右滑，
/// 最后盖在原来 ✕ 钮的位置上，把它吞掉。
///
/// 视频逐帧量右沿离栏右沿的距离（栏右沿随栏高 170→220 同步外扩，已扣除），
/// 除以 `钮径 + 缝`（211px）。0 = 右沿贴栏右沿（主页态、和钮重合成一颗圆），
/// 1 = 在钮左边一个缝处（搜索态）：
///
/// ```
/// t     0     .004  .010  .022  .040  .073  .117  .179  .260  .367  .498  .812  1
/// 缩进  0     .005  .012  .026  .052  .090  .146  .222  .283  .247  .206  .917  1
/// ```
///
/// 中段（t=.26~.5）在 .2~.28 一带小幅回落，是视频里 ✕ 钮从胶囊后面露出
/// 一截的那几帧，不是笔误。
double fieldInsetOf(double t) => _lerpTable(t, const [
      [0, 0],
      [.004, .005],
      [.010, .012],
      [.022, .026],
      [.040, .052],
      [.073, .090],
      [.117, .146],
      [.179, .222],
      [.260, .283],
      [.367, .247],
      [.498, .206],
      [.812, .917],
      [1, 1],
    ]);

/// 搜索框里的内容（放大镜 + 文字）的可见度。
///
/// 视频里提示文字的亮度（相对满亮）：t=.81 → .80、.50 → .44、.37 → .37，
/// 到 t≈.12 一带消失。胶囊宽度已经比线性快，如果内容仍跟宽度走，窄胶囊里
/// 还会残留半透明的字；所以单独给一条：t<.10 全隐，之后线性升到 .44@.5、
/// .80@.81、1@1。
double fieldInkOf(double t) => _lerpTable(t, const [
      [0, 0],
      [.10, 0],
      [.50, .44],
      [.81, .80],
      [1, 1],
    ]);

/// 右钮上「筛选」图标的可见度：搜索态满亮，被胶囊盖住的过程中淡出。
///
/// 对应视频里 ✕：f30（t=.81）还剩一半亮，f32（t=.50）只剩影子，f33
/// （t=.37）基本没了。主页态右边的放大镜不是这颗钮画的，是胶囊的那一颗
/// （见 `search_bar.dart` 的 `bar-travel-icon`），所以两者不会叠。
double filterInkOf(double t) => _lerpTable(t, const [
      [0, 0],
      [.40, 0],
      [.81, .50],
      [1, 1],
    ]);

/// 左块里那颗「主页」图标从面板第一格里的位置滑到钮心的进度 0→1。
///
/// **2026-12-01 第五轮修正后不再使用**：视频里左块显示的就是面板第一格
/// 的内容本身（随玻璃收窄被裁掉），没有第二颗图标。函数连同它的几何
/// 辅助（`panelHomeIconCenter` / `gridIconCenterOf`）一并删掉了，免得以后
/// 有人以为左块还需要自己画图标。
