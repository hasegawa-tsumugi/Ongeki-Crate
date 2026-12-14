import 'dart:math' as math;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:material_ui/material_ui.dart';

/// 平滑半径：**全程恒定**，两块玻璃永远不融合。
///
/// 2026-12-01 用户看过两段录屏后定：「按视频：去掉融球」。逐帧量过 ——
/// 左块与胶囊最接近的一帧（按住膨胀峰值 f029）间隙只剩 15px（≈4dp @390dp
/// 屏），两者**仍然是分离的**，中间是一条清晰的黑缝，全程没有任何液桥。
///
/// 取库默认 10 而不是 0：阈值 `k/2 = 5dp < 净间隙 9.75dp`，两块自然断开；
/// 而且 10 是库文档里「一行控件间距 8dp 时静止仍读作一行」的那个值，轮廓
/// 不会因为 k 太小而出硬边。
const double fusionSmoothingRest = 10;

/// 融合时胶囊被拉出来那一截的尺寸 —— **还没长成胶囊之前先是个圆包**。
///
/// 胶囊的宽度从 0 长起来，如果高度一直是满的 52dp，头几帧就是一个 52dp 高
/// 的竖条贴在钮左边；而 `LiquidBlob` 的圆角又被夹在 `min(w, h)/2`，宽度
/// 不足时左边缘是**一条直线** —— 于是画出来像钮上长了个方块疙瘩。
///
/// 真实液体被拉出来时先是个**鼓包**。所以成形之前（宽 < 栏高）画一个
/// **正方形**：宽高相等，圆角自然被夹到边长的一半，就是个正圆，接在钮上
/// 像一颗正在冒头的水珠。宽到栏高之后就按真实宽度拉长成胶囊，圆角封顶在
/// `h/2`，左端重新变成半圆。
///
/// 返回 `(左沿, 上沿, 右沿, 下沿)`。右沿始终钉在钮侧那一点上，只往左长。
({double left, double top, double right, double bottom}) fusionCapsuleShape({
  required double right,
  required double width,
  required double barHeight,
}) {
  if (width <= 0) {
    return (
      left: right,
      top: barHeight / 2,
      right: right,
      bottom: barHeight / 2
    );
  }
  // 成形前宽高相等（正方形 = 正圆），成形后高度封顶、只拉长。
  final side = width < barHeight ? width : barHeight;
  final top = (barHeight - side) / 2;
  return (left: right - width, top: top, right: right, bottom: top + side);
}

/// ── 按压形变：**照 0.1.3-beta9 那套**（2026-12-02 用户定） ──────────────
///
/// 用户原话：「按键所有的包括效果手感都参考 0.1.3 beta9」。那版的按键是库的
/// `LiquidButton`，按压形变全部来自 `LiquidPressDeformation`，四条数字：
///
/// * 按住时**等比**鼓胀 `1 + 4/栏高` —— 52dp 的钮就是 1.077 倍（宽高一样）；
/// * 拖拽时沿手指方向**拉伸**，系数 `4 / 栏高`；
/// * 元素向手指**倾斜**，位移 `min 边 × tanh(0.05 × 行程 / min 边)`；
/// * 进度由 `spring(阻尼比 0.5, 刚度 300)` 驱动，会**过冲一点**再回落 ——
///   那点回弹就是「手感」，不是缓动曲线能替代的。
///
/// 上一版用的是从录屏量出来的 1.32×1.30（横向比纵向鼓得多）。那是视频里的
/// 形状，用户现在明确要回到 beta9 的手感，所以这里换掉：**等比、小幅、带回弹**。
const double pressSwellPixels = 4.0;
const double pressDragStretchPixels = 4.0;
const double pressTravelSlope = 0.05;

/// 按压进度用的弹簧 —— 与 `InteractiveHighlight` 里那条**同一组参数**。
final SpringDescription pressSpring = springOf(0.5, 300.0);

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

/// 一次按压形变的**全部结果**：缩放 + 位移。
///
/// 为什么要把「形状」和「内容」分开：`0.1.3-beta9` 的按键是库的
/// `LiquidButton`，它的形变走 `layerBlock` → `_GlassTransform`，而后者
/// 是 `RenderProxyBox`，`paint` 时用 `pushTransform` 包住**整个子树**
/// （玻璃 + 图标）。也就是说 beta9 按下去时**图标跟着玻璃一起缩放、一起
/// 位移**，不是玻璃在图标周围自己胀。
///
/// 2026-12-02 我一度按「beta9 里图标不动」把它删掉，那是读错了实现 ——
/// `_GlassTransform` 在 `_buildCore` 的**外面**，包的就是带内容的那棵树。
/// 结果按下去只有玻璃鼓、图标坐着不动，读起来像「玻璃在图标外面涨潮」，
/// 用户当场指出「效果还是有问题，beta9 是对的」。
///
/// 所以现在把这个变换单独取出来：玻璃用它算出新的 rect，内容用同一份
/// 套 `Transform`，两者严格同步。
@immutable
class PressDeform {
  const PressDeform({
    this.scaleX = 1,
    this.scaleY = 1,
    this.translation = Offset.zero,
  });

