import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:fluid_glass/fluid_glass.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
// 只为 ScrollCacheExtent：material/widgets 都没把它 re-export 出来，
// 而 ListView.cacheExtent 已废弃、替代品正是这个类型。
import 'package:flutter/rendering.dart';
// 九宫格长按要把手指「交接」给底栏：需要自己发合成指针事件，以及
// PointerDeviceKind。
import 'package:flutter/gestures.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bar_fusion.dart';
import 'bar_morph.dart';
import 'screen_corner.dart';
import 'bottom_bar.dart';
import 'domain.dart';
import 'glass_hint.dart';
import 'motion.dart';
import 'ongeki/achievement.dart';
import 'ongeki/public_demo.dart';
import 'ongeki/chart_performance.dart';
import 'ongeki/ongeki_ui.dart';
import 'ongeki/player_binding.dart';
import 'ongeki/rating.dart';
import 'ongeki/release_logo.dart';
import 'ongeki/sdvx_chart.dart';
import 'ongeki/public_song_id.dart';
import 'prefetch.dart';
import 'repository.dart';
import 'screens.dart';
import 'search_bar.dart';
import 'theme.dart';

/// 筛选面板「等级」那一段的档位清单。
///
/// 顺序是手写的：先数字、再 `+` 档，逐级递增。**加新档位必须同步这里** ——
/// 2026-11-30 用户报「搜索里面没有 15+ 难度」，就是随包快照里那张
/// `levelLabel == '15+'`（Recollect Lines / MASTER）在旧列表里找不到对应
/// chip，那种谱面在任何等级筛选下都选不到。
///
/// 提成顶层常量是为了让 `test/filter_level_choices_test.dart` 能直接拿它和
/// 全库实际出现的 `levelLabel` 对账（state 里的 private 常量测不到）。
const List<String> levelChoices = [
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '7+',
  '8',
  '8+',
  '9',
  '9+',
  '10',
  '10+',
  '11',
  '11+',
  '12',
  '12+',
  '13',
  '13+',
  '14',
  '14+',
  '15',
  '15+',
];

class SongQueryApp extends StatefulWidget {
  const SongQueryApp({
    super.key,
    required this.preferences,
    this.repository,
    this.bundledLoader,
  });

  final SharedPreferences preferences;

  /// 注入点：默认走真实仓储。测试里换成假的，就能跑真正的启动 / 更新 / 失败 / 清空
  /// 流程 —— 这层是应用级的错误兜底（网络挂了要保留旧曲库、不能把界面清空），
  /// 之前因为构造写死 `SongRepository()` 而完全没被覆盖到。
  final SongRepository? repository;

  /// 注入点：内置曲库怎么读。默认走 `rootBundle`（真实资产通道）。
  ///
  /// 单测里换成直接读文件的实现：`rootBundle` 在 flutter_test 里要真实事件循环
  /// 才推进，同一文件里连跑多个 widget 用例时它会在第二个之后卡住，
  /// 表现出来就是界面永远停在「正在读取曲库…」—— 这是测试环境的问题，
  /// 但也说明启动链路该有个明确的接缝。
  final Future<Dataset?> Function()? bundledLoader;

  @override
  State<SongQueryApp> createState() => _SongQueryAppState();
}

class _SongQueryAppState extends State<SongQueryApp> {
  late final _repository = widget.repository ?? SongRepository();

  /// 必须用 key 拿 messenger，不能 `ScaffoldMessenger.of(context)`。
  ///
  /// 这个 State 的 context 在 `MaterialApp` **之上**，而 ScaffoldMessenger 是
  /// MaterialApp 自己插在内部的 —— 往上找永远找不到，会直接抛
  /// 「No ScaffoldMessenger widget found」，提示弹不出来还顺带扔个异步异常。
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _navigator = GlobalKey<NavigatorState>();
  bool _downloading = false;
  Dataset? _dataset;
  String _status = '正在读取曲库…';
  String? _error;
  String _scheme = 'official';
  ThemeMode _themeMode = ThemeMode.system;
  bool _busy = false;
  int _revision = 0;

  /// 0..1 的下载进度；null 表示进度未知（服务器没给 Content-Length）。
  double? _progress;

  @override
  void initState() {
    super.initState();
    final savedScheme =
        widget.preferences.getString('fontScheme') ?? 'official';
    _scheme = switch (savedScheme) {
      'official' || 'classic' || 'system' => savedScheme,
      _ => 'official',
    };
    _themeMode = switch (widget.preferences.getString('themeMode')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => widget.preferences.getBool('followSystemDarkMode') == false
          ? ThemeMode.light
          : ThemeMode.system,
    };
    _boot();
  }

  String get _effectiveScheme => switch (_scheme) {
        'official' || 'classic' || 'system' => _scheme,
        _ => 'official',
      };

  Future<void> _boot() async {
    final local = await _repository.loadLocal();
    final bundled = local == null
        ? await (widget.bundledLoader ?? SongRepository.loadBundled)()
        : null;
    if (!mounted) return;
    setState(() {
      _dataset = local ?? bundled;
      _status = local != null
          ? '本地曲库已就绪'
          : bundled != null
              ? '已加载内置曲库'
              : '尚未安装曲库';
    });
    unawaited(_checkUpdate());
  }

