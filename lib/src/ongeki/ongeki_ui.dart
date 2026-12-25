/// 音击（ONGEKI）相关页面；B50 读取共享的玩家资料。
library;

import 'package:material_ui/material_ui.dart';
import 'player_binding.dart';

import '../domain.dart';
import '../score/score_model.dart';
import '../theme.dart';
import 'b50_image_screen.dart';
import 'b50_widgets.dart';
import 'geki_build.dart';
import 'geki_model.dart';
import 'music_db.dart';
import 'music_ids.dart';
import 'public_demo.dart';
import 'public_song_id.dart';
import 'otogame_ui.dart';
import 'progress.dart';
import 'rating.dart';
import 'sdvx_chart.dart';
import 'source_switch_ui.dart';

Future<OngekiMusicDb>? _dbFuture;

/// 框满 50 张时「均」与「贡献」数值相同，只留一个免得重读。
String _frameStatText(FrameStat stat) => stat.count == 0
    ? ''
    : (stat.average == stat.contrib
        ? '均 ${formatRating(stat.average)}'
        : '均 ${formatRating(stat.average)} · +${formatRating(stat.contrib)}');

/// 定数表只加载一次（501KB，解析大概 60ms）。
Future<OngekiMusicDb> loadOngekiDb() => _dbFuture ??=
        OngekiMusicDb.loadAsset().catchError((Object error, StackTrace stack) {
      _dbFuture = null;
      Error.throwWithStackTrace(error, stack);
    });

Future<OngekiMusicIds>? _idsFuture;

/// `musicId` 映射表（261KB）同样只加载一次。
Future<OngekiMusicIds> loadOngekiMusicIds() => _idsFuture ??=
        OngekiMusicIds.loadAsset().catchError((Object error, StackTrace stack) {
      _idsFuture = null;
      _idsOrNullFuture = null;
      Error.throwWithStackTrace(error, stack);
    });

Future<OngekiMusicIds?>? _idsOrNullFuture;

/// 同 [loadOngekiMusicIds]，加载失败按「没有编号表」处理。只用于运行时反查，
/// 不能因为表读不到就让详情页/谱面页整页报错。
Future<OngekiMusicIds?> loadOngekiMusicIdsOrNull() =>
    _idsOrNullFuture ??= loadOngekiMusicIds()
        .then<OngekiMusicIds?>((ids) => ids, onError: (Object _) => null);

class B50Screen extends StatefulWidget {
  const B50Screen({super.key, this.dataset, this.debugBest, this.onOpenChart});

  final Dataset? dataset;
  final Future<void> Function(BuildContext, Song, Chart, int)? onOpenChart;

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
  bool _switchingSource = false;