  /// 静止：不缩、不偏。
  static const PressDeform none = PressDeform();

  final double scaleX;
  final double scaleY;

  /// 相对按下前位置的位移（逻辑像素）。
  final Offset translation;

  bool get isIdentity =>
      scaleX == 1 && scaleY == 1 && translation == Offset.zero;

  /// 把变换套到 [base] 上：**以中心为原点**缩放，再整体位移。
  Rect apply(Rect base) => Rect.fromCenter(
        center: base.center + translation,
        width: base.width * scaleX,
        height: base.height * scaleY,
      );

  /// 给内容层用的矩阵 —— 配 `Transform(alignment: Alignment.center)`。
  ///
  /// 顺序与 `LiquidPressDeformation.transform` 一致：先缩放后位移
  /// （矩阵左乘，读起来是先 translate 再 scale，实际作用在点上等价）。
  Matrix4 get matrix => Matrix4.identity()
    ..translateByDouble(translation.dx, translation.dy, 0, 1)
    ..scaleByDouble(scaleX, scaleY, 1, 1);
}

/// 求出一次按压的完整形变（玻璃与内容共用）。
///
/// 参数含义与 [pressDeformRect] 完全一致，见那边的说明。
///
/// ## 默认那条**直接调库**
///
/// 2026-12-02 用户：「和返回按键做的一样就好」。
///
/// 返回键（`LiquidButton`）的形变由 `LiquidPressDeformation.resolve` 算，
/// 库又把那个类公开出来，注释写得明白：「Material button、card、icon 都能
/// 用同一条法则通过 `Transform` 移动 —— 共享法则才让手感不会在两者之间漂」。
///
/// 所以这里不再手抄一遍公式（抄错了就「和 app 内不一致」，那正是前面几轮
/// 打转的根源），默认 `swellPixels` 时直接问库；只有面板那条 `16dp/宽度`
/// 是底栏自己的规律，仍走下面的通用式子。
///
/// 护栏：`press_bloat_test.dart` 逐点比对两者相等，不允许再漂。
PressDeform pressDeformOf(
  Size size, {
  required double progress,
  Offset travel = Offset.zero,
  double swellPixels = pressSwellPixels,
}) {
  final w = size.width;
  final h = size.height;
  if (w <= 0 || h <= 0) return PressDeform.none;
  if (swellPixels == pressSwellPixels) {
    final LiquidPressDeformation press = LiquidPressDeformation.resolve(
      size,
      offset: travel,
      pressProgress: progress,
    );
    return PressDeform(
      scaleX: press.scaleX,
      scaleY: press.scaleY,
      translation: Offset(press.translationX, press.translationY),
    );
  }
  final scale = 1 + swellPixels / h * progress;
  final drag = pressDragStretchPixels / h;
  final angle = math.atan2(travel.dy, travel.dx);
  final longest = math.max(w, h);
  final scaleX = scale +
      drag *
          (math.cos(angle) * travel.dx / longest).abs() *
          math.min(w / h, 1.0);
  final scaleY = scale +
      drag *
          (math.sin(angle) * travel.dy / longest).abs() *
          math.min(h / w, 1.0);
  final maxTravel = math.min(w, h);
  return PressDeform(
    scaleX: scaleX,
    scaleY: scaleY,
    translation: Offset(
      maxTravel * _tanh(pressTravelSlope * travel.dx / maxTravel),
      maxTravel * _tanh(pressTravelSlope * travel.dy / maxTravel),
    ),
  );
}

