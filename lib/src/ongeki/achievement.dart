import 'package:material_ui/material_ui.dart';
import '../domain.dart';
import '../theme.dart';
import 'chart_performance.dart';
import 'music_db.dart' show lunaticDiff;
import 'player_binding.dart';
import 'rating.dart';
import 'release_logo.dart';
import 'public_song_id.dart';
import 'source_switch_ui.dart';

const _tabs = ['评级', '标记', '白金分'];
const _filters = ['全部', '未达成', '已达成'];
const _targets = [
  ['S', 'SS', 'SSS', 'SSS+'],
  ['FB', 'FC', 'AB', 'AB+'],
  ['★1', '★2', '★3', '★4', '★5', '★6']
];
final _floors = {for (final (n, label) in rankBorders) label: n};

class _Progress {
  int score = 0, stars = 0;
  bool fc = false, fb = false, ab = false;
  bool get plateDone => ab && fb;
  bool hit(int tab, int i) => switch (tab) {
        0 => score >= _floors[_targets[0][i]]!,
        1 => [fb, fc || ab, ab, ab && score >= ongekiMaxScore][i],
        _ => stars >= i + 1
      };
}

final _empty = _Progress();
final _indexes = Expando<Map<(int, int), _Progress>>();
Map<(int, int), _Progress> _index(PlayerBindingSnapshot source) {
  final result = <(int, int), _Progress>{};
  void add(int? id, int diff, int? score, int? stars,
      {bool? fc, bool? ab, bool? fb}) {
    if (id == null) return;
    final v = result[(id, diff)] ??= _Progress();
    if (score != null && score > v.score) v.score = score;
    if (stars != null && stars <= 6 && stars > v.stars) v.stars = stars;
    v.fc |= fc == true;
    v.fb |= fb == true;
    v.ab |= ab == true;
  }

  for (final r in source.records) {
    add(r.musicId, r.diff, r.score > r.bestScore ? r.score : r.bestScore,
        r.stars,
        fc: r.fc, ab: r.ab, fb: r.fb);
  }
  if (source.machineBase case final base?) {
    for (final list in [base.best, base.newBest, base.platinum]) {
      for (final e in list) {
        add(e.musicId, e.diff, e.score, e.stars);
      }
    }
  }
  if (source.otogame case final data?) {
    for (final frame in data.frames) {
      for (final e in frame.entries.followedBy(frame.candidates)) {
        add(e.musicId, e.difficulty, e.score, e.stars,
            fc: e.fc, ab: e.ab, fb: e.fb);
      }
    }
  }
  return result;
}

_Progress _progress(PlayerBindingSnapshot? source, int? id, int diff) {
  if (source == null || id == null) return _empty;
  final index = _indexes[source] ??= _index(source);
  return index[(id, diff == 4 ? lunaticDiff : diff)] ?? _empty;
}

typedef _Entry = ({Song song, Chart chart, int? id, _Progress flags});

class AchievementScreen extends StatefulWidget {
  const AchievementScreen(
      {super.key,
      required this.dataset,
      required this.jacket,
      required this.onOpen});
  final Dataset dataset;
  final Widget Function(Song, double) jacket;
  final void Function(Song, Chart, int?) onOpen;
  @override
  State<AchievementScreen> createState() => _AchievementState();
}

// wikiwiki.jp/gameongeki/スペシャルプレート欲しい人向け, 称号一覧
const specialPlates = {
  '爽撃': 'Re:Fresh',
  '想撃': 'bright MEMORY Act.3',
  '閃撃': 'bright MEMORY Act.2',
  '耀撃': 'bright MEMORY Act.1',
  '輝撃': 'bright',
  '皇撃': 'RED Plus',
  '赤撃': 'RED',
  '波撃': 'SUMMER Plus',
  '夏撃': 'SUMMER',
  '進撃': 'ONGEKI Plus',
  '桜撃': 'ONGEKI'
};
String _level(Chart c) => c.levelLabel ?? c.level.toString();

