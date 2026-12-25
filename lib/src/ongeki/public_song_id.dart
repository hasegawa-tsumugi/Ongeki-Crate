import '../domain.dart';

/// 公开版合成曲目编号：`preview-01` 对应示例成绩的 `900001`。
/// 其它数字 ID 原样解析；真实曲库编号不在公开快照内。
int? publicSongMusicId(Song song) {
  final match = RegExp(r'^preview-(\d+)$').firstMatch(song.id);
  if (match != null) return 900000 + int.parse(match.group(1)!);
  return int.tryParse(song.id);
}
