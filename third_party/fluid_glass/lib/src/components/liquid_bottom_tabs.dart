import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable, visibleForTesting;
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../fluid_glass.dart';
import '../internal/glass_painters.dart';

/// PATCH(songquery): the rim the panel gets when the caller passes none.
///
/// A top-level tear-off, not a fresh closure per build: [DrawBackdrop] compares
/// the getter by identity, and a new closure every frame would keep taking the
/// "highlight changed" path.
Highlight? _standardRim() => Highlight.standard;

/// Marks the accent-tinted copy of the tabs inside a [LiquidBottomTabs], and
/// provides the press-driven scale to the tabs there.
///
/// The Flutter counterpart of `LocalLiquidBottomTabScale`. Since 0.1.12 the
/// copy is scaled where it is drawn — inside the selection pill, at paint time
/// — rather than in the widget tree, so [scale] reads 1.0 and [notifier] never
/// fires. The widget is kept so a tab can still tell which of its two
/// renderings it is in: `LiquidBottomTabScale.of(context)` returns a getter in
/// both, and `context.getElementForInheritedWidgetOfExactType` finds the widget
/// only in the copy.
class LiquidBottomTabScale extends InheritedNotifier<Listenable> {
  const LiquidBottomTabScale({
    super.key,
    required super.notifier,
    required this.scale,
    required super.child,
  });

  final double Function() scale;

  static double Function() of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<LiquidBottomTabScale>()
            ?.scale ??
        () => 1.0;
  }
}

/// Tells a [LiquidBottomTab] whether it is the selected one, for the screen
/// reader. Placed round each child of the visible row; the accent copy the pill
/// magnifies has none, and is excluded from semantics anyway.
class _TabSelection extends InheritedWidget {
  const _TabSelection({required this.selected, required super.child});

  final bool selected;

  static _TabSelection? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TabSelection>();

  @override
  bool updateShouldNotify(_TabSelection oldWidget) =>
      oldWidget.selected != selected;
}

/// One tab of a [LiquidBottomTabs].
class LiquidBottomTab extends StatelessWidget {
  const LiquidBottomTab({
    super.key,
    required this.onPressed,
    required this.children,
  });