  Future<void> _checkUpdate() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '正在检查数据更新';
      _error = null;
    });
    DataUpdateCheck result;
    try {
      result = await _repository.checkForUpdate();
    } catch (_) {
      result = DataUpdateCheck.failed;
    }
    if (!mounted) return;
    setState(() {
      _status = switch (result) {
        DataUpdateCheck.available => '发现曲库数据更新',
        DataUpdateCheck.latest => '数据已是最新',
        DataUpdateCheck.unknown => '暂无法判断数据是否最新',
        DataUpdateCheck.failed => '检查失败，保留本地曲库',
      };
    });
    if (result == DataUpdateCheck.failed || result == DataUpdateCheck.latest) {
      setState(() => _busy = false);
      return;
    }
    // available 与 unknown 都要让用户决定：没有侧车指纹（首次安装只有内置
    // 曲库、或升级前从没落过指纹）时，旧实现会静默跳过，于是这类设备永远
    // 停在随包的旧数据上。unknown 说「无法确认」，不假装有更新。
    final unsure = result == DataUpdateCheck.unknown;
    final dialogContext = _navigator.currentContext;
    if (dialogContext == null || !dialogContext.mounted) {
      setState(() => _busy = false);
      return;
    }
    final confirmed = await showAppDialog<bool>(
      context: dialogContext,
      builder: (context) => Dialog(
        key: const ValueKey('data-update-dialog'),
        backgroundColor: context.canvas,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 360,
          child: Chamfer(
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: LayoutBuilder(builder: (context, constraints) {
                final stacked = constraints.maxWidth < 280 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.3;
                final decline = OutlinedButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('暂不更新'),
                );
                final update = FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('更新'),
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      unsure ? '无法确认本地数据是否最新' : '发现曲库数据更新',
                      style: Theme.of(context)
                          .dialogTheme
                          .titleTextStyle
                          ?.copyWith(
                            fontSize: AppTokens.sectionFontSize,
                            color: context.cardInk,
                          ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      unsure
                          ? '现有信息不足以判断是否有新数据，下载才能获取最新曲库。暂不更新将继续使用当前数据。'
                          : '是否下载并更新曲库？暂不更新将继续使用当前数据。',
                      style: Theme.of(context)
                          .dialogTheme
                          .contentTextStyle
                          ?.copyWith(color: context.cardMuted),
                    ),
                    const SizedBox(height: 20),
                    if (stacked) ...[
                      update,
                      const SizedBox(height: 8),
                      decline,
                    ] else
                      Row(children: [
                        Expanded(child: decline),
                        const SizedBox(width: 12),
                        Expanded(child: update),
                      ]),
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (confirmed != true) _status = '已暂不更新，保留当前数据';
    });
    if (confirmed == true) await _update();
  }

  Future<void> _update({bool silent = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _downloading = true;
      _status = '正在下载曲库数据';
      _error = null;
      _progress = null;
    });
    try {
      final next = await _repository.fetchAndInstall(
        onProgress: (received, total, _) {
          if (!mounted) return;
          if (total <= 0) {
            if (_progress != null) setState(() => _progress = null);
            return;
          }
          final ratio = (received / total).clamp(0.0, 1.0);
          // 数据流按块回调，逐块 setState 会把主线程刷爆；变化满 2% 才重建。
          final last = _progress;
          if (last == null || (ratio - last).abs() >= 0.02) {
            setState(() => _progress = ratio);
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _dataset = next;
        _status = next is CheckedDataset && !next.updated ? '数据已是最新' : '数据已更新';
        _error = null;
        _progress = null;
        _revision++;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _status = _dataset == null ? '更新失败，暂无可用曲库' : '更新失败，保留本地曲库';
        _progress = null;
      });
      if (!silent) {
        _messenger.currentState
            ?.showSnackBar(SnackBar(content: Text('更新失败，保留现有曲库：$e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloading = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _clear() async {
    await _repository.clear();
    if (!mounted) return;
    setState(() {
      _dataset = null;
      _status = '本地曲库已删除';
      _revision++;
    });
  }

  Future<void> _setScheme(String value) async {
    final normalized = switch (value) {
      'official' || 'classic' || 'system' => value,
      _ => 'official',
    };
    await widget.preferences.setString('fontScheme', normalized);
    if (mounted) setState(() => _scheme = normalized);
  }

  Future<void> _setThemeMode(ThemeMode value) async {
    if (mounted) setState(() => _themeMode = value);
    await widget.preferences.setString('themeMode', value.name);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Ongeki Crate Preview',
        scaffoldMessengerKey: _messenger,
        navigatorKey: _navigator,
        theme: buildTheme(_effectiveScheme),
        darkTheme: buildTheme(_effectiveScheme, brightness: Brightness.dark),
        themeMode: _themeMode,
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: context.systemBars,
          child: Stack(children: [
            child!,
            if (_downloading)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 8,
                right: 12,
                child: Material(
                  key: const ValueKey('data-download-progress'),
                  color: context.card,
                  borderRadius: BorderRadius.circular(12),
                  elevation: 2,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              value: _progress, strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text(
                          _progress == null
                              ? '正在下载曲库'
                              : '曲库 ${(_progress! * 100).floor()}%',
                          style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        home: HomeScreen(
          dataset: _dataset,
          status: _status,
          error: _error,
          busy: _busy,
          progress: _progress,
          revision: _revision,
          scheme: _scheme,
          themeMode: _themeMode,
          onThemeMode: _setThemeMode,
          onUpdate: _checkUpdate,
          onScheme: _setScheme,
          onClear: _clear,
          loadLocalBytes: _repository.localBytes,
        ),
      );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.dataset,
    required this.status,
    required this.error,
    required this.busy,
    required this.progress,
    required this.revision,
    required this.scheme,
    required this.onUpdate,
    required this.onScheme,
    required this.onClear,
    required this.loadLocalBytes,
    this.themeMode = ThemeMode.system,
    this.onThemeMode,
  });
  final Dataset? dataset;
  final String status;
  final String? error;
  final bool busy;
  final double? progress;
  final int revision;
  final String scheme;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeMode;
  final Future<void> Function() onUpdate;
  final Future<void> Function(String) onScheme;
  final Future<void> Function() onClear;

  /// 关于页要显示「本地体积」。走回调而不是传数值：这个数只有真去看的时候才需要，
  /// 而它的大小又要跟着删除/更新变。
  final Future<int> Function() loadLocalBytes;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// `TickerProviderStateMixin` 服务两件事：底栏形态过渡的弹簧
/// （`BarMorph` 内部的 `GlassMorphController` 要一个 `vsync`），以及下面
/// 这条聚焦让位控制器 —— 它必须由两条栏**共用同一个实例**。
class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _searchController = TextEditingController();
  String _query = '';

  /// 排序区三栏 = 游戏里三组设置，各选一个、互不冲突：
  /// 茶色「タブ設定」决定怎么分段，绿色「タブ内ソート」决定段内顺序，
  /// 蓝色「ライバルスコア」决定对手榜显示哪项分数（本曲库无成绩数据）。
  TabGroup _tabGroup = TabGroup.genre;
  TabSort _tabSort = TabSort.recommended;
  RivalScore _rivalScore = RivalScore.technical;
  SongFilters _filters = SongFilters.empty;
  SongEngine? _engine;

  /// 搜索态：底栏整条换成「回主页 + 搜索胶囊 + 筛选」三段式。
  ///
  /// 原来这里推一整页「搜索与筛选」，用户要求改成图片里那条底部搜索栏，
  /// 并把筛选直接放到同一页上 —— 于是不再有第二个页面，只有这个开关。
  ///
  /// 2026-11-29 起它只是**目标态**：真正画出来的是 `_morph` 的进度，两条栏
  /// 全程都挂在树上、按进度各自露多少（见 `bar_morph.dart`）。所以凡是「点
  /// 下去之后应该怎样」的判断一律读这个字段，凡是「这一帧长什么样」一律读
  /// `_morph.progress`。
  bool _searchMode = false;

  /// 底栏形态过渡的弹簧进度源（只借库的动画，不借材质）。
  late BarMorph _morph;

  /// 聚焦让位的**唯一**进度源（0 = 全露，1 = 整块让位）。
  ///
  /// 玻璃在 `search_bar.dart` 画、内容裁切在 `bottom_bar.dart` 算，两边都按
  /// `宽度 × (1 − 这个值)` 走。以前各自持一个 `AnimationController`，两个
  /// ticker 起跑时刻差几十毫秒，过渡中间会出现「玻璃已收到 42dp、内容还满宽」
  /// 的一帧；真机上再叠一次动画被静默的卡顿，就成了「左边一颗圆、右边
  /// 工具还整块露着」（2026-12-04 beta20 截图）。
  ///
  /// 共用同一个实例之后两边读的是同一个数，差只可能来自一帧的重建顺序。
  late final AnimationController _expand = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  /// 筛选面板里改了任何条件之后的自增信号。
  ///
  /// 面板在弹出层（独立 route）里，页面的 `setState` 不会重建它；而面板里的
  /// 每一个 chip / 下拉都是直接改本 State 的字段（`_changed`），所以用这个
  /// notifier 把「改完了」广播给面板自己 —— 选中态才会立刻变色。
  final _filterRevision = ValueNotifier<int>(0);

  /// ---- 九宫格长按交接用的指针状态（2026-11-29） ------------------------
  ///
  /// 用户要求「长按九宫格 = 直接回主页，手指不停、落地就是底栏按压态，
  /// 可以继续横向拖；松手也不回搜索态」。
  ///
  /// 难处在于：按下时命中的是**搜索栏**（九宫格），长按触发后那一整条会被
  /// 换掉 —— 原来那条手势链随之销毁，后续的移动/抬起根本到不了底栏。
  /// 所以这里做「指针交接」：留一根手指的 id，在底栏建好的下一帧，用**同
  /// 坐标的合成指针**在底栏上重新按下，之后把真手指的移动/抬起原样转发给
  /// 这根合成指针。底栏收到的是完整的一次「按下—拖动—抬起」，按压态、跟手
  /// 拖拽、松手回弹全是库自己的动画，不需要假装。
  int? _holdPointer;
  Offset _holdPosition = Offset.zero;

  /// 合成指针的 id / device，取一个不会和系统分到的 id 撞车的数。
  static const int _handoffPointerId = 9071;
  static const int _handoffDeviceId = 9071;

  /// 当前是否已经发出了合成按下（未发出时转发移动是没有意义的）。
  bool _handoffActive = false;

  final _searchFocus = FocusNode();

  /// 筛选面板的选项清单。
  ///
  /// 以前是「推那一页时现算一次」，现在面板挂在主页上、随列表一起重建，
  /// 必须缓存 —— 否则每敲一个字都要把 1112 首重新遍历一遍去重。
  List<String> _genres = const [];
  List<String> _releases = const [];
  List<String> _homeCharacters = const [];
  List<String> _otherCharacters = const [];

  /// 档位清单见文件顶部的 [levelChoices]（提成顶层常量，护栏要拿它和全库
  /// 实际出现的 `levelLabel` 对账）。
  static const List<String> _levelChoices = levelChoices;

  /// 「关于」是**路由栈里的一页**，它拿到的是入栈那一刻的快照。曲库被删、更新完成
  /// 都发生在根状态里，而这页不会自己重建 —— 于是「删完曲库，统计还是旧的、
  /// 删除按钮还能再按一次」。这个计数器就是那页的刷新信号。
  final _libraryTick = ValueNotifier<int>(0);

  /// 卡片高度 120 + 底部间距 10。字号放大时整行必须跟着长 —— 固定 130 在
  /// 1.6 倍字号下会让卡片内容垂直溢出（实测溢出 19px，小屏 + 无障碍字号的常见组合）。
  static const _cardBody = 231.6875;
  static const _cardGap = 12.0;

  static double rowExtentOf(BuildContext context) {
    // 上限 1.5：再大就让卡片长得过头，宁可在极端字号下接受稍紧的排版。
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5);
    return (_cardBody + _cardGap) * scale;
  }

  /// 曲绘预取。与 [_Jacket] 共用同一份磁盘缓存（key 就是文件名）。
  late final PrefetchQueue _jackets = PrefetchQueue(load: _loadJacket);

  Future<void> _loadJacket(String artwork) async {
    // 只预取首选镜像；失败交给队列重试。可见图本身另有三条线路的回退。
    await DefaultCacheManager().downloadFile(
      '${jacketBases.first}$artwork',
      key: artwork,
    );
  }

  /// 上一次预取用了哪个起始索引。滚动回调是**每帧**触发的，而一屏内首索引
  /// 通常不变；不短路的话每帧都要算一遍索引、再对 4 个已去重条目做 Set.add。
  /// 成本不大但完全没必要，何况它跑在滚动回调里（UI 线程最敏感的路径）。
  int _prefetchFirst = -1;

  /// 预取滚动方向往下 4 张。等卡片真被构建才去取就晚了 —— 曲绘 TTFB 一秒以上。
  void _prefetchAhead(List<Song> results, double offset, double extent) {
    if (results.isEmpty) return;
    final first = (offset / extent).floor().clamp(0, results.length - 1);
    if (first == _prefetchFirst) return;
    _prefetchFirst = first;
    final end = (first + 4).clamp(0, results.length);
    _jackets.prefetch([for (var i = first; i < end; i++) results[i].artwork]);
  }

  @override
  void initState() {
    super.initState();
    _morph = BarMorph(vsync: this);
    _searchFocus.addListener(_syncExpand);
    _expand.addListener(_watchExpandTick);
    WidgetsBinding.instance.addObserver(this);
    _syncExpand();
    _rebuildEngine();
    // 屏幕圆角半径要尽早读到：底栏的左右边距按「与 R 角同心」算，读之前
    // 一律用兜底 51dp。放在 post-frame 里立即发起，首帧之后 setState 让底栏
    // 按真值重排一次 —— 差几 dp，但停在兜底值上整场会话都是错的。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      ScreenCorner.load(devicePixelRatio: dpr).then((_) {
        if (mounted) setState(() {});
      });
    });
  }

  /// 焦点变了：把共用的让位进度推向目标。
  void _syncExpand() {
    final double target = _searchFocus.hasFocus ? 1.0 : 0.0;
    if (_expand.value == target && !_expand.isAnimating) return;
    _expand.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  /// 让位进度**唯一一份**卡住检测。
  ///
  /// 2026-12-04 真机：主页态左边那块玻璃整块不见了，而「主页 / 工具」两格
  /// 内容还完整亮着。两个消费者读的是同一个控制器，唯一能让它们分家的就是
  /// **各判各的**：`search_bar.dart` 与 `bottom_bar.dart` 以前各自数「连续
  /// 两帧值没变」，谁先归位谁先跳，同一帧玻璃没了、内容还满宽。
  ///
  /// 现在检测只在这里做一次：值连续两帧没动、`isAnimating` 却仍为真 —— 那就
  /// 是 ticker 被静默（切后台、模态路由关掉 `TickerMode`、系统「减少动效」），
  /// `animateTo` 永远走不到终点。直接把值摆到目标，两边下一帧一起归位。
  double _expandSeen = -1;
  int _expandStillFrames = 0;
  Duration _expandStamp = Duration.zero;

  void _watchExpandTick() {
    final double v = _expand.value;
    final Duration stamp = WidgetsBinding.instance.currentSystemFrameTimeStamp;
    // 同一帧里通知多次只算一帧 —— 否则动画刚起步就被判死（实测裁切跳 0）。
    if (stamp == _expandStamp) return;
    _expandStamp = stamp;
    if ((v - _expandSeen).abs() <= 1e-7) {
      _expandStillFrames++;
    } else {
      _expandStillFrames = 0;
    }
    _expandSeen = v;
    if (_expandStillFrames >= 2 && _expand.isAnimating) {
      _settleExpand(force: true);
    }
  }

  /// 让位进度摆到焦点该在的位置。
  ///
  /// [force] 为假时只在「没有动画在跑、值又不对」时动手（回前台那条路）；
  /// 为真时直接写值 —— 调用方已经判定 ticker 死了，再等动画只会一直等下去。
  void _settleExpand({bool force = false}) {
    final double target = _searchFocus.hasFocus ? 1.0 : 0.0;
    if ((_expand.value - target).abs() <= .001) return;
    if (!force && _expand.isAnimating) return;
    _expand.value = target;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 后台期间 ticker 被静默，动画会停在中途；回前台补一次归位。
    if (state == AppLifecycleState.resumed) _settleExpand();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision ||
        oldWidget.dataset != widget.dataset) {
      _rebuildEngine();
    }
    final libraryChanged = oldWidget.dataset != widget.dataset ||
        oldWidget.status != widget.status ||
        oldWidget.error != widget.error ||
        oldWidget.busy != widget.busy ||
        oldWidget.progress != widget.progress ||
        oldWidget.revision != widget.revision;
    if (!libraryChanged) return;
    // 推到帧后再通知：didUpdateWidget 发生在构建阶段，这里直接置值会让
    // 监听者在 build 期间标脏，撞上框架「build 期间不能 markNeedsBuild」的断言。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _libraryTick.value++;
    });
  }

  void _rebuildEngine() {
    _engine = widget.dataset == null ? null : SongEngine(widget.dataset!.songs);
    // 结果集换了，预取短路键必须复位，否则同索引的新结果不会去取图。
    _prefetchFirst = -1;
    _rebuildFilterOptions();
  }

  /// 分类 / 版本 / 角色三组选项。角色按 id 去重：上游存在同名不同 id 的
  /// 联动角色，只按名字 toSet 会把它们合并成一条。
  void _rebuildFilterOptions() {
    final songs = widget.dataset?.songs ?? const <Song>[];
    _genres = songs.map((s) => s.genre).whereType<String>().toSet().toList()
      ..sort();
    _releases =
        songs.map((s) => s.releaseTag).whereType<String>().toSet().toList();
    final characterIds = <String, String>{};
    for (final s in songs) {
      final name = s.character;
      if (name == null) continue;
      characterIds.putIfAbsent(name, () => s.characterId ?? '');
    }
    final home = [
      for (final e in characterIds.entries)
        if (isHomeCharacterId(e.value)) e
    ]..sort((a, b) {
        final ai = int.tryParse(a.value) ?? 999999;
        final bi = int.tryParse(b.value) ?? 999999;
        return ai.compareTo(bi);
      });
    _homeCharacters = [for (final e in home) e.key];
    _otherCharacters = [
      for (final e in characterIds.entries)
        if (!isHomeCharacterId(e.value)) e.key
    ];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expand.removeListener(_watchExpandTick);
    _morph.dispose();
    _expand.dispose();
    _jackets.dispose();
    _listController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _libraryTick.dispose();
    _backdrop.dispose();
    super.dispose();
  }

  /// 列表数据按段返回：段头 + 段内曲目。搜索态不分段（相关度顺序本身就是
  /// 一层排序，再套分组只会把最相关的结果拆散）。
  List<SongGroup> get _groups {
    final engine = _engine;
    if (engine == null) return const [];
    if (_query.trim().isEmpty) {
      return engine.listGrouped(
        group: _tabGroup,
        sort: _tabSort,
        filter: _filters,
        predicate: _passesLevels,
      );
    }
    final hits = engine
        .search(_query)
        .map((hit) => hit.song)
        .where(_passesSearchFilters)
        .where(_passesLevels)
        .toList();
    return [SongGroup('', hits)];
  }

  /// 搜索结果也要过筛选 —— 直接复用 [SongFilters.matches]，
  /// 别再在这里抄一份判断（抄出来的那份迟早和浏览列表的走偏）。
  bool _passesSearchFilters(Song song) => _filters.matches(song, SortKey.title);

  bool _passesLevels(Song song) =>
      (_levels.isEmpty && _difficulties.isEmpty) ||
      song.charts.any((c) =>
          c.enabled &&
          (_difficulties.isEmpty || _difficulties.contains(c.difficulty)) &&
          (_levels.isEmpty ||
              _levels.contains(c.levelLabel ?? c.level.toString())));

  /// 排序状态栏文案：写清当前「分组 › 段内排序」的组合。
  String get _sortStatus {
    if (_query.trim().isNotEmpty) {
      return '搜索结果 · 相关度优先（最多先取60首再筛选）';
    }
    return '列表排序 · ${_tabGroup.label} › ${_tabSort.label}';
  }

  final _listController = ScrollController();

  /// 页面内容的 backdrop：`BackdropLayer` 把整屏内容捕获进它，底栏的玻璃
  /// 从这里取"下面的东西"来折射。**两侧必须是同一个实例**，否则玻璃折到
  /// 的是一片空白。
  ///
  /// 以前这里挂着一个 `_scrolling` notifier，用来在滚动时让手写玻璃跳过
  /// 折射层。换成 `fluid_glass` 后不需要了：库自己把 accent 副本的捕获
  /// 做成"内容不变就只抓一次"，滚动帧本来就不额外付捕获的钱；而在滚动时
  /// 偷偷关掉折射反而会让玻璃在起手/停手的瞬间闪一下。
  final _backdrop = LayerBackdrop();

  /// 主页态面板的按压进度：`LiquidBottomTabs` 写、`LiquidSearchBar` 读。
  ///
  /// 面板玻璃是搜索栏那边画的，库里那套 `1 + 16dp / width` 放大没有自己的
  /// 玻璃可作用，所以把数交出来由画玻璃的那一方用同一条规律实现。
  /// 由这里持有，是因为两条栏都挂在 `HomeScreen` 下、同一个生命周期。
  final _panelPress = ValueNotifier<double>(0);

  /// 左块（面板 / 搜索态那颗钮）的按压形变：搜索栏算、底栏内容用。
  ///
  /// 玻璃由搜索栏画、内容由底栏画，两边必须同一份 —— beta9 里
  /// `LiquidButton` 的形变包住整棵子树（玻璃 + 图标 + 文字），
  /// 拆成两处之后要靠这个值对齐。
  final _leftDeform = ValueNotifier<PressDeform>(PressDeform.none);

  /// 拖 tab 胶囊到边时，面板给的那 4dp 横移。
  ///
  /// beta9 里这 4dp 由库的 `_panelLayerBlock` 加在面板图层上（玻璃 + 内容
  /// 一起动）。我们的面板玻璃在搜索栏那一侧画，所以这个数也要跨过来 ——
  /// 否则内容在让位、玻璃钉死，读作「拖不动」。
  final _panelOffset = ValueNotifier<double>(0);

  /// 面板这次按压落在哪儿（面板坐标）：库写、画玻璃的那一侧读来定位光点。
  final _panelPressPos = ValueNotifier<Offset>(Offset.zero);

  final Set<int> _difficulties = {};
  final Set<String> _levels = {};

  /// 「重置排序」：三栏回到各自的默认（表格里 ★ 标的那一项）。
  void _resetSortSlots() => _changed(() {
        _tabGroup = TabGroup.genre;
        _tabSort = TabSort.recommended;
        _rivalScore = RivalScore.technical;
      });

  /// 三栏下拉的统一外观。
  ///
  /// 快照里没有数据的项（`available == false`）照表格列出来，但
  /// `enabled: false` + 灰字 —— 既看得出游戏里还有这一项，也不会让人选进去
  /// 之后发现列表根本没动。当前值本身不可用时同样显示成灰色。
  Widget _sortDropdown<T>({
    required String keyPrefix,
    required T value,
    required List<T> options,
    required String Function(T) labelOf,
    required bool Function(T) enabledOf,
    required ValueChanged<T>? onChanged,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: DropdownButtonFormField<T>(
          // 选中值变了要换 key，否则 FormField 会抱着旧的 initialValue 不放。
          key: ValueKey('$keyPrefix-$value'),
          initialValue: value,
          isExpanded: true,
          dropdownColor: context.controlSurface,
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                color: enabledOf(value) ? context.cardInk : context.cardFaint,
              ),
          iconEnabledColor: context.cardInk,
          iconDisabledColor: context.cardFaint,
          items: [
            for (final option in options)
              DropdownMenuItem<T>(
                value: option,
                enabled: enabledOf(option),
                child: Text(
                  labelOf(option),
                  style: TextStyle(
                    color:
                        enabledOf(option) ? context.cardInk : context.cardFaint,
                  ),
                ),
              ),
          ],
          onChanged: onChanged == null
              ? null
              : (v) {
                  if (v != null) onChanged(v);
                },
        ),
      );

  void _changed(VoidCallback action) {
    setState(action);
    // 排序/筛选/搜索词变了 → 结果集变了，预取短路键复位。
    _prefetchFirst = -1;
    // 筛选面板可能正开在弹出层里：它的选中态是照本 State 的字段画的，
    // 不发这个信号它就会停在打开那一刻的样子。
    _filterRevision.value++;
  }

  /// 当前页签。三个页签用 IndexedStack 同框：切回「主页」时曲库列表的滚动位置、
  /// 搜索框里没提交的字都还在 —— 换成 push/pop 换页会把这些状态一起丢掉。
  AppTab _tab = AppTab.home;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 选中胶囊放大的是「染过色的页签副本」（库的 accent 层）。参考 App 用
    // 蓝色 #0088FF / #0091FF 标记选中，但本项目是黑白街机风，用户也明确
    // 「不要加多余的颜色」—— 所以 accent 直接取内容的墨色：
    // 选中态只靠「玻璃胶囊 + 按压放大」表达，不引入第二种色相。
    final ink = dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    return LiquidGlassTheme(
      colors: LiquidGlassColors.forBrightness(Theme.of(context).brightness)
          .copyWith(accent: ink),
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    // 键盘高度必须在 **Scaffold 之上**读：body 里的 `viewInsets` 会被
    // Scaffold 抹成 0，而 `View.of` 虽然读得到真值却不构成依赖 —— 键盘一弹，
    // 这一层不会重建，Positioned.bottom 就停在旧值上。这里读既是真值，
    // 又让 HomeScreen 跟着重建。
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final searchBarClearance =
        LiquidSearchBar.clearanceOf(context, keyboardInset);
    return PopScope(
      // 搜索态下系统返回先退出搜索，别直接退出应用。
      canPop: !_searchMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searchMode) _exitSearch();
      },
      child: Scaffold(
        // **整屏内容都交给 BackdropLayer 捕获**，底栏的玻璃才有东西可折。
        // 玻璃组件画在它上面，是它的兄弟节点而不是子节点 —— 子节点会被
        // 一起捕获进纹理，等于玻璃折自己。
        //
        // Stack 必须 Clip.none：选中胶囊按压时会长到面板外并带投影，
        // Flutter 的 Stack 一溢出就裁剪（参考实现是 Compose 的 Box，不裁）。
        body: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: BackdropLayer(
              backdrop: _backdrop,
              child: Stack(children: [
                // RepaintBoundary：全屏背景是**静态**的（平铺纹理 + 反相
                // colorFilter，满屏下来是几十次带滤镜的 drawImageRect），
                // 隔成独立 layer 后只在主题/尺寸变化时重画。
                const Positioned.fill(
                    child: RepaintBoundary(
                        child: IgnorePointer(child: MusicBackdrop()))),
                Positioned.fill(
                    child: SafeArea(
                        child: IndexedStack(index: _tab.index, children: [
                  Column(children: [
                    if (widget.busy)
                      LinearProgressIndicator(value: widget.progress),
                    Expanded(
                        child: _buildResults(widget.dataset, _groups,
                            searchBarClearance: searchBarClearance)),
                  ]),
                  ToolsPlaceholderScreen(
                    onB50: _openB50,
                    onAchievement: widget.dataset == null
                        ? null
                        : () => Navigator.of(context).push(AppRoute(
                              builder: (_) => AchievementScreen(
                                dataset: widget.dataset!,
                                jacket: (song, size) =>
                                    _Jacket(artwork: song.artwork, size: size),
                                onOpen: (song, chart, id) =>
                                    Navigator.of(context).push(AppRoute(
                                  builder: (_) => _ChartInfoScreen(
                                      song: song,
                                      initialChart: chart,
                                      musicId: id),
                                )),
                              ),
                            )),
                  ),
                  ProfilePlaceholderScreen(
                      onBinding: () => showPublicDemo(context),
                      onSettings: _openSettings,
                      onAbout: _openAbout),
                ]))),
              ]),
            ),
          ),
          // 底栏：**两条栏永远都在树上**，各自订阅 `_morph` 决定露多少。
          //
          // 不是「按布尔值二选一」—— 那样切换就是把一整条 widget 拆了重建，
          // 右侧那颗圆钮会跟着重建，按压态当场断掉、图标硬闪。现在两颗玻璃
          // 各自只改自己的宽度和透明度，圆钮本身从头到尾是同一个 element。
          //
          // 这里**不**包 `AnimatedBuilder`：进度源直接交给两条栏自己订阅，
          // 每帧重建的就只有那 52dp 高的一条底栏，而不是整屏（含曲库列表）。
          //
          // 顺序（2026-12-01 第五轮修正）：**搜索栏在下面、主页面板在上面**。
          //
          // 面板的玻璃由搜索栏画（`drawGlass: false`，见 `bottom_bar.dart`），
          // 所以面板这一层只剩内容（三个按键 + 选中胶囊）。若把面板放在下面，
          // 那块玻璃就压在内容之上 —— 真机上 tab 栏看起来像「消失」了：图标
          // 被折射和描边糊住、选中胶囊整块不见。玻璃在下、内容在上才是正常的
          // 玻璃层次。
          //
          // 两层之间没有实际遮挡：面板内容被裁到左块当前宽度，右钮在栏右端，
          // 形变中互不相交。
          Stack(clipBehavior: Clip.none, children: [
            LiquidSearchBar(
              backdrop: _backdrop,
              controller: _searchController,
              focusNode: _searchFocus,
              onChanged: (v) => _changed(() => _query = v),
              onHome: _backHome,
              onHomeHold: _startHandoff,
              onHoldPointer: (pointer) => _holdPointer = pointer,
              onFilter: _openFilterSheet,
              onSearch: _openSearch,
              keyboardInset: keyboardInset,
              morph: _morph,
              // 主页态面板的按压进度：库写、这里画的那块玻璃读。
              panelPress: _panelPress,
              panelPressPos: _panelPressPos,
              panelOffset: _panelOffset,
              // 左块形变：本组件算、底栏内容层用（玻璃与内容同步缩）。
              leftDeformOut: _leftDeform,
              // 聚焦让位：**两条栏共用一个控制器**，否则 ticker 起跑差几帧，
              // 过渡中间玻璃与内容裁切会对不上。
              expandOut: _expand,
            ),
            LiquidGlassBar(
              current: _tab,
              onTab: (tab) => setState(() => _tab = tab),
              backdrop: _backdrop,
              morph: _morph,
              pressProgressOut: _panelPress,
              leftDeform: _leftDeform,
              panelOffsetOut: _panelOffset,
              pressPositionOut: _panelPressPos,
              // 聚焦时左块整块让位：玻璃不画（搜索栏那边）、内容跟着收窄
              // （底栏这边）。两边读**同一个** `_expand`，不会各算一套。
              focusNode: _searchFocus,
              expandOut: _expand,
            ),
          ]),
          // 复制提示：浮在底栏上方一点点。玻璃折的是同一个 backdrop ——
          // 主页本来就有 BackdropLayer，这笔开销是白捡的。
          GlassHint(
              backdrop: _backdrop,
              bottomInset: (_searchMode
                      ? searchBarClearance
                      : LiquidGlassBar.clearance(context)) +
                  8),
          // 全屏指针观察者：**只记录、不拦**。
          //
          // `translucent` 让它自己进命中链却不吃掉事件（返回 false，Stack
          // 继续往下测），所以底栏和内容都照常响应。它存在的唯一理由是
          // 九宫格长按之后的交接：搜索栏被换掉后，那根手指的移动/抬起只会
          // 落到这条常驻的链路上（见 [_startHandoff]）。
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) => _holdPointer ??= event.pointer,
              onPointerMove: _forwardHold,
              onPointerUp: _releaseHold,
              onPointerCancel: _releaseHold,
            ),
          ),
        ]),
      ),
    );
  }

  /// 进入搜索态：底栏整条换成三段式，**先不抢焦点**。
  ///
  /// 用户 2026-11-28 给的参考图是两张：进搜索页时是「九宫格 + 胶囊 + ×」，
  /// 点一下中间那颗胶囊，左侧那颗才让位、键盘才弹（第三张）。所以这里不再
  /// 自动 requestFocus —— 焦点由 `_SearchField` 的点击热区要，键盘跟着焦点来。
  void _openSearch() {
    if (_searchMode) return;
    // 顺手切回主页：搜索搜的是曲库，结果只长在主页那一页上；而且 IndexedStack
    // 里未选中的页是不布局的（Visibility + Offstage），停在「我的」页签上
    // 打开搜索，连结果列表都不会被构建。
    setState(() {
      _tab = AppTab.home;
      _searchMode = true;
    });
    _playMorph(open: true);
  }

  /// 退出搜索态。用户点 × 的口径是「清空并退出」：只把输入框关了、把过滤后
  /// 的结果留在主页上没有意义 —— 底栏恢复后看不出列表为什么是短的。
  void _exitSearch() {
    _searchFocus.unfocus();
    _searchController.clear();
    _prefetchFirst = -1;
    setState(() {
      _query = '';
      _searchMode = false;
    });
    _playMorph(open: false);
  }

  /// 把底栏往目标形态送：走库的那条 iOS 27 弹簧（打开 ζ≈0.76、收起 ζ≈0.86）。
  ///
  /// 系统开了「减少动效」就直接摆位 —— 不播 400ms 的弹簧，也不占 ticker。
  /// 注意只能在**事件回调**里调，不能进 build：`jumpTo` 会 `notifyListeners`，
  /// 在 build 里调就成了「一帧建一次、每次都通知自己重建」。
  void _playMorph({required bool open}) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _morph.jumpTo(open ? 1 : 0);
    } else if (open) {
      _morph.open();
    } else {
      _morph.close();
    }
  }

  /// 左侧九宫格：回到主页 —— 收起搜索，并让列表回到顶部。
  void _backHome() {
    if (_searchMode) _exitSearch();
    if (_tab != AppTab.home) setState(() => _tab = AppTab.home);
    if (_listController.hasClients) {
      _listController.animateTo(
        0,
        duration: Motion.slide,
        curve: Motion.easeOut,
      );
    }
  }

  /// 九宫格被长按：回主页，并把**这一根手指**交接给底栏。
  ///
  /// 用户 2026-11-29：「长按左侧四个方块的按键时，应该直接回到主页并保持手指
  /// 在主页 tab 栏上的长按状态，长按松手后也不要返回，长按回到主界面可以直接
  /// 拖动」。
  ///
  /// 为什么不能「直接换掉 widget 就完事」：按下那一刻命中的是搜索栏里的九宫格，
  /// Flutter 的手势链在 pointer down 时就固定了，换掉 widget 等于把这条链拆了，
  /// 后续的移动/抬起再也不会到达新出现的底栏 —— 表现就是「回到主页了，但手指
  /// 成了空气」。所以这里做两步：
  ///
  /// 1. 先换形态（`_searchMode = false`），底栏在这一帧里建出来；
  /// 2. 下一帧用**同一坐标的合成指针**在底栏上按下，之后真手指的移动/抬起
  ///    原样转发过去（见 [_forwardHold] / [_releaseHold]）。
  ///
  /// 底栏收到的是完整的一次「按下 → 拖动 → 抬起」，按压膨胀、跟手拖拽、松手
  /// 回弹都是库自己的动画，不是假装出来的。松手之后 `_handoffActive` 归位，
  /// 形态停在主页，不会退回搜索态。
  void _startHandoff(Offset globalPosition) {
    final pointer = _holdPointer;
    if (pointer == null) return;
    // 和点一下九宫格同一个口径：退出搜索、清空关键词、列表回顶。
    _searchFocus.unfocus();
    _searchController.clear();
    _prefetchFirst = -1;
    setState(() {
      _query = '';
      _searchMode = false;
      _tab = AppTab.home;
    });
    // 这里**不播弹簧**：用户的要求是「落地就是底栏的按压态」。走 300ms 的
    // morph 的话，合成指针按下的那一刻面板还没长回来，手指会落在空气上。
    _morph.jumpTo(0);
    _holdPosition = globalPosition;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 这一帧里手指已经抬起来了（或者手指换了）：不要再补一次按下，
      // 否则底栏会卡在按压态上。
      if (!mounted || _holdPointer != pointer) return;
      _handoffActive = true;
      GestureBinding.instance.handlePointerEvent(PointerDownEvent(
        pointer: _handoffPointerId,
        device: _handoffDeviceId,
        kind: PointerDeviceKind.touch,
        position: _holdPosition,
      ));
    });
  }

  /// 转发真手指的移动给合成指针 —— 底栏的胶囊就是被它拖动的。
  void _forwardHold(PointerMoveEvent event) {
    if (event.pointer != _holdPointer) return;
    _holdPosition = event.position;
    if (!_handoffActive) return;
    GestureBinding.instance.handlePointerEvent(PointerMoveEvent(
      pointer: _handoffPointerId,
      device: _handoffDeviceId,
      kind: PointerDeviceKind.touch,
      position: event.position,
      delta: event.delta,
    ));
  }

  /// 真手指抬起/被取消：把同一次抬起补给合成指针，底栏的弹簧才走完。
  void _releaseHold(PointerEvent event) {
    if (event.pointer != _holdPointer) return;
    if (_handoffActive) {
      _handoffActive = false;
      GestureBinding.instance.handlePointerEvent(PointerUpEvent(
        pointer: _handoffPointerId,
        device: _handoffDeviceId,
        kind: PointerDeviceKind.touch,
        position: event.position,
      ));
    }
    _holdPointer = null;
  }

  /// 打开筛选与排序面板。
  ///
  /// 2026-11-29 用户要求：搜索态右侧那颗从「关闭搜索」改成「筛选」，点开就是
  /// 原来挂在结果列表最上面的那份筛选排序，而列表里那个入口可以去掉了。
  ///
  /// 用半屏底部弹出层而不是整页：改一个条件就想看见结果条数变没变，整页跳转
  /// 会把「改完到底剩几首」藏在返回之后。
  Future<void> _openFilterSheet() async {
    // 键盘先收：面板要占下半屏，键盘留着只会把可点区域挤没。
    _searchFocus.unfocus();
    await showModalBottomSheet<void>(
      sheetAnimationStyle: Motion.modalStyle(context),
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .32),
      builder: (_) => _FilterPanelFrame(
        activeCount: _filters.count + _levels.length + _difficulties.length,
        child: AnimatedBuilder(
          animation: _filterRevision,
          builder: (_, __) => _filterPanelBody(context),
        ),
      ),
    );
  }

  /// 筛选面板的内容 —— 原来那张「筛选卡」展开后的全部控件，一件不少。
  ///
  /// 用 `SingleChildScrollView` 而不是 `ListView.builder`：这一整块只有几十个
  /// 控件，却要保证「三栏下拉 + 所有分组」全都在树上 —— 懒构建会在面板刚弹出
  /// 时漏掉视口外那几栏（小屏 320dp 上直接读成「面板里没有排序」）。
  Widget _filterPanelBody(BuildContext context) => SingleChildScrollView(
        key: const ValueKey('filter-sheet'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 当前排序组合：面板里改了排序它就跟着变（这一层在 AnimatedBuilder
            // 里重建），不用退回去看列表才知道现在按什么排的。
            Text(_sortStatus,
                style: TextStyle(color: context.inkMuted, fontSize: 12)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(
                  onPressed: () => _changed(() {
                        _filters = SongFilters.empty;
                        _difficulties.clear();
                        _levels.clear();
                      }),
                  child: const Text('清空全部筛选')),
              OutlinedButton(
                  onPressed: _resetSortSlots, child: const Text('重置排序')),
            ]),
            const SizedBox(height: 12),
            // 三栏对应游戏里三组设置，各选一个、可同时生效：
            // 分类（怎么分段）→ 排序（段内顺序）→ 对手榜（哪项分数）。
            // 快照里没有数据的项照表格列出来，但灰掉不可选。
            _sortDropdown<TabGroup>(
              keyPrefix: 'tab-group',
              value: _tabGroup,
              options: TabGroup.values,
              labelOf: (v) => v.label,
              enabledOf: (v) => v.available,
              onChanged: _query.trim().isNotEmpty
                  ? null
                  : (v) => _changed(() => _tabGroup = v),
            ),
            _sortDropdown<TabSort>(
              keyPrefix: 'tab-sort',
              value: _tabSort,
              options: TabSort.values,
              labelOf: (v) => v.label,
              enabledOf: (v) => v.available,
              onChanged: _query.trim().isNotEmpty
                  ? null
                  : (v) => _changed(() => _tabSort = v),
            ),
            _sortDropdown<RivalScore>(
              keyPrefix: 'rival-score',
              value: _rivalScore,
              options: RivalScore.values,
              labelOf: (v) => v.label,
              enabledOf: (v) => v.available,
              onChanged: _query.trim().isNotEmpty
                  ? null
                  : (v) => _changed(() => _rivalScore = v),
            ),
            const AppSectionTitle('难度'),
            Wrap(spacing: 6, children: [
              for (var i = 0; i < 5; i++)
                FilterChip(
                    // 选中只变底色，不加对勾（2026-11-29 用户要求）。
                    showCheckmark: false,
                    label: Text(difficultyNames[i]),
                    selected: _difficulties.contains(i),
                    onSelected: (yes) => _changed(() =>
                        yes ? _difficulties.add(i) : _difficulties.remove(i)))
            ]),
            _filterGroup('分类', _genres, _filters.genres,
                (v) => _filters = _filters.copyWith(genres: v)),
            _filterGroup('版本', _releases, _filters.releaseTags,
                (v) => _filters = _filters.copyWith(releaseTags: v)),
            const AppSectionTitle('等级'),
            Wrap(spacing: 6, children: [
              for (final level in _levelChoices)
                FilterChip(
                    // 选中只变底色，不加对勾（2026-11-29 用户要求）。
                    showCheckmark: false,
                    label: Text(level),
                    selected: _levels.contains(level),
                    onSelected: (yes) => _changed(
                        () => yes ? _levels.add(level) : _levels.remove(level)))
            ]),
            _characterFilterGroup(
                _homeCharacters,
                _otherCharacters,
                _filters.characters,
                (v) => _filters = _filters.copyWith(characters: v)),
          ],
        ),
      );

  Widget _filterGroup(String title, List<String> values, Set<String> selected,
          ValueChanged<Set<String>> update) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AppSectionTitle(title),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final v in values)
            FilterChip(
                // 选中只变底色，不加对勾（2026-11-29 用户要求）。
                showCheckmark: false,
                label: Text(v),
                selected: selected.contains(v),
                onSelected: (yes) => _changed(() {
                      final next = {...selected};
                      yes ? next.add(v) : next.remove(v);
                      update(next);
                    }))
        ]),
      ]);

  /// 角色筛选：本家与非本家分两段，中间留一行空隙。
  Widget _characterFilterGroup(List<String> home, List<String> other,
      Set<String> selected, ValueChanged<Set<String>> update) {
    Widget chips(List<String> values) =>
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final v in values)
            FilterChip(
                // 选中只变底色，不加对勾（2026-11-29 用户要求）。
                showCheckmark: false,
                label: Text(v),
                selected: selected.contains(v),
                onSelected: (yes) => _changed(() {
                      final next = {...selected};
                      yes ? next.add(v) : next.remove(v);
                      update(next);
                    }))
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const AppSectionTitle('角色'),
      if (home.isNotEmpty) chips(home),
      if (home.isNotEmpty && other.isNotEmpty) const SizedBox(height: 18),
      if (other.isNotEmpty) chips(other),
    ]);
  }

  /// 结果为空时的文案。三种「空」不是一回事，之前一律写「曲库是空的」——
  /// 于是选了分类 + 角色、交集为空的时候，界面在说图书馆没书。
  String _emptyLabel(Dataset? dataset) {
    if (_query.trim().isNotEmpty) return '没有匹配的曲目';
    if (dataset == null || dataset.songs.isEmpty) return '曲库是空的';
    if (_filters.count > 0 || _levels.isNotEmpty || _difficulties.isNotEmpty) {
      return '没有符合筛选条件的曲目';
    }
    return '曲库是空的';
  }

  Widget _buildResults(Dataset? dataset, List<SongGroup> groups,
      {required double searchBarClearance}) {
    final results = [for (final group in groups) ...group.songs];
    if (dataset == null) {
      return SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.library_music_outlined,
                size: 48,
                color: AppPalette.magenta,
              ),
              const SizedBox(height: 14),
              Text(widget.status, textAlign: TextAlign.center),
              if (widget.error != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    widget.error!,
                    style: const TextStyle(color: AppPalette.danger),
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: widget.busy ? null : widget.onUpdate,
                child: Text(widget.busy ? '正在下载…' : '下载曲库'),
              ),
            ],
          ),
        ),
      );
    }
    if (results.isEmpty) {
      final label = Text(
        _emptyLabel(dataset),
        style: TextStyle(color: context.inkFaint),
        textAlign: TextAlign.center,
      );
      if (!_searchMode) return Center(child: label);
      // 搜索态即使 0 首也不能是光秃秃一句「没有匹配」：筛选入口现在在底栏
      // 右侧那颗圆钮上（2026-11-29 起），但用户得看得见「筛过头了，去改条件」
      // 这条提示，否则只会以为曲库里没有这首歌。
      return ListView(
        // 一滚就收键盘：搜索栏靠焦点决定「三段式 / 胶囊吃满」，键盘不收起
        // 就回不到三段式那一态（回主页的九宫格在那一态里）。
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(15, 24, 15, searchBarClearance),
        children: [
          SizedBox(height: 160, child: Center(child: label)),
        ],
      );
    }
    final reasons = _query.isEmpty
        ? const <String, String>{}
        : {
            for (final hit in _engine!.search(_query))
              hit.song.id: hit.reason ?? '',
          };
    final extent = rowExtentOf(context);
    // 首屏：前 6 张直接排队。queue 按文件名去重，所以重复构建不会重复请求，
    // 而已被可见卡片在取的图会命中缓存管理器的 in-flight 合并，不会多打一次。
    // 判重用 O(1) 的 contains —— `seen` 是 O(n) 拷贝，滚过一千首后每次 build
    // 都会白复制一个千元素集合。
    if (!_jackets.contains(results.first.artwork)) {
      _prefetchAhead(results, 0, extent);
    }
    // 组头和卡片拍平到同一个 ListView：分组标题跟着列表一起滚，不单独吸顶。
    //
    // 搜索态以前在这里插一张「筛选卡」当首项，2026-11-29 用户要求把它撤掉：
    // 筛选改由底栏右侧那颗圆钮打开（半屏弹出层），列表首项不再占用。
    final items = <Object>[];
    for (final group in groups) {
      if (group.label.isNotEmpty) {
        items.add((label: group.label, count: group.songs.length));
      }
      items.addAll(group.songs);
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        // 滚动中只做预取；底栏的玻璃由库自己管，不需要在这里切换降级模式。
        if (notification is ScrollUpdateNotification) {
          _prefetchAhead(results, notification.metrics.pixels, extent);
        }
        return false;
      },
      child: ListView.builder(
        key: const PageStorageKey("song-list"),
        controller: _listController,
        // 同上：滚动即收键盘，搜索栏才能退回三段式。
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: items.length,
        // **1.5 屏**而不是 3 屏。这张卡的构建成本不低（IntrinsicHeight 一次
        // 预测量 + 两个 WordSafeText 各自跑 TextPainter + 平铺电路纹理），
        // 单张实测 3.5~4.3ms。3 屏 = 每侧多养 2 张，滚动一屏要构建 6~9 张，
        // UI 线程直接超帧。1.5 屏够防白屏，每帧只构建 3~5 张。
        scrollCacheExtent: ScrollCacheExtent.pixels(extent * 1.5),
        padding: EdgeInsets.fromLTRB(
            15,
            24,
            15,
            // 底栏高度 + 底边距 + 16dp 呼吸位。以前这里借的是旧圆钮的
            // `BottomControls.bottom`，换成导航栏后两者不再相关：顶部留白
            // 由 SafeArea 保证，这里只需固定一份让首屏不贴边。
            //
            // 搜索态换成搜索栏的避让量：那条栏拉伸到屏幕两端、高度相同，
            // 但底边距不一样（键盘弹起时只有 10dp 的缝）。
            _searchMode
                ? searchBarClearance
                : LiquidGlassBar.clearance(context)),
        itemBuilder: (context, index) {
          final item = items[index];
          if (item is ({String label, int count})) {
            return _GroupHeader(
              key: ValueKey('group-${item.label}'),
              label: item.label,
              count: item.count,
            );
          }
          final song = item as Song;
          return SongCardView(
            song: song,
            reason: reasons[song.id]?.isEmpty == true ? null : reasons[song.id],
            onTap: () => Navigator.of(
              context,
            ).push(AppRoute(builder: (_) => DetailScreen(song: song))),
          );
        },
      ),
    );
  }

  void _openB50() => Navigator.of(context).push(
        AppRoute(
          builder: (_) => B50Screen(
            dataset: widget.dataset,
            onOpenChart: (context, song, chart, musicId) =>
                Navigator.of(context).push(AppRoute(
              builder: (_) => _ChartInfoScreen(
                song: song,
                initialChart: chart,
                musicId: musicId,
              ),
            )),
          ),
        ),
      );

  void _openSettings() => Navigator.of(context).push(
        AppRoute(
          builder: (_) => SettingsScreen(
              scheme: widget.scheme,
              onChange: widget.onScheme,
              themeMode: widget.themeMode,
              onThemeMode: widget.onThemeMode,
              dataSection: ValueListenableBuilder<int>(
                valueListenable: _libraryTick,
                builder: (_, tick, __) => DataUpdateSection(
                  dataset: widget.dataset,
                  status: widget.status,
                  error: widget.error,
                  busy: widget.busy,
                  progress: widget.progress,
                  revision: widget.revision,
                  onUpdate: widget.onUpdate,
                  onClear: widget.onClear,
                  loadBytes: widget.loadLocalBytes,
                ),
              )),
        ),
      );
  void _openAbout() => Navigator.of(context).push(
        AppRoute(
          // 放在 ValueListenableBuilder 里，而不是直接构造 —— 否则这页会一直
          // 显示入栈那一刻的曲库统计（删库之后仍然写着 1112 首、按钮还能点）。
          builder: (_) => ValueListenableBuilder<int>(
            valueListenable: _libraryTick,
            builder: (_, tick, __) => AboutScreen(
              dataset: widget.dataset,
              status: widget.status,
              error: widget.error,
              busy: widget.busy,
              revision: tick,
              loadBytes: widget.loadLocalBytes,
              loadLicense: loadFontLicenseText,
              onUpdate: widget.onUpdate,
              onClear: widget.onClear,
            ),
          ),
        ),
      );
}

