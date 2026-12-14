/// 音击（ONGEKI）相关页面；B50 读取共享的玩家资料。
library;

import 'package:material_ui/material_ui.dart';
import 'player_binding.dart';

import '../domain.dart';
import '../score/score_model.dart';
import 'public_demo.dart';
import '../theme.dart';
import 'b50_image_screen.dart';
import 'geki_build.dart';
import 'geki_model.dart';
import 'music_db.dart';
import 'music_ids.dart';
import 'otogame_ui.dart';
import 'progress.dart';
import 'rating.dart';
import 'sdvx_chart.dart';

Future<OngekiMusicDb>? _dbFuture;

/// 定数表只加载一次（501KB，解析大概 60ms）。
Future<OngekiMusicDb> loadOngekiDb() => _dbFuture ??= OngekiMusicDb.loadAsset();

Future<OngekiMusicIds>? _idsFuture;

/// `musicId` 映射表（261KB）同样只加载一次。
Future<OngekiMusicIds> loadOngekiMusicIds() =>
    _idsFuture ??= OngekiMusicIds.loadAsset();

class B50Screen extends StatefulWidget {
  const B50Screen({super.key, this.dataset, this.debugBest});

  final Dataset? dataset;

  /// 只有截图测试用：直接给一份算好的结果，跳过真实查分。
  final GekiBest? debugBest;

  @override
  State<B50Screen> createState() => _B50ScreenState();
}

class _B50ScreenState extends State<B50Screen> {
  Dataset get _library => widget.dataset ?? Dataset(const []);
  final _bindings = PlayerBindingStore.instance;
  int _revision = 0;

