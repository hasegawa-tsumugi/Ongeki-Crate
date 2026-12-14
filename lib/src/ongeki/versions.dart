/// O.N.G.E.K.I. 客户端版本表。
///
/// 版本字符串长这样：`1.51.00`。AquaDX 给每首歌打的是整数版本号
/// （1050 = 1.50），otoge-db 打的是版本名。两边都要能对上。
library;

/// (版本码, 显示名, otoge-db 里的名字)
const List<(int, String, String)> ongekiVersions = [
  (100, 'オンゲキ', 'ONGEKI'),
  (105, 'オンゲキ PLUS', 'ONGEKI Plus'),
  (110, 'SUMMER', 'SUMMER'),
  (115, 'SUMMER PLUS', 'SUMMER Plus'),
  (120, 'R.E.D.', 'RED'),
  (125, 'R.E.D. PLUS', 'RED Plus'),
  (130, 'bright', 'bright'),
  (135, 'bright MEMORY Act.1', 'bright MEMORY Act.1'),
  (140, 'bright MEMORY Act.2', 'bright MEMORY Act.2'),
  (145, 'bright MEMORY Act.3', 'bright MEMORY Act.3'),
  (150, 'Re:Fresh', 'Re:Fresh'),
  (160, 'Re:Fresh Act.2', 'Re:Fresh Act.2'),
];

/// 第一个改用 Re:Fresh 计分规则的版本。
const int refreshVersion = 150;

/// 定数表覆盖的版本（定数随版本调整，所以按 client 选表）。
const List<int> constTables = [145, 150, 160];

/// `1.51.00` / `1.51` / `1051` / `151` → `151`（主次版本 × 100）。
int? parseClientVersion(Object? value) {
  if (value == null) return null;
  if (value is int) return value >= 1000 ? value - 900 : value;
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  final parts = text.split('.');
  final major = int.tryParse(parts[0]);
  if (major == null) return null;
  if (parts.length < 2) return major * 100;
  final minor = int.tryParse('${parts[1]}0'.substring(0, 2));
  return major * 100 + (minor ?? 0);
}

/// 宽松版：直接喂 `lastRomVersion` 之类的字段，拿不到就是 null。
///
/// 私服写 `1.60.00`，也有服写 `160` 或 `1060`，都按 [parseClientVersion] 换算。
int? parseRomVersion(Object? value) {
  if (value == null) return null;
  final client = parseClientVersion(value);
  if (client == null || client <= 0) return null;
  return client;
}

/// client → 所属大版本（1.51 → 150，1.47 → 145）。未知按最新算。
int family(int? client) {
  if (client == null) return ongekiVersions.last.$1;
  var best = ongekiVersions.first.$1;
  for (final (code, _, _) in ongekiVersions) {
    if (client >= code) best = code;
  }
  return best;
}

/// client → 版本显示名。
String versionName(int? client) {
  if (client == null) return '?';
  final fam = family(client);
  for (final (code, name, _) in ongekiVersions) {
    if (code == fam) return name;
  }
  return 'Ver.${client ~/ 100}.${(client % 100).toString().padLeft(2, '0')}';
}

/// 是否使用 Re:Fresh 计分规则。
bool isRefreshClient(int? client) => client == null || client >= refreshVersion;

/// 该 client 应该用哪张定数表。
int constTableFor(int? client) {
  if (client == null) return constTables.last;
  var pick = constTables.first;
  for (final table in constTables) {
    if (client >= table) pick = table;
  }
  return pick;
}

/// otoge-db 的版本名 / AquaDX 的整数版本 → 版本码。
int? songVersionOf({String? otogeName, int? aquaVersion}) {
  if (aquaVersion != null && aquaVersion > 0) {
    return parseClientVersion(aquaVersion);
  }
  if (otogeName != null) {
    final wanted = otogeName.trim();
    for (final (code, _, otoge) in ongekiVersions) {
      if (otoge == wanted) return code;
    }
  }
  return null;
}

/// 新曲框归属。
///
/// Re:Fresh：Re:Fresh 之后（含 Act.2）加入的都算新曲。
/// bright MEMORY 及更早：只算该版本自己新增的。
bool isNewSong(int? songVersion, int? client) {
  if (songVersion == null) return false;
  if (isRefreshClient(client)) return songVersion >= refreshVersion;
  return songVersion == family(client);
}
