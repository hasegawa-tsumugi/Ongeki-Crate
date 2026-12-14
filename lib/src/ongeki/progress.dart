/// O.N.G.E.K.I. 版本进度：现在到哪一版、曲库跟上没有。
///
/// 只用一个数据源 —— otoge-db 的 `music-ex.json`（每天更新，带每首歌的加入版本）。
/// 官方公告时间线在 App 里没法维护，所以「当前版本」判定为「该版本曲数达标的最新一版」。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'music_db.dart';
import 'versions.dart';

const String ongekiCatalogUrl =
    'https://cdn.jsdelivr.net/gh/zvuc/otoge-db@master/ongeki/data/music-ex.json';
const String ongekiCatalogFallback =
    'https://raw.githubusercontent.com/zvuc/otoge-db/master/ongeki/data/music-ex.json';

/// 某版本至少这么多首才认它「到了」，避免刚公布一两首就误判。
const int progressMinSongs = 5;

class VersionRow {
  const VersionRow({
    required this.code,
    required this.name,
    required this.songs,
    required this.isCurrent,
  });

  final int code;
  final String name;
  final int songs;
  final bool isCurrent;
}

class ProgressReport {
  const ProgressReport({
    required this.rows,
    required this.catalogSongs,
    required this.current,
    required this.constTable,
    required this.constSnapshot,
    required this.source,
    required this.lagging,
  });

  final List<VersionRow> rows;
  final int catalogSongs;

  /// otoge-db 认为的当前版本名；空串表示判定失败。
  final String current;

  /// 本地定数表覆盖到哪一版。
  final int constTable;
  final String constSnapshot;

  /// 数据来源说明（含失败原因）。
  final String source;

  /// 曲库是不是落后于当前版本。
  final bool lagging;

  int get catalogNewestCode {
    var newest = 0;
    for (final row in rows) {
      if (row.code > newest) newest = row.code;
    }
    return newest;
  }
}

/// 拉一次 otoge-db 并统计。
Future<ProgressReport> fetchOngekiProgress({
  http.Client? client,
  OngekiMusicDb? db,
  Duration timeout = const Duration(seconds: 40),
}) async {
  final own = client == null;
  final io = client ?? http.Client();
  String source = '';
  List<dynamic> rows = const [];
  try {
    http.Response response;
    try {
      response = await _get(io, ongekiCatalogUrl, timeout);
    } on Exception {
      // jsDelivr 被挡时退回 raw.githubusercontent（国内通常更慢，但也在）。
      response = await _get(io, ongekiCatalogFallback, timeout);
    }
    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded is List && decoded.length > 100) {
        rows = decoded;
        source = 'otoge-db';
      } else {
        source = '数据格式不对（${decoded is List ? decoded.length : 0} 条）';
      }
    } else {
      source = 'HTTP ${response.statusCode}';
    }
  } catch (error) {
    source = '下载失败：$error';
  } finally {
    if (own) io.close();
  }

  final counts = <int, int>{};
  for (final row in rows) {
    if (row is! Map) continue;
    final code = songVersionOf(otogeName: row['version']?.toString());
    if (code == null) continue;
    counts[code] = (counts[code] ?? 0) + 1;
  }

  var currentCode = 0;
  for (final entry in counts.entries) {
    if (entry.value >= progressMinSongs && entry.key > currentCode) {
      currentCode = entry.key;
    }
  }

  final ordered = ongekiVersions.reversed.toList();
  final versionRows = <VersionRow>[
    for (final (code, name, _) in ordered)
      VersionRow(
        code: code,
        name: name,
        songs: counts[code] ?? 0,
        isCurrent: code == currentCode,
      ),
  ];

  final table = db == null ? 0 : db.snapshots.keys.fold<int>(0, (a, b) => a > b ? a : b);
  final snapshot = db == null ? '' : (db.snapshots[table] ?? '');
  final currentName = currentCode == 0
      ? ''
      : ongekiVersions.firstWhere((v) => v.$1 == currentCode).$2;

  return ProgressReport(
    rows: versionRows,
    catalogSongs: rows.length,
    current: currentName,
    constTable: table,
    constSnapshot: snapshot,
    source: source,
    lagging: currentCode > table && table > 0,
  );
}

Future<http.Response> _get(http.Client client, String url, Duration timeout) async {
  final response = await client
      .get(
        Uri.parse(url),
        headers: const {
          'User-Agent': 'Mozilla/5.0 (Ongeki Crate)',
          'Accept': 'application/json',
        },
      )
      .timeout(timeout);
  if (response.statusCode != 200) {
    throw http.ClientException('HTTP ${response.statusCode}', Uri.parse(url));
  }
  return response;
}
