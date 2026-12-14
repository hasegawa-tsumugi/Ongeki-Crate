import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 屏幕圆角半径（dp）。
///
/// ## 为什么要自己读
///
/// Flutter 没有读取屏幕圆角的 API —— `MediaQuery` 只给安全区与刘海，
/// `displayFeatures` 只有挖孔，圆角不在其中。所以走原生：
/// `MainActivity.kt` 用 Android 11（API 30）起才有的
/// `WindowInsets.getRoundedCorner()` 读四角半径，取最小值，以**物理像素**
/// 返回，这里除以 `devicePixelRatio` 换成 dp。
///
/// ## 兜底
///
/// 读不到（系统太旧、厂商没上报、跑在桌面/测试环境）时用 **[fallbackCornerRadius]**
/// = 51dp。这个数不是随手取的：主流国产机与 Pixel 的圆角在 40~60dp 之间，
/// 51 是这批设备的中间值。用固定值而不是比例，是因为圆角是**硬件属性**，
/// 不随屏幕尺寸缩放 —— 同一代工艺下 6.1 寸和 6.7 寸的圆角几乎一样大。
///
/// 只读一次（屏幕旋转时四角最小值不变），结果缓存在 [_cached]。
///
/// ## 当前状态：几何算法不再消费它（2026-12-02）
///
/// 用户后来给的参数规范把安全边距定成 **24dp 定值**，所以
/// `LiquidGlassBar.insetOf` 不再用「R 角 − 按钮半径」推导，这个值目前
/// **没有调用方**（`HomeScreen.initState` 仍在启动时读一次并缓存）。
///
/// 保留它的理由：这是一项真实能力（原生 MethodChannel 已实现、验证过），
/// 若以后要恢复「与屏幕圆角对齐」或按圆角做别的适配，直接取 [radius] 即可，
/// 不必重建通道。24dp 与「R 角 − h/2」（51 − 27.5 = 23.5dp）只差 0.5dp，
/// 视觉上两者是同一个位置。
class ScreenCorner {
  ScreenCorner._();

  /// 读不到时的兜底半径（dp）。
  static const double fallbackCornerRadius = 51.0;

  static const MethodChannel _channel =
      MethodChannel('com.tsumugi.ogkcrate/display');

  static double? _cached;

  /// 已经读到的值；`null` = 还没读（或读失败）。
  static double? get cached => _cached;

  /// 读一次并缓存。可重复调用，只有第一次真的走平台通道。
  ///
  /// 必须传 `devicePixelRatio`：原生给的是物理像素。
  static Future<double> load({required double devicePixelRatio}) async {
    final hit = _cached;
    if (hit != null) return hit;

    var dp = fallbackCornerRadius;
    try {
      final px = await _channel.invokeMethod<int>('screenCornerRadius');
      if (px != null && px > 0) {
        final logical = px / devicePixelRatio;
        // 合理性夹一道：真机上没见过小于 8dp 或大于 120dp 的圆角。
        // 越界说明某个厂商上报了脏数据，宁可回落也不要把布局算崩。
        if (logical >= 8 && logical <= 120) dp = logical;
      }
    } on PlatformException catch (e) {
      debugPrint('ScreenCorner: 读取失败，回落 ${fallbackCornerRadius}dp —— $e');
    } on MissingPluginException {
      // 测试环境 / 未注册通道，静默回落。
    }
    _cached = dp;
    return dp;
  }

  /// 同步取当前值：还没 load 过就返回兜底值。
  ///
  /// 几何计算（`bottomOf` / `insetOf`）在 build 里是同步的，不能 await。
  /// 所以启动时先 `load()` 一次，之后一律走这个同步读。
  static double get radius => _cached ?? fallbackCornerRadius;

  @visibleForTesting
  static void debugSet(double? value) => _cached = value;
}
