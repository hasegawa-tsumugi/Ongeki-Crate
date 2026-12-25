/// B50 分享长图。
///
/// 版式照 `astrbot_plugin_otoge_prober` 的音击 B50 图重画：**浅色纸面 + 5 列白卡**
/// （原图 1872px 宽，这里按 936 逻辑像素 × 2 倍导出，尺寸一一对应），页头一整块
/// 白色面板，卡里有曲绘、评级牌、灯。
///
/// 与界面同源：数据来自同一个 [GekiBest]，排版不读界面状态，所以生成出来的
/// 图和页面上看到的名次、rating 一定一致。海报固定浅色版式 —— 它是发出去给
/// 别人看的，不能跟着自己的浅色/深色主题变。
///
/// 生成走 [captureB50Poster]：先把曲绘解码好（见 `poster_artwork.dart`），再插
/// 进 Overlay 的屏幕外位置真实排版并绘制，最后用 `RenderRepaintBoundary.toImage`
/// 取像素。**不能截当前视口** —— B50 是 `ListView`，视口里只有前几行。
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../score/score_model.dart' show formatScore;
import 'geki_model.dart';
import 'poster_artwork.dart';
import 'rating.dart';

/// 海报的逻辑宽度。固定值是有意的：不同机型（320dp / 430dp）导出的图排版
/// 必须一样。936 × 2 = 1872，与参考实现的画布同宽。
const double kB50PosterWidth = 936;

/// 截图倍率。936×2 → 1872 像素宽，长图约 5600px 高，PNG 3~5MB。
const double kB50PosterPixelRatio = 2;

const double _margin = 15;
const double _cardW = 175;
const double _cardH = 96;
const double _gapX = 7.75; // 5 列：5×175 + 4×7.75 + 2×15 = 936
const double _gapY = 10;
const double _jacket = 62;
const double _headerH = 186;
const double _tabH = 34;
const double _tabGap = 23;
const double _cardsGap = 11;
const double _sectionGap = 23;
const double _footerH = 37;

const Color _ink = Color(0xFF2B2140);
const Color _mute = Color(0xFF7C6F86);
const Color _pink = Color(0xFFE5508F);
const Color _plum = Color(0xFF3B2A55);
const Color _panel = Color(0xFFFFFFFF);
const Color _newColor = Color(0xFFF062A0);
const Color _bestColor = Color(0xFF468CEB);
const Color _platColor = Color(0xFFE2A81C);

/// 难度色：曲绘描边 + 底边条。LUNATIC 用近黑，和游戏里的标签一致。
const Map<String, Color> _diffColor = {
  'BAS': Color(0xFF2F9A55),
  'ADV': Color(0xFFE88C14),
  'EXP': Color(0xFFD4344F),
  'MAS': Color(0xFF8A46C4),
  'LUN': Color(0xFF22222A),
};

/// 评级小牌子：(底色, 字色)。
const Map<String, (Color, Color)> _rankChip = {
  'SSS+': (Color(0xFFF6C544), Color(0xFF4A3000)),
  'SSS': (Color(0xFFF062A0), Color(0xFFFFFFFF)),
  'SS': (Color(0xFFF4943E), Color(0xFFFFFFFF)),
  'S': (Color(0xFF5698EC), Color(0xFFFFFFFF)),
};

/// 灯牌：(底色, 字色, 描边)。
const Map<String, (Color, Color, Color)> _lampChip = {
  'AB+': (Color(0xFFFFF4C8), Color(0xFFB07000), Color(0xFFF0BE3C)),
  'AB': (Color(0xFFFFF4C8), Color(0xFFB07000), Color(0xFFF0BE3C)),
  'FC': (Color(0xFFE2F6E8), Color(0xFF1E8A46), Color(0xFF6CC88C)),
  'FB': (Color(0xFFE2F0FF), Color(0xFF2868C8), Color(0xFF78B0F0)),
};

class B50Poster extends StatelessWidget {
  const B50Poster({
    super.key,
    required this.best,
    this.stamp,
    this.jackets,
    this.chineseLabels = false,
  });

  final GekiBest best;

  /// 页脚时间。测试传固定值，避免快照依赖当天日期。
  final String? stamp;