/// 按压后玻璃的矩形：鼓胀 + 跟手倾斜 + 拖拽拉伸。
///
/// [travel] 是手指从按下那一刻起的位移（栏内坐标）。为 `Offset.zero` 时只剩
/// 等比鼓胀 —— 也就是「按住不动」的样子，与 beta9 的 `LiquidButton` 一致。
///
/// [swellPixels] 是「按到底时短边多出几 dp」，默认 [pressSwellPixels]（4dp），
/// 对应原版 `LiquidButton` 的 `1 + 4dp / size.height`。
///
/// **面板要用另一个数**：原版 `LiquidBottomTabs` 的面板层是
/// `scale = lerp(1, 1 + 16dp / size.width, progress)` —— 按**宽度**算、
/// 而且只缩放、不平移不拉伸。传 `swellPixels: 16 / w * h` 就等价于
/// `1 + 16/w`（因为这里除以的是 `h`）；[travel] 传 `Offset.zero` 即不倾斜。
///
/// 不夹 [progress]：弹簧本来会过冲到 1 以上再回落，那点回弹正是要的手感。
Rect pressDeformRect(
  Rect base, {
  required double progress,
  Offset travel = Offset.zero,
  double swellPixels = pressSwellPixels,
}) =>
    pressDeformOf(
      base.size,
      progress: progress,
      travel: travel,
      swellPixels: swellPixels,
    ).apply(base);

/// 融合体在一帧里的按压状态。
///
/// `LiquidFusion` 只画，不接手势；而形状的鼓起和光的喷洒都要跟着手指走。
/// 这个 driver 就是那条线：手势层写 [progress]，融合体读它。
///
/// 为什么不用 `AnimationController` 直接当 `ValueListenable`：`LiquidFusion`
/// 的 `pressSource` 要的是 `ValueListenable<LiquidFusionPress?>`，而按压的
/// 位置、半径、进度是三个一起变的量，合成一个不可变对象传下去最省事 ——
/// 顺便也满足了「不每帧重建 widget」这条（`repaint` 一挂，绘制才动）。
class FusionPress extends ChangeNotifier
    implements ValueListenable<LiquidFusionPress?> {
  FusionPress({required TickerProvider vsync})
      : _controller = AnimationController.unbounded(vsync: vsync) {
    _controller.addListener(_sync);
  }

  final AnimationController _controller;

  /// 按下时的手指位置与作用半径（融合体坐标系）。
  Offset _at = Offset.zero;
  double _radius = 0;

  /// 手指从按下那一刻起的位移，喂给 [pressDeformRect] 做倾斜与拉伸。
  Offset _travel = Offset.zero;

  /// 当前按压的是哪一颗（判断「这次读值还归不归我」）。
  ///
  /// **松手时不清空**：弹簧回落那 400ms 里形状还得继续收，清空了
  /// [progressOf] 会立刻返回 0、玻璃瞬间跳回原尺寸。只在下一颗按下时被换掉。
  Object? _owner;

  /// 是否还按着（用来判断 [value] 该不该返回 null）。
  bool _held = false;

  /// 这颗钮在融合体坐标系里的范围 —— 高光中心夹在里面。
  ///
  /// 原版 `InteractiveHighlight` 把光的 position 夹到 `[0, size]`
  /// （按钮自己的局部范围）：手指拖到按钮外面时光不会跟着飞出玻璃。
  Rect? _bounds;

  /// 按压进行到哪儿（0 = 松手，1 = 按到底）。
  ///
  /// **不夹到 1**：beta9 的 `SpringValue` 也不夹 —— 过冲那一小截正是回弹感。
  double get progress => _controller.value;

  /// **[owner] 那一颗**的按压进度；不是它就返回 0。
  ///
  /// 为什么必须分所有权：整条栏只有一个 [FusionPress]（光要跟着唯一的
  /// 手指走），但形状是**每块玻璃各自**的事。都读共享的 [progress] 的话，
  /// 按左边那颗，右边的钮和面板会跟着一起鼓 —— 2026-12-02 实测出来
  /// 的「逻辑有问题」就是这个。
  double progressOf(Object? owner) =>
      owner != null && owner == _owner ? _controller.value : 0.0;

  /// 手指相对按下点的位移（栏内坐标）。
  Offset get travel => _travel;

  /// **[owner] 那一颗**的手指位移；不是它就返回零。
  ///
  /// 和 [progressOf] 同理：`travel` 也是共享的，只按 progress 分所有权还不够
  /// —— 按左边那颗拖一下，右边那颗会跟着歪（2026-12-02 实测：宽 55dp 变成
  /// 73.6dp，就是被 travel 拉出来的）。
  Offset travelOf(Object? owner) =>
      owner != null && owner == _owner ? _travel : Offset.zero;

  @override
  LiquidFusionPress? get value {
    if (_controller.value <= 0 && !_held) return null;
    return LiquidFusionPress(
      position: _at,
      progress: _controller.value,
      radius: _radius,
      owner: _owner,
    );
  }

  void down({
    required Object owner,
    required Offset position,
    required double radius,
    Rect? bounds,
  }) {
    _owner = owner;
    _held = true;
    // `position` 是**手指按下的位置**，不是钮心 —— 原版
    // `InteractiveHighlight.onDragStart` 记的是 `down.position`，高光就从
    // 指尖散开。之前这里传的是钮心，按在钮边缘时高光会从中间冒出来。
    _at = position;
    _bounds = bounds;
    _travel = Offset.zero;
    _radius = radius;
    // 与 beta9 的 `InteractiveHighlight._down` 同一条弹簧：带回弹，不是缓动。
    _controller.animateWith(
        SpringSimulation(pressSpring, _controller.value, 1, 0));
  }

  /// 手指动了：累计位移（倾斜/拉伸用），光点跟着走。
  void moveBy(Offset delta) {
    if (!_held) return;
    _travel += delta;
    final next = _at + delta;
    final b = _bounds;
    _at = b == null
        ? next
        : Offset(
            next.dx.clamp(b.left, b.right),
            next.dy.clamp(b.top, b.bottom),
          );
    notifyListeners();
  }

  void up() {
    _held = false;
    _travel = Offset.zero;
    _bounds = null;
    _controller.animateWith(
        SpringSimulation(pressSpring, _controller.value, 0, 0));
  }

  void _sync() => notifyListeners();

  @override
  void dispose() {
    _controller.removeListener(_sync);
    _controller.dispose();
    super.dispose();
  }
}