/// 筛选与排序面板的外框：半屏、圆角、顶部一条品红（和 App 里其他面板同一族）。
///
/// 2026-11-29 用户选定「半屏底部弹出面板」：从底部滑出、盖住下半屏，上半屏仍
/// 看得见结果；点遮罩或下滑收起。内容由调用方给（`_filterPanelBody`），
/// 每次改动通过 `AnimatedBuilder` 重建，选中态立刻跟手。
class _FilterPanelFrame extends StatelessWidget {
  const _FilterPanelFrame({required this.child, required this.activeCount});

  final Widget child;

  /// 当前生效的筛选条数：标题右侧那行「已选 N 项」，0 项就不显示。
  final int activeCount;

  @override
  Widget build(BuildContext context) => Container(
        // 0.78 屏高：再多会把结果区完全盖死，再少装不下「分类 + 版本 + 等级 +
        // 角色 + 三栏排序」这一长串（内容本身可滚，高度只是给个舒服的起点）。
        height: MediaQuery.sizeOf(context).height * .78,
        decoration: BoxDecoration(
          color: context.canvas,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          border: const Border(
              top: BorderSide(color: AppPalette.magenta, width: 4)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 抓手：只有视觉作用（真正的下滑关闭由 modal 自己提供）。
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.outline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                child: Row(children: [
                  const Text('筛选与排序',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  if (activeCount > 0) ...[
                    const SizedBox(width: 8),
                    Text('已选 $activeCount 项',
                        style:
                            TextStyle(fontSize: 13, color: context.inkMuted)),
                  ],
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('完成'),
                  ),
                ]),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      );
}

/// 长按复制的统一反馈：写剪贴板 + 一次短震动 + 一根玻璃胶囊提示。
///
/// 提示**不是弹窗**（2026-11-27 用户要求）：外观沿用底栏搜索键那套液态玻璃，
/// 在中下部浮现约 1 秒，且完全惰性 —— 点、长按、拖拽都没反应，
/// 由 `GlassHint` 保证。震动仍然保留（胶囊要抬眼才看得见）。
void _copyToClipboard(String text, String label) {
  Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.mediumImpact();
  glassHint.show('已复制 $label');
}

/// 详情页的复制口径：**长按哪一项就只复制哪一项**。
///
/// 缺值（null、空串、界面上的占位「—」）一律不挂手势 —— 复制一个「—」既没
/// 意义也容易让人以为拿到了数据。返回 null 就是「这块不可长按」。
VoidCallback? _copyCallback(String? text, String label) {
  final value = text?.trim();
  if (value == null || value.isEmpty || value == '—') return null;
  return () => _copyToClipboard(value, label);
}

/// 给一段已有的内容挂上自己的复制手势（值缺失时原样返回，不加手势）。
Widget _copyable(String? text, String label, Widget child) {
  final onLongPress = _copyCallback(text, label);
  if (onLongPress == null) return child;
  return AppLongPress(onLongPress: onLongPress, child: child);
}

class SongCardView extends StatelessWidget {
  const SongCardView(
      {super.key,
      required this.song,
      this.reason,
      required this.onTap,
      this.height});
  final Song song;
  final String? reason;
  final VoidCallback onTap;
  final double? height;
  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width <= 350;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // 封面对读曲名没有帮助，2.0 字号下把它收小一点：320 宽时文字列只有
    // 162dp，「ＧＯ！ＧＯ！」这种 6 个全角字符要 204dp，标题要么被断词、要么
    // 缩到 26.7 —— 和作者名（26）一样大，标题层级就没了。让出 24dp 之后
    // 标题能停在 31，读起来还是「标题」。更宽的屏幕上文字列本来就够，不动。
    final image = narrow ? (scale >= 1.8 ? 64.0 : 88.0) : 104.0;
    // 卡片宽度 = 屏宽 − 列表左右各 15；文字列再让开卡片内边距 12×2、封面、
    // 间距和右侧 6dp 的留白。宽度得在这里算好传给 WordSafeText —— 卡片内部
    // 套着 IntrinsicHeight，里面再放 LayoutBuilder 会抛 intrinsic 断言。
    final textWidth = MediaQuery.sizeOf(context).width -
        30 -
        24 -
        image -
        (narrow ? 10 : 12) -
        6;
    final fonts = FontRoles.of(context);
    final fallback =
        fonts.content == 'Official' ? const ['MPLUS1p'] : null;
    final minimum = height ?? (narrow ? 215.0 : 231.6875);
    final artistName = (song.artist ?? '').trim();
    final genre = (song.genre ?? '').trim();
    final hasLeadText = genre.isNotEmpty || song.isNew || reason != null;
    // 「LEVEL」标签宽度必须跟着字号长：原来 scale > 1.2 时固定 76dp，
    // 2.0 字号下 12px 变 24px，「LEVEL」放不进 76dp，被硬断成「LEVE / L」。
    // 46 × 字号 是量的实际宽度（1.6 → 73.6，2.0 → 92），下限 76 保持原样。
    final levelLabelWidth =
        scale > 1.2 ? math.max(76.0, 46 * scale) : (narrow ? 46.0 : 54.0);
    final charts = {for (final c in song.playableCharts) c.difficulty: c};
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PressScale(
        // 整行宽的卡片不能用 .94 那种幅度：360dp 会缩掉 22dp，看着像跳了一下。
        // .985 只动 5dp，刚好够「按到了」。
        scale: .985,
        // RepaintBoundary 把卡片内容隔成独立 layer。ListView 自带的边界在
        // PressScale **外面**，所以缩放一动就要重画整卡（平铺电路纹理 + 白字
        // + 4 个难度环）。而**每次开始滚动都会触发一次按压动画**
        // （onPointerDown 立刻 down，位移超 8dp 才取消）—— 等于一滑就把一张卡
        // 拖进 240ms 的重绘区，这是「起手那一下顿」的直接来源。
        // 隔开后缩放只更新 layer 的 transform，内容不再重画。
        child: RepaintBoundary(
          // 长按复制曲名（2026-11-26）。InkWell 的 onLongPress 写死 500ms，
          // 复制手势统一走 AppLongPress（300ms），所以套在 Material 外面。
          // 长按先被外层识别 → InkWell 的 tap 在竞技场里被拒，不会误进详情页。
          child: AppLongPress(
            onLongPress: () => _copyToClipboard(song.title, '曲名'),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                child: ClipPath(
                  clipper: const _SongCardClipper(18),
                  child: CustomPaint(
                    foregroundPainter: ChamferOutlinePainter(
                      18,
                      context.outline,
                      1,
                    ),
                    child: Container(
                      key: ValueKey('card-${song.id}'),
                      constraints: BoxConstraints(minHeight: minimum),
                      decoration: BoxDecoration(
                          color: context.card, image: context.cardCircuit),
                      child: IntrinsicHeight(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                            Expanded(
                                child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        12, 12, 12, 12),
                                    child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                              key:
                                                  ValueKey('jacket-${song.id}'),
                                              width: image,
                                              height: image,
                                              decoration: BoxDecoration(
                                                  border: Border.all(
                                                      color: Colors.black,
                                                      width: 3)),
                                              child: _Jacket(
                                                  artwork: song.artwork,
                                                  size: image - 6)),
                                          SizedBox(width: narrow ? 10 : 12),
                                          Expanded(
                                              child: Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          right: 6),
                                                  child: Column(
                                                      key: ValueKey(
                                                          'info-${song.id}'),
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        if (genre.isNotEmpty)
                                                          Text(genre,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                  color: Color(genreColors[song
                                                                          .genreId] ??
                                                                      AppPalette
                                                                          .magenta
                                                                          .toARGB32()),
                                                                  fontSize: 12,
                                                                  height: 1.4,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold)),
                                                        if (song.isNew)
                                                          Text('NEW',
                                                              style: TextStyle(
                                                                  color: context
                                                                      .cardInk,
                                                                  fontSize: 9)),
                                                        if (reason != null)
                                                          Text(reason!,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                  color: context
                                                                      .cardMuted,
                                                                  fontSize:
                                                                      10)),
                                                        Padding(
                                                            padding:
                                                                EdgeInsets.only(
                                                                    top:
                                                                        hasLeadText
                                                                            ? 4
                                                                            : 0,
                                                                    bottom: 6),
                                                            child: WordSafeText(
                                                                song.title,
                                                                // 2.0 字号 + 320 宽下「GO!GO!」比文字列
                                                                // 还宽，原来被硬断成「GO!G / O!」。
                                                                minScale: .72,
                                                                maxLines: 2,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                maxWidth:
                                                                    textWidth,
                                                                style: TextStyle(
                                                                    fontFamily:
                                                                        fonts
                                                                            .content,
                                                                    fontFamilyFallback:
                                                                        fallback,
                                                                    color: context
                                                                        .cardInk,
                                                                    fontSize:
                                                                        narrow
                                                                            ? 17
                                                                            : 18,
                                                                    height:
                                                                        1.35,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .bold))),
                                                        Text(
                                                            'ARTIST: ${artistName.isEmpty ? '—' : artistName}',
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                                fontFamily: fonts
                                                                    .content,
                                                                fontFamilyFallback:
                                                                    fallback,
                                                                fontSize: 13,
                                                                height: 1.5,
                                                                color: context
                                                                    .cardMuted,
                                                                fontWeight: context
                                                                        .isDark
                                                                    ? FontWeight
                                                                        .w500
                                                                    : FontWeight
                                                                        .w600)),
                                                      ]))),
                                        ]))),
                            Container(
                                key: ValueKey('levels-${song.id}'),
                                constraints:
                                    const BoxConstraints(minHeight: 48),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                    color: Colors.transparent,
                                    border: Border(
                                        top: BorderSide(
                                            color: context.outline))),
                                child: Row(children: [
                                  SizedBox(
                                      width: levelLabelWidth,
                                      child: Text('LEVEL',
                                          style: TextStyle(
                                              fontFamily: fonts.numeric,
                                              fontSize: 12,
                                              color: context.cardMuted))),
                                  Expanded(child: Builder(builder: (context) {
                                    final available =
                                        MediaQuery.sizeOf(context).width -
                                            30 -
                                            24 -
                                            levelLabelWidth;
                                    final items = charts.values.toList();
                                    final columns = math.max(1, items.length);
                                    final cell =
                                        (available - (columns - 1) * 5) /
                                            columns;
                                    return Wrap(
                                        spacing: 5,
                                        runSpacing: 6,
                                        children: [
                                          for (final chart in items)
                                            SizedBox(
                                                width: cell,
                                                child: Center(
                                                    child: DifficultyRing(
                                                        chart: chart,
                                                        label:
                                                            song.displayLevel(
                                                                chart))))
                                        ]);
                                  })),
                                ])),
                            Container(
                                key: ValueKey('character-${song.id}'),
                                constraints:
                                    const BoxConstraints(minHeight: 34),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 7),
                                decoration: BoxDecoration(
                                    color: Colors.transparent,
                                    border: Border.all(
                                        color: context.outline, width: 3)),
                                // 2.0 字号下一行塞不下标签和角色名：Row 只能把
                                // 「Character : 」压成两行，冒号独占一行很难看。
                                // 大字号时改成分行排（标签一行、角色名一行），
                                // 1.0/1.6 仍走原来的单行 Row，视觉不变。
                                child: scale >= 1.8
                                    ? Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                            Text('Character : ',
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    height: 1.25,
                                                    color: context
                                                        .characterMuted)),
                                            Text(song.character ?? '—',
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    height: 1.25,
                                                    color: context.characterInk,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          ])
                                    : Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                            Flexible(
                                                child: Text('Character : ',
                                                    style: TextStyle(
                                                        fontSize: 13,
                                                        height: 1.25,
                                                        color: context
                                                            .characterMuted))),
                                            const SizedBox(width: 8),
                                            Expanded(
                                                child: Text(
                                                    song.character ?? '—',
                                                    style: TextStyle(
                                                        fontSize: 13,
                                                        height: 1.25,
                                                        color: context
                                                            .characterInk,
                                                        fontWeight:
                                                            FontWeight.bold))),
                                          ])),
                          ])),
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

