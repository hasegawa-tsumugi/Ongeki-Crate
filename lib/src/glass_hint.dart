import 'dart:async';

import 'package:fluid_glass/fluid_glass.dart';
import 'package:material_ui/material_ui.dart';

import 'bottom_bar.dart';

/// 胶囊高度。**尺寸定死不动**：2026-11-28 用户要求「和下方按键一致，
/// 维持现有大小」—— 要的是玻璃的规格跟底栏那块一样，不是把胶囊做成 64dp。
const double hintHeight = 40;

/// 胶囊 40dp、**当初配平时的**底栏按键 64dp。玻璃的描边羽化和投影都是
/// 「以 dp 为单位的绝对值」，把底栏那套原样搬过来，放到小一半的形状上比例
/// 就放大了一半（描边糊掉、投影晕成一圈云），读起来就不像同一块玻璃了。
///
/// 所以这边按高度等比缩 = 0.625。尺寸本身不动。
///
/// **基准钉死在 64，不跟 [LiquidGlassBar.barHeight] 走**：2026-11-28 底栏
/// 按参考图缩到 48dp 时，这个比例若跟着变成 40/48，胶囊的羽化/投影会自己
/// 胖回去 33% —— 那是没人要求的视觉变化。胶囊是对照 64dp 那块玻璃调平的。
const double hintReferenceHeight = 64;
const double hintScale = hintHeight / hintReferenceHeight;

/// 全局的「轻提示」通道：复制、保存成功都往这里丢一句话。
///
/// 为什么不用 SnackBar：**用户明确不要弹窗**（2026-11-27）。SnackBar 会占住
/// 屏幕底边、有进出场动画、还要排队，复制这种高频操作不需要这些。
/// 这里换成一根中下部浮现的玻璃胶囊 —— 外观沿用底栏搜索键同一套液态玻璃，
/// 但它**完全惰性**（见 [GlassHint]），点了、长按、拖拽都没有任何反应。
///
/// 单例是有意的：复制入口散在主页卡片、详情页十几行、谱面卡里，逐个往下传
/// 回调会把参数表撑爆；而提示本身没有页面归属，落在一个信号上最省。
final GlassHintController glassHint = GlassHintController();

class GlassHintController extends ChangeNotifier {
  String _text = '';
  int _tick = 0;

  /// 当前要显示的文案，例如「已复制 曲名」。
  String get text => _text;

  /// 播报序号。每 [show] 一次 +1，宿主据此判断「又该弹一次了」——
  /// 连着复制同一行两次时文案不变，只看文案是分不出第二次的。
  int get tick => _tick;

  void show(String text) {
    _text = text;
    _tick++;
    notifyListeners();
  }
}

/// 中下部浮现的玻璃胶囊提示。**只做展示**。
///
/// 三条「没有反应」是怎么保证的，缺一条都不算：
/// 1. `LiquidButton(onPressed: null)` —— 库对「禁用」的定义就是「不接手势、
///    不做按压形变、不画按压高光，点击穿透到它下面的东西」；
/// 2. 外面再套一层 [IgnorePointer] —— 连命中测试都不参与，哪怕以后有人把
///    `onPressed` 传回来也点不到；
/// 3. 没有拖拽 / 长按识别器 —— 库的按钮只认 onPressed，不存在拖拽形变
///    （那是底栏胶囊按住拖动时才有的行为，这里没有）。
///
/// 调用方必须把页面内容包进 `BackdropLayer` 并把同一个 `LayerBackdrop`
/// 传进来，玻璃才有东西可折；厂牌主题色沿用底栏那套（accent = 墨色）。
class GlassHint extends StatefulWidget {
  const GlassHint({
    super.key,
    required this.backdrop,
    this.bottomInset = 88,
    this.dark,
  });

  final Backdrop backdrop;

  /// 胶囊底边距。主页要避让底栏，详情页没有底栏，各自传各自的。
  final double bottomInset;

  /// 底色取自哪里。null = 跟随主题。
  ///
  /// 曲绘全屏页是**黑底**但用的是浅色主题，靠主题判断会把白字变成黑字、
  /// 压在纯黑上直接看不见，所以那里必须显式传 true。
  final bool? dark;

  /// 停留时长（不含进出场动画）。
  static const Duration hold = Duration(milliseconds: 1100);

  @override
  State<GlassHint> createState() => _GlassHintState();
}

class _GlassHintState extends State<GlassHint> {
  Timer? _hold;
  bool _visible = false;
  String _text = '';
  int _seenTick = 0;

  @override
  void initState() {
    super.initState();
    _seenTick = glassHint.tick;
    glassHint.addListener(_onSignal);
  }

  @override
  void dispose() {
    glassHint.removeListener(_onSignal);
    _hold?.cancel();
    super.dispose();
  }