  /// 曲绘。null 时全部画「?」占位（测试、或者一张都没取到）。
  final PosterJackets? jackets;

  /// 段名语言。
  ///
  /// `false`（默认）= `NEW / BEST / PLATINUM`，即参考实现
  /// （astrbot_plugin_otoge_prober 的音击出图）的版式；
  /// `true` = 「新曲 / 旧曲 / P 分」。
  ///
  /// 英文和 `PLATINUM` 一起才和段头右侧的 AVG 胶囊宽度平衡，中文的「P 分」
  /// 反而显得短一截；要中文版把这一个参数传 true 即可，版面高度不变。
  final bool chineseLabels;

  @override
  Widget build(BuildContext context) {
    final sections = _sectionsOf(best);
    // 字体必须从主题继承：`TextStyle` 只写字号/颜色，族名和 fallback 由这里给。
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();

    final Widget poster = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFFF4F8),
            Color(0xFFFDEDF5),
            Color(0xFFFFF8FB),
          ],
        ),
      ),
      child: CustomPaint(
        painter: const _Backdrop(),
        child: DefaultTextStyle(
          style: base.copyWith(
            color: _ink,
            fontSize: 12,
            height: 1.2,
            decoration: TextDecoration.none,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, sections),
              for (final section in sections) ...[
                const SizedBox(height: _tabGap),
                _sectionHead(section),
                const SizedBox(height: _cardsGap),
                _cards(section),
              ],
              const SizedBox(height: _sectionGap),
              _footer(context),
              const SizedBox(height: _footerH - 30),
            ],
          ),
        ),
      ),
    );

    // 长图是「印刷品」，字号不能跟着手机的无障碍设置放大：1.4 倍就会把
    // 卡片里的曲名/分数挤到溢出（实测 RenderFlex overflowed by 9px），
    // 页头也会被撑高、整张图的排版全乱。截图路径外面通常包着 MediaQuery，
    // 这里直接把它压成 noScaling；没有 MediaQuery 时（裸测）原样返回。
    final media = MediaQuery.maybeOf(context);
    if (media == null) return poster;
    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.noScaling),
      child: poster,
    );
  }

  Widget _header(BuildContext context, List<_Section> sections) {
    final shown = best.shown ?? best.calc;
    final note = _ratingNote();
    return Container(
      height: _headerH - 26,
      margin: const EdgeInsets.fromLTRB(_margin, _margin, _margin, 0),
      padding: const EdgeInsets.fromLTRB(18, 15, 20, 12),
      decoration: BoxDecoration(
        color: _panel.withValues(alpha: .97),
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F8F3C6B),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _avatar(),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        best.player.isEmpty ? '（未命名）' : best.player,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 33,
                          height: 1.06,
                          fontWeight: FontWeight.w800,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          _pill(
                            'オンゲキ ${best.versionLabel}',
                            _pink,
                            Colors.white,
                          ),
                          if (_sourceLabel(best.server) case final source?)
                            _pill(
                              source,
                              const Color(0xFFFDE3EE),
                              const Color(0xFFB0346E),
                            ),
                          if (stamp != null && stamp!.isNotEmpty)
                            _pill(
                              stamp!.split(' ').first,
                              const Color(0xFFF0ECF6),
                              _mute,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      'RATING',
                      style: TextStyle(
                        fontSize: 14,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                        color: _pink,
                      ),
                    ),
                    _ratingNumber(shown),
                    if (note.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          note,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFFD67828),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) const SizedBox(width: 9),
                Expanded(child: _summary(sections[i])),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// 页头的三段小结。与正文段落同源，只算一次。
  List<_Section> _sectionsOf(GekiBest value) {
    final stats = value.frameStats();
    return [
      if (value.new10.isNotEmpty)
        _Section(
          chineseLabels ? '新曲' : 'NEW',
          value.new10,
          _newColor,
          stats['new']!,
          false,
        ),
      if (value.best50.isNotEmpty)
        _Section(
          chineseLabels ? '旧曲' : 'BEST',
          value.best50,
          _bestColor,
          stats['best']!,
          false,
        ),
      if (value.showPlatinum && value.plat50.isNotEmpty)
        _Section(
          chineseLabels ? 'P 分' : 'PLATINUM',
          value.plat50,
          _platColor,
          stats['plat']!,
          true,
        ),
    ];
  }

  /// 段名后面的计数：英文只留数字，中文跟「张」（「NEW 10 张」中英混排太难看）。
  String _countLabel(int count) => chineseLabels ? '$count 张' : '$count';

  String _ratingNote() {
    if (best.externallyRated) return '';
    final shown = best.shown;
    final calc = best.calc;
    final buffer = StringBuffer();
    if (shown == null) {
      buffer.write(calc == null ? '本机推算' : '本机重算 ${formatRating(calc)}');
    } else if (calc == null) {
      buffer.write('机台上传值');
    } else if (calc != shown) {
      final delta = calc - shown;
      buffer
        ..write('本机重算 ${formatRating(calc)}')
        ..write('（${delta > 0 ? '+' : '-'}${formatRating(delta.abs())}）');
    }
    if (best.unknown.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write('  ·  ');
      buffer.write('${best.unknown.length} 张无定数，未计分');
    }
    return buffer.toString();
  }

  Widget _avatar() => Container(
        width: 88,
        height: 88,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFFFDE9F1),
          border: Border.all(color: _pink, width: 4),
        ),
        child: Text(
          best.player.isEmpty ? '?' : best.player.substring(0, 1),
          style: const TextStyle(
            fontSize: 42,
            fontWeight: FontWeight.w800,
            color: _pink,
          ),
        ),
      );

  Widget _pill(String text, Color background, Color foreground) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: foreground,
          ),
        ),
      );

  Widget _ratingNumber(int? value) {
    final text = value == null ? '—' : formatRating(value);
    final colors = _tierGradient(value == null ? 0 : value ~/ 1000);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (rect) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      ).createShader(rect),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 56,
          height: 1,
          fontWeight: FontWeight.w800,
          letterSpacing: -.5,
          color: Colors.white,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _summary(_Section section) {
    final stat = section.stat;
    final tag = stat.average == stat.contrib
        ? 'AVG ${formatRating(stat.contrib)}'
        : 'AVG ${formatRating(stat.average)}  +${formatRating(stat.contrib)}';
    return Container(
      height: 32,
      padding: const EdgeInsets.fromLTRB(9, 0, 9, 0),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF4F8),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 18,
            decoration: BoxDecoration(
              color: section.color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 7),
          Text(
            section.label,
            style: TextStyle(
              fontSize: 13,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: section.color,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            _countLabel(section.charts.length),
            style: const TextStyle(fontSize: 10.5, color: _mute),
          ),
          const Spacer(),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                tag,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: _ink,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHead(_Section section) {
    final stat = section.stat;
    // 满 50 张时 average 与 contrib 是同一个数（sum ÷ 50），这时只写一个数 ——
    // 以前写成「AVG +13.459」，孤零零一个加号读起来像写漏了。
    final tag = stat.average == stat.contrib
        ? 'AVG ${formatRating(stat.contrib)}'
        : 'AVG ${formatRating(stat.average)}  +${formatRating(stat.contrib)}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _margin),
      child: Row(
        children: [
          Container(
            height: _tabH,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: section.color,
              borderRadius: BorderRadius.circular(_tabH / 2),
              boxShadow: [
                BoxShadow(
                  color: section.color.withValues(alpha: .35),
                  blurRadius: 9,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Text(
              '${section.label} ${section.charts.length}',
              style: const TextStyle(
                fontSize: 17,
                height: 1.1,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _panel.withValues(alpha: .92),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              tag,
              style: const TextStyle(
                fontSize: 13,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: _ink,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 2,
              color: _panel.withValues(alpha: .85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cards(_Section section) {
    final charts = section.charts;
    final rows = <Widget>[];
    for (var start = 0; start < charts.length; start += 5) {
      final row = <Widget>[];
      for (var slot = 0; slot < 5; slot++) {
        if (slot > 0) row.add(const SizedBox(width: _gapX));
        final index = start + slot;
        row.add(index < charts.length
            ? _PosterCard(
                index: index + 1,
                chart: charts[index],
                platinum: section.platinum,
                color: section.color,
                jacket: jackets?.imageFor(charts[index]),
              )
            : const SizedBox(width: _cardW, height: _cardH));
      }
      if (rows.isNotEmpty) rows.add(const SizedBox(height: _gapY));
      rows.add(Row(children: row));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _margin),
      child: Column(children: rows),
    );
  }

  Widget _footer(BuildContext context) => Container(
        height: _footerH,
        padding: const EdgeInsets.fromLTRB(_margin + 3, 0, _margin + 3, 0),
        decoration: BoxDecoration(
          color: _panel.withValues(alpha: .84),
        ),
        child: Row(
          children: [
            const Text(
              'Ongeki Crate',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: .4,
                color: _mute,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              stamp ?? '',
              style: const TextStyle(fontSize: 11, color: _mute),
            ),
            const Spacer(),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  _footerNote(),
                  style: const TextStyle(fontSize: 11, color: _mute),
                ),
              ),
            ),
          ],
        ),
      );

  String _footerNote() {
    // 数的是「整张长图里没有曲绘的卡片」，不是只有 P 分那一段 ——
    // 只看 plat50 会算漏新曲/旧曲的缺图，页脚数字和肉眼看到的字母占位对不上。
    final charts = <GekiChart>[
      ...best.new10,
      ...best.best50,
      if (best.showPlatinum) ...best.plat50,
    ];
    final missing =
        charts.where((chart) => jackets?.imageFor(chart) == null).length;
    const base = '曲绘 otoge-db · 按 Re:Fresh 规则本机重算';
    return missing > 0 ? '$base · $missing 张缺曲绘' : base;
  }
}

/// 低对比的粉色圆斑，模拟参考实现的樱花底。固定位置 —— 出图不能每次都不一样。
class _Backdrop extends CustomPainter {
  const _Backdrop();

  static const _spots = <(double, double, double, double)>[
    (0.12, 0.06, 0.16, .10),
    (0.86, 0.14, 0.11, .09),
    (0.42, 0.34, 0.09, .07),
    (0.92, 0.52, 0.14, .08),
    (0.08, 0.68, 0.12, .07),
    (0.58, 0.86, 0.10, .06),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final (x, y, r, alpha) in _spots) {
      paint.color = const Color(0xFFF7A8C8).withValues(alpha: alpha);
      canvas.drawCircle(
        Offset(size.width * x, size.height * y),
        size.width * r,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Backdrop oldDelegate) => false;
}

class _Section {
  const _Section(this.label, this.charts, this.color, this.stat, this.platinum);

  /// 段名，不带数量（数量由 `charts.length` 决定，写死过会和实际对不上）。
  final String label;
  final List<GekiChart> charts;
  final Color color;
  final FrameStat stat;
  final bool platinum;
}

class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.index,
    required this.chart,
    required this.platinum,
    required this.color,
    required this.jacket,
  });

  final int index;
  final GekiChart chart;
  final bool platinum;
  final Color color;
  final ui.Image? jacket;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _cardW,
      height: _cardH,
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
      decoration: BoxDecoration(
        color: _panel.withValues(alpha: .97),
        borderRadius: BorderRadius.circular(11),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A8F3C6B),
            blurRadius: 7,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 曲名吃满整张卡片的宽度：曲名被截断是最影响看图的。
          Text(
            chart.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 3),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _jacketBox(),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (platinum) _platinumTop() else _scoreTop(),
                      if (!platinum) ...[
                        const SizedBox(height: 1),
                        _chipRow(chart),
                      ],
                      const Spacer(),
                      _bottomLine(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _jacketBox() {
    final difficulty = _diffColor[chart.diffName] ?? _diffColor['MAS']!;
    final constText =
        chart.constValue == null ? '?' : formatConst(chart.constValue!);
    return Container(
      width: _jacket,
      height: _jacket,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: difficulty,
        borderRadius: BorderRadius.circular(7),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (jacket != null)
              RawImage(
                image: jacket,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
              )
            else
              // 没找到曲绘：用曲名首字 + 难度色画一个色块。比一个问号整齐，
              // 也不会让人以为图挂了。
              //
              // 底色必须**混成不透明**再画：外框那层 Container 的底色就是难度色，
              // 半透明铺上去等于直接把紫/红整块透出来，字也跟着看不见了。
              ColoredBox(
                color: Color.alphaBlend(
                  difficulty.withValues(alpha: .16),
                  Colors.white,
                ),
                child: Center(
                  child: Text(
                    chart.title.isEmpty ? '?' : chart.title.substring(0, 1),
                    style: TextStyle(
                      fontSize: 27,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: difficulty,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                height: 15,
                color: difficulty.withValues(alpha: .94),
                alignment: Alignment.center,
                child: Text(
                  '${chart.diffName} $constText',
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 1.1,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scoreTop() => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          formatScore(chart.score),
          style: const TextStyle(
            fontSize: 19,
            height: 1.15,
            fontWeight: FontWeight.w800,
            color: _plum,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      );

  Widget _platinumTop() {
    final stars = chart.stars.clamp(0, 5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            '★' * stars + '☆' * (5 - stars),
            style: TextStyle(
              fontSize: 15,
              height: 1.1,
              color: chart.stars >= 6
                  ? const Color(0xFFEC5CBE)
                  : const Color(0xFFEEB024),
            ),
          ),
        ),
        if (chart.platinum > 0)
          Row(
            children: [
              Text(
                'P ${formatScore(chart.platinum)}',
                style: const TextStyle(
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFB07000),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _bottomLine() {
    final value = chart.valueFor(platinumFrame: platinum);
    final gold = platinum ? chart.stars >= 5 : chart.score >= 1007500;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '#$index',
          style: const TextStyle(fontSize: 10.5, height: 1.1, color: _mute),
        ),
        const Spacer(),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value == null ? '—' : formatRating(value),
              style: TextStyle(
                fontSize: 18,
                height: 1.05,
                fontWeight: FontWeight.w800,
                color: gold ? const Color(0xFFD68C00) : color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 评级 / 灯小牌子。放不下时整行等比缩小，不会溢出卡片。
Widget _chipRow(GekiChart chart) {
  final (bg, fg) = _rankChip[chart.rank] ?? (const Color(0xFFE4E0EA), _mute);
  final lamps = <String>[
    if (chart.lamp.isNotEmpty) chart.lamp,
    if (chart.fb) 'FB',
  ];
  return FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      children: [
        _chip(chart.rank, bg, fg),
        for (final lamp in lamps)
          Padding(
            padding: const EdgeInsets.only(left: 3),
            child: _chip(
              lamp,
              _lampChip[lamp]!.$1,
              _lampChip[lamp]!.$2,
              border: _lampChip[lamp]!.$3,
            ),
          ),
      ],
    ),
  );
}

Widget _chip(String text, Color background, Color foreground,
        {Color? border}) =>
    Container(
      height: 14,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(7),
        border: border == null ? null : Border.all(color: border, width: 1),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          height: 1.1,
          fontWeight: FontWeight.w800,
          color: foreground,
        ),
      ),
    );

/// 评级 → 大数字的渐变（上 → 下）。21 以上彩虹，和参考实现一致。
List<Color> _tierGradient(int rating) {
  if (rating >= 21) {
    return const [
      Color(0xFFFF82B4),
      Color(0xFF9B6EF0),
      Color(0xFF5AC8E8),
    ];
  }
  const steps = <int, (Color, Color)>{
    20: (Color(0xFFFF96BE), Color(0xFFE5508F)),
    19: (Color(0xFFC86EE6), Color(0xFF9646C8)),
    18: (Color(0xFFF0BE50), Color(0xFFE8981E)),
    17: (Color(0xFFF06E6E), Color(0xFFD63C5A)),
    15: (Color(0xFFF4A83C), Color(0xFFE27818)),
    13: (Color(0xFF46BE96), Color(0xFF1E966E)),
    11: (Color(0xFF5CAAF0), Color(0xFF3C78DC)),
  };
  for (final entry in steps.entries) {
    if (rating >= entry.key) return [entry.value.$1, entry.value.$2];
  }
  return const [Color(0xFF9696A5), Color(0xFF6E6E80)];
}

String? _sourceLabel(String server) => switch (server) {
      'aqua' => 'AquaDX',
      'munet' => 'MuNET',
      'rin' => 'RinNET',
      'official' => 'オンゲキ-NET',
      'nageki' => 'Nageki-Net',
      'otogame' => 'Otogame',
      '' => null,
      _ => server,
    };

/// 等一帧真正走完（布局 → 绘制 → 层合成）。`SchedulerBinding.endOfFrame`
/// 在同一帧里会被复用，连等两次拿到的可能是同一个 future，所以自己建
/// `Completer` 挂 post-frame 回调。
Future<void> _afterFrame() {
  final completer = Completer<void>();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!completer.isCompleted) completer.complete();
  });
  WidgetsBinding.instance.ensureVisualUpdate();
  return completer.future;
}

/// 把 [best] 渲染成 PNG 字节。
///
/// 海报插在 root overlay 的屏幕外左侧：`Stack` 会裁掉它不给人看见，但
/// `RepaintBoundary` 自己的 layer 仍然完整，`toImage` 拿到的就是整张长图。
/// 外面套 `UnconstrainedBox` 是因为窄屏（320dp）会把 936 宽的海报压窄 ——
/// 压窄后行内文本全被省略，导出的图和宽屏机型不一致。
///
/// [jackets] 传进来的位图由调用方负责 dispose；不传就现取，取完自己释放。
Future<Uint8List> captureB50Poster(
  BuildContext context,
  GekiBest best, {
  double pixelRatio = kB50PosterPixelRatio,
  String? stamp,
  PosterJackets? jackets,
  void Function(int done, int total)? onJackets,
}) async {
  // 先把 context 上的东西读完再去取曲绘：取图是异步的，等回来这条
  // context 可能已经不在树上了（页面被关掉），那时再用就是越界。
  final overlay = Overlay.of(context, rootOverlay: true);
  final media = MediaQuery.of(context);
  final owned = jackets == null;
  final art = jackets ?? await loadPosterJackets(best, onProgress: onJackets);
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: 0,
      top: 0,
      child: Transform.translate(
        offset: const Offset(-(kB50PosterWidth + 3000), 0),
        child: UnconstrainedBox(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: kB50PosterWidth,
              child: MediaQuery(
                // 海报不跟系统字号缩放：图会被别人看到，放大字号会把长图
                // 撑成一张只有三四行的报纸。
                data: media.copyWith(textScaler: TextScaler.noScaling),
                child: B50Poster(best: best, stamp: stamp, jackets: art),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  try {
    await _afterFrame();
    await _afterFrame();
    final boundary = key.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) {
      throw StateError('海报没有渲染出来');
    }
    // 2 倍下这张图画布是 1872×5496（约 41MB 位图）。低内存机型上 `toImage`
    // 可能直接抛（分配失败），同倍率重试只会再失败一次 —— 所以按 2 → 1.5 → 1
    // 依次降档，能出一张稍糊的也比「生成失败」有用。
    return await encodeWithFallback(
      posterRatiosFor(pixelRatio),
      (ratio) async {
        final image = await boundary.toImage(pixelRatio: ratio);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('图片编码失败');
          return data.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      },
    );
  } finally {
    entry.remove();
    if (owned) art.dispose();
  }
}

/// 降档序列：首选倍率 → 3/4 → 1。已经 ≤1 时不重复。
List<double> posterRatiosFor(double preferred) {
  final ratios = <double>[preferred];
  final mid = preferred * .75;
  if (mid >= 1 && mid < preferred) ratios.add(mid);
  if (preferred > 1) ratios.add(1);
  return ratios;
}

/// 按 [ratios] 依次尝试 [encode]，第一个成功就返回；全失败才抛。
///
/// 抽成纯函数是为了能测：`toImage` 失败在 `flutter test` 里没法直接造
/// （要靠真的分配不了内存），但把「编不出图」注入成 [encode] 抛错就够了。
Future<Uint8List> encodeWithFallback(
  List<double> ratios,
  Future<Uint8List> Function(double ratio) encode,
) async {
  Object? lastError;
  for (final ratio in ratios) {
    try {
      return await encode(ratio);
    } catch (error) {
      lastError = error;
    }
  }
  throw StateError('长图没编码出来：$lastError');
}