class _SongCardClipper extends CustomClipper<Path> {
  const _SongCardClipper(this.size);
  final double size;
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width - size, 0)
    ..lineTo(s.width, size)
    ..lineTo(s.width, s.height)
    ..lineTo(0, s.height)
    ..close();
  @override
  bool shouldReclip(covariant _SongCardClipper oldClipper) =>
      oldClipper.size != size;
}

class DifficultyRing extends StatelessWidget {
  const DifficultyRing({super.key, required this.chart, required this.label});
  final Chart chart;
  final String label;
  @override
  Widget build(BuildContext context) {
    final color =
        difficultyTones[chart.difficulty.clamp(0, difficultyTones.length - 1)];
    return CustomPaint(
        painter: _DifficultyRingPainter(color),
        child: Container(
          width: MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 42 : 34,
          height: MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 42 : 34,
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Text(label,
                  style: TextStyle(
                    fontFamily: FontRoles.of(context).numeric,
                    fontSize: 15,
                    color: context.cardInk,
                    fontWeight: FontWeight.bold,
                  )),
            ),
          ),
        ));
  }
}

class _DifficultyRingPainter extends CustomPainter {
  const _DifficultyRingPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFF787878);
    canvas.drawOval(rect, paint);
    canvas.drawArc(
        rect, -math.pi / 2, math.pi / 2, false, paint..color = color);
  }

  @override
  bool shouldRepaint(_DifficultyRingPainter old) => old.color != color;
}

