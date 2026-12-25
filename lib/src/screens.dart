import 'package:fluid_glass/fluid_glass.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'bottom_bar.dart';
import 'domain.dart';
import 'ongeki/bp_rank.dart';
import 'ongeki/player_binding.dart';
import 'ongeki/player_card.dart';
import 'ongeki/player_appearance.dart';
import 'ongeki/player_appearance_editor.dart';
import 'ongeki/source_switch_ui.dart';
import 'ongeki/rating.dart';
import 'theme.dart';
import 'version.dart';

/// 字体许可全文：第三方声明 + Josefin Sans 的 OFL 1.1 全文拼接。
/// 真机从随包 assets 读；测试注入假实现（rootBundle 在 flutter_test 里
/// 有顺序依赖，同一文件连跑多个用例第二个起不再推进，别直接在测试里读）。
Future<String> loadFontLicenseText() async {
  final notices = await rootBundle.loadString(
    'assets/fonts/THIRD-PARTY-NOTICES.txt',
  );
  final ofl = await rootBundle.loadString(
    'assets/fonts/LICENSE-JosefinSans.txt',
  );
  final mplus = await rootBundle.loadString('assets/fonts/LICENSE-MPLUS1p.txt');
  return '$notices\n\n$ofl\n\n$mplus';
}

class FilterSheet extends StatefulWidget {
  const FilterSheet({
    super.key,
    required this.initial,
    required this.genres,
    required this.characters,
    required this.releases,
  });
  final SongFilters initial;
  final List<String> genres, characters, releases;
  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late Set<String> genres, characters, releases;
  @override
  void initState() {
    super.initState();
    genres = {...widget.initial.genres};
    characters = {...widget.initial.characters};
    releases = {...widget.initial.releaseTags};
  }

  void _toggle(Set<String> set, String value) =>
      setState(() => set.contains(value) ? set.remove(value) : set.add(value));