  Future<void> _chooseSource() async {
    if (_switchingSource || _openingChart) return;
    setState(() => _switchingSource = true);
    try {
      final server = await pickPlayerSource(context);
      if (server == null || !mounted) return;
      await applyPlayerSource(context, server);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('切换数据源失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _switchingSource = false);
    }
  }

  Widget _sourceAction(BuildContext context) => PlayerSourceSwitchButton(
        key: const ValueKey('b50-switch-source'),
        switching: _switchingSource,
        onPressed: _chooseSource,
      );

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
    final revision = _revision;
    try {
      await _bindings.load();
      if (mounted && revision == _revision) await _run();
    } catch (error) {
      if (mounted && revision == _revision) {
        setState(() => _error = '玩家资料读取失败：$error');
      }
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

  bool _openingChart = false;

  Future<void> _openChart(int musicId, int difficulty, String title) async {
    final open = widget.onOpenChart;
    if (open == null || _openingChart || _switchingSource) return;
    final revision = _revision;
    final chartDifficulty = difficulty == lunaticDiff ? 4 : difficulty;
    _openingChart = true;
    try {
      if (!mounted ||
          revision != _revision ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      final songs = _library.songs;
      final key = title.trim();
      final candidates = songs
          .where((song) =>
              publicSongMusicId(song) == musicId ||
              (key.isNotEmpty && song.title == key))
          .toList();
      if (candidates.length == 1) {
        final song = candidates.single;
        final charts = song.playableCharts
            .where((chart) => chart.difficulty == chartDifficulty);
        if (charts.length == 1) {
          ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
          await open(context, song, charts.single, musicId);
          return;
        }
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('当前曲库找不到对应谱面')),
      );
    } finally {
      _openingChart = false;
    }
  }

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
      if (!mounted || revision != _revision) return;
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
        action: _sourceAction(context),
        child: OtogameBestView(
          snapshot: snapshot,
          musicIds: loadOngekiMusicIds(),
        ),
      );
    }
    final stats = _best?.frameStats();
    return AppPage(
      title: 'B50',
      action: _sourceAction(context),
      child: ListView(
        key: ObjectKey(snapshot ?? widget.debugBest),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          if (widget.debugBest == null && _bindings.value == null)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('还没有成绩。可加载本地合成示例。'),
              TextButton(
                onPressed: () => showPublicDemo(context),
                child: const Text('加载合成示例'),
              ),
            ]),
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
              stat: stats!['new']!,
              onOpenChart: widget.onOpenChart == null ? null : _openChart,
            ),
            _FrameSection(
              title: '旧曲 50',
              charts: _best!.best50,
              stat: stats['best']!,
              onOpenChart: widget.onOpenChart == null ? null : _openChart,
              limit: 20,
            ),
            _FrameSection(
              title: 'P 分 50',
              charts: _best!.plat50,
              stat: stats['plat']!,
              onOpenChart: widget.onOpenChart == null ? null : _openChart,
              platinum: true,
              limit: 20,
            ),
          ],
        ],
      ),
    );
  }

  Widget _errorCard(BuildContext context, String message) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Chamfer(
          padding: const EdgeInsets.all(12),
          child: Text(message,
              style: const TextStyle(fontSize: 13, color: AppPalette.danger))));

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
      else if (shown == null)
        '本机重算',
    ].join(' · ');
    return B50RatingCard(
      player: best.player.isEmpty ? '（未命名）' : best.player,
      rating: headline == null ? '—' : formatRating(headline),
      note: note,
      onPoster: () => _openPoster(best),
    );
  }
}

class _FrameSection extends StatelessWidget {
  const _FrameSection({
    required this.title,
    required this.charts,
    required this.stat,
    this.onOpenChart,
    this.platinum = false,
    this.limit,
  });

  final String title;
  final List<GekiChart> charts;
  final void Function(int, int, String)? onOpenChart;
  final FrameStat stat;
  final bool platinum;
  final int? limit;

  @override
  Widget build(BuildContext context) => charts.isEmpty
      ? const SizedBox.shrink()
      : B50Frame(
          key: ValueKey(title),
          title: title,
          stat: _frameStatText(stat),
          count: charts.length,
          initiallyOpen: true,
          limit: limit,
          rowBuilder: (i) => _chartRow(charts[i]),
        );

  Widget _chartRow(GekiChart chart) => B50ScoreRow(
        title: chart.title,
        difficulty: chart.diff,
        rating: chart.valueFor(platinumFrame: platinum),
        onTap: onOpenChart == null
            ? null
            : () => onOpenChart!(chart.musicId, chart.diff, chart.title),
        details: [
          if (platinum) ...[
            if (chart.platinum > 0) '白金分 ${formatScore(chart.platinum)}',
            '${chart.stars.clamp(0, 5)} 星',
          ] else
            formatScore(chart.score),
          if (chart.lamp.isNotEmpty) chart.lamp,
        ],
      );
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
              final failed = _future;
              return Center(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Chamfer(
                          padding: const EdgeInsets.all(16),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text('曲目表读取失败，请检查网络后重试',
                                style: TextStyle(color: context.cardMuted)),
                            TextButton(
                                onPressed: () {
                                  if (_future == failed) {
                                    setState(() => _future = _load());
                                  }
                                },
                                child: const Text('重试'))
                          ]))));
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              itemCount: report.rows.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Chamfer(
                    padding: const EdgeInsets.all(16),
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
                  );
                }
                if (index == 1) return const SizedBox(height: 14);
                final row = report.rows[index - 2];
                return Padding(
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
                );
              },
            );
          },
        ),
      );
}