class _Jacket extends StatefulWidget {
  const _Jacket({required this.artwork, required this.size});
  final String? artwork;
  final double size;
  @override
  State<_Jacket> createState() => _JacketState();
}

class _JacketState extends State<_Jacket> {
  int _attempt = 0;
  Timer? _timer;
  @override
  void didUpdateWidget(covariant _Jacket oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artwork != widget.artwork) {
      _timer?.cancel();
      _timer = null;
      _attempt = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artwork = widget.artwork;
    if (artwork == null) return _placeholder();
    final url = '${jacketBases[_attempt]}$artwork';
    // **按显示尺寸解码，不要按原图**。曲绘源图普遍 512² 甚至更大，而卡片上
    // 只显示 88/104dp；按原尺寸解码 = 每张多解 4~30 倍像素、多占 1~4MB，
    // 滚动时不断有新图进出内存缓存 → 解码 + 纹理上传 + GC 抖动全砸在滚动帧上。
    // `memCacheWidth` 只影响**内存里解码后的位图**，磁盘缓存仍是原文件，
    // 所以与预取（`DefaultCacheManager.downloadFile` 按 cacheKey 取）互不干扰。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = (widget.size * dpr).round();
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: CachedNetworkImage(
        key: ValueKey('$artwork@$_attempt'),
        imageUrl: url,
        // 缓存键必须与镜像无关：默认键就是 URL，换镜像等于换一条缓存记录，
        // A 线路挂掉改用 B 取到的图，等 A 恢复后又要重下一遍。
        cacheKey: artwork,
        memCacheWidth: px,
        memCacheHeight: px,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        fadeInDuration: Duration.zero,
        placeholder: (_, __) => _placeholder(),
        errorWidget: (_, __, ___) {
          if (_attempt < jacketBases.length - 1 && _timer == null) {
            _timer = Timer(Duration(seconds: _attempt == 0 ? 2 : 5), () {
              if (mounted) setState(() => _attempt++);
              _timer = null;
            });
          }
          return _placeholder();
        },
      ),
    );
  }

  Widget _placeholder() => Container(
        width: widget.size,
        height: widget.size,
        color: const Color(0xFF353535),
        child: const Icon(
          Icons.music_note,
          color: AppPalette.onCardFaint,
          size: 20,
        ),
      );
}

