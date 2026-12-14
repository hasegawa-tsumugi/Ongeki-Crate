/// 游戏内部 `musicId` → 曲名 / 作者 / 版本 / 各难度定数。
///
/// 为什么必须单独存一份：私服 `GetUserMusicApi` 返回的 `musicId` 是游戏内部
/// 编号（`4`、`7`、`8`、`25`…），而曲库（`songs-*.json`）用的是另一套带章节
/// 后缀的 6 位 id（`520100`）。两套编号之间没有算术关系，只能查表。
/// 数据来自 AquaDX 的 `all-music.json`（`{"4":{"name":"初音ミクの消失",…}}`）。
///
/// 这份表同时是**定数的第一手来源之一**：`notes[i].lv` 就是这台服务器算 rating
/// 时用的定数。官方定数表（`ongeki_consts.json`）在某些难度上会缺值，
/// 那份缺的时候从这里补。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// 一首歌在游戏侧的元数据。
class OngekiMusicRef {
  const OngekiMusicRef({
    required this.id,
    required this.title,
    required this.composer,
    required this.version,
    required this.lunatic,
    required this.levels,
  });

  /// 游戏内部编号。
  final int id;

  final String title;

  final String composer;

  /// 版本码（100 = 1.00，150 = Re:Fresh，160 = Re:Fresh Act.2）。
  /// AquaDX 写的 `ver` 是 `1050` 这种四位形式，构造时已换算好。
  final int version;

  /// 这首歌是否存在 LUNATIC 谱。
  final bool lunatic;

  /// 按 BAS / ADV / EXP / MAS [ / LUN ] 顺序的定数，缺的位是 `null`。
  final List<double?> levels;

  /// 难度下标（0..4，LUNATIC = 4）→ 定数。
  double? levelAt(int index) =>
      index >= 0 && index < levels.length ? levels[index] : null;
}

class OngekiMusicIds {
  const OngekiMusicIds(this._byId);

  static const assetPath = 'assets/ongeki_music_ids.json';

  final Map<int, OngekiMusicRef> _byId;

  int get length => _byId.length;

  /// `musicId` 可能是 `int`、`num`、`"5201"`、`"5201.0"`（浮点带小数点）。
  OngekiMusicRef? operator [](Object? musicId) {
    final id = _asId(musicId);
    return id == null ? null : _byId[id];
  }

  Iterable<OngekiMusicRef> get all => _byId.values;

  factory OngekiMusicIds.fromJson(Map<String, dynamic> json) {
    final byId = <int, OngekiMusicRef>{};
    json.forEach((key, value) {
      final id = int.tryParse(key.trim());
      if (id == null || value is! Map) return;
      final map = Map<String, dynamic>.from(value);
      byId[id] = OngekiMusicRef(
        id: id,
        title: (map['name'] ?? '').toString(),
        composer: (map['composer'] ?? '').toString(),
        version: songVersionCode(map['ver']),
        lunatic: map['lunatic'] == true,
        levels: [
          for (final note in (map['notes'] as List?) ?? const [])
            if (note is Map) _asLevel(note['lv']) else null,
        ],
      );
    });
    return OngekiMusicIds(byId);
  }

  static Future<OngekiMusicIds> loadAsset({AssetBundle? bundle}) async {
    final text = await (bundle ?? rootBundle).loadString(assetPath);
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const FormatException('$assetPath 不是对象');
    }
    return OngekiMusicIds.fromJson(Map<String, dynamic>.from(decoded));
  }
}

/// AquaDX 的 `ver`（`1050`）→ 版本码（`150`）。已经是三位数的原样返回。
int songVersionCode(Object? raw) {
  final value = raw is num ? raw.toInt() : int.tryParse('$raw');
  if (value == null || value <= 0) return 0;
  return value >= 1000 ? value - 900 : value;
}

int? _asId(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.truncate() : null;
  if (raw == null) return null;
  // `"5201.0"` 这种被浮点带出来的形态：先按 num 解析再取整，
  // 不能直接剥非数字字符（那会把 5201.0 变成 52010）。
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  final asNum = num.tryParse(text);
  if (asNum != null) return asNum.isFinite ? asNum.truncate() : null;
  return null;
}

double? _asLevel(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw <= 0 ? null : raw.toDouble();
  final text = raw.toString().trim();
  if (text.isEmpty || text == '-') return null;
  final value = double.tryParse(text);
  if (value == null || value <= 0) return null;
  return value;
}