class _AchievementState extends State<AchievementScreen> {
  final store = PlayerBindingStore.instance;
  late final List<String> releases;
  static const categories = ['姓名牌', '版本', '难度', '角色'];
  static const all = '全部谱面';
  int mode = 1, tab = 0, filter = 0;
  final _selected = [2, 0, 4];
  int get goal => _selected[tab];
  List<String> get goals => _targets[tab];
  String asset(int i) => switch (tab) {
        0 => chartRankAsset(goals[i]),
        1 => chartBadgeAsset(goals[i]),
        _ => '$chartAssetRoot/UI_CMN_Platinum_Star_${i + 1}.png'
      };
  bool _done(_Entry e) => plate ? e.flags.plateDone : e.flags.hit(tab, goal);
  final difficulties = [-1, 3, -1, 3];
  int get diff => difficulties[mode];
  late final List<List<String>> options;
  late final List<String> choices;
  String get target => choices[mode];
  bool get plate => mode == 0;
  List<_Entry> total = [];
  final available = <int>{};
  Future<void> _chooseTarget() async {
    var tab = mode;
    final result = await showAppDialog<(int, String)>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => Dialog(
                backgroundColor: ctx.canvas,
                insetPadding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth: 440,
                        maxHeight: MediaQuery.sizeOf(ctx).height * .72),
                    child: Chamfer(
                        padding: const EdgeInsets.all(12),
                        child: Material(
                            type: MaterialType.transparency,
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(children: [
                                    for (var i = 0; i < 4; i++)
                                      Expanded(
                                          child: InkWell(
                                              onTap: () =>
                                                  update(() => tab = i),
                                              child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                          vertical: 14,
                                                          horizontal: 4),
                                                  decoration: BoxDecoration(
                                                      border: Border(
                                                          bottom: BorderSide(
                                                              width: 2,
                                                              color: i == tab
                                                                  ? Theme.of(ctx)
                                                                      .colorScheme
                                                                      .primary
                                                                  : Colors
                                                                      .transparent))),
                                                  child: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(categories[i],
                                                          style: TextStyle(fontWeight: FontWeight.bold, color: tab == i ? ctx.cardInk : ctx.cardMuted))))))
                                  ]),
                                  const SizedBox(height: 8),
                                  Flexible(
                                      child: GridView.builder(
                                          key: ValueKey(tab),
                                          shrinkWrap: true,
                                          itemCount: options[tab].length,
                                          gridDelegate:
                                              SliverGridDelegateWithFixedCrossAxisCount(
                                                  crossAxisCount: tab == 2
                                                      ? 4
                                                      : tab == 3
                                                          ? 2
                                                          : 1,
                                                  mainAxisExtent: 48,
                                                  mainAxisSpacing: 4,
                                                  crossAxisSpacing: 4),
                                          itemBuilder: (_, index) {
                                            final value = options[tab][index];
                                            final selected =
                                                choices[tab] == value;
                                            final tag = tab == 0
                                                ? specialPlates[value]
                                                : tab == 1
                                                    ? value
                                                    : null;
                                            final logo = tag == null
                                                ? null
                                                : releaseLogoAsset(tag);
                                            return InkWell(
                                                onTap: () => Navigator.pop(
                                                    ctx, (tab, value)),
                                                child: Container(
                                                    color: selected
                                                        ? Theme.of(ctx)
                                                            .colorScheme
                                                            .primary
                                                            .withValues(
                                                                alpha: .13)
                                                        : ctx.controlSurface,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8),
                                                    child: Row(children: [
                                                      if (logo != null) ...[
                                                        Image.asset(logo,
                                                            width: 48,
                                                            height: 36,
                                                            fit:
                                                                BoxFit.contain),
                                                        const SizedBox(
                                                            width: 10)
                                                      ],
                                                      if (tab == 0) ...[
                                                        Text(value,
                                                            style: const TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold)),
                                                        const SizedBox(
                                                            width: 12)
                                                      ],
                                                      Expanded(
                                                          child: FittedBox(
                                                              fit: BoxFit
                                                                  .scaleDown,
                                                              alignment: tab == 2
                                                                  ? Alignment
                                                                      .center
                                                                  : Alignment
                                                                      .centerLeft,
                                                              child: Text(
                                                                  tab == 0
                                                                      ? tag!
                                                                      : value,
                                                                  style: TextStyle(
                                                                      color: tab ==
                                                                              0
                                                                          ? ctx
                                                                              .cardMuted
                                                                          : ctx
                                                                              .cardInk)))),
                                                      if (selected)
                                                        Icon(
                                                            Icons.check_rounded,
                                                            size: 16,
                                                            color: Theme.of(ctx)
                                                                .colorScheme
                                                                .primary)
                                                    ])));
                                          })),
                                ])))))));
    if (result == null || !mounted) return;
    if (mode != result.$1 || target != result.$2) filter = 0;
    mode = result.$1;
    choices[mode] = result.$2;
    _refresh();
  }

  bool switching = false;
  List<_Entry> rows = [];
  @override
  void initState() {
    super.initState();
    final dates = <String, String>{};
    for (final s in widget.dataset.songs) {
      final tag = s.releaseTag;
      if (tag == null || tag.isEmpty) continue;
      final date = s.dateAdded ?? '';
      if (!dates.containsKey(tag) || date.compareTo(dates[tag]!) > 0) {
        dates[tag] = date;
      }
    }
    releases = dates.keys.toList()
      ..sort((a, b) => dates[b]!.compareTo(dates[a]!));
    releases.add('全部版本');
    final actors = <int, String>{};
    final levels = <String, int>{};
    for (final s in widget.dataset.songs) {
      final id = int.tryParse(s.characterId ?? '') ?? 0;
      if (id >= 1 && id <= 17 && s.character != null) actors[id] = s.character!;
      for (final c in s.playableCharts) {
        final l = _level(c);
        levels[l] = c.level * 2 + (l.endsWith('+') ? 1 : 0);
      }
    }
    options = [
      specialPlates.keys.toList(),
      releases,
      levels.keys.toList()..sort((a, b) => levels[b]!.compareTo(levels[a]!)),
      [for (final key in actors.keys.toList()..sort()) actors[key]!]
    ];
    choices = [for (final list in options) list.firstOrNull ?? ''];
    store.addListener(_refresh);
    _load();
  }

  bool _loading = false;
  String? _warning;
  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _warning = null;
    });
    try {
      await store.load();
    } catch (_) {
      _warning = '成绩读取失败';
    }
    _loading = false;
    _refresh();
  }

  void _message(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  @override
  void dispose() {
    store.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (_loading) return;
    final source = store.value;
    available.clear();
    final next = <_Entry>[];
    for (final s in widget.dataset.songs) {
      if (plate &&
          (s.releaseTag != specialPlates[target] ||
              s.isBonus ||
              (target == '耀撃' &&
                  (s.dateAdded ?? '').compareTo('2022-07-14') > 0))) {
        continue;
      }
      if (mode == 1 && target != '全部版本' && s.releaseTag != target) continue;
      if (mode == 3 && s.character != target) continue;
      final id = publicSongMusicId(s);
      for (final c in s.playableCharts) {
        if (plate && c.difficulty > 3 || mode == 2 && _level(c) != target) {
          continue;
        }
        if (c.difficulty < 0 || c.difficulty >= difficultyNames.length) {
          continue;
        }
        available.add(c.difficulty);
        next.add((
          song: s,
          chart: c,
          id: id,
          flags: _progress(source, id, c.difficulty)
        ));
      }
    }
    if (diff != -1 && !available.contains(diff)) difficulties[mode] = -1;
    next.sort((a, b) => b.chart.levelValue.compareTo(a.chart.levelValue));
    total = next;
    _selectDifficulty();
  }

  final _counts = List<int>.filled(6, 0);
  int passed = 0;
  final groups = <String, List<_Entry>>{};
  void _selectDifficulty() {
    rows = diff < 0
        ? total
        : total.where((e) => e.chart.difficulty == diff).toList();
    passed = plate ? total.where((e) => e.flags.plateDone).length : 0;
    _counts.fillRange(0, goals.length, 0);
    if (!plate) {
      for (final e in rows) {
        for (var i = 0; i < goals.length; i++) {
          if (e.flags.hit(tab, i)) _counts[i]++;
        }
      }
    }
    setState(_group);
  }

  Future<void> _switch() async {
    if (switching || _loading) return;
    setState(() => switching = true);
    try {
      final name = await pickPlayerSource(context);
      if (!mounted || name == null) return;
      await applyPlayerSource(context, name);
    } catch (e) {
      if (mounted) _message('切换数据源失败：$e');
    } finally {
      if (mounted) setState(() => switching = false);
    }
  }

  Future<void> _pick(
      List<String> options, String current, ValueChanged<String> change) async {
    final value = await showAppDialog<String>(
        context: context,
        builder: (ctx) => Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(24),
            child: Chamfer(
                padding: const EdgeInsets.all(12),
                child: ListView(shrinkWrap: true, children: [
                  for (final name in options)
                    Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                            title: Text(name),
                            trailing: name == current
                                ? const Icon(Icons.check_rounded)
                                : null,
                            onTap: () => Navigator.pop(ctx, name)))
                ]))));
    if (value != null && mounted && value != current) {
      final previous = diff;
      change(value);
      if (diff != previous) {
        _selectDifficulty();
      } else {
        setState(_group);
      }
    }
  }

  Widget _select(String text, VoidCallback tap, {Widget? leading}) =>
      FilledButton(
          onPressed: tap,
          style: FilledButton.styleFrom(
              backgroundColor: context.controlSurface,
              foregroundColor: context.cardInk,
              padding: const EdgeInsets.symmetric(horizontal: 8)),
          child: Row(children: [
            if (leading != null) ...[leading, const SizedBox(width: 6)],
            Expanded(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(text))),
            const Icon(Icons.expand_more, size: 18)
          ]));
  Widget _strip(List<String> labels, int current, ValueChanged<int> change) =>
      Material(
          type: MaterialType.transparency,
          child: Row(children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                  child: Semantics(
                      selected: i == current,
                      button: true,
                      child: InkWell(
                          onTap: () => change(i),
                          child: Container(
                              alignment: Alignment.center,
                              constraints: const BoxConstraints(minHeight: 46),
                              decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(
                                          width: 2,
                                          color: i == current
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : Colors.transparent))),
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(labels[i],
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: i == current
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : context.cardMuted)))))))
          ]));
  // https://zh.moegirl.org.cn/音击#登场人物 — character IDs, not table order.
  static const _actors = <int, int>{
    1: 0xff999e,
    2: 0xffea73,
    3: 0x4791ff,
    4: 0x8d5ce0,
    5: 0xff71d9,
    6: 0x50bfa3,
    7: 0xfff2f4,
    8: 0xd169ed,
    9: 0x94f453,
    10: 0xced1d9,
    11: 0x484878,
    12: 0xcc0000,
    13: 0xbaf4ff,
    14: 0xffd427,
    15: 0xffbad4,
    16: 0x4f9bab,
    17: 0x604aa3
  };
  // Accents sampled from the release logos, not official palette specifications.
  static const _versions = <String, int>{
    'ONGEKI': 0xf79ab7,
    'ONGEKI Plus': 0xfaa6c4,
    'SUMMER': 0xfff100,
    'SUMMER Plus': 0xf6db29,
    'RED': 0xff2a00,
    'RED Plus': 0xff4a2e,
    'bright': 0xcfbaff,
    'bright MEMORY Act.1': 0xbdc3fe,
    'bright MEMORY Act.2': 0xafcefe,
    'bright MEMORY Act.3': 0xa4d2ff,
    'Re:Fresh': 0x4bdc6b,
    'Re:Fresh Act.2': 0x61e67d
  };
  Color get _fill {
    final tag = plate
        ? specialPlates[target]
        : mode == 1 && target != '全部版本'
            ? target
            : releases.first;
    final id = int.tryParse(total.firstOrNull?.song.characterId ?? '');
    final rgb = mode == 3 ? _actors[id] : _versions[tag];
    return rgb == null
        ? Theme.of(context).colorScheme.primary
        : Color(0xff000000 | rgb);
  }

  Color get _track => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff414141)
      : const Color(0xffdddddd);
  Widget _metric(int i) {
    final selected = i == goal;
    final n = _counts[i];
    final color = Theme.of(context).colorScheme.primary;
    return Expanded(
        child: Semantics(
            selected: selected,
            button: true,
            child: InkWell(
                customBorder: AppTokens.controlShape,
                onTap: selected
                    ? null
                    : () => setState(() {
                          _selected[tab] = i;
                          _group();
                        }),
                child: Container(
                    padding: const EdgeInsets.all(9),
                    color: Colors.transparent,
                    child: Column(children: [
                      Row(children: [
                        if (tab != 2)
                          Image.asset(asset(i),
                              width: 32, height: 30, fit: BoxFit.contain),
                        const SizedBox(width: 5),
                        Expanded(
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(goals[i],
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: selected
                                            ? color
                                            : context.cardInk)))),
                        const SizedBox(width: 4),
                        Flexible(
                            flex: 2,
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('$n/${rows.length}',
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: context.cardInk,
                                        fontWeight: FontWeight.w600))))
                      ]),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                          value: rows.isEmpty ? 0 : n / rows.length,
                          minHeight: 4,
                          color: _fill,
                          backgroundColor: _track)
                    ])))));
  }

  Widget _tile(_Entry e) {
    final diff = e.chart.difficulty;
    final state = _done(e);
    final name = plate ? 'AB + FB' : goals[goal];
    return Semantics(
        button: true,
        label: '${e.song.title} $name ${state == true ? '已达成' : '未达成'}',
        child: GestureDetector(
            key: ValueKey('achievement-${e.song.id}-$diff'),
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onOpen(e.song, e.chart, e.id),
            child: Container(
                padding: const EdgeInsets.all(1.5),
                color: difficultyTones[diff],
                child: LayoutBuilder(
                    builder: (ctx, box) =>
                        Stack(fit: StackFit.expand, children: [
                          widget.jacket(e.song, box.maxWidth),
                          if (state == true) ...[
                            const ColoredBox(color: Colors.black45),
                            Center(
                                child: plate
                                    ? Row(children: [
                                        for (final badge in ['AB', 'FB'])
                                          Expanded(
                                              child: Image.asset(
                                                  chartBadgeAsset(badge)))
                                      ])
                                    : Image.asset(asset(goal),
                                        width: box.maxWidth *
                                            (tab == 1 ? 0.7 : 0.88),
                                        fit: BoxFit.contain))
                          ]
                        ])))));
  }

  void _group() {
    groups.clear();
    for (final e in rows) {
      final v = _done(e);
      if (filter != 0 && filter != (v == true ? 2 : 1)) {
        continue;
      }
      (groups[_level(e.chart)] ??= []).add(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final logo = releaseLogoAsset(plate
        ? specialPlates[target]
        : mode == 1
            ? target
            : null);
    final label = diff < 0 ? all : difficultyNames[diff];
    final tone = diff < 0 ? context.cardMuted : difficultyTones[diff];
    return BackSurface(
        child: Scaffold(
            body: Stack(children: [
      const Positioned.fill(child: IgnorePointer(child: MusicBackdrop())),
      SafeArea(
          top: false,
          child: CustomScrollView(key: ObjectKey(store.value), slivers: [
            SliverToBoxAdapter(
                child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        BackSurface.left + BackSurface.diameter + 12,
                        MediaQuery.paddingOf(context).top + BackSurface.top,
                        16,
                        16),
                    child: SizedBox(
                        height: BackSurface.diameter,
                        child: Row(children: [
                          const Expanded(
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text('达成进度',
                                      style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold)))),
                          const SizedBox(width: 8),
                          ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxWidth:
                                      (MediaQuery.sizeOf(context).width * .45)
                                          .clamp(0.0, 168.0)
                                          .toDouble()),
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: PlayerSourceSwitchButton(
                                      switching: switching,
                                      onPressed: _loading ? null : _switch)))
                        ])))),
            if (_loading)
              const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()))
            else ...[
              if (_warning case final warning?)
                SliverToBoxAdapter(
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Chamfer(
                            padding: const EdgeInsets.all(12),
                            child: Row(children: [
                              Expanded(child: Text(warning)),
                              TextButton(
                                  onPressed: _load, child: const Text('重试'))
                            ])))),
              SliverToBoxAdapter(
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(children: [
                        Row(children: [
                          Expanded(
                              flex: 3,
                              child: _select(mode == 2 ? 'Lv. $target' : target,
                                  _chooseTarget,
                                  leading: logo == null
                                      ? null
                                      : Image.asset(logo,
                                          width: 48,
                                          height: 38,
                                          fit: BoxFit.contain))),
                          const SizedBox(width: 8),
                          Expanded(
                              flex: 2,
                              child: _select(
                                  label,
                                  () => _pick([
                                        all,
                                        for (final i
                                            in available.toList()..sort())
                                          difficultyNames[i]
                                      ], label, (v) {
                                        difficulties[mode] =
                                            difficultyNames.indexOf(v);
                                        filter = 0;
                                      }),
                                  leading: Container(
                                      width: 4, height: 20, color: tone)))
                        ]),
                        const SizedBox(height: 12),
                        if (plate)
                          Chamfer(
                              padding: const EdgeInsets.all(16),
                              child: Column(children: [
                                Row(children: [
                                  for (final badge in ['AB', 'FB'])
                                    Image.asset(chartBadgeAsset(badge),
                                        width: 30),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text('$target · 全谱面',
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold)))),
                                  Flexible(
                                      child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child:
                                              Text('$passed/${total.length}')))
                                ]),
                                const SizedBox(height: 10),
                                LinearProgressIndicator(
                                    color: _fill,
                                    backgroundColor: _track,
                                    value: total.isEmpty
                                        ? 0
                                        : passed / total.length)
                              ]))
                        else
                          Chamfer(
                              padding: const EdgeInsets.all(8),
                              child: Material(
                                  type: MaterialType.transparency,
                                  child: Column(children: [
                                    _strip(_tabs, tab, (i) {
                                      if (tab == i) return;
                                      tab = i;
                                      _selectDifficulty();
                                    }),
                                    for (var start in [0, goals.length ~/ 2])
                                      Row(children: [
                                        for (int j = 0;
                                            j < goals.length ~/ 2;
                                            j++)
                                          _metric(start + j)
                                      ])
                                  ]))),
                        const SizedBox(height: 8),
                        _strip(
                            _filters,
                            filter,
                            (i) => setState(() {
                                  filter = i;
                                  _group();
                                })),
                        if (groups.isEmpty)
                          Padding(
                              padding: const EdgeInsets.all(28),
                              child: Text(
                                  rows.isEmpty ? '当前范围暂无谱面' : '没有符合筛选条件的谱面'))
                      ]))),
              for (final g in groups.entries) ...[
                SliverToBoxAdapter(
                    child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        child: Row(children: [
                          Text('Level ${g.key}',
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: context.cardInk)),
                          const SizedBox(width: 8),
                          Expanded(child: Divider(color: tone, thickness: 1)),
                          const SizedBox(width: 8),
                          Text('${g.value.length}',
                              style: TextStyle(color: context.cardMuted))
                        ]))),
                SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 5,
                                mainAxisSpacing: 4,
                                crossAxisSpacing: 4),
                        itemCount: g.value.length,
                        itemBuilder: (_, i) => _tile(g.value[i])))
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 32))
            ]
          ]))
    ])));
  }
}