/// 把若干个按压源合成**一份** [LiquidFusionPress]，交给融合体去画光。
///
/// ## 为什么光必须由玻璃画
///
/// 2026-12-03 用户：「tab 的拖动效果高光不对」。beta9 里按压光画在
/// `DrawBackdrop` 的子树里（`InteractiveHighlight.wrapOverlay`），也就是
/// **玻璃自己的图层内**，所以它会跟着玻璃的折射、rim 一起被着色。
///
/// 我们的玻璃在 `search_bar.dart` 的 `LiquidFusion` 里、内容在
/// `bottom_bar.dart` 的另一层，光要是挂在内容层上就会**盖在玻璃表面**：
/// 白光糊上去，rim 被冲掉，看起来像一块发白的塑料。所以光改由
/// `LiquidFusion.pressSource` 交给着色器 —— 那是玻璃自己的一部分。
///
/// ## 坐标
///
/// `LiquidFusionPress.position` 用的是**融合体的坐标**（整条栏）。而每个
/// `InteractiveHighlight` 的 `glowPosition` 是**它自己那颗钮**的局部坐标，
/// 所以要加一个 [origin]。
class FusionPressSource extends ChangeNotifier
    implements ValueListenable<LiquidFusionPress?> {
  FusionPressSource();

  /// 一个已经接上来的按压源。
  final List<_PressBinding> _bindings = <_PressBinding>[];

  LiquidFusionPress? _value;

  @override
  LiquidFusionPress? get value => _value;

  /// 接一颗钮：进度与手指位置都来自它自己的 [InteractiveHighlight]。
  ///
  /// [origin] 是这颗钮在融合体坐标里的左上角。
  void bindButton({
    required InteractiveHighlight highlight,
    /// 这颗钮的左沿在融合体坐标里的位置 —— **取函数，不是值**。
    ///
    /// 传值会把绑定那一瞬的坐标钉死（那时还没 build，`_gBtnLeft` 是 0），
    /// 光点于是落在栏的最左边。
    required Offset Function() origin,
    required double Function() size,
    Object? owner,
  }) {
    _add(_PressBinding(
      owner: owner ?? highlight,
      highlight: highlight,
      origin: origin,
      size: size,
    ));
  }

  /// 接一块面板：进度、让位、光点都由库发布。
  ///
  /// [glowRadius] 是光斑的半径，**必须给一格宽的一半左右**：面板是一条
  /// 182×55 的长条，按 `size` 取 55 会让光斑直径 110dp 横跨两格 —— 2026-12-03
  /// 用户要的是「光效只能在当前按键生效」。
  void bindPanel({
    required ValueNotifier<double> progress,
    required ValueNotifier<Offset> position,
    required double Function() size,
    required double Function() glowRadius,
  }) {
    _add(_PressBinding(
      owner: progress,
      panelProgress: progress,
      panelPosition: position,
      origin: () => Offset.zero,
      size: size,
      glowRadius: glowRadius,
    ));
  }

  void _add(_PressBinding binding) {
    _bindings.add(binding);
    binding.addListener(_recompute);
    _recompute();
  }

  void _recompute() {
    _PressBinding? best;
    for (final _PressBinding b in _bindings) {
      if (b.progress <= .001) continue;
      if (best == null || b.progress > best.progress) best = b;
    }
    if (best == null) {
      if (_value != null) {
        _value = null;
        notifyListeners();
      }
      return;
    }
    _value = LiquidFusionPress(
      position: best.origin() + best.localGlow(),
      progress: best.progress,
      // 与 `LiquidButton` 同一条：光的半径取控件自身的短边（按钮）。
      // 面板单独给（一格宽的一半），否则光斑跨格。
      radius: best.glowRadiusNow(),
      // 不额外扩散：`LiquidFusion` 默认 `radius * 3` 的 reach 会越过
      // 邻格，用户要「只在当前按键生效」。
      reach: best.glowRadiusNow(),
      owner: best.owner,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    for (final _PressBinding b in _bindings) {
      b.removeListener(_recompute);
      b.dispose();
    }
    _bindings.clear();
    super.dispose();
  }
}

/// 一路按压源：要么是一颗钮（读它自己的 `InteractiveHighlight`），
/// 要么是库发布的面板（直接读两个 notifier）。
class _PressBinding extends ChangeNotifier {
  _PressBinding({
    required this.owner,
    this.highlight,
    this.panelProgress,
    this.panelPosition,
    required this.origin,
    required this.size,
    this.glowRadius,
  }) {
    highlight?.addListener(notifyListeners);
    panelProgress?.addListener(notifyListeners);
    panelPosition?.addListener(notifyListeners);
  }

  final Object owner;
  final InteractiveHighlight? highlight;
  final ValueNotifier<double>? panelProgress;
  final ValueNotifier<Offset>? panelPosition;
  final Offset Function() origin;
  final double Function() size;

  /// 光斑半径；null 时取控件短边（按钮那条）。
  final double Function()? glowRadius;

  double glowRadiusNow() => glowRadius?.call() ?? size();

  double get progress => highlight?.pressProgress ?? panelProgress?.value ?? 0;

  /// 光点在**融合体**坐标里的位置。
  Offset localGlow() {
    final InteractiveHighlight? h = highlight;
    if (h != null) return h.glowPosition(Size.square(size()));
    return panelPosition?.value ?? Offset.zero;
  }

  @override
  void dispose() {
    highlight?.removeListener(notifyListeners);
    panelProgress?.removeListener(notifyListeners);
    panelPosition?.removeListener(notifyListeners);
    super.dispose();
  }
}

/// 一块融合玻璃：形状由 [blobs] 给，内容由 [children] 叠上去。
///
/// 薄封装存在的意义只有一个 —— 把「尺寸 = 融合体的坐标系」这件事钉住：
/// `LiquidFusion` 的 `blobs` 和 `children` 用的都是**它自己被布局成的那块
/// 盒子**的坐标，盒子会被 `Positioned.fill` 撑成整条栏，所以调用方永远
/// 按「栏内坐标」算 rect，不用管融合体实际收得多紧。
class FusionBody extends StatelessWidget {
  const FusionBody({
    super.key,
    required this.backdrop,
    required this.blobs,
    required this.smoothing,
    this.pressSource,
    this.repaint,
    this.surfaceColor,
    this.children = const <Widget>[],
  });

  final Backdrop backdrop;
  final List<LiquidBlob> blobs;
  final double smoothing;
  final ValueListenable<LiquidFusionPress?>? pressSource;

  /// 形状在动时把它挂上：绘制跟着通知走，widget 不用重建。
  final Listenable? repaint;

  final Color? surfaceColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (blobs.isEmpty) return const SizedBox.shrink();
    return LiquidFusion(
      backdrop: backdrop,
      blobs: blobs,
      smoothing: smoothing,
      // 表面色必须显式给：和 `LiquidButton` 那三块玻璃取同一份主题色，
      // 否则过渡中玻璃的底色会跳一下。
      surfaceColor: surfaceColor,
      pressSource: pressSource,
      repaint: repaint,
      children: children,
    );
  }
}

/// 圆角矩形的 blob（圆钮就是 `radius = h/2` 的那种）。
LiquidBlob capsule(Rect rect) => LiquidBlob(rect);

/// 在 [from] 与 [to] 之间做整数保护的比例插值，给形状用。
double lerpClamped(double from, double to, double t) =>
    from + (to - from) * t.clamp(0.0, 1.0);

/// 一条从 [a] 到 [b] 的矩形（用于「面板流向钮」这类拉伸）。
Rect stretchTo(Rect a, Rect b, double t) {
  final right = lerpClamped(a.right, b.left, t);
  return Rect.fromLTRB(
      a.left, a.top, math.max(a.left + a.height, right), a.bottom);
}
