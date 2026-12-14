import 'dart:convert';

const otogameSource = 'Otogame';
const otogameMaxJsonLength = 2 * 1024 * 1024;

// 只持久化成绩和展示字段，不保留原始导出或未知元数据。
class OtogameImport {
  OtogameImport._(this.profile, this.rating, this.frames);

  final Map<String, Object?> profile;
  final int? rating;
  final List<OtogameFrame> frames;

  factory OtogameImport.parse(String text) {
    if (text.length > otogameMaxJsonLength) {
      throw const FormatException('JSON 太大，请使用仅包含档案和 Rating 的导出');
    }
    final trimmed = text.trim();
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const FormatException('不是有效的 JSON');
    }
    return OtogameImport.fromJson(decoded);
  }

  factory OtogameImport.fromJson(Object? raw) {
    final root = _object(raw, '导出');
    if (root.containsKey('log')) {
      throw const FormatException('不接受 HAR，请使用 Otogame 成绩 JSON');
    }
    final profile = _payload(root['profile'], 'profile');
    final rating = _payload(root['rating'], 'rating');
    return OtogameImport._(
      Map.unmodifiable({
        for (final field in const [
          'level',
          'battle_point',
          'new_player_rating',
          'player_rating',
          'highest_rating',
          'highest_player_rating',
          'new_highest_rating',
          'reincarnation_num',
          'play_count',
        ])
          if (_integer(profile[field]) case final int value) field: value,
        if (_name(profile['user_name'] ??
                profile['player_name'] ??
                profile['name'])
            case final String name)
          'user_name': name,
      }),
      _integer(rating['rating']),
      List.unmodifiable([
        for (final (key, label) in const [
          ('best_rating', 'B50'),
          ('best_new_rating', 'N10'),
          ('p_score_rating', 'P50'),
        ])
          OtogameFrame(
            key: key,
            label: label,
            contribution: _integer(rating[key]),
            entries: _rows(rating['${key}_list'], '${key}_list'),
            candidates: _rows(rating['next_${key}_list'], 'next_${key}_list',
                optional: true),
          ),
      ]),
    );
  }

  int? get totalPlayCount => profile['play_count'] as int?;

  Map<String, Object?> toJson() => {
        'profile': profile,
        'rating': {
          'rating': rating,
          for (final frame in frames) ...{
            frame.key: frame.contribution,
            '${frame.key}_list': frame.entries.map((e) => e.toJson()).toList(),
            'next_${frame.key}_list':
                frame.candidates.map((e) => e.toJson()).toList(),
          },
        },
      };
}

class OtogameFrame {
  const OtogameFrame(
      {required this.key,
      required this.label,
      required this.contribution,
      required this.entries,
      required this.candidates});

  final String key;
  final String label;
  final int? contribution;
  final List<OtogameEntry> entries;
  final List<OtogameEntry> candidates;
}

class OtogameEntry {
  const OtogameEntry._(this.musicId, this.difficulty, this.title, this.score,
      this.rating, this.platinum, this.stars, this.ab, this.fc, this.fb);

  final int musicId;
  final int difficulty;
  final String? title;
  final int? score, rating, platinum, stars;
  final bool? ab, fc, fb;

  Map<String, Object?> toJson() => {
        'music_id': musicId,
        'difficulty_id': difficulty,
        if (title != null) 'music': {'name': title},
        'score': score,
        'rating': rating,
        'platinum_score_max': platinum,
        'platinum_score_star': stars,
        'is_all_break': ab,
        'is_full_combo': fc,
        'is_full_bell': fb,
      };
}

int? _integer(Object? raw) {
  final parsed = raw is String ? int.tryParse(raw.trim()) : raw;
  return parsed is int && parsed >= 0 ? parsed : null;
}

String? _name(Object? raw) {
  if (raw is! String) return null;
  final name = raw.trim();
  return name.isEmpty || name.length > 256 ? null : name;
}

bool? _flag(Object? value) => value is bool ? value : null;

Map _object(Object? raw, String field) {
  if (raw is Map) return raw;
  throw FormatException('缺少或无法读取 $field 对象');
}

Map _payload(Object? raw, String field) {
  final map = _object(raw, field);
  return map.containsKey('data') ? _object(map['data'], '$field.data') : map;
}

List<OtogameEntry> _rows(Object? raw, String field, {bool optional = false}) {
  if (raw == null && optional) return const [];
  if (raw is! List) throw FormatException('缺少或无法读取 $field 列表');
  return List.unmodifiable([
    for (var i = 0; i < raw.length; i++)
      _row(_object(raw[i], '$field 第 ${i + 1} 项'), '$field 第 ${i + 1} 项'),
  ]);
}

OtogameEntry _row(Map row, String field) {
  final id = _integer(row['music_id']);
  final diff = _integer(row['difficulty_id']);
  if (id == null || id == 0 || diff == null || (diff > 4 && diff != 10)) {
    throw FormatException('$field 的外层 music_id 或 difficulty_id 无效');
  }
  final music = row['music'];
  return OtogameEntry._(
      id,
      diff == 4 ? 10 : diff,
      _name(music is Map ? music['name'] : null),
      _integer(row['score']),
      _integer(row['rating']),
      _integer(row['platinum_score_max']),
      _integer(row['platinum_score_star']),
      _flag(row['is_all_break']),
      _flag(row['is_full_combo']),
      _flag(row['is_full_bell']));
}