/// 列表里的分组标题（分类 / 角色 / 版本 / 等级 / 五十音行 …）。
///
/// 跟着列表一起滚，不吸顶：吸顶要套 SliverPersistentHeader，而这里的组头
/// 只在「分类」这类分组下出现，吸顶反而会让第一张卡片被压掉一截。
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({super.key, required this.label, required this.count});
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 14,
              decoration: BoxDecoration(
                color: AppPalette.magenta,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.cardInk,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$count',
              style: TextStyle(color: context.cardMuted, fontSize: 12),
            ),
          ],
        ),
      );
}

/// 乐曲详情页。
///
/// 外层只做一件与内容无关的事：套 `GlassPage`（内容捕获 + 玻璃提示宿主），
/// 并把左上角的返回钮作为 `overlay` 递进去 —— 那颗钮是玻璃，必须画在捕获层
/// 之外，否则它折的是自己。页面内容在 [_DetailBody] 里 —— 拆开是为了让详情页
/// 本身不必变成 Stateful，那个 backdrop 实例的生命周期交给 `GlassPage` 管。
class DetailScreen extends StatelessWidget {
  const DetailScreen({super.key, required this.song});
  final Song song;

  @override
  Widget build(BuildContext context) => BackSurface(
      buttonKey: const ValueKey('detail-back'), child: _DetailBody(song: song));
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({required this.song});
  final Song song;
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: PlayerBindingStore.instance,
      builder: (context, snapshot, _) => _build(
        context,
        (publicSongMusicId(song) ?? song.id).toString(),
      ),
    );
  }

  Widget _build(BuildContext context, String displayId) {
    final charts = song.playableCharts;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width <= 350;
    final stackedHeader = scale > 1.3 || width < 340;
    final jacketSize = stackedHeader ? 112.0 : (narrow ? 100.0 : 120.0);
    const detailColumnGap = 14.0;
    // 「对战角色」「标记」都是拼出来的值，界面显示与长按复制必须逐字一致 ——
    // 两处各拼一遍迟早走样，先算好再共用。
    final enemyText = [
      if (song.character != null) song.character!,
      if (song.enemyLevel != null) 'Lv ${song.enemyLevel}',
      if (song.enemyType != null) song.enemyType!,
    ].join(' ／ ');
    final markText = [
      if (song.isNew) '新曲',
      if (song.isBonus) 'ボーナストラック',
    ].join(' / ');
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(
              child: OfficialBackground(child: SizedBox.expand())),
          SafeArea(
            child: ListView(
              // 详情页没有底部控件（左下角不该出现菜单钮），所以不再给
              // `BottomControls.clearance` 那 90dp 的避让位——那是给固定底栏
              // 留的，按钮撤掉之后只会变成一截看不见内容的死区。底部安全区
              // 由外层 SafeArea 负责，这里只留一点收尾留白。
              padding: const EdgeInsets.fromLTRB(16, 74, 16, 18),
              children: [
                Chamfer(
                  fill: AppPalette.card,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SongDetailHeader(
                        song: song,
                        stacked: stackedHeader,
                        jacketSize: jacketSize,
                      ),
                      const SizedBox(height: 12),
                      Divider(height: 1, color: context.outline),
                      const SizedBox(height: 10),
                      // 左侧版本；右侧上排为 BPM / ID，下排分类横跨两列。
                      // 大字号或窄屏时仍退回版本横幅 + 单列信息行。
                      LayoutBuilder(builder: (context, constraints) {
                        final twoColumns =
                            !stackedHeader && constraints.maxWidth >= 260;
                        final releaseLogo = releaseLogoAsset(song.releaseTag);
                        Widget infoField(String label, String? value) {
                          if (!twoColumns) {
                            return AppInfoRow(label, value ?? '—',
                                onLongPress: _copyCallback(value, label));
                          }
                          return _summaryField(context, label, value);
                        }

                        // bright MEMORY Act 图自带 Act 编号，不再重复显示版本
                        // 小字（长按整块仍复制完整版本号）。未知标签没有
                        // logo 时退回文字字段，不显示空图。
                        final coversAct = stackedReleaseTags
                            .contains(song.releaseTag?.trim());
                        Widget versionBlock() {
                          if (releaseLogo == null) {
                            return infoField('版本', song.releaseTag);
                          }
                          return _copyable(
                            song.releaseTag,
                            '版本',
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('版本',
                                    style: TextStyle(
                                        color: context.cardMuted,
                                        fontSize: 12)),
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: double.infinity,
                                  height:
                                      releaseLogoBaseHeight(song.releaseTag) *
                                          scale.clamp(1.0, 1.6),
                                  child: Image.asset(
                                    releaseLogo,
                                    fit: BoxFit.contain,
                                    alignment: Alignment.centerLeft,
                                    filterQuality: FilterQuality.high,
                                    // 语义只标「版本」，不重复播报版本文案。
                                    semanticLabel: '版本 logo',
                                    errorBuilder: (_, __, ___) => Text(
                                      song.releaseTag ?? '—',
                                      style: TextStyle(
                                          color: context.cardInk, fontSize: 14),
                                    ),
                                  ),
                                ),
                                if (song.releaseTag != null && !coversAct)
                                  Text(song.releaseTag!,
                                      style: TextStyle(
                                          color: context.cardMuted,
                                          fontSize: 12)),
                              ],
                            ),
                          );
                        }

                        if (!twoColumns) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (releaseLogo != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: versionBlock(),
                                )
                              else
                                versionBlock(),
                              infoField('ID', displayId),
                              infoField('BPM', song.bpm?.toString()),
                              infoField('分类', song.genre),
                            ],
                          );
                        }

                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 与上方曲绘同宽，让右侧信息与曲名共用起边。
                            SizedBox(width: jacketSize, child: versionBlock()),
                            const SizedBox(width: detailColumnGap),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                          child: infoField(
                                              'BPM', song.bpm?.toString())),
                                      const SizedBox(width: 12),
                                      Expanded(
                                          child: infoField('ID', displayId)),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  infoField('分类', song.genre),
                                ],
                              ),
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
                const _Section(title: 'CHARTS', name: '难度'),
                if (charts.isEmpty)
                  const Text('当前数据集中没有可用谱面。')
                else
                  for (final chart in charts)
                    _ChartDetail(
                      chart: chart,
                      label: song.displayLevel(chart),
                      onView: () => Navigator.of(context).push(
                        AppRoute(
                          builder: (_) => _ChartInfoScreen(
                            song: song,
                            initialChart: chart,
                          ),
                        ),
                      ),
                    ),
                if (song.aliases.isNotEmpty) ...[
                  const _Section(title: 'ALIASES', name: '别名'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final alias in song.aliases)
                        _copyable(
                          alias,
                          '别名',
                          Chamfer(
                            fill: AppPalette.card,
                            padding: const EdgeInsets.all(9),
                            child: Text(
                              alias,
                              style: TextStyle(color: context.cardInk),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                // 所有字段都可能为空（例如只有 id 与曲名的残缺条目）。
                // 原来无条件渲染整节，结果是一张没有内容的黑色薄片 ——
                // minimal 用例在 390@1.0 下就是一条突兀的空缝。整节跟着内容走。
                if (song.chapter != null ||
                    song.character != null ||
                    song.enemyLevel != null ||
                    song.enemyType != null ||
                    song.dateAdded != null ||
                    song.isNew ||
                    song.isBonus ||
                    song.copyright != null) ...[
                  const _Section(title: 'INFO', name: '信息'),
                  Chamfer(
                    fill: AppPalette.card,
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        if (song.chapter != null)
                          AppInfoRow('章节', song.chapter!,
                              onLongPress: _copyCallback(song.chapter, '章节')),
                        if (song.character != null ||
                            song.enemyLevel != null ||
                            song.enemyType != null)
                          AppInfoRow(
                            '对战角色',
                            enemyText,
                            onLongPress: _copyCallback(enemyText, '对战角色'),
                          ),
                        if (song.dateAdded != null)
                          AppInfoRow('更新日期', song.dateAdded!,
                              onLongPress:
                                  _copyCallback(song.dateAdded, '更新日期')),
                        if (song.isNew || song.isBonus)
                          AppInfoRow(
                            '标记',
                            markText,
                            onLongPress: _copyCallback(markText, '标记'),
                          ),
                        if (song.copyright != null)
                          AppInfoRow('版权', song.copyright!,
                              onLongPress: _copyCallback(song.copyright, '版权')),
                      ],
                    ),
                  ),
                ],
                if (song.wikiUrl != null ||
                    charts.any((chart) => chart.chartLink != null)) ...[
                  const _Section(title: 'LINKS', name: '外部链接'),
                  if (song.wikiUrl != null)
                    _LinkRow(label: '攻略 wiki', url: song.wikiUrl!),
                  for (final chart in charts)
                    if (chart.chartLink != null)
                      _LinkRow(
                        label: '${difficultyNames[chart.difficulty]} 谱面预览',
                        url: 'https://sdvx.in/ongeki/${chart.chartLink}.htm',
                      ),
                ],
              ],
            ),
          ),
          // 返回钮已经搬到 `GlassPage.overlay` 那一层（玻璃要画在捕获层之外），
          // 这里不再有底部/角落控件。
        ],
      ),
    );
  }

  Widget _summaryField(BuildContext context, String label, String? value) {
    return _copyable(
      value,
      label,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: TextStyle(color: context.cardMuted, fontSize: 12)),
          const SizedBox(height: 2),
          Text(value ?? '—',
              style: TextStyle(color: context.cardInk, fontSize: 15)),
        ],
      ),
    );
  }
}

