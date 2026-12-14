/// 共享的绑定成功快照，不保存登录凭据或会话。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'geki_model.dart';
import 'otogame_import.dart';

Map<String, Object?> gekiRecordToJson(GekiRecord record) => {
      'musicId': record.musicId,
      'title': record.title,
      'diff': record.diff,
      'score': record.score,
      'bestScore': record.bestScore,
      'platinum': record.platinum,
      'platinumMax': record.platinumMax,
      'stars': record.stars,
      'fc': record.fc,
      'ab': record.ab,
      'fb': record.fb,
    };

GekiRecord gekiRecordFromJson(Map<String, dynamic> json) => GekiRecord(
      musicId: json['musicId'] as int?,
      title: json['title'] as String,
      diff: json['diff'] as int,
      score: json['score'] as int,
      bestScore: json['bestScore'] as int,
      platinum: json['platinum'] as int,
      platinumMax: json['platinumMax'] as int,
      stars: json['stars'] as int,
      fc: json['fc'] as bool,
      ab: json['ab'] as bool,
      fb: json['fb'] as bool,
    );

/// 原始档案只允许这些展示字段；cardId 是资料卡头像资源 ID，
/// 不是登录卡号。未知字段、登录卡号、keychip 和认证信息均不保存。
Map<String, Object?> _archiveProfile(Map<String, dynamic>? profile) => {
      for (final key in const [
        'userName',
        'name',
        'playerName',
        'nickName',
        'level',
        'playerLevel',
        'userLevel',
        'reincarnationNum',
        'playCount',
        'totalPlayCount',
        'playerRating',
        'newPlayerRating',
        'newHighestRating',
        'battlePoint',
        'bestBattlePoint',
        'overDamageBattlePoint',
        'highestRating',
        'highestPlayerRating',
        'lastRomVersion',
        'romVersion',
        'lastDataVersion',
        'titleId',
        'title',
        'cardId',
        'characterId',
        'iconId',
        'nameplateId',
        'trophyId',
        'exp',
        'totalExp',
      ])
        if (profile?[key] case final Object value)
          if (value is String || value is num || value is bool) key: value,
    };

/// 机台名单 → JSON。存 `mid:diff:score:platMax:star` 文本，和档案里的写法一致。
Map<String, Object?> _machineBaseToJson(MachineRatingBase? base) => {
      'best': [
        for (final s in base?.best ?? const <MachineChartSlot>[]) _slotText(s)
      ],
      'new': [
        for (final s in base?.newBest ?? const <MachineChartSlot>[])
          _slotText(s)
      ],
      'plat': [
        for (final s in base?.platinum ?? const <MachineChartSlot>[])
          _slotText(s)
      ],
    };

String _slotText(MachineChartSlot slot) =>
    '${slot.musicId}:${slot.diff}:${slot.score}:${slot.platinumMax}:${slot.stars}';

MachineRatingBase? _machineBaseFromJson(Object? raw) {
  if (raw is! Map) return null;
  List<MachineChartSlot> read(Object? value) =>
      machineSlots((value as List?)?.map((e) => '$e').join(','));
  final base = MachineRatingBase(
    best: read(raw['best']),
    newBest: read(raw['new']),
    platinum: read(raw['plat']),
  );
  return base.isEmpty ? null : base;
}

class PlayerBindingSnapshot {
  PlayerBindingSnapshot({
    required this.server,
    required this.playerName,
    required List<GekiRecord> records,
    required this.updatedAt,
    this.level = 0,
    this.playCount = 0,
    this.serverRating,
    this.calculatedRating,
    this.client,
    this.hasLampData = false,
    this.machineBase,
    this.otogame,
    Map<String, dynamic>? rawProfile,
  })  : records = List.unmodifiable(records),
        rawProfile = Map.unmodifiable(_archiveProfile(rawProfile));

  final String server;
  final String playerName;
  final int level;
  final int playCount;
  final List<GekiRecord> records;
  final DateTime updatedAt;
  final int? serverRating;
  final int? calculatedRating;
  final int? client;
  final bool hasLampData;
  final Map<String, Object?> rawProfile;
  final OtogameImport? otogame;

  factory PlayerBindingSnapshot.fromOtogame(OtogameImport data) {
    final profile = data.profile;
    return PlayerBindingSnapshot(
      server: otogameSource,
      playerName: profile['user_name'] as String? ?? '未提供玩家名',
      records: const [],
      updatedAt: DateTime.now(),
      serverRating: data.rating ??
          profile['new_player_rating'] as int?,
      rawProfile: {
        'level': profile['level'],
        'battlePoint': profile['battle_point'],
        'reincarnationNum': profile['reincarnation_num'],
        'newHighestRating': profile['new_highest_rating'],
        'highestRating': profile['highest_rating'],
        'highestPlayerRating': profile['highest_player_rating'],
      },
      otogame: data,
    );
  }

  /// 机台自己切好的 B50/P50 名单。有它时 B50 成员以机台为准，
  /// 不再用本地「按 rate 排序 + 排除下架谱」的推算。
  final MachineRatingBase? machineBase;

  /// 旧快照的 level 可能来自转生次数，不可用作真实等级的回退。
  int? get profileLevel {
    for (final key in const ['level', 'playerLevel', 'userLevel']) {
      final value = rawProfile[key];
      if (value is num &&
          value.isFinite &&
          value >= 0 &&
          value == value.truncateToDouble()) {
        return value.toInt();
      }
    }
    return null;
  }

  int? get reincarnationCount {
    final value = rawProfile['reincarnationNum'];
    return value is num &&
            value.isFinite &&
            value > 0 &&
            value == value.truncateToDouble()
        ? value.toInt()
        : null;
  }