  Widget _group(String title, List<String> values, Set<String> selected) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionTitle(title),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final value in values)
                FilterChip(
                  // 选中只变底色，不加对勾（2026-11-29 用户要求）。
                  showCheckmark: false,
                  // 显式给标签定色：只靠 chipTheme 时浅色主题会拿到白色文字，
                  // 白底白字等于整组筛选项「消失」（见 chamfer/light 回归用例）。
                  label: Text(
                    value,
                    style: TextStyle(
                        color: selected.contains(value)
                            ? Colors.white
                            : context.cardInk),
                  ),
                  selected: selected.contains(value),
                  onSelected: (_) => _toggle(selected, value),
                ),
            ],
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Container(
          height: MediaQuery.sizeOf(context).height * .82,
          decoration: BoxDecoration(
            color: context.canvas,
            border: const Border(
                top: BorderSide(color: AppPalette.magenta, width: 4)),
            image: DecorationImage(
                image: const AssetImage('assets/tex/bg_mesh.webp'),
                opacity: context.meshOpacity,
                repeat: ImageRepeat.repeat),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '筛选曲目',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        genres.clear();
                        characters.clear();
                        releases.clear();
                      }),
                      child: const Text('全部清除'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  children: [
                    _group('分类', widget.genres, genres),
                    _group('角色', widget.characters, characters),
                    _group('版本', widget.releases, releases),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      SongFilters(
                        genres: genres,
                        characters: characters,
                        releaseTags: releases,
                        rows: widget.initial.rows,
                      ),
                    ),
                    child: Text(
                      '应用筛选（${genres.length + characters.length + releases.length}）',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.scheme,
    required this.onChange,
    this.themeMode = ThemeMode.system,
    this.onThemeMode,
    this.dataSection,
    this.menuAction,
  });
  final VoidCallback? menuAction;
  final String scheme;
  final Future<void> Function(String) onChange;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeMode;
  final Widget? dataSection;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String scheme;
  late ThemeMode themeMode;
  @override
  void initState() {
    super.initState();
    scheme = widget.scheme;
    themeMode = widget.themeMode;
  }

  bool _saving = false;
  String? _saveError;

  @override
  void didUpdateWidget(SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scheme != widget.scheme) scheme = widget.scheme;
    if (oldWidget.themeMode != widget.themeMode) themeMode = widget.themeMode;
  }

  Future<void> _change({String? font, ThemeMode? mode}) async {
    if (_saving ||
        (font == null && mode == null) ||
        font == scheme ||
        mode == themeMode) {
      return;
    }
    final previous = (scheme, themeMode);
    setState(() {
      _saving = true;
      _saveError = null;
      scheme = font ?? scheme;
      themeMode = mode ?? themeMode;
    });
    try {
      if (font != null) {
        await widget.onChange(font);
      } else if (mode != null) {
        await widget.onThemeMode?.call(mode);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (font != null) scheme = previous.$1;
        if (mode != null) themeMode = previous.$2;
        _saveError = '设置保存失败，请重新选择。';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const choices = <String, String>{
      'official': '官方混排',
      'classic': '旧版游戏圆体 · 系统界面字',
      'system': '全部系统字体',
    };
    const descriptions = <String, String>{
      'official': '拉丁与数字用 Josefin Sans，日文用 M PLUS 1p，其余使用系统字体。',
      'classic': '曲目内容与数字保留原字体，界面文案使用系统字体。',
      'system': '不使用随包字体，统一交给系统渲染。',
    };
    return AppPage(
      title: '设置',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Chamfer(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Material(
              type: MaterialType.transparency,
              child: RadioGroup<ThemeMode>(
                groupValue: themeMode,
                onChanged: (value) => _change(mode: value),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AppSectionTitle('主题模式'),
                      for (final mode in [
                        ThemeMode.light,
                        ThemeMode.dark,
                        ThemeMode.system
                      ])
                        RadioListTile<ThemeMode>(
                          value: mode,
                          enabled: !_saving,
                          activeColor: AppPalette.magenta,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 8),
                          title: Text(
                              switch (mode) {
                                ThemeMode.light => '浅色',
                                ThemeMode.dark => '深色',
                                ThemeMode.system => '跟随系统',
                              },
                              style: TextStyle(color: context.cardInk)),
                        ),
                      Text('手动选择立即生效并自动保存，不依赖系统配色。',
                          style: TextStyle(color: context.cardMuted)),
                    ]),
              ),
            ),
          ),
          if (_saving) const LinearProgressIndicator(semanticsLabel: '正在保存设置'),
          if (_saveError != null)
            Semantics(
                liveRegion: true,
                child: Text(_saveError!,
                    style: const TextStyle(color: AppPalette.danger))),
          const SizedBox(height: 16),
          // 统一卡片表面：白色 / 半透明深灰基底，电路在卡片内。
          Chamfer(
            fill: AppPalette.card,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppSectionTitle('字体方案'),
                Text(
                  '切换后立即生效并自动保存。',
                  style: TextStyle(color: context.cardMuted),
                ),
                const SizedBox(height: 12),
                // Flutter 3.32 起 Radio 的 groupValue/onChanged 被废弃，改由祖先
                // RadioGroup 统一持有。写成祖先而不是逐项传参，切换时也不会有一帧
                // 出现「两个都被选中」的中间态。
                // ListTile 的水波纹要画在最近的 Material 上；卡片本身是带底色的
                // DecoratedBox，夹在中间时 Flutter 会断言「背景或水波纹可能看不见」。
                // 透明 Material 承住水波纹，卡片的底色照旧由 Chamfer 提供。
                Material(
                  type: MaterialType.transparency,
                  child: RadioGroup<String>(
                    groupValue: scheme,
                    onChanged: (value) => _change(font: value),
                    child: Column(
                      children: [
                        for (final entry in choices.entries)
                          RadioListTile<String>(
                            enabled: !_saving,
                            value: entry.key,
                            // 卡片是深色底，文字颜色必须显式给 —— 默认的正文色
                            // 是给白底页面的黑字，放进卡片就看不见了。
                            title: Text(
                              entry.value,
                              style: TextStyle(
                                color: context.cardInk,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              descriptions[entry.key]!,
                              style: TextStyle(color: context.cardMuted),
                            ),
                            activeColor: AppPalette.magenta,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '字体文件随安装包分发；切换字体方案不会改变曲库数据。',
                  style: TextStyle(
                    color: context.cardFaint,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (widget.dataSection != null) ...[
            const SizedBox(height: 16),
            widget.dataSection!,
          ],
          // 2026-12-13 用户要求删掉设置页的「预览」卡：设置页不再自带示例排版，
          // 字体方案只留选项本身与上面那句说明。
        ],
      ),
    );
  }
}

class ToolsPlaceholderScreen extends StatelessWidget {
  const ToolsPlaceholderScreen(
      {super.key, required this.onB50, this.onAchievement});
  final VoidCallback? onAchievement;

  final VoidCallback onB50;

  @override
  Widget build(BuildContext context) => _PlaceholderPage(
        tab: AppTab.tools,
        entries: [
          (label: 'B50', icon: Icons.leaderboard_outlined, onTap: onB50),
          if (onAchievement != null)
            (
              label: '达成进度',
              icon: Icons.grid_view_rounded,
              onTap: onAchievement!
            ),
        ],
      );
}

class ProfilePlaceholderScreen extends StatefulWidget {
  const ProfilePlaceholderScreen({
    super.key,
    required this.onBinding,
    required this.onSettings,
    required this.onAbout,
  });

  final VoidCallback onBinding, onSettings, onAbout;

  @override
  State<ProfilePlaceholderScreen> createState() =>
      _ProfilePlaceholderScreenState();
}

class _ProfilePlaceholderScreenState extends State<ProfilePlaceholderScreen> {
  String? _error;
  bool _clearing = false;
  bool _switching = false;
  bool _editing = false;
  bool _loading = true;
  bool _loadFailed = false;
  bool get _busy => _loading || _switching || _clearing || _editing;

  Future<void> _chooseSource() async {
    if (_busy) return;
    setState(() {
      _switching = true;
      _error = null;
    });
    try {
      final server = await pickPlayerSource(context);
      if (!mounted || server == null) return;
      await applyPlayerSource(context, server);
    } catch (error) {
      if (mounted) setState(() => _error = '切换数据源失败：$error');
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await Future.wait([
        PlayerBindingStore.instance.load(),
        PlayerAppearanceStore.instance.load()
      ]);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _error = '读取玩家资料失败：$error';
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editAppearance({bool avatar = false}) async {
    if (_busy) return;
    setState(() => _editing = true);
    try {
      await PlayerAppearanceStore.instance.load();
      if (!mounted) return;
      await showAppDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => PlayerAppearanceEditor(
              store: PlayerAppearanceStore.instance, avatar: avatar));
    } catch (error) {
      if (mounted) setState(() => _error = '读取自定义资料失败：$error');
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _unbind() async {
    if (_busy) return;
    setState(() => _clearing = true);
    try {
      final confirmed = await showAppDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          title: const Text('登出？'),
          content: const Text('仅清除本机的示例资料与成绩快照。'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('登出')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _error = null);
      await PlayerBindingStore.instance.clear();
    } catch (error) {
      if (mounted) setState(() => _error = '登出失败：$error');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  String _rating(Object? value) =>
      value is num ? formatRating(value.toInt()) : '未提供';

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<PlayerBindingSnapshot?>(
        valueListenable: PlayerBindingStore.instance,
        builder: (context, player, _) {
          final profile = player?.rawProfile;
          final freshMax = profile?['newHighestRating'];
          final maxRating = freshMax is num && freshMax > 0
              ? freshMax
              : profile?['highestRating'] ?? profile?['highestPlayerRating'];
          final rawBattlePoint = profile?['battlePoint'];
          final rankIndex =
              bpRankIndex(rawBattlePoint is num ? rawBattlePoint : null);
          final rank = bpRank(rawBattlePoint is num ? rawBattlePoint : null);
          final battlePoint = rank == null ? null : rawBattlePoint as num;
          final reincarnation = player?.reincarnationCount;
          return ListView(
            padding: EdgeInsets.fromLTRB(
                20, 28, 20, LiquidGlassBar.clearance(context)),
            children: [
              const Text('我的',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
              const SizedBox(height: 18),
              // 官网页版玩家卡：段位旗 + 头像 + 段位名条 / Lv.名字 / RATING。
              ValueListenableBuilder<PlayerAppearance>(
                  valueListenable: PlayerAppearanceStore.instance,
                  builder: (context, appearance, _) => PlayerCard(
                        appearance: appearance,
                        onEditAvatar: () => _editAppearance(avatar: true),
                        onEditTitle: () => _editAppearance(),
                        rankIndex: rankIndex,
                        rankName: rank,
                        battlePoint: battlePoint?.toInt(),
                        playerName: player?.playerName,
                        level: player?.profileLevel,
                        rating: _rating(
                            player?.serverRating ?? player?.calculatedRating),
                        maxRating: _rating(maxRating),
                        sourceAction: PlayerSourceSwitchButton(
                          key: const ValueKey('profile-switch-source'),
                          switching: _switching,
                          onPressed: _busy ? null : _chooseSource,
                        ),
                        details: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (reincarnation != null) ...[
                              const SizedBox(height: 6),
                              Text('转生 $reincarnation 次',
                                  style: TextStyle(color: context.cardMuted)),
                            ],
                            if (player != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                  player.otogame == null
                                      ? '${player.server} · 游玩乐曲数 ${player.playCount} 首'
                                      : '${player.server} · 本机缓存',
                                  style: TextStyle(color: context.cardMuted)),
                              if (player.otogame?.totalPlayCount
                                  case final int count)
                                Text('总游玩次数 $count 次',
                                    style: TextStyle(color: context.cardMuted)),
                              const SizedBox(height: 6),
                              Text(
                                  '更新于 ${player.updatedAt.toLocal().toString().split('.').first}',
                                  style: TextStyle(
                                      color: context.cardFaint, fontSize: 12)),
                              if (player.serverRating == null &&
                                  player.calculatedRating != null)
                                Text('Rating 为本地计算值',
                                    style: TextStyle(
                                        color: context.cardFaint,
                                        fontSize: 12)),
                            ],
                          ],
                        ),
                      )),

              if (_loading)
                Semantics(liveRegion: true, child: const Text('正在读取玩家资料…')),
              if (_error != null)
                Semantics(
                    liveRegion: true,
                    child: Text(_error!,
                        style: const TextStyle(color: AppPalette.danger))),
              if (_loadFailed)
                TextButton(
                    onPressed: _busy
                        ? null
                        : () {
                            setState(() {
                              _loading = true;
                              _loadFailed = false;
                              _error = null;
                            });
                            _load();
                          },
                    child: const Text('重新读取资料')),
              const SizedBox(height: 18),
              Chamfer(
                padding: EdgeInsets.zero,
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(children: [
                    _PlaceholderEntry(
                        label: '加载合成示例',
                        icon: Icons.badge_outlined,
                        compact: true,
                        onTap: _busy ? null : widget.onBinding),
                    _PlaceholderEntry(
                        label: '设置',
                        icon: Icons.tune_rounded,
                        compact: true,
                        onTap: widget.onSettings),
                    _PlaceholderEntry(
                        label: '关于',
                        icon: Icons.info_outline_rounded,
                        compact: true,
                        onTap: widget.onAbout),
                  ]),
                ),
              ),
              if (player != null)
                TextButton(
                    onPressed: _busy ? null : _unbind,
                    child: Text(_clearing ? '正在登出…' : '登出')),
            ],
          );
        },
      );
}

/// 两个占位页共用的骨架：大标题 +（可选）入口列表。
///
/// 用 ListView 而不是 Column：小屏 + 2.0 字号下内容会超过一屏，Column 直接溢出。
///
/// **没有说明文字卡片**：原先这里有一段 `body` 文案，2026-11-24 按用户要求
/// 删掉（「工具和我的内的文字解释删除」）。页面只保留标题与真实入口。
class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({
    required this.tab,
    this.entries = const [],
  });

  final AppTab tab;
  final List<({String label, IconData icon, VoidCallback onTap})> entries;

  @override
  Widget build(BuildContext context) => ListView(
        padding:
            EdgeInsets.fromLTRB(20, 28, 20, LiquidGlassBar.clearance(context)),
        children: [
          Row(children: [
            Icon(tab.icon, size: 26, color: AppPalette.magenta),
            const SizedBox(width: 10),
            Text(tab.label,
                style:
                    const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          ]),
          if (entries.isNotEmpty) ...[
            const SizedBox(height: 18),
            Chamfer(
              padding: EdgeInsets.zero,
              // ListTile 的水波纹要画在最近的 Material 上；卡片本身是带底色的
              // DecoratedBox，夹在中间会断言「水波纹可能看不见」。
              child: Material(
                type: MaterialType.transparency,
                child: Column(children: [
                  for (final entry in entries)
                    _PlaceholderEntry(
                      label: entry.label,
                      icon: entry.icon,
                      onTap: entry.onTap,
                    ),
                ]),
              ),
            ),
          ],
        ],
      );
}

class _PlaceholderEntry extends StatelessWidget {
  const _PlaceholderEntry({
    this.compact = false,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: MediaQuery.sizeOf(context).width < 360 ? 12 : 16,
              vertical: compact ? 14 : 16),
          child: Row(children: [
            Icon(icon,
                size: 22,
                color: onTap == null ? context.cardFaint : AppPalette.magenta),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: context.cardInk,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
            ),
            Icon(Icons.chevron_right_rounded,
                size: 20, color: context.cardFaint),
          ]),
        ),
      );
}

/// 1_656_352 → `1.6 MB`。这行只是让人有个量级概念，不需要更细的精度。

String _formatBytes(int bytes) {
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).round()} KB';
  return '$bytes B';
}

String localDatasetUpdatedAt(Object? raw) {
  if (raw is! String) return '未知';
  final date = DateTime.tryParse(raw);
  // DateTime.parse 会把 2 月 30 日等输入归一化，因此额外核对日期部分。
  final parts = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T').firstMatch(raw);
  if (date == null || parts == null) return '未知';
  final y = int.parse(parts[1]!);
  final m = int.parse(parts[2]!);
  final d = int.parse(parts[3]!);
  final day = DateTime.utc(y, m, d);
  if (day.year != y || day.month != m || day.day != d) return '未知';
  if (!RegExp(r'T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d').hasMatch(raw)) return '未知';
  return date.toLocal().toString().split('.').first;
}

class DataUpdateSection extends StatefulWidget {
  const DataUpdateSection({
    super.key,
    required this.dataset,
    required this.status,
    required this.error,
    required this.busy,
    required this.revision,
    required this.onUpdate,
    required this.onClear,
    required this.loadBytes,
    this.progress,
  });

  final Dataset? dataset;
  final String status;
  final String? error;
  final bool busy;
  final int revision;
  final double? progress;
  final Future<void> Function() onUpdate, onClear;
  final Future<int> Function() loadBytes;

  @override
  State<DataUpdateSection> createState() => _DataUpdateSectionState();
}

class _DataUpdateSectionState extends State<DataUpdateSection> {
  int? _bytes;
  String? _bytesError;
  int _readId = 0;
  bool _pending = false;
  String? _actionError;

  Future<void> _run(Future<void> Function() action) async {
    if (_pending || widget.busy) return;
    setState(() {
      _pending = true;
      _actionError = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _actionError = '曲库操作失败，请重试。');
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant DataUpdateSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) _reload();
  }

  Future<void> _reload() async {
    final id = ++_readId;
    try {
      final bytes = await widget.loadBytes();
      if (mounted && id == _readId) {
        setState(() {
          _bytes = bytes;
          _bytesError = null;
        });
      }
    } catch (error) {
      if (mounted && id == _readId) {
        setState(() => _bytesError = '体积读取失败：$error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = widget.dataset?.songs ?? const <Song>[];
    final charts =
        songs.fold<int>(0, (count, song) => count + song.playableCharts.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionTitle('数据更新'),
        _InfoBox(rows: [
          ('状态', widget.status),
          ('本机数据更新时间', localDatasetUpdatedAt(widget.dataset?.meta['builtAt'])),
          ('曲目 / 谱面', '${songs.length} / $charts'),
          (
            '分类',
            '${songs.map((song) => song.genre).whereType<String>().toSet().length}'
          ),
          ('数据快照', '${widget.dataset?.meta['version'] ?? '—'}'),
          ('曲库来源', 'otoge-db オンゲキ'),
          (
            '本地体积',
            _bytesError ?? (_bytes == null ? '读取中…' : _formatBytes(_bytes!))
          ),
        ]),
        if (widget.busy) LinearProgressIndicator(value: widget.progress),
        if (_actionError != null)
          Semantics(
              liveRegion: true,
              child: Text(_actionError!,
                  style: const TextStyle(color: AppPalette.danger))),
        if (widget.error != null)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(widget.error!,
                  style: const TextStyle(color: AppPalette.danger))),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed:
              widget.busy || _pending ? null : () => _run(widget.onUpdate),
          icon: const Icon(Icons.sync),
          label: Text(widget.busy ? '正在检查…' : '检查更新'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: widget.busy || _pending || widget.dataset == null
              ? null
              : () => _run(() async {
                    final revision = widget.revision;
                    final confirmed = await showAppDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        scrollable: true,
                        insetPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        title: const Text('删除本地曲库？'),
                        content: const Text('删除后需要联网重新下载。'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('取消')),
                          FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('删除')),
                        ],
                      ),
                    );
                    if (confirmed != true ||
                        !mounted ||
                        widget.busy ||
                        widget.dataset == null ||
                        widget.revision != revision) {
                      return;
                    }
                    await widget.onClear();
                  }),
          icon: const Icon(Icons.delete_outline),
          label: const Text('删除本地曲库'),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class AboutScreen extends StatefulWidget {
  const AboutScreen({
    super.key,
    required this.dataset,
    required this.status,
    required this.error,
    required this.busy,
    required this.onUpdate,
    required this.onClear,
    required this.loadBytes,
    required this.loadLicense,
    this.revision = 0,
    this.menuAction,
  });
  final VoidCallback? menuAction;
  final Dataset? dataset;
  final String status;
  final String? error;
  final bool busy;
  final Future<void> Function() onUpdate, onClear;

  /// 本地曲库占多少字节。走回调而不是传数值：只有真打开这页才需要读。
  final Future<int> Function() loadBytes;

  /// 许可全文（第三方声明 + OFL）。走回调注入：测试里 rootBundle 有顺序
  /// 依赖，假实现才能稳定断言弹窗内容。
  final Future<String> Function() loadLicense;

  /// 曲库变过几次。变一次就重取一次体积（删库之后不能还写着 1.6 MB）。
  final int revision;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  int? _bytes;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant AboutScreen old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision) _reload();
  }

  Future<void> _reload() async {
    final value = await widget.loadBytes();
    if (mounted) setState(() => _bytes = value);
  }

  @override
  Widget build(BuildContext context) {
    final dataset = widget.dataset;
    final songs = dataset?.songs ?? const <Song>[];
    final charts = songs.fold<int>(
      0,
      (count, song) => count + song.playableCharts.length,
    );
    final genres =
        songs.map((song) => song.genre).whereType<String>().toSet().length;
    return AppPage(
      title: '关于',
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const AppSectionTitle('数据集'),
          _InfoBox(
            rows: [
              ('曲目', '${songs.length}'),
              ('可用谱面', '$charts'),
              ('分类', '$genres'),
              ('本地体积', _bytes == null ? '读取中…' : _formatBytes(_bytes!)),
            ],
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final text = await widget.loadLicense();
              if (!context.mounted) return;
              await Navigator.of(context).push(AppRoute(
                  builder: (_) => AppPage(
                      title: '字体与第三方许可',
                      menuAction: widget.menuAction,
                      child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(children: [
                            Text(text),
                            TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('关闭'))
                          ])))));
            },
            icon: const Icon(Icons.description_outlined),
            label: const Text('查看全文许可'),
          ),
          const AppSectionTitle('应用'),
          const _InfoBox(
            rows: [
              ('版本', appVersionLabel),
              ('包名', 'com.tsumugi.ogkcrate'),
            ],
          ),
          const AppSectionTitle('渲染诊断'),
          _RenderDiagnostics(),
        ],
      ),
    );
  }
}