/// Shared song artwork, title, reading and artist header.
class _SongDetailHeader extends StatelessWidget {
  const _SongDetailHeader(
      {required this.song, required this.stacked, required this.jacketSize});

  final Song song;
  final bool stacked;
  final double jacketSize;

  @override
  Widget build(BuildContext context) {
    final jacket = _jacket(context, jacketSize);
    if (stacked) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        jacket,
        const SizedBox(height: 12),
        _titleBlock(context, fitTitle: true),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      jacket,
      const SizedBox(width: 14),
      Expanded(child: _titleBlock(context, maxHeight: jacketSize)),
    ]);
  }

  /// 单行 + scaleDown 比让装饰符号掉行好，也避免在拉丁词中间断成「GO! G / O!」。
  ///
  /// [maxHeight] 用于横排（与曲绘并排）：右列整体高度不超过曲绘高度。
  /// 先按实际样式量出曲名与读音占掉的高度，剩下的才给作者；作者按实际行高
  /// 算出能放几行，超出用省略号收尾（数据集里最长作者名 131 字符，不封顶
  /// 会把右列拉到比曲绘高一倍）。
  Widget _titleBlock(BuildContext context,
      {bool fitTitle = false, double? maxHeight}) {
    final fonts = FontRoles.of(context);
    final titleStyle = TextStyle(
      fontFamily: fonts.content,
      fontSize: 20,
      height: 1.25,
      color: context.cardInk,
      fontWeight: FontWeight.bold,
    );
    final artist = (song.artist ?? '').trim();
    final kana = (song.titleKana ?? '').trim();
    final title = _copyable(
      song.title,
      '曲名',
      fitTitle
          ? LayoutBuilder(builder: (context, constraints) {
              final painter = TextPainter(
                text: TextSpan(text: song.title, style: titleStyle),
                textDirection: TextDirection.ltr,
                maxLines: 1,
                textScaler: MediaQuery.textScalerOf(context),
              )..layout();
              final ratio = painter.width <= 0
                  ? 1.0
                  : constraints.maxWidth / painter.width;
              painter.dispose();
              // 缩一点点就能放下 → 单行缩放，避免 ♥ 之类被挤到第二行。
              // 但需要缩到 70% 以下说明曲名太长（数据集里最长 52 字符），
              // 硬缩会让标题比正文还小，标题层级倒挂；这种情况宁可排两行。
              if (ratio >= .7) {
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(song.title, style: titleStyle),
                );
              }
              // 缩太多就放弃单行，改为完整换行 —— 曲名同样不 ellipsis。
              return WordSafeText(
                song.title,
                style: titleStyle,
                maxWidth: constraints.maxWidth,
              );
            })
          : WordSafeText(song.title, style: titleStyle),
    );

    Widget build({int? artistLines}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            if (kana.isNotEmpty) ...[
              const SizedBox(height: 5),
              _copyable(
                song.titleKana,
                '读音',
                Text(
                  song.titleKana!,
                  style: TextStyle(
                    color: context.cardMuted,
                    fontFamily: fonts.content,
                  ),
                ),
              ),
            ],
            // 列表可以省略，详情保留完整作者名以便阅读和复制；
            // 横排封顶时按行数截断（ellipsis），堆叠布局仍完整显示。
            if (artist.isNotEmpty) ...[
              const SizedBox(height: 7),
              if (artistLines == null)
                _copyable(
                  artist,
                  '作者',
                  WordSafeText(
                    artist,
                    minScale: .62,
                    style: TextStyle(color: context.cardMuted),
                  ),
                )
              else if (artistLines > 0)
                _copyable(
                  artist,
                  '作者',
                  WordSafeText(
                    artist,
                    minScale: .62,
                    maxLines: artistLines,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.cardMuted),
                  ),
                ),
            ],
          ],
        );

    if (maxHeight == null) return build();

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final scaler = MediaQuery.textScalerOf(context);
      final base = DefaultTextStyle.of(context).style;
      double measured(String text, TextStyle style) {
        if (text.isEmpty || width <= 0) return 0;
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout(maxWidth: width);
        final height = painter.height;
        painter.dispose();
        return height;
      }

      // 曲名走 WordSafeText：可能为了不断开长词按比例缩字号，量高时照同样的
      // 字号比例来，否则行数/行高对不上。
      final unitScale =
          widestUnitScale(song.title, titleStyle, scaler, width, .72);
      final titleTextStyle = base.merge(titleStyle);
      var used = measured(
        song.title,
        unitScale >= 1
            ? titleTextStyle
            : titleTextStyle.copyWith(
                fontSize: (titleStyle.fontSize ?? 14) * unitScale),
      );
      if (kana.isNotEmpty) {
        used += 5 +
            measured(
              kana,
              base.merge(TextStyle(
                  color: context.cardMuted, fontFamily: fonts.content)),
            );
      }
      var artistLines = 0;
      if (artist.isNotEmpty) {
        final available = maxHeight - used - 7;
        if (available > 0) {
          final style = base.merge(TextStyle(color: context.cardMuted));
          final painter = TextPainter(
            text: TextSpan(text: artist, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout(maxWidth: width);
          var consumed = 0.0;
          for (final line in painter.computeLineMetrics()) {
            // 行高取整/亚像素误差留 0.5dp 余量，宁可少一行也不让末行探出曲绘底边。
            if (consumed + line.height > available + .5) break;
            consumed += line.height;
            artistLines++;
          }
          painter.dispose();
        }
      }
      return build(artistLines: artistLines);
    });
  }

  /// 曲绘：点一下全屏查看。没有曲绘（残缺条目）时不响应点击。
  Widget _jacket(BuildContext context, double size) {
    final artwork = song.artwork;
    final image = _Jacket(artwork: artwork, size: size);
    if (artwork == null) return image;
    return GestureDetector(
      key: const ValueKey('detail-jacket'),
      onTap: () => Navigator.of(context).push(
        // 全屏页也要有 backdrop：保存成功的提示是一根玻璃胶囊。
        // dark: true —— 这页是黑底，浅色主题下那颗胶囊得按深色画，
        // 否则黑字压在纯黑上看不见。
        AppRoute(
            builder: (_) => BackSurface(
                dark: true,
                buttonKey: const ValueKey('jacket-back'),
                child: _JacketViewer(artwork: artwork))),
      ),
      child: image,
    );
  }
}

/// 曲绘的全屏查看页：黑底、可双指放大，点任意处或左上角返回，右上角可保存。
///
/// 复用 `_Jacket` 而不是自己再写一份 `CachedNetworkImage` —— 换线路重试、
/// 缓存键、按尺寸解码那套逻辑都在里面，重复一遍必然走样。
class _JacketViewer extends StatefulWidget {
  const _JacketViewer({required this.artwork});
  final String artwork;

  @override
  State<_JacketViewer> createState() => _JacketViewerState();
}

/// 曲绘原始字节的取法。
///
/// 默认实现走 `DefaultCacheManager`：与卡片、详情页共用同一份磁盘缓存
/// （`cacheKey = artwork`），命中时不发网络请求，没命中它自己下载，
/// 多条线路依次试、全挂才算失败。
///
/// 做成可替换的变量只为测试 —— 真实实现必须有网络和磁盘，用例里没法跑。
@visibleForTesting
JacketBytesLoader jacketBytesLoader = _loadJacketBytes;

typedef JacketBytesLoader = Future<Uint8List> Function(String artwork);

Future<Uint8List> _loadJacketBytes(String artwork) async {
  final cache = DefaultCacheManager();
  Object? last;
  for (final base in jacketBases) {
    try {
      final file = await cache.getSingleFile('$base$artwork', key: artwork);
      return await file.readAsBytes();
    } catch (e) {
      last = e;
    }
  }
  throw last ?? Exception('no jacket source');
}

class _JacketViewerState extends State<_JacketViewer> {
  /// 保存中，防连点（一次保存要先取图、再写进相册，几百毫秒到几秒）。
  bool _saving = false;

  String get _artwork => widget.artwork;

