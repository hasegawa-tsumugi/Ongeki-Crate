import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songquery_flutter/src/ongeki/player_appearance.dart';
import 'package:songquery_flutter/src/ongeki/player_appearance_editor.dart';
import 'package:songquery_flutter/src/ongeki/player_card.dart';
import 'package:songquery_flutter/src/theme.dart';

void main() {
  late Directory dir;
  late PlayerAppearanceStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('player_appearance_test');
    store = PlayerAppearanceStore(documentsDirectory: () async => dir);
  });
  tearDown(() async {
    store.dispose();
    await dir.delete(recursive: true);
  });

  test('五种原创称号占位图可解码且尺寸一致', () async {
    for (final asset in playerTitleAssets) {
      final codec =
          await ui.instantiateImageCodec(await File(asset).readAsBytes());
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 320);
      expect(frame.image.height, 64);
      frame.image.dispose();
      codec.dispose();
    }
  });

  testWidgets('默认占位、头像持久化重载、移除和无效图片不覆盖', (tester) async {
    await store.load();
    expect(store.value.title, isEmpty);
    expect(store.value.plate, isNull);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PlayerCard(appearance: store.value))));
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
    final bytes = File('assets/ongeki_rank/badge_00.png').readAsBytesSync();
    await tester.runAsync(
        () => store.save(title: '自定义称号', plate: 4, avatarBytes: bytes));
    final path = store.value.avatarPath!;
    expect(path, startsWith(dir.path));
    expect(File(path).existsSync(), isTrue);
    final reload = PlayerAppearanceStore(documentsDirectory: () async => dir);
    await tester.runAsync(reload.load);
    expect(reload.value.title, '自定义称号');
    expect(reload.value.plate, 4);
    expect(reload.value.avatarPath, path);
    await tester.runAsync(() async {
      await expectLater(
          store.save(title: '不能保存', avatarBytes: Uint8List.fromList([1, 2, 3])),
          throwsException);
    });
    expect(store.value.title, '自定义称号');
    await tester.runAsync(() => store.save(title: '', removeAvatar: true));
    expect(store.value.avatarPath, isNull);
    expect(File(path).existsSync(), isFalse);
    reload.dispose();
  });

  Widget host({bool avatar = false, Future<Uint8List?> Function()? pick}) =>
      MaterialApp(
        theme: buildTheme('official', brightness: Brightness.dark),
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => PlayerAppearanceEditor(
                            store: store,
                            avatar: avatar,
                            pickAvatar: pick ?? () async => null)),
                    child: const Text('编辑')))),
      );

  testWidgets('编辑称号取消不保存，选择底板保存并可重载', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '未保存');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.value.title, isEmpty);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '自己的称号');
    await tester.ensureVisible(find.byKey(const ValueKey('title-option-2')));
    await tester.tap(find.byKey(const ValueKey('title-option-2')));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.value.title, '自己的称号');
    expect(store.value.plate, 2);
    final reload = PlayerAppearanceStore(documentsDirectory: () async => dir);
    await reload.load();
    expect(reload.value.title, '自己的称号');
    expect(reload.value.plate, 2);
    reload.dispose();
  });

  testWidgets('头像选择取消不保存，保存后可移除', (tester) async {
    final bytes = File('assets/ongeki_rank/badge_00.png').readAsBytesSync();
    await tester.pumpWidget(host(avatar: true, pick: () async => bytes));
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择图片'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(store.value.avatarPath, isNull);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择图片'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(store.value.avatarPath, isNotNull);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除头像'));
    await tester.runAsync(() async {
      await tester.tap(find.text('保存'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(store.value.avatarPath, isNull);
  });

  testWidgets('坏图回退且 320 宽两倍字号无溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final broken = File('${dir.path}/broken.png');
    broken.writeAsStringSync('invalid');
    await tester.runAsync(() => tester.pumpWidget(MaterialApp(
        theme: buildTheme('official'),
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(320, 740), textScaler: TextScaler.linear(2)),
            child: Scaffold(
                body: SingleChildScrollView(
                    child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: PlayerCard(
                            rankIndex: 0,
                            level: 42,
                            playerName: '这是一个很长的测试名字',
                            appearance: PlayerAppearance(
                                title: '这是非常长的自定义称号',
                                plate: 4,
                                avatarPath: broken.path)))))))));
    await tester.runAsync(() async {
      final context = tester.element(find.byType(PlayerAvatar));
      await precacheImage(FileImage(broken), context, onError: (error, stack) {});
    });
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