  Map<String, Object?> toJson() => {
        'version': 2,
        'server': server,
        'playerName': playerName,
        'level': level,
        'playCount': playCount,
        'records': records.map(gekiRecordToJson).toList(),
        'updatedAt': updatedAt.toIso8601String(),
        'serverRating': serverRating,
        'calculatedRating': calculatedRating,
        'client': client,
        'hasLampData': hasLampData,
        'machineBase': _machineBaseToJson(machineBase),
        'rawProfile': rawProfile,
        if (otogame != null) 'otogame': otogame!.toJson(),
      };

  factory PlayerBindingSnapshot.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    if (version != 1 && version != 2) {
      throw const FormatException('不支持的绑定快照版本');
    }
    return PlayerBindingSnapshot(
      server: json['server'] as String,
      playerName: json['playerName'] as String,
      level: json['level'] as int,
      playCount: json['playCount'] as int,
      records: [
        for (final record in json['records'] as List)
          gekiRecordFromJson(Map<String, dynamic>.from(record as Map)),
      ],
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      serverRating: json['serverRating'] as int?,
      calculatedRating: json['calculatedRating'] as int?,
      client: json['client'] as int?,
      hasLampData: json['hasLampData'] as bool,
      machineBase: _machineBaseFromJson(json['machineBase']),
      rawProfile: Map<String, dynamic>.from(json['rawProfile'] as Map),
      otogame: json['otogame'] == null
          ? null
          : OtogameImport.fromJson(json['otogame']),
    );
  }
}

/// 页面共享同一实例；先持久化成功，再通知监听者。失败不会覆盖上次成功绑定。
class PlayerBindingStore extends ValueNotifier<PlayerBindingSnapshot?> {
  PlayerBindingStore._() : super(null);

  @visibleForTesting
  PlayerBindingStore.forTesting() : super(null);

  static final instance = PlayerBindingStore._();
  Map<String, PlayerBindingSnapshot> _snapshots = {};

  PlayerBindingSnapshot? snapshotFor(String server) => _snapshots[server];
  static const preferencesKey = 'ongeki.player.binding.v1';
  Future<void>? _loaded;
  Future<void> _pending = Future.value();

  Future<void> load() => _enqueue(_ensureLoaded);

  Future<void> _ensureLoaded() =>
      _loaded ??= _load().catchError((Object error) {
        _loaded = null;
        throw error;
      });

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final text = prefs.getString(preferencesKey);
    if (text == null) return;
    try {
      final json = Map<String, dynamic>.from(jsonDecode(text) as Map);
      final snapshots = <String, PlayerBindingSnapshot>{};
      final String selected;
      if (json.containsKey('snapshots')) {
        if (json['version'] != 1) {
          throw const FormatException('不支持的分服快照版本');
        }
        final raw = Map<String, dynamic>.from(json['snapshots'] as Map);
        for (final entry in raw.entries) {
          final snapshot = PlayerBindingSnapshot.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (snapshot.server != entry.key) {
            throw const FormatException('快照服务器不匹配');
          }
          snapshots[entry.key] = snapshot;
        }
        selected = json['selectedServer'] as String;
        if (!snapshots.containsKey(selected)) {
          throw const FormatException('选中服务器没有缓存');
        }
      } else {
        final snapshot = PlayerBindingSnapshot.fromJson(json);
        snapshots[snapshot.server] = snapshot;
        selected = snapshot.server;
      }
      _snapshots = snapshots;
      value = snapshots[selected];
    } on FormatException {
      value = null;
    } on TypeError {
      value = null;
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending =
        next.then<void>((_) {}, onError: (Object error, StackTrace stack) {});
    return next;
  }

  Future<void> _persist(
    Map<String, PlayerBindingSnapshot> snapshots,
    String selected,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
        preferencesKey,
        jsonEncode({
          'version': 1,
          'selectedServer': selected,
          'snapshots': {
            for (final entry in snapshots.entries)
              entry.key: entry.value.toJson(),
          },
        }))) {
      throw StateError('绑定快照保存失败');
    }
    _snapshots = snapshots;
    value = snapshots[selected];
  }

  Future<void> save(PlayerBindingSnapshot snapshot) => _enqueue(() async {
        await _ensureLoaded();
        await _persist(
            {..._snapshots, snapshot.server: snapshot}, snapshot.server);
      });

  /// 没有缓存时拒绝切换，不触发查询。
  Future<void> selectCached(String server) => _enqueue(() async {
        await _ensureLoaded();
        if (!_snapshots.containsKey(server)) {
          throw StateError('该服务器没有缓存，请先绑定');
        }
        await _persist({..._snapshots}, server);
      });

  /// 只清除成绩绑定，不修改既有 CredentialVault。
  Future<void> clear() => _enqueue(() async {
        await _ensureLoaded();
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.remove(preferencesKey)) throw StateError('登出失败');
        _snapshots = {};
        value = null;
      });
}

List<MachineChartSlot> machineSlots(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  final out = <MachineChartSlot>[];
  for (final segment in raw.split(',')) {
    final parts = segment.split(':');
    if (parts.length < 3) continue;
    final musicId = int.tryParse(parts[0]);
    final diff = int.tryParse(parts[1]);
    final score = int.tryParse(parts[2]);
    if (musicId == null || diff == null || score == null) continue;
    if (musicId == 0 && score == 0) continue;
    out.add(MachineChartSlot(
      musicId: musicId,
      diff: diff,
      score: score,
      platinumMax: parts.length > 3 ? (int.tryParse(parts[3]) ?? 0) : 0,
      stars: parts.length > 4 ? (int.tryParse(parts[4]) ?? 0) : 0,
    ));
  }
  return out;
}