  GekiBest? _best;
  String? _error;
  String? _note;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _best = widget.debugBest;
    if (widget.debugBest == null) {
      _bindings.addListener(_bindingChanged);
      _restore();
    }
  }

  Future<void> _restore() async {
    try {
      await _bindings.load();
      if (mounted) await _run();
    } catch (error) {
      if (mounted) setState(() => _error = '玩家资料读取失败：$error');
    }
  }

  void _bindingChanged() {
    if (mounted && widget.debugBest == null) _run();
  }

  @override
  void didUpdateWidget(covariant B50Screen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.debugBest != widget.debugBest) {
      _bindings.removeListener(_bindingChanged);
      _revision++;
      _best = widget.debugBest;
      _loading = false;
      _error = null;
      _note = null;
      if (widget.debugBest == null) {
        _bindings.addListener(_bindingChanged);
        _restore();
      }
    } else if (widget.debugBest == null &&
        oldWidget.dataset != widget.dataset) {
      _run();
    }
  }

  @override
  void dispose() {
    _bindings.removeListener(_bindingChanged);
    _revision++;
    super.dispose();
  }

  /// 生成分享图：页面只负责跳转，渲染/保存/分享都在图页里做。
  void _openPoster(GekiBest best) => Navigator.of(context).push(
        AppRoute(builder: (_) => B50ImageScreen(best: best)),
      );

  Future<void> _run() async {
    final revision = ++_revision;
    final snapshot = _bindings.value;
    setState(() {
      _loading = snapshot != null && snapshot.otogame == null;
      _error = null;
      _best = null;
      _note = null;
    });
    if (snapshot == null || snapshot.otogame != null) return;
    try {
      final db = await loadOngekiDb();
      final ids = await loadOngekiMusicIds();
      final built = buildGekiBest(
        records: snapshot.records,
        dataset: _library,
        db: db,
        musicIds: ids,
        server: snapshot.server,
        player: snapshot.playerName,
        client: snapshot.client,
        shown: snapshot.serverRating,
        hasLampData: snapshot.hasLampData,
        machineBase: snapshot.machineBase,
      );
      if (!mounted || revision != _revision) return;
      setState(() {
        _best = built.best;
        _note = [
          if (snapshot.machineBase != null) 'B50 成员按机台上传的名单',
          if (built.removed > 0) '${built.removed} 张已下架，机台不计分',
          if (built.withoutLamp > 0)
            '服务端没给 FC/AB 标记，${built.withoutLamp} 张谱的 rate 会偏低',
          if (built.unmatched > 0) '${built.unmatched} 首连曲名都查不到',
          if (built.withoutConst > 0)
            '${built.withoutConst} 张谱没有定数（多半是 LUNATIC 0），不计分',
          if (built.best.plat50.isNotEmpty &&
              built.best.plat50.every((c) => c.stars == 0))
            '这台服没回白金分，P 分框按 0 星算',
        ].join(' · ');
      });
    } catch (error) {
      if (!mounted || revision != _revision) return;
      setState(() => _error = '本机计算失败：$error');
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.debugBest == null ? _bindings.value : null;
    if (snapshot != null && snapshot.otogame != null) {
      return AppPage(
        title: 'B50',
        child: OtogameBestView(snapshot: snapshot, musicIds: loadOngekiMusicIds()),
      );
    }
    return AppPage(
        title: 'B50',
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          children: [
            if (widget.debugBest == null && _bindings.value == null)
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('还没有成绩。可加载本地合成示例。'),
                TextButton(
                  onPressed: () => showPublicDemo(context),
                  child: const Text('加载合成示例'),
                ),
              ])
            else if (widget.debugBest == null)
              Text('${_bindings.value!.server} · 本机重算，不会重新请求成绩',
                  style: TextStyle(color: context.cardMuted, fontSize: 12)),
            if (_loading) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(minHeight: 2),
            ],
            if (_error != null) _errorCard(context, _error!),
            if (_best != null) ...[
              const SizedBox(height: 18),
              _ratingCard(context, _best!),
              if (_note != null && _note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _note!,
                    style: TextStyle(fontSize: 12, color: context.cardMuted),
                  ),
                ),
              const SizedBox(height: 14),
              _FrameSection(
                title: '新曲 10',
                charts: _best!.new10,
                stat: _best!.frameStats()['new']!,
              ),
              _FrameSection(
                title: '旧曲 50',
                charts: _best!.best50,
                stat: _best!.frameStats()['best']!,
                limit: 20,
              ),
              _FrameSection(
                title: 'P 分 50',
                charts: _best!.plat50,
                stat: _best!.frameStats()['plat']!,
                platinum: true,
                limit: 20,
              ),
            ],
          ],
        ),
      );
  }

  Widget _errorCard(BuildContext context, String message) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0x22FF4D4F),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          message,
          style: const TextStyle(fontSize: 13, color: Color(0xFFD4380D)),
        ),
      );

  Widget _ratingCard(BuildContext context, GekiBest best) {
    final calc = best.calc;
    final shown = best.shown;
    final delta = best.delta;
    // 服务端给了就以它为准 —— 那是游戏客户端自己算的，本机只是重算参考。
    final headline = shown ?? calc;
    final note = [
      best.versionLabel,
      if (shown != null && calc != null && delta != null && delta != 0)
        '本机重算 ${formatRating(calc)}（${delta > 0 ? '+' : '-'}${formatRating(delta.abs())}）'
      else if (shown != null && calc != null)
        '本机重算一致'
      else if (shown == null)
        '本机重算',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: context.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  best.player.isEmpty ? '（未命名）' : best.player,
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
                onPressed: () => _openPoster(best),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                headline == null ? '—' : formatRating(headline),
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  color: context.cardInk,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Rating',
                style: TextStyle(fontSize: 13, color: context.cardMuted),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            note,
            style: TextStyle(fontSize: 12, color: context.cardMuted),
          ),
        ],
      ),
    );
  }
}

class _FrameSection extends StatefulWidget {
  const _FrameSection({
    required this.title,
    required this.charts,
    required this.stat,
    this.platinum = false,
    this.limit,
  });

  final String title;
  final List<GekiChart> charts;
  final FrameStat stat;
  final bool platinum;
  final int? limit;

  @override
  State<_FrameSection> createState() => _FrameSectionState();
}

class _FrameSectionState extends State<_FrameSection> {
  bool _open = true;

