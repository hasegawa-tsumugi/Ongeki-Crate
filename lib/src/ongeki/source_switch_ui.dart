import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'player_binding.dart';
import 'public_demo.dart';

/// 公开快照不含在线数据源：只在本机已保存的合成示例之间切换。
class PlayerSourceSwitchButton extends StatelessWidget {
  const PlayerSourceSwitchButton({
    super.key,
    required this.switching,
    required this.onPressed,
  });

  final bool switching;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        onPressed: switching ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: context.controlSurface,
          foregroundColor: context.cardInk,
          disabledBackgroundColor: context.controlSurface,
          disabledForegroundColor: context.cardMuted,
          minimumSize: const Size(48, AppTokens.controlHeight),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        icon: const Icon(Icons.swap_horiz_rounded, size: 18),
        label: Text(switching ? '正在切换…' : '切换数据源'),
      );
}

/// 「我的」页、B50 与达成进度共用的数据源选择对话框。
Future<String?> pickPlayerSource(BuildContext context) {
  final store = PlayerBindingStore.instance;
  return showAppDialog<String>(
    context: context,
    builder: (context) {
      final names = <String>{
        if (store.value != null) store.value!.server,
        for (final server in const ['公开版示例', '官服', 'Otogame'])
          if (store.snapshotFor(server) != null) server,
      }.toList();
      return Dialog(
        key: const ValueKey('source-picker-dialog'),
        backgroundColor: context.canvas,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 360,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .72),
            child: Chamfer(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: Text(
                      '选择数据源',
                      style: Theme.of(context)
                          .dialogTheme
                          .titleTextStyle
                          ?.copyWith(
                            fontSize: AppTokens.sectionFontSize,
                            color: context.cardInk,
                          ),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (names.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text('还没有本机合成示例。',
                                  style: TextStyle(color: context.cardMuted)),
                            ),
                          for (final name in names)
                            _SourceOption(
                              name: name,
                              current: store.value?.server == name,
                              cached: store.snapshotFor(name) != null,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _SourceOption extends StatelessWidget {
  const _SourceOption({
    required this.name,
    required this.current,
    required this.cached,
  });

  final String name;
  final bool current;
  final bool cached;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: ValueKey('source-option-$name'),
      customBorder: AppTokens.controlShape,
      onTap: () {
        if (ModalRoute.isCurrentOf(context) == true) {
          Navigator.pop(context, name);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
        child: Row(
          children: [
            Icon(
              current
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: current ? AppPalette.magenta : context.cardFaint,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$name${current ? ' · 当前' : ''}${cached ? ' · 已缓存' : ''}',
                style: TextStyle(
                  color: context.cardInk,
                  fontSize: 16,
                  fontWeight: current ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 选择本机已有的合成快照；没有任何快照时引导加载合成示例。
Future<void> applyPlayerSource(BuildContext context, String server) async {
  final store = PlayerBindingStore.instance;
  if (store.snapshotFor(server) == null) {
    await showPublicDemo(context);
  } else {
    await store.selectCached(server);
  }
}
