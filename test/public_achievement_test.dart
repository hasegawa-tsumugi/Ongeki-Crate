import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songquery_flutter/src/domain.dart';
import 'package:songquery_flutter/src/ongeki/achievement.dart';
import 'package:songquery_flutter/src/ongeki/geki_model.dart';
import 'package:songquery_flutter/src/ongeki/player_binding.dart';
import 'package:songquery_flutter/src/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Dataset data;

  setUpAll(() async {
    data = Dataset.fromJson(
        jsonDecode(await File('assets/songs-demo.json').readAsString()));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PlayerBindingStore.instance.clear();
  });

  testWidgets('达成进度：合成示例展示三类目标、四类筛选对象与版本配色', (tester) async {
    final store = PlayerBindingStore.instance;
    final snap = PlayerBindingSnapshot(
      server: '公开版示例',
      playerName: '示例玩家',
      updatedAt: DateTime.utc(2026),
      level: 12,
      playCount: 12,
      client: 160,
      hasLampData: true,
      rawProfile: const {},
      records: [
        for (var i = 1; i <= 12; i++)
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
      ],
    );
    await tester.runAsync(() => store.save(snap));
    expect(data.songs.length, 12);
    expect(data.songs.map((s) => s.releaseTag).toSet().length, 12);

    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme('official', brightness: Brightness.dark),
      home: AchievementScreen(
        dataset: data,
        jacket: (song, size) =>
            Container(width: size, height: size, color: Colors.blueGrey),
        onOpen: (song, chart, id) {},
      ),
    ));
    Future<void> settle() async {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    await settle();
    await settle();
    expect(tester.takeException(), isNull);
    expect(find.text('达成进度'), findsOneWidget);
    for (final label in ['评级', '标记', '白金分', '全部', '未达成', '已达成']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Re:Fresh Act.2'), findsOneWidget);
    expect(find.text('MASTER'), findsOneWidget);
    final bars =
        tester.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(bars, isNotEmpty);
    for (final bar in bars) {
      expect(bar.color, const Color(0xff61e67d));
      expect(bar.backgroundColor, const Color(0xff414141));
    }

    await tester.tap(find.text('Re:Fresh Act.2'));
    await settle();
    for (final item in ['姓名牌', '版本', '难度', '角色']) {
      expect(find.text(item), findsWidgets, reason: item);
    }
    await tester.tap(find.text('角色').last);
    await settle();
    await tester.tap(find.text('星野 示例').last);
    await settle();
    expect(find.text('星野 示例'), findsOneWidget);
    final actorBars = tester
        .widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(actorBars.any((b) => b.color == const Color(0xffff999e)), isTrue);

    await tester.tap(find.text('未达成'));
    await settle();
    await tester.tap(find.text('全部'));
    await settle();
    expect(find.text('?'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