/// 玻璃渲染的自诊断。
///
/// 存在的理由：液态玻璃有两级降级，**都是静默的** ——
/// 1. 这台设备的图形后端不支持 shader 滤镜（Skia）→ 只剩磨砂，没有折射扭曲；
/// 2. `fluid_glass` 的 fragment program 没加载成功 → 同样只剩磨砂。
///
/// 两种情况下界面完全正常、不报错，只是「效果不见了」。真机上说「没有扭曲」
/// 时，光看界面分不清是哪种，所以把状态摆在这里。
class _RenderDiagnostics extends StatefulWidget {
  @override
  State<_RenderDiagnostics> createState() => _RenderDiagnosticsState();
}

class _RenderDiagnosticsState extends State<_RenderDiagnostics> {
  @override
  void initState() {
    super.initState();
    // 加载是异步的：首帧可能还在「加载中」，完成后刷一次。
    if (!FluidGlass.isReady) {
      FluidGlass.ensureInitialized().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final supported = isRuntimeShaderSupported();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _InfoBox(
          rows: [
            ('shader 滤镜', supported ? '支持（Impeller）' : '不支持（磨砂回退）'),
            ('玻璃 shader', FluidGlass.isReady ? '已加载' : '加载中…'),
            ('玻璃库', 'fluid_glass 0.6.1（Kyant0 移植）'),
          ],
        ),
        if (!supported)
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 4, right: 4),
            child: Text(
              '当前图形后端不支持 shader 滤镜，底栏退化为纯磨砂玻璃。'
              '这通常意味着 Impeller 未启用。',
              style: TextStyle(fontSize: 12, color: context.cardMuted),
            ),
          ),
      ],
    );
  }
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.rows});
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => Chamfer(
        fill: AppPalette.card,
        child: Column(
          children: [
            for (final row in rows) AppInfoRow(row.$1, row.$2),
          ],
        ),
      );
}
