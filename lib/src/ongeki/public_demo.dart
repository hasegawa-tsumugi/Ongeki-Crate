import 'package:material_ui/material_ui.dart';

import 'geki_model.dart';
import 'player_binding.dart';

Future<void> showPublicDemo(BuildContext context) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('加载合成示例'),
      content: const Text('公开版不连接账号或机台。示例成绩仅保存在本机。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('加载')),
      ],
    ),
  );
  if (accepted != true || !context.mounted) return;
  try {
    await PlayerBindingStore.instance.save(PlayerBindingSnapshot(
      server: '公开版示例',
      playerName: '示例玩家',
      updatedAt: DateTime.now(),
      level: 12,
      playCount: 12,
      client: 160,
      hasLampData: true,
      rawProfile: {'battlePoint': 1800, 'newHighestRating': 12500},
      records: [
        for (var i = 1; i <= 12; i++) ...[
          GekiRecord(
            musicId: 900000 + i,
            diff: 3,
            score: 985000 + i * 1400,
            bestScore: 985000 + i * 1400,
            platinum: 760 + i * 85,
            stars: i % 7,
            fc: i % 2 == 0,
            ab: i % 4 == 0,
            fb: i % 5 == 0,
          ),
          if (i.isEven)
            GekiRecord(
              musicId: 900000 + i,
              diff: 2,
              score: 965000 + i * 900,
              bestScore: 965000 + i * 900,
              platinum: 700 + i * 60,
              stars: i % 5,
              fc: i % 3 == 0,
              ab: i % 6 == 0,
            ),
        ],
      ],
    ));
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('无法保存本机示例')));
  }
}