  void _onSignal() {
    if (!mounted || glassHint.tick == _seenTick) return;
    _seenTick = glassHint.tick;
    // 页面被别的路由盖住时不弹：主页在详情页底下收到信号的话，
    // 它那根胶囊会在返回时早就过期的东西。
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _hold?.cancel();
    setState(() {
      _text = glassHint.text;
      _visible = true;
    });
    _hold = Timer(GlassHint.hold, () {
      if (!mounted) return;
      setState(() => _visible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark ?? Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xFF111111);
    // 文案样式从主题的 bodyMedium 派生：**不能只写 fontFamily**。ThemeData 的
    // 字体是「Official + [MPLUS1p, MiSans] 兜底」两段式，只指定 family 会把
    // 汉字兜底丢掉，中文字直接变成一排方块（2026-11-27 首版就栽在这）。
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    return Positioned.fill(
      // 整层不参与命中测试：胶囊浮在内容上方，但手指永远穿透到下面。
      child: IgnorePointer(
        child: Padding(
          padding: EdgeInsets.only(bottom: widget.bottomInset),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween<double>(begin: .92, end: 1).animate(animation),
                  child: child,
                ),
              ),
              // 隐藏时换成零尺寸占位而不是留着透明胶囊：玻璃只要被画出来就会
              // 触发一次 backdrop 捕获，常驻会白白吃掉每帧的采样开销。
              child: !_visible
                  ? const SizedBox.shrink(key: ValueKey('hint-none'))
                  : Semantics(
                      key: ValueKey('hint-$_seenTick'),
                      container: true,
                      liveRegion: true,
                      label: _text,
                      child: ExcludeSemantics(
                        child: LiquidButton(
                          key: const ValueKey('glass-hint'),
                          // null = 惰性：不接手势、没有按压形变，点击穿透。
                          // 再配 `isInteractive: false`，连跟手高光那层都不挂 ——
                          // 它本来就不会亮，但少一层少一次重绘。
                          onPressed: null,
                          isInteractive: false,
                          backdrop: widget.backdrop,
                          height: hintHeight,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          highlight: hintRim,
                          shadow: hintShadow,
                          child: Text(
                            _text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textScaler: TextScaler.noScaling,
                            style: base.copyWith(
                              color: ink,
                              fontSize: 13,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 胶囊的描边：羽化按 [hintScale] 从底栏那条等比缩下来，并且**换成均匀发光**。
///
/// 库默认的 [HighlightStyle.standard] 是「45° 打光」—— 光在圆形按键上正好
/// 绕一圈，看着是完整一圈亮边；但 40dp 高的宽胶囊上，长边只有靠近左上那一段
/// 亮、往右下渐暗，边缘像是断了一截。小胶囊要的是完整一圈细线，所以用
/// [HighlightStyle.plain]（平涂），亮度沿用 standard 的 0x80FFFFFF，不额外提亮。
///
/// 顶层函数而不是每次 build 造闭包：`DrawBackdrop` 按标识比较 getter，
/// 每帧新闭包会一直走「高光变了」的重绘路径。
final HighlightStyle _rimStyle =
    HighlightStyle.plain.copyWith(color: const Color(0x80FFFFFF));

Highlight? hintRim() => Highlight(
      width: Highlight.standard.width,
      blurRadius: barRimBlur * hintScale,
      style: _rimStyle,
    );

/// 投影同样按高度等比缩：半径 24 → 15dp、偏移 4 → 2.5dp。
///
/// 库的 `GlassShadow.standard` 半径是 24dp —— 那是给 64dp 的按键配的；压在
/// 40dp 的胶囊上，这团阴影比形状本身还大，看着像浮在一层雾上。
GlassShadow? hintShadow() => GlassShadow.standard.copyWith(
      radius: GlassShadow.standard.radius * hintScale,
      offset: Offset(0, GlassShadow.standard.offset.dy * hintScale),
    );

/// 需要玻璃提示的页面外壳：把内容捕获进 backdrop，自己挂在栈顶。
///
/// 用它的页面（详情、全屏曲绘）本来没有 `BackdropLayer`，而玻璃折的是
/// 「它下面的东西」，不套就没内容可折、胶囊会是一片空白。
class GlassPage extends StatefulWidget {
  const GlassPage({
    super.key,
    required this.child,
    this.hintBottomInset = 88,
    this.dark,
    this.overlay,
  });

  final Widget child;
  final double hintBottomInset;

  /// 强制按深色渲染玻璃与提示文字（曲绘全屏页是黑底、主题却是浅色）。
  final bool? dark;

  /// 画在捕获层**外面**的玻璃控件（例如详情页的返回钮）。
  ///
  /// 玻璃折的是「它下面的内容」，画进 `BackdropLayer` 里等于折自己 —— 所以
  /// 需要玻璃的地方必须由这一层递出 backdrop，在捕获层之外建控件。
  /// 回调里拿到的是同一个 `LayerBackdrop` 实例（2026-11-29 加，详情页返回钮
  /// 改成与底栏同款玻璃时引入）。
  final Widget Function(BuildContext context, Backdrop backdrop)? overlay;

  @override
  State<GlassPage> createState() => _GlassPageState();
}

class _GlassPageState extends State<GlassPage> {
  /// 页面内容的 backdrop。两侧必须是同一个实例，否则玻璃折到一片空白。
  final _backdrop = LayerBackdrop();

  @override
  Widget build(BuildContext context) {
    final brightness = widget.dark == null
        ? Theme.of(context).brightness
        : (widget.dark! ? Brightness.dark : Brightness.light);
    // accent 取墨色，跟底栏一致：这套界面不要多余的颜色。
    final ink = brightness == Brightness.dark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF000000);
    return LiquidGlassTheme(
      colors: LiquidGlassColors.forBrightness(brightness).copyWith(accent: ink),
      // 胶囊按压不会长到内容外，但要跟主页保持同一套 Stack 配置。
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: BackdropLayer(backdrop: _backdrop, child: widget.child),
        ),
        if (widget.overlay != null) widget.overlay!(context, _backdrop),
        GlassHint(
          backdrop: _backdrop,
          bottomInset: widget.hintBottomInset,
          dark: widget.dark,
        ),
      ]),
    );
  }
}
