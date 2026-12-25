import '../motion.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// 窄屏 + 大字号：B50 的评级卡与分段标题改成纵排，避免固定宽数字列挤爆。
/// 常规宽度/字号恒为 false，观感完全不变。
/// 360dp@2.0 实测单行会溢出 15px；2 倍字号即便宽屏也一律纵排（更好读）。
bool b50StackedNarrow(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final scale = MediaQuery.textScalerOf(context).scale(1);
  return scale >= 2.0 || (width <= 360 && scale >= 1.6);
}

class B50Frame extends StatefulWidget {
  const B50Frame(
      {super.key,
      required this.title,
      required this.count,
      required this.rowBuilder,
      this.stat,
      this.limit,
      this.initiallyOpen = false});
  final String title;
  final String? stat;
  final int count;
  final int? limit;
  final bool initiallyOpen;
  final Widget Function(int) rowBuilder;

  @override
  State<B50Frame> createState() => _B50FrameState();
}

class _B50FrameState extends State<B50Frame>
    with AutomaticKeepAliveClientMixin {
  late bool _open = widget.initiallyOpen;
  bool _all = false;
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final stacked = b50StackedNarrow(context);
    final stat = widget.stat;
    final meta = stat == null || stat.isEmpty
        ? null
        : Text(stat, style: TextStyle(fontSize: 12, color: context.cardMuted));
    final limit = widget.limit ?? widget.count;
    final remaining = widget.count - limit;
    final visible = _all || remaining <= 0 ? widget.count : limit;
    return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Chamfer(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            child: Material(
                type: MaterialType.transparency,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                          button: true,
                          expanded: _open,
                          child: InkWell(
                              customBorder: AppTokens.controlShape,
                              onTap: () => setState(() => _open = !_open),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(children: [
                                      Expanded(
                                          child: Text(widget.title,
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: context.cardInk))),
                                      if (!stacked && meta != null) ...[
                                        Flexible(child: meta),
                                        const SizedBox(width: 4)
                                      ],
                                      Icon(
                                          _open
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                          size: 20,
                                          color: context.cardMuted)
                                    ]),
                                    if (stacked && meta != null) meta,
                                  ]))),
                      const SizedBox(height: 4),
                      AnimatedSize(
                          alignment: Alignment.topCenter,
                          duration: Motion.of(context, Motion.expand),
                          curve: Motion.easeOut,
                          child: !_open
                              ? const SizedBox(
                                  width: double.infinity, height: 0)
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                      if (widget.count == 0)
                                        Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 10),
                                            child: Text('没有已计入的谱面',
                                                style: TextStyle(
                                                    color: context.cardMuted,
                                                    fontSize: AppTokens
                                                        .captionFontSize,
                                                    height: 1.4))),
                                      for (var i = 0; i < visible; i++)
                                        widget.rowBuilder(i),
                                      if (remaining > 0)
                                        InkWell(
                                            customBorder:
                                                AppTokens.controlShape,
                                            onTap: () =>
                                                setState(() => _all = !_all),
                                            child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 6),
                                                child: Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    children: [
                                                      Flexible(
                                                          child: Text(
                                                              _all
                                                                  ? '收起'
                                                                  : '展开剩余 $remaining 首',
                                                              style: TextStyle(
                                                                  fontSize: 11,
                                                                  color: context
                                                                      .cardMuted))),
                                                      const SizedBox(width: 2),
                                                      Icon(
                                                          _all
                                                              ? Icons
                                                                  .expand_less
                                                              : Icons
                                                                  .expand_more,
                                                          size: 15,
                                                          color:
                                                              context.cardMuted)
                                                    ])))
                                    ])),
                    ]))));
  }
}

/// 本地重算与 Otogame 共用的 B50 评级卡，沿用 App 的切角 + 电路纹理卡片。
class B50RatingCard extends StatelessWidget {
  const B50RatingCard({
    super.key,
    required this.player,
    required this.rating,
    required this.onPoster,
    this.note,
  });

  final String player;
  final String rating;
  final VoidCallback onPoster;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final value = Text(
      rating,
      style: TextStyle(
        fontSize: 40,
        fontWeight: FontWeight.w700,
        color: context.cardInk,
      ),
    );
    final label = Text(
      'Rating',
      style: TextStyle(fontSize: 13, color: context.cardMuted),
    );
    return Chamfer(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  player,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.cardMuted,
                  ),
                ),
              ),
              // 分享图入口放这里：算完 rating 才有意义，卡片右上角离数字最近。
              IconButton(
                key: const ValueKey('b50-poster-button'),
                onPressed: () {
                  if (ModalRoute.isCurrentOf(context) != false) onPoster();
                },
                tooltip: '生成分享图',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                icon: Icon(
                  Icons.image_outlined,
                  size: 19,
                  color: context.cardMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          // 2 倍字号下 40pt 数字 + 「Rating」在 320 宽里溢出 313px；
          // 窄屏大字改成上下两行，常规宽度仍是原来的 baseline 同行。
          if (b50StackedNarrow(context))
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [value, label],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: value)),
                const SizedBox(width: 10),
                label
              ],
            ),
          if (note != null && note!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              note!,
              style: TextStyle(fontSize: 12, color: context.cardMuted),
            ),
          ],
        ],
      ),
    );
  }
}
