import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:songquery_flutter/src/version.dart';

/// 版本标识的唯一真值在 `pubspec.yaml`，`lib/src/version.dart` 是给界面读的副本。
/// 这份测试就是那条「别忘同步」的护栏：出包前改了 pubspec 却忘了改常量，
/// 关于页会显示旧版本，等于又回到「分不清装的是哪一版」。
void main() {
  test('version.dart 与 pubspec.yaml 的版本必须一致', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match =
        RegExp(r'^version:\s*(\S+)\s*$', multiLine: true).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml 里找不到 version 行');

    final declared = match!.group(1)!;
    expect(
      appVersionLabel,
      declared,
      reason: 'lib/src/version.dart 拼出的标签（$appVersionLabel）'
          '与 pubspec.yaml（$declared）不一致，改了版本号要两处一起改',
    );
  });

  test('版本号不是初始占位值', () {
    // 0.0.1+1 是项目初始值。回到它说明有人回滚了 pubspec，
    // 或者新包忘了 bump —— 两种都会让 Android 端无法区分新旧。
    expect(appVersionLabel, isNot('0.0.1+1'));
  });

  test('不再有 build 号（用户要求彻底去掉）', () {
    // 2026-11-24 用户指示：「build 不要了，以后也不要出现」。
    // pubspec 里带 `+N` 就又回来了，这里直接拦住。
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match =
        RegExp(r'^version:\s*(\S+)\s*$', multiLine: true).firstMatch(pubspec);
    final declared = match!.group(1)!;
    expect(declared, isNot(contains('+')),
        reason: 'pubspec 的 version 不该再有 +N（build 号），只留版本名');
  });

  test('默认是 beta 版：标签形如 x.y.z-betaN', () {
    // 只有用户明确说「出正式版」时才去掉 -beta。默认出包必须带 beta 序号，
    // 否则一个测试包会被当成正式版发出去。
    if (appBeta > 0) {
      expect(appVersionLabel, matches(RegExp(r'^\d+\.\d+\.\d+-beta\d+$')));
    } else {
      // 正式版：不能带任何后缀。
      expect(appVersionLabel, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    }
  });

  test('beta 序号非负', () {
    expect(appBeta, greaterThanOrEqualTo(0));
  });

  test('应用名是 Ongeki Crate Preview（桌面图标下显示的那个）', () {
    // 2026-11-29 用户指定：「应用名称也应该为 Ongeki Crate」。
    // 这一条和 `tool/check_apk.py` 的「应用名」检查是两道关：
    // 这里守源码（改错立刻在 flutter test 红），那边守**装出来的包**
    // （构建缓存、文件被换掉之类源码看不出的情况）。
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final labels =
        RegExp(r'android:label="([^"]*)"').allMatches(manifest).toList();
    expect(labels, hasLength(1),
        reason: 'manifest 里应当只有 application 上一条 label；'
            '多处 label（比如给 activity 也写一个）会盖掉它');
    expect(labels.single.group(1), 'Ongeki Crate Preview');

    // 近期任务卡（后台卡片、任务切换器）上的名字**不是** manifest 的 label，
    // 而是 `MaterialApp.title` —— Flutter 用它设 Android 的 task description。
    // 2026-12-03 用户：「我把应用到后台 上面显示的是音击曲库 帮我改成应用名」。
    // 两处必须同一个字符串，改一处忘了另一处就是这次的故障。
    final String app = File('lib/src/app.dart').readAsStringSync();
    final title = RegExp(r"title:\s*'([^']*)'").firstMatch(app);
    expect(title, isNotNull, reason: '`MaterialApp` 没有 title 了？');
    expect(title!.group(1), 'Ongeki Crate Preview',
        reason: '近期任务卡上的应用名（`MaterialApp.title`）和桌面名字不一致');
  });
}