  /// 段名写着「50」，就必须能看到 50 首。默认只铺前 [widget.limit] 行免得
  /// 一张卡片太长，尾部给一行可点的「展开剩余 N 首」，点开后原地补齐——
  /// 以前这里是一行不可点的静态文字，等于把后半段藏死了。
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    if (widget.charts.isEmpty) return const SizedBox.shrink();
    final stat = widget.stat;
    final limit = widget.limit;
    final hidden = limit == null || _showAll ? 0 : widget.charts.length - limit;
    final visible = !_open
        ? const <GekiChart>[]
        : (hidden <= 0 ? widget.charts : widget.charts.take(limit!).toList());

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      decoration: BoxDecoration(
        color: context.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: context.cardInk,
                  ),
                ),
                const Spacer(),
                Text(
                  stat.count == 0
                      ? ''
                      // 框满 50 张时「均」与「贡献」数值相同，只留一个免得重读。
                      : (stat.average == stat.contrib
                          ? '均 ${formatRating(stat.average)}'
                          : '均 ${formatRating(stat.average)}'
                              ' · +${formatRating(stat.contrib)}'),
                  style: TextStyle(fontSize: 12, color: context.cardMuted),
                ),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: context.cardMuted,
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < visible.length; i++)
            _chartRow(context, i, visible[i]),
          if (_open &&
              widget.limit != null &&
              widget.charts.length > widget.limit!)
            InkWell(
              onTap: () => setState(() => _showAll = !_showAll),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _showAll
                          ? '收起'
                          : '展开剩余 ${widget.charts.length - widget.limit!} 首',
                      style: TextStyle(fontSize: 11, color: context.cardMuted),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      _showAll ? Icons.expand_less : Icons.expand_more,
                      size: 15,
                      color: context.cardMuted,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chartRow(BuildContext context, int index, GekiChart chart) {
    final value = chart.valueFor(platinumFrame: widget.platinum);
    final constText =
        chart.constValue == null ? '?' : formatConst(chart.constValue!);
    final tail = widget.platinum
        ? '★${chart.stars.clamp(0, 5)}'
        : '${formatScore(chart.score)}${chart.lamp.isEmpty ? '' : ' ${chart.lamp}'}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(
              '${index + 1}',
              style: TextStyle(fontSize: 12, color: context.cardMuted),
            ),
          ),
          Expanded(
            child: Text(
              chart.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: context.cardInk),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${chart.diffName} $constText',
            style: TextStyle(fontSize: 11, color: context.cardMuted),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 84,
            child: Text(
              tail,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, color: context.cardMuted),
            ),
          ),
          SizedBox(
            width: 58,
            child: Text(
              value == null ? '—' : formatRating(value),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.cardInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ChartBrowserScreen extends StatefulWidget {
  const ChartBrowserScreen({super.key, this.dataset});

  final Dataset? dataset;

  @override
  State<ChartBrowserScreen> createState() => _ChartBrowserScreenState();
}

class _ChartBrowserScreenState extends State<ChartBrowserScreen> {
  Dataset get _library => widget.dataset ?? Dataset(const []);
  final _query = TextEditingController();
  List<Song> _results = const [];

  @override
  void initState() {
    super.initState();
    _results = _library.songs.take(20).toList();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search(String raw) {
    final key = ongekiNorm(raw);
    setState(() {
      _results = key.isEmpty
          ? _library.songs.take(20).toList()
          : _library.songs
              .where((s) => ongekiNorm(s.title).contains(key))
              .take(40)
              .toList();
    });
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: '谱面',
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _query,
                onChanged: _search,
                decoration: const InputDecoration(
                  hintText: '曲名',
                  prefixIcon: Icon(Icons.search, size: 20),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                itemCount: _results.length,
                itemBuilder: (context, index) {
                  final song = _results[index];
                  final links = [
                    for (final chart in song.charts)
                      if (chart.chartLink != null) chart,
                  ];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: context.cardInk,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final chart in links)
                              ActionChip(
                                label: Text(
                                  ongekiDiffShort[chart.difficulty.clamp(0, 4)],
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onPressed: () => Navigator.of(context).push(
                                  AppRoute(
                                    builder: (_) => ChartViewScreen(
                                      title: song.title,
                                      layers: chartLayersFor(chart.chartLink),
                                      label: ongekiDiffShort[
                                          chart.difficulty.clamp(0, 4)],
                                    ),
                                  ),
                                ),
                              ),
                            if (links.isEmpty)
                              Text(
                                '暂无谱面',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: context.cardMuted,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
}

class ChartViewScreen extends StatelessWidget {
  const ChartViewScreen({
    super.key,
    required this.title,
    required this.layers,
    required this.label,
  });

  final String title;
  final ChartLayers? layers;
  final String label;

  @override
  Widget build(BuildContext context) {
    final value = layers;
    return AppPage(
      title: '$title · $label',
      child: value == null
          ? Center(
              child: Text(
                '这首没有谱面图',
                style: TextStyle(color: context.cardMuted),
              ),
            )
          : InteractiveViewer(
              minScale: 0.2,
              maxScale: 6,
              // 三层图尺寸一致，Stack 按第一层撑开即可，不强制长宽比 ——
              // sdvx.in 的谱面是竖长条，写死比例会把音符压扁。
              child: Center(
                child: SizedBox(
                  width: 520,
                  child: Stack(
                    children: [
                      for (final url in value.stacked)
                        Image.network(
                          url,
                          width: 520,
                          fit: BoxFit.fitWidth,
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                                  ? child
                                  : SizedBox(
                                      height: 120,
                                      child: Center(
                                        child: SizedBox(
                                          width: 26,
                                          height: 26,
                                          child: CircularProgressIndicator(
                                            value: progress
                                                        .expectedTotalBytes ==
                                                    null
                                                ? null
                                                : progress
                                                        .cumulativeBytesLoaded /
                                                    progress
                                                        .expectedTotalBytes!,
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      ),
                                    ),
                          errorBuilder: (context, error, stack) => SizedBox(
                            height: 120,
                            child: Center(
                              child: Text('谱面图加载失败，请检查网络后重试',
                                  style: TextStyle(color: context.cardMuted)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key, this.debugReport});

  /// 只有截图测试用：直接给一份统计好的报告，跳过联网。
  final ProgressReport? debugReport;

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  Future<ProgressReport>? _future;

  @override
  void initState() {
    super.initState();
    _future = widget.debugReport == null
        ? _load()
        : Future<ProgressReport>.value(widget.debugReport);
  }

  Future<ProgressReport> _load() async {
    final db = await loadOngekiDb();
    return fetchOngekiProgress(db: db);
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: '版本进度',
        child: FutureBuilder<ProgressReport>(
          future: _future,
          builder: (context, state) {
            if (state.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final report = state.data;
            if (report == null || state.hasError) {
              return Center(
                child: Text(
                  '拿不到曲目表（${state.error ?? '未知错误'}）',
                  style: TextStyle(color: context.cardMuted),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.card,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        report.current.isEmpty ? '版本未知' : report.current,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: context.cardInk,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '曲目表 ${report.catalogSongs} 首 · ${report.source}',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.cardMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        report.constTable == 0
                            ? '定数表未加载'
                            : '定数表覆盖到 ${report.constTable ~/ 100}.'
                                '${(report.constTable % 100).toString().padLeft(2, '0')}'
                                '（${report.constSnapshot}）',
                        style: TextStyle(
                          fontSize: 12,
                          color: report.lagging
                              ? const Color(0xFFD4380D)
                              : context.cardMuted,
                        ),
                      ),
                      if (report.lagging)
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text(
                            '曲目表已经比定数表新，新曲的 rate 会缺定数',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFFD4380D),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                for (final row in report.rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 20,
                          child: row.isCurrent
                              ? const Icon(
                                  Icons.circle,
                                  size: 8,
                                  color: AppPalette.magenta,
                                )
                              : null,
                        ),
                        Expanded(
                          child: Text(
                            row.name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: row.isCurrent
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: context.cardInk,
                            ),
                          ),
                        ),
                        Text(
                          '${row.songs} 首',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.cardMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      );
}
