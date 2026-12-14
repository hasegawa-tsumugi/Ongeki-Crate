library;

import 'dart:convert';

class ScoreRecord {
  const ScoreRecord({
    required this.musicId,
    required this.difficulty,
    required this.score,
    this.platinumScore = 0,
    this.platinumScoreMax = 0,
    this.fullCombo = false,
    this.fullChain = false,
    this.allJustice = false,
  });

  final String musicId;

  final int difficulty;

  final int score;

  final int platinumScore;
  final int platinumScoreMax;
  final bool fullCombo;
  final bool fullChain;
  final bool allJustice;

  double get percent => score / 1010000 * 100;

  static const difficultyLabels = ['BASIC', 'ADVANCED', 'EXPERT', 'MASTER', 'LUNATIC'];

  String get difficultyLabel =>
      difficulty >= 0 && difficulty < difficultyLabels.length
          ? difficultyLabels[difficulty]
          : 'D$difficulty';
}

class PlayerSnapshot {
  const PlayerSnapshot({
    required this.name,
    required this.level,
    required this.rating,
    required this.playCount,
    required this.records,
  });

  final String name;
  final int level;
  final int rating;
  final int playCount;
  final List<ScoreRecord> records;

  PlayerSnapshot sortedByScore() => PlayerSnapshot(
        name: name,
        level: level,
        rating: rating,
        playCount: playCount,
        records: [...records]..sort((a, b) => b.score.compareTo(a.score)),
      );

  static const empty = PlayerSnapshot(
    name: '',
    level: 0,
    rating: 0,
    playCount: 0,
    records: [],
  );
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

bool _asBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final lower = value.trim().toLowerCase();
    return lower == 'true' || lower == '1';
  }
  return false;
}

String _asString(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  if (value is num || value is bool) return '$value';
  return '';
}

String _asIdText(Object? value) {
  if (value is num) {
    if (value is double && !value.isFinite) return '';
    return value.truncate().toString();
  }
  return _asString(value);
}

String formatScore(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}

Object? pick(Map map, List<String> keys) {
  for (final key in keys) {
    if (key.contains('.')) {
      final segments = key.split('.');
      Object? cursor = map;
      for (final segment in segments) {
        if (cursor is! Map) {
          cursor = null;
          break;
        }
        cursor = _pickOne(cursor, segment);
      }
      if (cursor != null) return cursor;
      continue;
    }
    final direct = _pickOne(map, key);
    if (direct != null) return direct;
  }
  return null;
}

Object? _pickOne(Map map, String key) {
  if (map.containsKey(key)) return map[key];
  final lower = key.toLowerCase();
  for (final entry in map.entries) {
    if (entry.key.toString().toLowerCase() == lower) return entry.value;
  }
  return null;
}

Map<String, dynamic> unwrap(Map<String, dynamic> root, List<String> wanted) {
  var current = root;
  for (var depth = 0; depth < 4; depth++) {
    for (final key in wanted) {
      if (pick(current, [key]) != null) return current;
    }
    final next = pick(current, const ['data', 'result', 'response', 'body']);
    if (next is Map) {
      current = Map<String, dynamic>.from(next);
      continue;
    }
    return current;
  }
  return current;
}

List<Map<String, dynamic>> asObjectList(Object? value) {
  if (value is List) {
    return [
      for (final item in value)
        if (item is Map) Map<String, dynamic>.from(item)
    ];
  }
  if (value is Map) {
    return [
      for (final item in value.values)
        if (item is Map) Map<String, dynamic>.from(item)
    ];
  }
  if (value is String && value.trim().startsWith('[')) {
    try {
      return asObjectList(jsonDecode(value));
    } on FormatException {
      return const [];
    }
  }
  return const [];
}

const _userKeys = ['userData', 'user', 'player', 'profile'];
const _musicKeys = [
  'userMusicList',
  'userMusic',
  'musicList',
  'musics',
  'userMusicData',
  'musicDetailList',
];

PlayerSnapshot parseSnapshot({
  required Map<String, dynamic> user,
  required Map<String, dynamic> music,
}) {
  final u = unwrap(user, _userKeys);

  final nested = pick(u, _userKeys);
  final profile = nested is Map ? Map<String, dynamic>.from(nested) : u;

  final name = _asString(
    pick(profile, const [
      'userName',
      'user.userName',
      'name',
      'playerName',
      'nickName',
    ]),
  );
  final rating = _asInt(
        pick(profile, const [
          'rating',
          'playerRating',
          'userRating',
          'battlePoint',
          'userData.rating',
        ]),
      ) ??
      0;
  final level = _asInt(
        pick(profile, const ['level', 'playerLevel', 'userLevel', 'reincarnationNum']),
      ) ??
      0;
  final playCount = _asInt(
        pick(profile, const ['playCount', 'totalPlayCount', 'playcount', 'totalPlay']),
      ) ??
      0;

  final m = unwrap(music, _musicKeys);

  final rawList = pick(m, _musicKeys) ?? pick(u, _musicKeys);
  final records = <ScoreRecord>[];
  for (final item in asObjectList(rawList)) {
    final musicId = pick(item, const ['musicId', 'musicID', 'id', 'songId']);
    final musicIdText = _asIdText(musicId);
    if (musicIdText.isEmpty) continue;
    final difficulty = _asInt(pick(item, const [
          'difficulty',
          'difficultyId',
          'musicDifficulty',

          'level',
        ])) ??
        0;

    final score = _asInt(pick(item, const [
          'score',
          'Score',
          'value',
          'achievement',
          'techScoreMax',
          'deluxscoreMax',
          'scoreMax',
        ])) ??
        0;
    records.add(
      ScoreRecord(
        musicId: musicIdText,
        difficulty: difficulty,
        score: score,
        platinumScore:
            _asInt(pick(item, const ['platinumScore', 'platinum_score'])) ?? 0,
        platinumScoreMax:
            _asInt(pick(item, const ['platinumScoreMax', 'platinumMax'])) ?? 0,
        fullCombo: _asBool(pick(item, const ['isFullCombo', 'fullCombo', 'full_combo'])),
        fullChain: _asBool(pick(item, const ['isFullChain', 'fullChain', 'full_chain'])),
        allJustice: _asBool(pick(item, const ['isAllJustice', 'allJustice', 'all_justice'])),
      ),
    );
  }

  return PlayerSnapshot(
    name: name,
    level: level,
    rating: rating,
    playCount: playCount,
    records: records,
  );
}

const _listKeys = [
  'userMusicList',
  'bestlist',
  'bestList',
  'ratingList',
  'list',
  'items',
  'data',
  'result',
];

List<Map<String, dynamic>> pluckList(Map<String, dynamic> root) {
  var current = root;
  for (var depth = 0; depth < 3; depth++) {
    for (final key in _listKeys) {
      final value = pick(current, [key]);
      if (value == null) continue;
      final wrapper = key == 'data' || key == 'result';
      if (wrapper && value is! List) continue;
      final list = asObjectList(value);
      if (list.isNotEmpty) return list;
    }
    final next = pick(current, const ['data', 'result']);
    if (next is! Map) return const [];
    current = Map<String, dynamic>.from(next);
  }
  return const [];
}
