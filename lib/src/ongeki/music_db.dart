/// O.N.G.E.K.I. 曲库定数与版本归属。
///
/// 数据来自 otoge-db（三张定数表：1.45 / 1.50 / 1.60）。之所以要按版本存多张，
/// 是因为定数会随版本调整 —— 用今天的定数算两年前的成绩会偏高。
///
/// 私服与官服给的都只有「游戏 musicId」，otoge-db 里没有这个字段，所以只能
/// 按曲名（+ 作者）匹配。重名时依次用：非 BONUS 优先 → 作者一致 → 定数最接近。
library;

import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'versions.dart';

/// 难度 id → 表内下标。LUNATIC 在游戏里是 10，不是 4。
int diffIndex(int gameDiff) => gameDiff == lunaticDiff ? 4 : gameDiff.clamp(0, 4);

/// 游戏里 LUNATIC / Re:MASTER 的难度 id。
const int lunaticDiff = 10;

const List<String> ongekiDiffNames = [
  'BASIC',
  'ADVANCED',
  'EXPERT',
  'MASTER',
  'LUNATIC',
];

const List<String> ongekiDiffShort = ['BAS', 'ADV', 'EXP', 'MAS', 'LUN'];

/// 全角 → 半角、去空白、小写。用作曲名/作者的匹配键。
///
/// Python 那边用的是 NFKC；Dart 没有内置归一化，这里做最常见的两种等价
/// （全角 ASCII 与全角空格）就够覆盖日文曲名里的差异。
String ongekiNorm(String? value) {
  if (value == null || value.isEmpty) return '';
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    var code = rune;
    if (code >= 0xFF01 && code <= 0xFF5E) code -= 0xFEE0;
    if (code == 0x3000 ||
        code == 0x20 ||
        code == 0x09 ||
        code == 0x0A ||
        code == 0x0D) {
      continue;
    }
    buffer.writeCharCode(code);
  }
  return buffer.toString().toLowerCase();
}

List<double?> _constRow(Object? value) {
  if (value is! List) return List<double?>.filled(5, null);
  return [
    for (var i = 0; i < 5; i++)
      i < value.length && value[i] is num ? (value[i] as num).toDouble() : null,
  ];
}

class OngekiSong {
  OngekiSong({
    required this.title,
    required this.artist,
    required this.lunatic,
    required this.bonus,
    this.version,
  });

  final String title;
  final String artist;
  final bool lunatic;

  /// BONUS TRACK：有成绩但永远不计入 rating。
  final bool bonus;

  /// 加入游戏的版本码（150 = Re:Fresh）。
  final int? version;

  /// 定数表版本 → 五档定数。
  final Map<int, List<double?>> consts = {};

  /// 已从街机下架的谱面，最后已知定数。
  List<double?>? removedConsts;

  /// 该难度在这个 client 版本下的定数。
  double? constOf(int gameDiff, int? client) {
    final idx = diffIndex(gameDiff);
    final table = constTableFor(client);
    final keys = consts.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final t in keys) {
      if (t <= table) {
        final value = consts[t]![idx];
        if (value != null) return value;
      }
    }
    // client 比所有含该曲的表都旧（或该难度是新加的）：退到最早已知值。
    final ascending = consts.keys.toList()..sort();
    for (final t in ascending) {
      final value = consts[t]![idx];
      if (value != null) return value;
    }
    return null;
  }

  /// 已下架谱面的最后已知定数。
  double? removedConst(int gameDiff) {
    final row = removedConsts;
    if (row == null) return null;
    return row[diffIndex(gameDiff)];
  }
}

class OngekiMusicDb {
  OngekiMusicDb._(this.songs, this._byTitle, this.snapshots, this.built);

  final List<OngekiSong> songs;

  /// `norm(曲名)#lunatic` → 候选曲目。
  final Map<String, List<OngekiSong>> _byTitle;

  /// 定数表版本 → 快照日期。
  final Map<int, String> snapshots;

  /// 数据构建日期。
  final String built;

  static String _titleKey(String title, bool lunatic) =>
      '${ongekiNorm(title)}#${lunatic ? 1 : 0}';