  final VoidCallback onPressed;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final double Function() scale = LiquidBottomTabScale.of(context);
    final Listenable? notifier = context
        .dependOnInheritedWidgetOfExactType<LiquidBottomTabScale>()
        ?.notifier;
    final _TabSelection? selection = _TabSelection.maybeOf(context);
    return Expanded(
      // A tab, as a screen reader should hear it: one of a set, this one
      // selected or not, and activated the way a tap activates it. Without it
      // the bar read as loose labels with nothing to press.
      child: Semantics(
        container: true,
        button: true,
        inMutuallyExclusiveGroup: selection != null,
        selected: selection?.selected ?? false,
        onTap: onPressed,
        child: ClipPath(
          clipper: const GlassShapeClipper(Capsule()),
          // Slop-free, like Compose's `clickable`: nudging a tab label
          // sideways must not silently swallow the tap.
          child: DragInspector(
            onTap: onPressed,
            behavior: HitTestBehavior.opaque,
            child: ListenableBuilder(
              listenable: notifier ?? const AlwaysStoppedAnimation<double>(0),
              builder: (BuildContext context, Widget? _) {
                return Transform.scale(
                  scale: scale(),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    spacing: 2,
                    children: children,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A bar of tabs behind a single pill of liquid glass that slides between them,
/// magnifying the accent-tinted copy of the tabs underneath.
///
/// Three pieces of glass would be the literal reading of the design: the panel,
/// an accent-tinted copy of the panel for the pill to look through, and the
/// pill. Drawn that way the copy had to be captured with an
/// `OffsetLayer.toImageSync` on every frame the pill moved — a pipeline flush
/// per frame, and by a wide margin the most expensive thing on screen while a
/// tab was being switched. So the copy is not a glass element of its own. The
/// pill's backdrop ([_AccentGlassBackdrop]) draws the copy's glass itself, only
/// over the pill's own footprint, and the accent tab row it shows is an
/// ordinary captured subtree whose content does not change while the pill
/// moves, so it is captured once and read every frame.
class LiquidBottomTabs extends StatefulWidget {
  const LiquidBottomTabs({
    super.key,
    required this.selectedTabIndex,
    required this.onTabSelected,
    required this.backdrop,
    required this.tabsCount,
    required this.children,
    this.isInteractive = true,
    this.height = defaultHeight,
    this.onTabReselected,
    this.highlight,
    this.drawGlass = true,
    this.pillOpacity,
    this.pressProgressOut,
    this.panelWidth,
    this.panelOffsetOut,
    this.pressPositionOut,
    this.contentMatrix,
  }) : assert(tabsCount > 0, 'A tab bar needs at least one tab.'),
       assert(
         children.length == tabsCount,
         'tabsCount must match the number of children.',
       ),
       assert(
         selectedTabIndex >= 0 && selectedTabIndex < tabsCount,
         'selectedTabIndex must name one of the tabs.',
       ),
       assert(
         height > _inset * 2,
         'The bar has to be taller than its insets, or there is no row.',
       );

  /// The height the bar has always had: a 56 row inside a 4dp inset.
  static const double defaultHeight = 64.0;

  /// The rim drawn just inside the panel's edge, or null for
  /// [Highlight.standard].
  ///
  /// PATCH(songquery): not in upstream 0.6.1, which always took the default.
  final HighlightGetter? highlight;

  /// Whether this widget paints its own glass.
  ///
  /// PATCH(songquery): not in upstream 0.6.1.
  ///
  /// `false` skips the **panel** glass only and keeps the selection pill. It
  /// exists because the app needs the bottom bar to be **one glass shape that
  /// changes width** — a 52dp circle that grows into the full tab capsule,
  /// exactly as the iOS 26 Photos recording does. That glass is drawn by the
  /// caller (`search_bar.dart`'s `FusionBody`) so its rim and its rounded ends
  /// follow the animated width; this widget then contributes the content on
  /// top of it.
  ///
  /// The pill stays: it is the selected-tab fill, the press glow and the drag
  /// feedback. Dropping it (an earlier cut) made the bar read as "the tab UI
  /// disappeared" — taps still selected, but nothing lit up or moved.
  final bool drawGlass;

  /// Opacity of the selection pill, driven by a listenable (null = always 1).
  ///
  /// PATCH(songquery): not in upstream 0.6.1.
  ///
  /// The app fades this to 0 while the bar morphs into the search layout: the
  /// recording's collapsed 52dp left button shows **only the icon**, with no
  /// tinted selection behind it. A pill is also wider than that circle (one
  /// full tab ≈ 59dp), so leaving it visible leaves a sheared edge where the
  /// caller's circular clip cuts it.
  ///
  /// A listenable rather than a `double` so the fade rebuilds only the pill
  /// layer — a changed `double` would rebuild the whole tab tree (children,
  /// semantics, layout) on every frame of the morph.
  final ValueListenable<double>? pillOpacity;

  /// Where the current press's progress is published, or null to not publish.
  ///
  /// PATCH(songquery): not in upstream 0.6.1.
  ///
  /// With [drawGlass] false the panel's glass is drawn by the caller, so the
  /// `1 + 16dp / width` swell this widget applies in `_panelLayerBlock` has
  /// nowhere to land — the caller's glass would sit still while the content
  /// on it grew. The caller therefore needs the same number, and this is how
  /// it gets it: the press progress is written here on every tick, and the
  /// caller drives its own glass with the identical law. Read it, never write
  /// it — the value comes from the drag animation.
  final ValueNotifier<double>? pressProgressOut;

  /// How wide the caller's panel glass currently is, or null for the full
  /// width.
  ///
  /// PATCH(songquery): not in upstream 0.6.1.
  ///
  /// With [drawGlass] false the panel's glass — its rim, its refraction, and
  /// the glow a press paints on it — is the caller's business, and the caller
  /// narrows it as the bar morphs into the search layout (182dp down to a
  /// single 55dp circle). The glow this widget paints is a rectangle over the
  /// panel's layout box, so without this it keeps brightening the full 182dp
  /// for the whole morph: once the glass is a 55dp circle the rest of that
  /// rectangle sits outside it as a bright square, and the circle itself shows
  /// the rectangle's square corners.
  ///
  /// A listenable rather than a `double`, for the same reason as
  /// [pillOpacity]: the value changes every frame of the morph, and a changed
  /// constructor argument would rebuild the whole tab tree (children,
  /// semantics, layout) with it. Here it rebuilds a clip and nothing else.
  final ValueListenable<double>? panelWidth;

  /// Where the panel's over-drag give is published, or null to not publish.
  ///
  /// PATCH(songquery): not in upstream 0.6.1.
  ///
  /// With [drawGlass] false the panel's glass is the caller's, so the 4dp
  /// sideways give `_panelLayerBlock` applies to it lands on nothing. beta9
  /// had it, and it is most of what makes a drag in progress feel attached to
  /// the bar rather than to the finger alone.
  final ValueNotifier<double>? panelOffsetOut;

  /// Where the panel's press sits, in panel coordinates, or null to not publish.
  ///
  /// PATCH(songquery): not in upstream 0.6.1.
  ///
  /// With [drawGlass] false the caller's glass draws the glow (it is the one
  /// with a shader to draw it in), and a glow needs a position as well as a
  /// progress. This is `_highlightPosition` — the same point this widget would
  /// have lit its own panel from — published on the same tick.
  final ValueNotifier<Offset>? pressPositionOut;

  /// A transform for the panel's **content**, applied inside this widget.
  ///
  /// PATCH(songquery): not in upstream 0.6.1.
  ///
  /// beta9's panel transform wrapped the content and nothing else: the
  /// selection pill is a sibling of the panel in its `Stack`, so pressing a
  /// tab scaled the icons by the panel's `1 + 16dp / width` while the pill kept
  /// its own `78 / 56`. Wrapping the whole bar from outside scales both, and
  /// the pill comes out at `1.088 × 1.39` — a bigger, softer blob than beta9's.
  ///
  /// So the caller hands the matrix in and this widget applies it to the row,
  /// leaving the pill to its own law. `Transform` is always in the tree
  /// (identity at rest): adding and removing it would reparent the row and
  /// rebuild every tab's state mid-press.
  final ValueListenable<Matrix4>? contentMatrix;

  final int selectedTabIndex;
  final ValueChanged<int> onTabSelected;
  final Backdrop backdrop;
  final int tabsCount;
  final List<Widget> children;

  /// False keeps every tap and drops everything that moves, for a platform
  /// asking for reduced motion: the pill jumps to the tab instead of springing
  /// across, the panel and pill do not swell under a press, and the pill no
  /// longer drags. Pass `!MediaQuery.disableAnimationsOf(context)`.
  final bool isInteractive;

  /// The height of the panel. The tab row and the pill are this minus a 4dp
  /// inset top and bottom, and a press swells the pill by the same proportion
  /// at any height (78 against the default 56 row).
  final double height;

  /// The tab that is already selected was tapped again — the usual cue to
  /// scroll its page back to the top, or pop it to its root.
  ///
  /// [onTabSelected] cannot carry this: it only reports a change. Nor can the
  /// tab's own [LiquidBottomTab.onPressed], because the selection pill sits on
  /// the selected tab and takes the finger itself (it swells, and drags). A
  /// press on the pill that lifts where it went down, without dragging it
  /// anywhere, is reported here.
  final ValueChanged<int>? onTabReselected;

  /// Whether [context] is inside the accent-tinted copy of the tabs that the
  /// selection pill magnifies, rather than the bar's own visible row.
  ///
  /// Every tab is built twice, and the copy is tinted as a whole: anything
  /// that keeps its own colours — an unread badge — turns into a blot of
  /// accent there, and anything that must exist once — a `LayerLink` target,
  /// a `GlobalKey` — exists twice. Build those only where this is false.
  static bool isAccentCopy(BuildContext context) =>
      context.getElementForInheritedWidgetOfExactType<LiquidBottomTabScale>() !=
      null;

  @override
  State<LiquidBottomTabs> createState() => _LiquidBottomTabsState();
}

const double _inset = 4.0;

class _LiquidBottomTabsState extends State<LiquidBottomTabs>
    with TickerProviderStateMixin {
  /// The accent-tinted tab row, captured as it is painted. Nothing inside it
  /// animates, so the capture is taken when the row first paints and again
  /// only when its content changes — a theme or a label — never per frame.
  final LayerBackdrop _tabsBackdrop = LayerBackdrop();

  late final SpringValue _offsetAnimation = SpringValue(
    vsync: this,
    value: 0,
    visibilityThreshold: 0.5,
  );
  late final DampedDragAnimation _animation;
  late final InteractiveHighlight _interactiveHighlight;
  late _AccentGlassBackdrop _pillBackdrop;
  late final Listenable _repaint;

  double get _panelHeight => widget.height;

  /// The height of the accent tab row, and of the pill: the panel minus its
  /// inset on each side.
  double get _rowHeight => widget.height - _inset * 2;

  double _tabWidth = 0;

  /// How far the finger has moved the pill in the current press, for telling
  /// a tap on the selected tab from a drag that came back to it.
  double _pillTravel = 0;
  double _maxWidth = 0;
  int _currentIndex = 0;

  // Read in `build`, used by the pill's backdrop during paint.
  Color _containerColor = const Color(0x00000000);

  /// What the page is painted on — the scaffold, behind a page whose own
  /// background is transparent. Read in `build`, used by the pill's backdrop
  /// during paint (see [_AccentGlassBackdrop.drawBackdrop]).
  Color _pageColor = const Color(0xFFFFFFFF);
  bool _isLtr = true;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.selectedTabIndex;
    _animation = DampedDragAnimation(
      vsync: this,
      initialValue: widget.selectedTabIndex.toDouble(),
      valueRange: (start: 0, end: (widget.tabsCount - 1).toDouble()),
      visibilityThreshold: 0.001,
      initialScale: 1,
      pressedScale: 78 / 56,
      onDragStopped: _onDragStopped,
      onDrag: _onDrag,
    );
    _interactiveHighlight = InteractiveHighlight(
      vsync: this,
      position: _highlightPosition,
    );
    _pillBackdrop = _AccentGlassBackdrop(
      page: widget.backdrop,
      tabs: _tabsBackdrop,
      owner: this,
    );
    _repaint = Listenable.merge(<Listenable>[
      _animation,
      _interactiveHighlight,
      _offsetAnimation,
    ]);
    // PATCH(songquery): publish the press progress so the caller's glass can
    // follow the same `1 + 16dp / width` swell this widget would have applied
    // to its own panel (see `pressProgressOut`).
    _animation.addListener(_publishPress);
    // 到边给的 4dp 来自 `_offsetAnimation`，不一起听就发不出去。
    _offsetAnimation.addListener(_publishPress);
  }

  void _publishPress() {
    final ValueNotifier<double>? press = widget.pressProgressOut;
    if (press != null) {
      final double p = _animation.pressProgress;
      if (press.value != p) press.value = p;
    }
    final ValueNotifier<double>? give = widget.panelOffsetOut;
    if (give != null) {
      final double o = _panelOffset;
      if (give.value != o) give.value = o;
    }
    final ValueNotifier<Offset>? where = widget.pressPositionOut;
    if (where != null && _maxWidth > 0) {
      // `glowPosition` = `_highlightPosition(size, 动画位置)`，就是这块面板
      // 本来会从哪儿亮起来的那一点。
      //
      // 加 `_inset`：`_highlightPosition` 用的是「格 × 格宽」而没算行内那
      // 4dp 内边距，所以比实际格心偏左 4dp（2026-12-03 实测：格心 33、
      // 它给 29）。它自己那层光沿用上游口径不动，只在这里补上。
      final Offset at = _interactiveHighlight
              .glowPosition(Size(_maxWidth, _panelHeight)) +
          const Offset(_inset, 0);
      if (where.value != at) where.value = at;
    }
  }

  @override
  void didUpdateWidget(LiquidBottomTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Before the index: a tab added after sign-in has to be in range by the
    // time the pill is sent to it, or it is clamped onto the old last tab.
    if (widget.tabsCount != oldWidget.tabsCount) {
      _animation.valueRange = (
        start: 0,
        end: (widget.tabsCount - 1).toDouble(),
      );
    }
    if (widget.selectedTabIndex != _currentIndex) {
      _setCurrentIndex(widget.selectedTabIndex, notify: false);
    }
    if (widget.backdrop != oldWidget.backdrop) {
      _pillBackdrop.dispose();
      _pillBackdrop = _AccentGlassBackdrop(
        page: widget.backdrop,
        tabs: _tabsBackdrop,
        owner: this,
      );
    }
  }

  @override
  void dispose() {
    _animation.removeListener(_publishPress);
    _offsetAnimation.dispose();
    _animation.dispose();
    _interactiveHighlight.dispose();
    _tabsBackdrop.dispose();
    _pillBackdrop.dispose();
    super.dispose();
  }

  /// The 4dp of give the whole panel takes on when dragged past an end.
  double get _panelOffset {
    if (_maxWidth == 0) return 0;
    final double fraction = (_offsetAnimation.value / _maxWidth).clamp(
      -1.0,
      1.0,
    );
    return 4.0 * fraction.sign * Curves.easeOut.transform(fraction.abs());
  }

  /// Where the pill's top-left corner sits within the bar.
  Offset get _pillOffset {
    final double along = _inset + _animation.value * _tabWidth;
    return Offset(
      (_isLtr ? along : _maxWidth - along - _tabWidth) + _panelOffset,
      _inset,
    );
  }

  Offset _highlightPosition(Size size, Offset offset) {
    return Offset(
      _isLtr
          ? (_animation.value + 0.5) * _tabWidth + _panelOffset
          : size.width - (_animation.value + 0.5) * _tabWidth + _panelOffset,
      size.height / 2,
    );
  }

  void _setCurrentIndex(int index, {bool notify = true}) {
    if (_currentIndex == index) return;
    _currentIndex = index;
    if (widget.isInteractive) {
      _animation.animateToValue(index.toDouble());
    } else {
      _animation.snapToValue(index.toDouble());
    }
    if (notify) widget.onTabSelected(index);
  }

  void _onDrag(Size size, Offset dragAmount) {
    if (_tabWidth == 0) return;
    _animation.updateValue(
      (_animation.targetValue + dragAmount.dx / _tabWidth * (_isLtr ? 1 : -1))
          .clamp(0.0, (widget.tabsCount - 1).toDouble()),
    );
    _offsetAnimation.snapTo(_offsetAnimation.value + dragAmount.dx);
  }

  void _onDragStopped() {
    final int targetIndex = _animation.targetValue.round().clamp(
      0,
      widget.tabsCount - 1,
    );
    // Compose reports the selection through a `snapshotFlow` on the index,
    // which only emits when it actually changes; reporting on every release
    // would fire a spurious selection each time the pill is merely touched.
    if (_currentIndex != targetIndex) {
      _currentIndex = targetIndex;
      widget.onTabSelected(targetIndex);
    }
    // Unconditional, as in Compose: this is what re-presses the pill while it
    // settles back onto the tab.
    _animation.animateToValue(targetIndex.toDouble());
    _offsetAnimation.animateTo(0, springOf(1.0, 300.0));
  }

  void _panelLayerBlock(GlassLayer layer) {
    if (!widget.isInteractive) return;
    layer.translationX = _panelOffset;
    final double scale = ui.lerpDouble(
      1.0,
      1.0 + 16.0 / math.max(layer.size.width, 1.0),
      _animation.pressProgress,
    )!;
    layer.scaleX = scale;
    layer.scaleY = scale;
  }

  void _pillLayerBlock(GlassLayer layer) {
    if (!widget.isInteractive) return;
    layer.scaleX = _animation.scaleX;
    layer.scaleY = _animation.scaleY;
    final double velocity = _animation.velocity / 10.0;
    layer.scaleX /= 1.0 - (velocity * 0.75).clamp(-0.2, 0.2);
    layer.scaleY *= 1.0 - (velocity * 0.25).clamp(-0.2, 0.2);
  }

  @override
  Widget build(BuildContext context) {
    final bool isLight = Theme.of(context).brightness == Brightness.light;
    final LiquidGlassColors colors = LiquidGlassTheme.of(context);
    final Color accentColor = colors.accent;
    _containerColor = colors.container;
    _pageColor = Theme.of(context).scaffoldBackgroundColor;
    _isLtr = Directionality.of(context) == TextDirection.ltr;
    final Color containerColor = _containerColor;

    void drawContainer(Canvas canvas, Size size) {
      canvas.drawRect(Offset.zero & size, Paint()..color = containerColor);
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _maxWidth = constraints.maxWidth;
        _tabWidth = (_maxWidth - _inset * 2) / widget.tabsCount;
        // The first frame of an app can lay this out at zero width (the
        // engine reports a 0x0 view before the real one), which made every
        // tab negative and tripped `DrawBackdrop`'s constraint asserts. There
        // is nothing to draw in that frame; hold the height and wait.
        if (!_maxWidth.isFinite || _tabWidth <= 0) {
          _tabWidth = 0;
          return SizedBox(
            width: _maxWidth.isFinite ? _maxWidth : 0,
            height: _panelHeight,
          );
        }

        // Nothing here is rebuilt while the pill moves. Every animated value
        // — the panel's give, the pill's position, the press — is read during
        // paint by the render objects below, which listen to `_repaint`.
        return SizedBox(
          width: _maxWidth,
          height: _panelHeight,
          child: Stack(
            alignment: _isLtr ? Alignment.centerLeft : Alignment.centerRight,
            // The pill paints outside the panel by design: it carries a
            // drop shadow and grows to 1.39x while pressed. A Stack clips
            // as soon as a positioned child overflows, and the pill's
            // `left` lands exactly on 0 at the first tab and exactly on the
            // panel width at the last, so rounding alone decided whether
            // the clip engaged and sheared the corners off at either end.
            clipBehavior: Clip.none,
            children: <Widget>[
              // The panel itself. Its give under an over-drag is part of the
              // layer transform, so it costs a repaint and not a layout.
              //
              // PATCH(songquery): `drawGlass == false` skips the glass and
              // renders only what is inside it (see [drawGlass]).
              if (!widget.drawGlass)
                // PATCH(songquery): `drawGlass == false` 只渲染**内容** ——
                // 不画玻璃，也**不画光**。
                //
                // 2026-12-03 用户：「tab 的拖动效果高光不对 而且上方还被切了一块」。
                //
                // 之前这里自己画了一层按压光（`IgnorePointer` + `CustomPaint`
                // 调 `paintOverlay`）。那层光落在**玻璃之上**（我们的玻璃由
                // `search_bar.dart` 的 `LiquidFusion` 画在另一层），白雾直接
                // 糊在玻璃表面、把 rim 冲掉 —— 而 beta9 的光是**玻璃自己画**
                // 的（`wrapOverlay` 在 `DrawBackdrop` 子树里）。
                //
                // 现在光交给 `LiquidFusion.pressSource`（见 `FusionPressSource`），
                // 由玻璃的着色器画在里面；这里只留内容。
                //
                // ⚠️ 外面这层 `SizedBox` **不能省**：`Row` 的 `mainAxisSize`
                // 是 max，但没有宽度约束时它会缩到内容宽度，内容于是顶到面板
                // 左沿再被裁 —— 就是「上方被切了一块」。
                SizedBox(
                  height: _panelHeight,
                  width: _maxWidth,
                  child: _PanelContent(
                    matrix: widget.contentMatrix,
                    width: _maxWidth,
                    height: _panelHeight,
                    child: Padding(
                      padding: const EdgeInsets.all(_inset),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          for (int i = 0; i < widget.children.length; i++)
                            _TabSelection(
                              selected: i == widget.selectedTabIndex,
                              child: widget.children[i],
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                DrawBackdrop(
                  backdrop: widget.backdrop,
                  shape: () => const Capsule(),
                  // PATCH(songquery): 面板模糊半径 8 → 2，与 LiquidButton 的
                  // `..blur(2)` 对齐（本项目要求底栏与右侧搜索钮雾度一致）。
                  // 除这一处和 blurRadius 常量外未改上游 0.6.1。
                  effects: (BackdropEffectScope scope) => scope
                    ..vibrancy()
                    ..blur(2)
                    ..lens(24, 24),
                  layerBlock: _panelLayerBlock,
                  highlight: widget.highlight ?? _standardRim,
                  onDrawSurface: drawContainer,
                  // The surface only paints src-over, so the isolating
                  // save-layer would change nothing but cost a pass.
                  isolateSurface: false,
                  repaint: _repaint,
                  // PATCH(songquery, 2026-12-04): 面板上**不再画**那层按压光。
                  //
                  // 上游把 `_interactiveHighlight` 的径向光铺在整块面板上，半
                  // 径是短边 1.5 倍（55dp 栏高 → 82.5dp，直径 165dp）—— 比一
                  // 整条 182dp 的面板还宽。手指按在一格上，相邻两格跟着亮，
                  // 用户的原话是「tab 栏光效诡异」「光效只能在当前按键生效」。
                  //
                  // 参考软件的光是画在**选中胶囊自己的形状里**（被 Capsule 裁
                  // 掉），所以它只照亮那一个键。这里照做：光挪到胶囊的
                  // `onDrawSurface`（见下面），面板这块只留内容。
                  child: SizedBox(
                      height: _panelHeight,
                      width: _maxWidth,
                      child: Padding(
                        padding: const EdgeInsets.all(_inset),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            for (int i = 0; i < widget.children.length; i++)
                              _TabSelection(
                                selected: i == widget.selectedTabIndex,
                                child: widget.children[i],
                              ),
                          ],
                        ),
                      ),
                    ),
                ),

              // The accent-tinted copy of the tabs: invisible on screen,
              // captured for the pill to draw through its glass. Only the
              // tabs are here — the glass around them is the pill's business
              // (see [_AccentGlassBackdrop]) — and nothing in this subtree
              // moves, so the capture is taken once and held until a tab's
              // content actually changes. It sits where the panel's content
              // sits, give included, and the pill maps into it through the
              // render tree — so the copy a pill shows is always the tab
              // under it.
              ExcludeSemantics(
                child: _Invisible(
                  child: _PaintShifted(
                    repaint: _repaint,
                    offset: () => Offset(_panelOffset, _inset),
                    childSize: () => Size(_maxWidth, _rowHeight),
                    child: BackdropLayer(
                      backdrop: _tabsBackdrop,
                      // PATCH(songquery, 2026-12-03): 回到 beta9 的 **1.0**。
                      //
                      // catalog 复刻时这里按上游 Kotlin 写成 `lerp(1, 1.2,
                      // pressProgress)`。但用户现在的基准是「tab 栏拖动效果
                      // 改回 0.1.3beta9」，而 beta9 这一份副本是 `_unitScale`
                      // 恒 1.0 —— 按住/拖动时胶囊里那颗图标不放大，只有胶囊
                      // 自己按 `78/56` 鼓。
                      //
                      // 想找回 1.2 就把下面那个 1 改成 `1 + .2 * pressProgress`。
                      child: LiquidBottomTabScale(
                        notifier: _repaint,
                        scale: () => 1.0,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _inset,
                          ),
                          child: ColorFiltered(
                            colorFilter: ColorFilter.mode(
                              accentColor,
                              BlendMode.srcIn,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: widget.children,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // The selection pill.
              //
              // Moved at paint time by a render object laid out to the whole
              // bar, which also shifts hit testing: Flutter bounds-checks every
              // ancestor before descending into it, so a pill drawn outside its
              // own layout box would stop receiving touches as soon as it left
              // the first tab.
              _PaintShifted(
                repaint: _repaint,
                offset: () => _pillOffset,
                childSize: () => Size(_tabWidth, _rowHeight),
                // PATCH(songquery): `pillOpacity` 只影响**画面**，不影响手势 ——
                // 胶囊淡出后仍然可以拖动选页签（`DragInspector` 在下面）。
                // 用 `Opacity` 而不是不建：`_PaintShifted` 的布局尺寸参与命中
                // 测试，抽掉会让手指在拖动中段丢掉这颗胶囊。
                child: ListenableBuilder(
                  listenable:
                      widget.pillOpacity ?? const AlwaysStoppedAnimation(1.0),
                  builder: (BuildContext context, Widget? child) => Opacity(
                    opacity:
                        (widget.pillOpacity?.value ?? 1.0).clamp(0.0, 1.0),
                    child: child,
                  ),
                  child: IgnorePointer(
                  ignoring: !widget.isInteractive,
                  child: DragInspector(
                    // The pill is dragged along the bar.
                    claimAxis: Axis.horizontal,
                    onDragStart: (Offset position, Size size) {
                      _pillTravel = 0;
                      _interactiveHighlight.handleDown(position);
                      _animation.handleDragStart(position);
                    },
                    onDrag: (Offset position, Offset delta, Size size) {
                      _pillTravel += delta.distance;
                      _interactiveHighlight.handleMove(position);
                      _animation.handleDrag(size, delta);
                    },
                    // After `onDragEnd`, which has already moved
                    // [_currentIndex] if the pill was dragged to another tab.
                    onTap: () {
                      if (_pillTravel > kTouchSlop) return;
                      if (_currentIndex != widget.selectedTabIndex) return;
                      widget.onTabReselected?.call(_currentIndex);
                    },
                    onDragEnd: () {
                      _interactiveHighlight.handleUp();
                      _animation.handleDragEnd();
                    },
                    onDragCancel: () {
                      _interactiveHighlight.handleUp();
                      _animation.handleDragEnd();
                    },
                    // PATCH(songquery): `drawGlass == false` 只跳过**面板**那块
                    // 玻璃，选中胶囊照画 —— 胶囊承担的是「选中底色 + 按压光 + 拖
                    // 动时的跟手反馈」，它不是面板玻璃的一部分。曾经在这里换成
                    // `SizedBox.expand()`，结果整条底栏看起来「tab 栏和长按拖动
                    // 都消失了」：手势还在（能选中），但一点视觉反馈都没有。
                    child: DrawBackdrop(
                            backdrop: _pillBackdrop,
                            shape: () => const Capsule(),
                            effects: (BackdropEffectScope scope) {
                              final double progress = _animation.pressProgress;
                              scope.lens(
                                10 * progress,
                                14 * progress,
                                chromaticAberration: true,
                              );
                              // The pill's own backdrop blurs the page by
                              // [_AccentGlassBackdrop.blurRadius] *inside this
                              // element's layer*, so that blur's reach has to be part
                              // of what the element samples. Without it the blur runs
                              // out of pixels at the pill's border and the pill wears
                              // a ring of half-blurred, darkened backdrop.
                              if (scope.padding <
                                  _AccentGlassBackdrop.blurRadius) {
                                scope.padding = _AccentGlassBackdrop.blurRadius;
                              }
                            },
                            highlight: () => Highlight.standard.copyWith(
                              alpha: _animation.pressProgress,
                            ),
                            shadow: () => GlassShadow.standard.copyWith(
                              alpha: _animation.pressProgress,
                            ),
                            innerShadow: () => GlassInnerShadow(
                              radius: 8 * _animation.pressProgress,
                              alpha: _animation.pressProgress,
                            ),
                            layerBlock: _pillLayerBlock,
                            // The pill carries the light; it is not lit by it.
                            receivesLight: false,
                            onDrawSurface: (Canvas canvas, Size size) {
                              final double progress = _animation.pressProgress;
                              final Rect rect = Offset.zero & size;
                              canvas.drawRect(
                                rect,
                                Paint()
                                  ..color =
                                      (isLight
                                              ? const Color(0xFF000000)
                                              : const Color(0xFFFFFFFF))
                                          .withValues(
                                            alpha: 0.1 * (1 - progress),
                                          ),
                              );
                              // 按压光（PATCH(songquery, 2026-12-04)：对齐参考
                              // 软件）。
                              //
                              // 参考包（`com.kyant.backdrop.catalog`）的选中
                              // 胶囊按住时是「底光 0.08p + 径向光 0.15p」，光
                              // 心在**胶囊中心**、半径短边 1.5 倍，画在胶囊自己
                              // 的表面里，于是被胶囊形状裁掉、不会漏到旁边的格
                              // 子上。
                              //
                              // 上一版这里只有一层 `0.03p` 的黑色 —— 按住把胶
                              // 囊拖起来的时候，胶囊是**变暗**的，不是发亮。
                              // 那正是「光效有问题」：拖动时的光效整个反了。
                              final Color light = colors.glow;
                              canvas.drawRect(
                                rect,
                                Paint()
                                  ..color = light.withValues(alpha: 0.08 * progress)
                                  ..blendMode = BlendMode.plus,
                              );
                              canvas.drawRect(
                                rect,
                                Paint()
                                  ..shader = ui.Gradient.radial(
                                    rect.center,
                                    size.shortestSide * 1.5,
                                    <Color>[
                                      light.withValues(alpha: 0.15 * progress),
                                      light.withValues(alpha: 0),
                                    ],
                                  )
                                  ..blendMode = BlendMode.plus,
                              );
                            },
                            isolateSurface: false,
                            repaint: _repaint,
                          ),
                  ),
                ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 将真实面板局部坐标映射到未形变的副本内容行；行的原点已含横向让位和 4dp inset。
@visibleForTesting
Matrix4 accentPanelToRowTransform({
  required Size panelSize,
  required double rowGive,
  required Matrix4 panelMatrix,
}) {
  return Matrix4.identity()
    ..translateByDouble(-rowGive, -_inset, 0, 1)
    ..translateByDouble(panelSize.width / 2, panelSize.height / 2, 0, 1)
    ..multiply(panelMatrix)
    ..translateByDouble(-panelSize.width / 2, -panelSize.height / 2, 0, 1);
}

/// The pill's backdrop: the page, and over it the accent-tinted glass copy of
/// the bar — blurred and refracted page, container tint, accent tabs, rim —
/// drawn by hand over just the pill's footprint.
///
/// This is what a second `DrawBackdrop` captured through a `BackdropLayer` used
/// to provide, at the price of an `OffsetLayer.toImageSync` on every frame the
/// pill moved. Drawing it here instead costs the same blur and lens passes
/// over a third of the pixels and no capture at all. The geometry is the whole
/// bar's: the effect chain is resolved for the bar-sized element and then run
/// in a save-layer the size of the pill's window onto it
/// ([BackdropEffectScope.resolve]'s `layerRect`), so the lens still bends
/// along the bar's edge exactly where it did.
class _AccentGlassBackdrop extends Backdrop {
  _AccentGlassBackdrop({
    required this.page,
    required this.tabs,
    required this.owner,
  });

  /// What the bar refracts.
  final Backdrop page;

  /// The captured accent tab row, in whose coordinates the copy is drawn.
  final LayerBackdrop tabs;

  final _LiquidBottomTabsState owner;

  /// The blur the copy applies to the page, in logical pixels.
  ///
  /// PATCH(songquery): 2.0（上游 0.6.1 为 8.0）。选中胶囊底下那份 accent 副本
  /// 必须和面板用同一个雾度，否则胶囊里看着比周围更糊、选中态会"换一种玻璃"。
  static const double blurRadius = 2.0;

  final BackdropEffectScope _scope = BackdropEffectScope();
  final FragmentShaderCache _rimShaders = FragmentShaderCache();
  final BakedDecoration _shadowBake = BakedDecoration();

  // The copy's outlines, kept while their sizes hold — which is always, short
  // of a resize. A continuous-corner capsule is twelve cubics solved afresh,
  // and a new path every frame also misses Impeller's tessellation cache: the
  // row's outline (clip and rim) and one per tab under the pill were rebuilt
  // on every frame of a press or a slide. The same memo `DrawBackdrop` keeps.
  static const RoundedRectangularShape _shape = Capsule();
  (Size, TextDirection)? _rowKey;
  GlassOutline? _rowOutline;
  RectangleCorners? _rowCorners;
  (Size, TextDirection)? _tabKey;
  GlassOutline? _tabOutline;

  GlassOutline _rowOutlineFor(Size size, TextDirection direction) {
    if (_rowKey != (size, direction)) {
      _rowKey = (size, direction);
      _rowOutline = _shape.createOutline(size, direction);
      _rowCorners = _shape.corners(size, direction);
    }
    return _rowOutline!;
  }

  GlassOutline _tabOutlineFor(Size size, TextDirection direction) {
    if (_tabKey != (size, direction)) {
      _tabKey = (size, direction);
      _tabOutline = _shape.createOutline(size, direction);
    }
    return _tabOutline!;
  }

  @override
  bool get isCoordinatesDependent => true;

  /// Repaints when the page or the tab row changes — **and on every frame of
  /// the press and the slide.**
  ///
  /// Everything the copy draws follows the press: its lens strength and rim
  /// alpha, the tabs' scale, and the window it fills, which is the pill's
  /// layer mapped into the row and so grows with the pill's scale and moves
  /// with the pill. Listening to the page and the row alone, the copy was
  /// only redrawn when one of them changed — on a still page, a few times
  /// during a press and never while the pill was held. The pill kept scaling
  /// on its layer over a copy frozen at some earlier progress, the copy's
  /// lens bent along an edge that was no longer where the copy's frame
  /// was, and part of the page came out twice: a pale band inside the frame,
  /// plain white over a page of white cards. Compose redraws the copy on
  /// every frame of the press because it reads the progress in its draw;
  /// here that has to be said.
  late final Listenable _repaintNotifier = Listenable.merge(<Listenable>[
    ?page.repaintNotifier,
    tabs,
    owner._repaint,
    ?owner.widget.panelWidth,
    ?owner.widget.contentMatrix,
  ]);

  @override
  Listenable? get repaintNotifier => _repaintNotifier;

  @override
  void drawBackdrop(BackdropDrawContext context) {
    final RenderBox? consumer = context.consumer;
    if (consumer == null || !consumer.attached) return;

    // **The pill is opaque.** A captured page is only as opaque as what was
    // painted into it, and a page usually leaves its background to the
    // scaffold behind it: between the cards, around the text, the capture is
    // transparent. The bar can live with that — under the bar *is* the
    // scaffold. Under the pill is the bar. So wherever the page capture was
    // clear, the pill let the bar show through it: the bar's own labels as a
    // grey ghost behind the pill's, and the bar's bright lower rim with the
    // text it refracts as a white bar across the bottom of the pill, in the
    // strip a press uncovers past the row. The page is laid on the scaffold's
    // colour first, the way it sits on the screen. Everything else below is
    // the glass as designed: the copy's own lens magnifying the bar inside
    // the inner frame, the pill's lens and dispersion round the outside.
    context.canvas.drawRect(
      (Offset.zero & context.size).inflate(context.sampleMargin),
      Paint()..color = owner._pageColor,
    );

    // 胶囊超出真实面板的部分仍显示页面，由胶囊自己的lens折射。
    page.drawBackdrop(context);

    final LayerBackdropSource? row = tabs.source;
    if (row == null || !row.hasContent) return;
    final Matrix4? toRow = tabs.consumerToSourceTransform(consumer);
    if (toRow == null) return;
    final Size layoutSize = Size(owner._maxWidth, owner._panelHeight);
    final double panelWidth = owner.widget.drawGlass
        ? layoutSize.width
        : (owner.widget.panelWidth?.value ?? layoutSize.width);
    if (panelWidth <= 0) return;
    final Size panelSize = Size(panelWidth, layoutSize.height);
    final Matrix4 panelMatrix;
    if (!owner.widget.drawGlass && owner.widget.contentMatrix != null) {
      panelMatrix = owner.widget.contentMatrix!.value;
    } else {
      final GlassLayer panelLayer = GlassLayer()..reset(layoutSize);
      owner._panelLayerBlock(panelLayer);
      // helper 负责中心原点，不能再乘一次 GlassLayer 的中心变换。
      panelMatrix = Matrix4.identity()
        ..translateByDouble(panelLayer.translationX, panelLayer.translationY, 0, 1)
        ..scaleByDouble(panelLayer.scaleX, panelLayer.scaleY, 1, 1);
    }
    final Matrix4 panelToRow = accentPanelToRowTransform(
      panelSize: layoutSize,
      rowGive: owner._panelOffset,
      panelMatrix: panelMatrix,
    );
    final Matrix4 rowToPanel = Matrix4.copy(panelToRow);
    if (rowToPanel.invert() == 0.0) return;
    final Matrix4 toPanel = Matrix4.copy(rowToPanel)..multiply(toRow);
    final Matrix4 toPill = Matrix4.copy(toPanel);
    if (toPill.invert() == 0.0) return;

    // The pill's whole padded layer, in the row's coordinates: exactly what
    // the compositor will let a save-layer inside it cover, so that is what
    // the copy's save-layers are given. Asking for more would be cut back to
    // this, and a lens handed a texture smaller than it was told would bend
    // the wrong place.
    final Rect pillLayer = (Offset.zero & context.size).inflate(
      context.sampleMargin,
    );
    final Rect window = MatrixUtils.transformRect(toPanel, pillLayer);

    final Size rowSize = row.sourceSize;
    final TextDirection direction = context.textDirection;
    final double dpr = context.devicePixelRatio;
    final GlassQuality quality = context.quality;
    const RoundedRectangularShape shape = _shape;
    final GlassOutline outline = _rowOutlineFor(panelSize, direction);
    final double progress = owner._animation.pressProgress;

    final Canvas canvas = context.canvas;
    canvas.save();
    canvas.transform(toPill.storage);

    // 1. The copy's drop shadow, outside its shape. Baked once — its inputs
    // hold still — and blitted; only the strip of it the pill uncovers while
    // pressed is ever seen.
    paintGlassShadow(
      canvas,
      Offset.zero,
      panelSize,
      outline,
      GlassShadow.standard,
      dpr,
      cache: _shadowBake,
      cacheKey: (panelSize, shape, direction, dpr),
    );

    canvas.save();
    outline.clip(canvas);

    // 2. The page through the copy's effects, over the window only.
    _scope.beginUpdate(
      size: panelSize,
      textDirection: direction,
      shape: shape,
      devicePixelRatio: dpr,
      quality: quality,
    );
    _scope
      ..vibrancy()
      ..blur(blurRadius)
      ..lens(24 * progress, 24 * progress);
    // layerRect、裁切和lens都在真实面板局部空间，不能再用47dp内容行的边界。
    // 这里保留原有窗口收敛策略；引擎snapshot的物理取整不在本次修复范围。
    final Rect layer = window.intersect(canvas.getLocalClipBounds());
    final List<ui.ImageFilter> filters = layer.isEmpty
        ? const <ui.ImageFilter>[]
        : _scope.resolve(layerRect: layer);
    // Only the lens needs the narrower region: it is the one effect that
    // places itself by geometry. The innermost stage — vibrancy and the blur —
    // keeps the whole window. Given only the row, the blur ran out of pixels
    // at the row's edges and the pill showed the page almost unblurred along
    // its top and bottom at rest: the background seen straight through.
    for (int i = filters.length - 1; i >= 0; i--) {
      canvas.saveLayer(
        i == 0 ? window : layer,
        Paint()..imageFilter = filters[i],
      );
    }
    canvas.save();
    canvas.transform(toPanel.storage);
    page.drawBackdrop(context);
    canvas.restore();
    for (int i = 0; i < filters.length; i++) {
      canvas.restore();
    }

    // 3. The container tint, the press glow, and the accent tabs — each tab
    // scaled about its own centre by the press, as `LiquidBottomTabScale` used
    // to scale it in the tree.
    canvas.drawRect(window, Paint()..color = owner._containerColor);
    // **No press glow in the copy.** The bar paints one itself, and the pill
    // already fades in its own `Highlight` with the press — drawing a third
    // here puts it *inside what the lens magnifies*, so at full press the pill
    // fills with a sheet of white and the blurred page the rest of the bar
    // shows disappears from under it. The glow belongs on the bar, not in the
    // thing being looked at through a lens.

    // 玻璃用面板坐标；文字和图标仍使用原内容行，不随新面板映射二次缩放。
    final Rect rowWindow = MatrixUtils.transformRect(panelToRow, window);
    canvas.save();
    canvas.transform(rowToPanel.storage);
    final double scale = ui.lerpDouble(1.0, 1.2, progress)!;
    final double tabWidth = owner._tabWidth;
    final int count = owner.widget.tabsCount;
    for (int slot = 0; slot < count; slot++) {
      final Rect tab = Rect.fromLTWH(
        _inset + slot * tabWidth,
        0,
        tabWidth,
        rowSize.height,
      );
      if (!tab.overlaps(rowWindow)) continue;
      canvas.save();
      canvas.translate(tab.left, tab.top);
      _tabOutlineFor(tab.size, direction).clip(canvas);
      canvas.translate(-tab.left, -tab.top);
      if (scale != 1.0) {
        final Offset centre = tab.center;
        canvas.translate(centre.dx, centre.dy);
        canvas.scale(scale);
        canvas.translate(-centre.dx, -centre.dy);
      }
      row.drawSource(canvas, dpr);
      canvas.restore();
    }
    canvas.restore();

    canvas.restore();

    // 4. The copy's rim, fading in with the press.
    paintGlassHighlight(
      canvas,
      Offset.zero,
      panelSize,
      outline,
      Highlight.standard.copyWith(alpha: progress),
      _rowCorners!,
      _rimShaders,
      dpr,
      shadeRim: quality.hasShadedRim,
    );

    canvas.restore();
  }

  void dispose() {
    _scope.dispose();
    _rimShaders.clear();
    _shadowBake.dispose();
  }
}

/// Lays its child out at [childSize] inside a box the size of the whole bar,
/// and paints and hit-tests it at [offset] — read fresh on every paint, so the
/// pill (and the captured row it looks into) moves without a layout.
class _PaintShifted extends SingleChildRenderObjectWidget {
  const _PaintShifted({
    required this.repaint,
    required this.offset,
    required this.childSize,
    required Widget super.child,
  });

  final Listenable repaint;
  final Offset Function() offset;
  final Size Function() childSize;

  @override
  _RenderPaintShifted createRenderObject(BuildContext context) =>
      _RenderPaintShifted(
        repaint: repaint,
        offset: offset,
        childSize: childSize,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPaintShifted renderObject,
  ) {
    renderObject
      ..repaint = repaint
      ..offset = offset
      ..childSize = childSize;
  }
}

class _RenderPaintShifted extends RenderBox
    with RenderObjectWithChildMixin<RenderBox> {
  _RenderPaintShifted({
    required this._repaint,
    required this._offset,
    required this._childSize,
  });

  Listenable _repaint;
  set repaint(Listenable value) {
    if (_repaint == value) return;
    if (attached) _repaint.removeListener(markNeedsPaint);
    _repaint = value;
    if (attached) _repaint.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  Offset Function() _offset;
  set offset(Offset Function() value) {
    if (_offset == value) return;
    _offset = value;
    markNeedsPaint();
  }

  Size Function() _childSize;
  set childSize(Size Function() value) {
    if (_childSize == value) return;
    _childSize = value;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    child?.layout(BoxConstraints.tight(_childSize()));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final RenderBox? child = this.child;
    if (child != null) context.paintChild(child, offset + _offset());
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final Offset offset = _offset();
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final RenderBox? child = this.child;
    if (child == null) return false;
    return result.addWithPaintOffset(
      offset: _offset(),
      position: position,
      hitTest: (BoxHitTestResult result, Offset transformed) =>
          child.hitTest(result, position: transformed),
    );
  }
}

/// Paints its child but composites it away, so a [BackdropLayer] inside can
/// still capture it.
///
/// [Opacity] with `0` skips painting the child entirely, which would leave the
/// captured layer empty.
///
/// Clipping to nothing rather than filtering to nothing: the [BackdropLayer]
/// inside is a repaint boundary, so its own layer is still recorded in full
/// and the clip only removes it from the screen. A transparent `dstIn` colour
/// filter costs an offscreen pass instead.
class _Invisible extends StatelessWidget {
  const _Invisible({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRect(clipper: const _ClipToNothing(), child: child);
  }
}

class _ClipToNothing extends CustomClipper<Rect> {
  const _ClipToNothing();

  @override
  Rect getClip(Size size) => Rect.zero;

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}

/// 面板内容的形变层 —— 与 beta9 的 `_panelLayerBlock` 同构：**只包内容**，
/// 不包选中胶囊（胶囊是 `Stack` 里的兄弟，有它自己的 `78/56`）。
///
/// `matrix` 为 null 或单位矩阵时也保留这一层：`Transform` 进出树会让
/// `Row` 换父、每个 tab 的 State 重建，按压中途重建就会把弹簧丢掉。
class _PanelContent extends StatelessWidget {
  const _PanelContent({
    required this.matrix,
    required this.width,
    required this.height,
    required this.child,
  });

  final ValueListenable<Matrix4>? matrix;
  final double width;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ValueListenable<Matrix4>? m = matrix;
    // 原点 = 面板中心，与 `GlassLayer` 以元素中心缩放一致。
    final Offset origin = Offset(width / 2, height / 2);
    if (m == null) {
      return Transform(
        alignment: Alignment.topLeft,
        origin: origin,
        transform: Matrix4.identity(),
        child: child,
      );
    }
    return ListenableBuilder(
      listenable: m,
      builder: (BuildContext context, Widget? inner) => Transform(
        alignment: Alignment.topLeft,
        origin: origin,
        transform: m.value,
        // 视觉形变：热区必须留在原地，否则拖动坐标会被矩阵带偏。
        transformHitTests: false,
        child: inner,
      ),
      child: child,
    );
  }
}