  /// 存进相册。位置是 `Pictures/Ongeki Crate/`（Android 走 MediaStore，
  /// 相册与文件管理器都看得见）。
  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    glassHint.show('正在保存…');
    try {
      if (!await Gal.hasPermission(toAlbum: true) &&
          !await Gal.requestPermission(toAlbum: true)) {
        glassHint.show('没有存储权限，无法保存');
        return;
      }
      final bytes = await jacketBytesLoader(_artwork);
      final name = _artwork.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '');
      await Gal.putImageBytes(bytes,
          album: 'Ongeki Crate', name: 'ongeki-$name');
      glassHint.show('已保存到相册');
    } catch (e) {
      glassHint.show('保存失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              // 曲绘是方形的，让它在屏幕上尽可能大，但留出一点边距。
              onTap: () => BackSurface.pop(context),
              child: SafeArea(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: SizedBox.expand(
                    child: Center(
                      child: LayoutBuilder(builder: (context, constraints) {
                        final side = math.min(
                              constraints.maxWidth,
                              constraints.maxHeight,
                            ) -
                            24;
                        return _Jacket(artwork: _artwork, size: side);
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: SafeArea(
              child: Row(children: [
                _ViewerButton(
                  semantics: '保存图片',
                  icon: Icons.download_rounded,
                  busy: _saving,
                  onTap: _save,
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// 全屏页右上角的圆形钮（保存）。半透明黑底，压在曲绘上仍看得清。
class _ViewerButton extends StatelessWidget {
  const _ViewerButton({
    required this.semantics,
    required this.icon,
    required this.onTap,
    this.busy = false,
  });

  final String semantics;
  final IconData icon;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: !busy,
        label: semantics,
        child: InkWell(
          onTap: busy ? null : onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0x66000000),
              shape: BoxShape.circle,
            ),
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                : Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      );
}

class _ChartDetail extends StatelessWidget {
  const _ChartDetail({
    required this.chart,
    required this.label,
    required this.onView,
  });
  final Chart chart;
  final String label;
  final VoidCallback onView;

  List<String> get _counts => [
        if (chart.noteCount != null) '物量 ${chart.noteCount}',
        if (chart.bells != null) '铃铛 ${chart.bells}',
      ];

  /// 长按这张谱面卡复制的内容：难度 + 定数 · 物量/铃铛 · 谱师。
  ///
  /// 单行、`·` 分隔 —— 粘到聊天框里一眼能读，也不会像原来的整首复制那样
  /// 复制「另一个难度」的信息。
  String get _clipText {
    final designer = (chart.designer ?? '').trim();
    return [
      '${difficultyNames[chart.difficulty.clamp(0, 4)]} $label',
      if (_counts.isNotEmpty) _counts.join(' '),
      if (designer.isNotEmpty) '谱师 $designer',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final difficulty = chart.difficulty.clamp(0, 4);
    final name = difficultyNames[difficulty];
    final designer = (chart.designer ?? '').trim();
    final numeric = FontRoles.of(context).numeric;
    final details = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                  width: 5, height: 30, color: difficultyTones[difficulty]),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: WordSafeText(name,
                    style: TextStyle(
                      color: context.cardInk,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    )),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(label,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: context.cardInk,
                        fontFamily: numeric,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      )),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right, size: 20, color: context.cardMuted),
            ],
          ),
          if (designer.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 15, top: 2),
              child: Text(
                '谱师 $designer',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.cardMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.normal,
                ),
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Chamfer(
        fill: AppPalette.card,
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onView,
            child: AppLongPress(
              onLongPress: () => _copyToClipboard(_clipText, '$name 谱面'),
              child: details,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChartInfoScreen extends StatefulWidget {
  const _ChartInfoScreen({
    required this.song,
    required this.initialChart,
    this.musicId,
  });

  final Song song;
  final Chart initialChart;
  final int? musicId;

  @override
  State<_ChartInfoScreen> createState() => _ChartInfoScreenState();
}

class _ChartInfoScreenState extends State<_ChartInfoScreen> {
  final _store = PlayerBindingStore.instance;
  late final Future<bool> _loaded;
  late final List<Chart> _charts;
  late final PageController _pages;
  late int _index;
  int? _pagerPointer;
  int? _pressedPage;

  @override
  void initState() {
    super.initState();
    _charts = widget.song.playableCharts;
    _index = _charts
        .indexWhere((c) => c.difficulty == widget.initialChart.difficulty);
    if (_index < 0) _index = 0;
    _pages = PageController(initialPage: _index);
    _loaded = _store.load().then((_) => true, onError: (Object _) => false);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: '谱面详情',
      background: context.isDark
          ? const MusicBackdrop()
          : const OfficialBackground(child: SizedBox.expand()),
      overlay: _charts.length == 1
          ? null
          : (context, backdrop) => Positioned(
                left: 0,
                right: 0,
                bottom: MediaQuery.paddingOf(context).bottom + _pagerGap,
                child: Center(
                  child: Builder(
                      builder: (context) => _buildPager(context, backdrop)),
                ),
              ),
      // 不预留底部条带：内容一直铺到底，圆点按键直接浮在内容上方（GlassPage
      // 的捕获层在下面，玻璃能折到卡片）。滚动余量交给列表末尾的 padding。
      child: PageView.builder(
        controller: _pages,
        itemCount: _charts.length,
        onPageChanged: (index) => setState(() => _index = index),
        itemBuilder: (context, index) => _buildChart(context, _charts[index]),
      ),
    );
  }

  void _selectChart(BuildContext context, int index) {
    if (index == _index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: Motion.slide,
        curve: Motion.easeOut,
      );
    }
  }

  /// 底部切换圆点：高 23dp、距内容底 18.5dp，直接悬浮在页面内容上方。
  static const double _pagerHeight = 23;
  static const double _pagerGap = 18.5;

  /// 多难度时列表末尾留白：圆点顶在 41.5dp，再加 34.5dp 收尾间距，与原先
  /// 「底部留 52 + 列表尾距 24」的滚到底位置一致，最后一张卡不会被圆点挡住。
  static const double _pagerListInset = _pagerGap + _pagerHeight + 34.5;

  /// 难度圆点胶囊按键（与主页底栏同款液态玻璃），浮在内容上方，底部不另设栏。
  Widget _buildPager(BuildContext context, Backdrop backdrop) {
    const height = _pagerHeight;
    const inset = 10.0;
    const step = 13.0;
    final ink = LiquidGlassTheme.of(context).accent;
    final glow = Theme.of(context).brightness == Brightness.dark
        ? ink.withValues(alpha: .75)
        : const Color(0x99FFFFFF);
    return LiquidButton(
      key: const ValueKey('chart-pager-pill'),
      backdrop: backdrop,
      surfaceColor: LiquidGlassTheme.of(context).container,
      highlight: barRim,
      isInteractive: !MediaQuery.disableAnimationsOf(context),
      height: height,
      padding: EdgeInsets.zero,
      onPressed: () => _selectChart(
        context,
        _pressedPage ?? (_index + 1) % _charts.length,
      ),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        // Track the dot without competing with LiquidButton's press gesture.
        onPointerDown: (event) {
          if (_pagerPointer != null) return;
          _pagerPointer = event.pointer;
          _pressedPage = ((event.localPosition.dx - inset) / step)
              .floor()
              .clamp(0, _charts.length - 1);
        },
        onPointerUp: (event) {
          // The button dispatches its tap during the same pointer event.
          scheduleMicrotask(() => _clearPagerPointer(event.pointer));
        },
        onPointerCancel: (event) => _clearPagerPointer(event.pointer),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: inset),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _charts.length; i++)
                  Semantics(
                    key: ValueKey('chart-page-$i'),
                    button: true,
                    selected: i == _index,
                    label: difficultyNames[_charts[i].difficulty.clamp(0, 4)],
                    onTap: () => _selectChart(context, i),
                    child: SizedBox(
                      width: step,
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color:
                                i == _index ? ink : ink.withValues(alpha: .35),
                            shape: BoxShape.circle,
                            boxShadow: i == _index
                                ? [
                                    BoxShadow(
                                        color: glow,
                                        blurRadius: 4,
                                        spreadRadius: 1)
                                  ]
                                : null,
                          ),
                          child: const SizedBox.square(dimension: 6),
                        ),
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

  void _clearPagerPointer(int pointer) {
    if (_pagerPointer != pointer) return;
    _pagerPointer = null;
    _pressedPage = null;
  }

  Widget _buildChart(BuildContext context, Chart chart) {
    final level = widget.song.displayLevel(chart);
    final songTitle = widget.song.title;
    final difficulty = chart.difficulty.clamp(0, 4);
    final name = difficultyNames[difficulty];
    final designer = chart.designer?.trim() ?? '';
    final layers = chartLayersFor(chart.chartLink);
    final difficultyLabel = Row(
      children: [
        Container(width: 5, height: 30, color: difficultyTones[difficulty]),
        const SizedBox(width: 10),
        Expanded(
          child: WordSafeText(
            name,
            style: TextStyle(
              color: context.cardInk,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
    final difficultyHeader = Row(children: [
      Expanded(child: difficultyLabel),
      const SizedBox(width: 12),
      Text(level,
          style: TextStyle(
            color: context.cardInk,
            fontFamily: FontRoles.of(context).numeric,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          )),
    ]);
    final width = MediaQuery.sizeOf(context).width;
    final stacked =
        width < 340 || MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          key: PageStorageKey('chart-${chart.difficulty}'),
          primary: false,
          padding: EdgeInsets.fromLTRB(
              14, 0, 14, _charts.length > 1 ? _pagerListInset : 24),
          children: [
            Chamfer(
              circuitAlignment:
                  context.isDark ? Alignment.topLeft : Alignment.centerLeft,
              padding: const EdgeInsets.all(14),
              child: _SongDetailHeader(
                song: widget.song,
                stacked: stacked,
                jacketSize: stacked ? 112 : (width <= 350 ? 100 : 120),
              ),
            ),
            const SizedBox(height: 12),
            FutureBuilder<bool>(
              future: _loaded,
              builder: (context, load) => ValueListenableBuilder(
                valueListenable: _store,
                builder: (context, snapshot, _) => _ChartScoreCard(
                  header: difficultyHeader,
                  result: chartPerformanceFor(
                    snapshot,
                    widget.musicId ?? publicSongMusicId(widget.song),
                    chart.difficulty,
                  ),
                  unreadable: load.data == false,
                ),
              ),
            ),
            if (layers != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.grid_on_rounded),
                label: const Text('打开谱面图'),
                onPressed: () => Navigator.of(context).push(AppRoute(
                  builder: (_) => ChartViewScreen(
                    title: songTitle,
                    layers: layers,
                    label: name,
                  ),
                )),
              ),
            ],
            const _Section(title: 'CHART DATA', name: '谱面数据'),
            Chamfer(
              circuitAlignment:
                  context.isDark ? Alignment.topLeft : Alignment.centerLeft,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              child: Column(children: [
                AppInfoRow('物量', chart.noteCount?.toString() ?? '—'),
                AppInfoRow('铃铛', chart.bells?.toString() ?? '—'),
                AppInfoRow('谱师', designer.isEmpty ? '—' : designer),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartScoreCard extends StatelessWidget {
  const _ChartScoreCard({
    required this.header,
    required this.result,
    required this.unreadable,
  });

  final Widget header;
  final ChartPerformance? result;
  final bool unreadable;

  Widget _badge(String name) => Image.asset(
        chartBadgeAsset(name),
        width: 40,
        height: 40,
        semanticLabel: name,
      );

  @override
  Widget build(BuildContext context) {
    final data = result;
    final score = data?.score;
    final stars = data?.stars;
    final lamps = data?.lamps ?? const <String>[];
    final hasPlatinum = data?.platinum != null || stars != null;
    final caption = TextStyle(
      color: context.cardMuted,
      fontSize: AppTokens.captionFontSize,
    );
    return Chamfer(
      circuitAlignment:
          context.isDark ? Alignment.topLeft : Alignment.centerLeft,
      padding: const EdgeInsets.all(AppTokens.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (unreadable && data == null) ...[
            const SizedBox(height: 6),
            Text('无法读取本地成绩', style: caption),
          ],
          if (data != null) const SizedBox(height: 6),
          if (score != null) ...[
            Row(children: [
              Expanded(
                  child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '$score',
                  semanticsLabel: '最高技术分 $score',
                  maxLines: 1,
                  style: TextStyle(
                    color: context.cardInk,
                    fontFamily: FontRoles.of(context).numeric,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              )),
              const SizedBox(width: 8),
              Image.asset(
                chartRankAsset(rankOf(score)),
                height: 34,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ]),
            if (hasPlatinum || lamps.isNotEmpty) ...[
              const SizedBox(height: 10),
              Divider(height: 1, color: context.outline),
              const SizedBox(height: 10),
            ],
          ],
          if (hasPlatinum)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('白金分', style: caption),
                if (data?.platinum case final platinum?)
                  Text('$platinum',
                      style: TextStyle(
                        color: context.cardInk,
                        fontFamily: FontRoles.of(context).numeric,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      )),
                if (stars != null)
                  Image.asset(
                    '$chartAssetRoot/UI_CMN_Platinum_Star_$stars.png',
                    width: 108,
                    height: 24,
                    semanticLabel: '白金 $stars 星',
                  ),
              ],
            ),
          if (lamps.isNotEmpty) ...[
            if (hasPlatinum) const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final lamp in lamps) _badge(lamp),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.name});
  final String title, name;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  color: AppPalette.magenta,
                  fontSize: 17,
                  fontWeight: FontWeight.bold)),
          Text(name, style: TextStyle(fontSize: 11, color: context.inkMuted)),
        ]),
      );
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.label, required this.url});
  final String label, url;
  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        title: Text(label),
        trailing: const Icon(Icons.open_in_new, size: 16),
        onTap: () async {
          final uri = Uri.tryParse(url);
          if (uri != null) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
      );
}