  factory OngekiMusicDb.fromJson(Map<String, dynamic> data) {
    final byKey = <String, OngekiSong>{};
    final rawSongs = data['songs'];
    if (rawSongs is Map) {
      for (final entry in rawSongs.entries) {
        final value = entry.value;
        if (value is! List || value.length < 5) continue;
        byKey['${entry.key}'] = OngekiSong(
          title: '${value[0]}',
          artist: '${value[1]}',
          lunatic: value[2] == 1 || value[2] == true,
          bonus: value[3] == 1 || value[3] == true,
          version: value[4] is num ? (value[4] as num).toInt() : null,
        );
      }
    }

    final rawTables = data['tables'];
    if (rawTables is Map) {
      for (final entry in rawTables.entries) {
        final table = int.tryParse('${entry.key}');
        final rows = entry.value;
        if (table == null || rows is! Map) continue;
        for (final row in rows.entries) {
          byKey['${row.key}']?.consts[table] = _constRow(row.value);
        }
      }
    }

    final rawDeleted = data['deleted'];
    if (rawDeleted is Map) {
      for (final entry in rawDeleted.entries) {
        byKey['${entry.key}']?.removedConsts = _constRow(entry.value);
      }
    }

    final byTitle = <String, List<OngekiSong>>{};
    for (final song in byKey.values) {
      byTitle
          .putIfAbsent(_titleKey(song.title, song.lunatic), () => [])
          .add(song);
    }

    final rawSnapshots = data['snapshots'];
    final snapshots = <int, String>{};
    if (rawSnapshots is Map) {
      for (final entry in rawSnapshots.entries) {
        final table = int.tryParse('${entry.key}');
        if (table != null) snapshots[table] = '${entry.value}';
      }
    }

    return OngekiMusicDb._(
      byKey.values.toList(),
      byTitle,
      snapshots,
      '${data['built'] ?? ''}',
    );
  }

  /// 从打包的 assets 读。测试里可以直接用 [fromJson]，不必碰 asset。
  static Future<OngekiMusicDb> loadAsset({AssetBundle? bundle}) async {
    final text =
        await (bundle ?? rootBundle).loadString('assets/ongeki_consts.json');
    return OngekiMusicDb.fromJson(
      jsonDecode(text) as Map<String, dynamic>,
    );
  }

  /// 按曲名找曲目。[lunatic] 表示游戏里的 LUNATIC/Re:MASTER 条目。
  OngekiSong? match(
    String title, {
    String? artist,
    bool lunatic = false,
    List<double?>? serverConsts,
  }) {
    var candidates =
        _byTitle[_titleKey(title, lunatic)] ?? const <OngekiSong>[];
    if (candidates.isEmpty) return null;
    if (candidates.length > 1) {
      final plain = candidates.where((s) => !s.bonus).toList();
      if (plain.isNotEmpty) candidates = plain;
    }
    if (candidates.length > 1 && artist != null && artist.isNotEmpty) {
      final key = ongekiNorm(artist);
      final same = candidates.where((s) => ongekiNorm(s.artist) == key).toList();
      if (same.isNotEmpty) candidates = same;
    }
    if (candidates.length > 1 && serverConsts != null) {
      final scored = candidates.toList()
        ..sort((a, b) => _distance(a, serverConsts)
            .compareTo(_distance(b, serverConsts)));
      candidates = scored;
    }
    return candidates.first;
  }

  /// 最新一张表的定数与服务端自带定数的差距，用来消歧同名曲。
  static int _distance(OngekiSong song, List<double?> serverConsts) {
    if (song.consts.isEmpty) return 1 << 20;
    final newest = song.consts.keys.reduce((a, b) => a > b ? a : b);
    final row = song.consts[newest]!;
    var total = 0.0;
    for (var i = 0; i < 5; i++) {
      final a = row[i] ?? 0;
      final b = serverConsts[i] ?? 0;
      total += (a - b).abs();
    }
    return (total * 1000).round();
  }

  /// 该版本码有多少首歌（用于版本进度）。
  int countByVersion(int versionCode) =>
      songs.where((s) => s.version == versionCode).length;

  /// 曲目里出现过的最大版本码。
  int get newestVersion {
    var newest = 0;
    for (final song in songs) {
      final v = song.version;
      if (v != null && v > newest) newest = v;
    }
    return newest;
  }
}
