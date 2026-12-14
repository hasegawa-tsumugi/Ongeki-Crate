import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'domain.dart';

const jacketBases = <String>[
  'https://gcore.jsdelivr.net/gh/hasegawa-tsumugi/otoge-db@main/ongeki/jacket/',
  'https://testingcf.jsdelivr.net/gh/hasegawa-tsumugi/otoge-db@main/ongeki/jacket/',
  'https://otoge-db.net/ongeki/jacket/',
];
const dataBases = <String>[
  'https://fastly.jsdelivr.net/gh/hasegawa-tsumugi/otoge-db@main/ongeki/data/music-ex.json',
  'https://cdn.jsdelivr.net/gh/hasegawa-tsumugi/otoge-db@main/ongeki/data/music-ex.json',
  'https://gcore.jsdelivr.net/gh/hasegawa-tsumugi/otoge-db@main/ongeki/data/music-ex.json',
  'https://raw.githubusercontent.com/hasegawa-tsumugi/otoge-db/main/ongeki/data/music-ex.json',
];

/// 保持 Dataset API，额外携带本次检查是否安装了新数据。
class CheckedDataset extends Dataset {
  CheckedDataset(Dataset dataset, {required this.updated})
      : super(dataset.songs, meta: dataset.meta);

  final bool updated;
}

enum DataUpdateCheck { available, latest, unknown, failed }

/// 上一次成功安装时上游给出的「同源指纹」。
///
/// 只记 ETag 不够：jsDelivr 一类线路可能不发 ETag，或者发的是弱 ETag；
/// 这时还得有字节数与 Last-Modified 才能判断「到底变没变」。
///
/// **线路必须一起记**（[url]）。各家的 ETag 口径不一样，实测同一份文件
/// jsDelivr 给弱 ETag `W/"194620-47007985bd6c1c6f"`（大小+时间戳），
/// raw.githubusercontent 给强哈希 `"7359e9a1…"`。只存 ETag、固定拿第一条
/// 线路去比的话，一旦某次是回退线路装成功的，存下来的值永远对不上，
/// 之后每次冷启都白下一次 —— 正好把这个优化抵消掉。
class UpstreamFingerprint {
  const UpstreamFingerprint({
    required this.url,
    this.etag = '',
    this.contentLength = 0,
    this.lastModified = '',
  });

  final String url;
  final String etag;

  /// 上游报的 `content-length`。**不是**本地文件大小：本地是重新编码过的
  /// JSON（`Dataset.toJson`），字节数和上游原文件对不上，拿它比必然误报更新。
  final int contentLength;

  final String lastModified;

  /// 侧车四行：线路 / ETag / 字节数 / Last-Modified。空值留空行。
  String encode() =>
      '$url\n$etag\n${contentLength > 0 ? contentLength : ''}\n$lastModified';

  /// 兼容两种旧格式：两行（线路 + ETag）与一行（只有 ETag）。
  ///
  /// 一行那种不知道产自哪条线路，按「通常是第一条」上下注；猜错只会多下一次，
  /// 代价可控。
  factory UpstreamFingerprint.decode(String raw) {
    final lines = raw.split('\n');
    if (lines.length >= 2) {
      return UpstreamFingerprint(
        url: lines[0].trim(),
        etag: lines[1].trim(),
        contentLength:
            lines.length > 2 ? (int.tryParse(lines[2].trim()) ?? 0) : 0,
        lastModified: lines.length > 3 ? lines[3].trim() : '',
      );
    }
    return UpstreamFingerprint(url: dataBases.first, etag: lines.first.trim());
  }
}

class SongRepository {
  SongRepository({
    http.Client? client,
    Future<Directory> Function()? documentsDir,
  })  : _client = client ?? http.Client(),
        _documentsDir = documentsDir ?? getApplicationDocumentsDirectory;

  final http.Client _client;

  /// 注入点：默认走 path_provider，测试里指向临时目录。
  final Future<Directory> Function() _documentsDir;

  Future<Directory> get _dir async {
    final d = Directory('${(await _documentsDir()).path}/dataset');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> get _file async => File('${(await _dir).path}/songs.json');

  /// 上一次成功安装时上游给的 ETag，用来判断「还用不用下」。
  Future<File> get _etagFile async =>
      File('${(await _dir).path}/songs.json.etag');

  Future<void> _writeFingerprint(UpstreamFingerprint fingerprint) async =>
      (await _etagFile).writeAsString(fingerprint.encode(), flush: true);

  /// 只读检查：仅 HEAD，同一来源的指纹才可比，不创建目录或下载正文。
  ///
  /// 没有侧车（首次安装只有内置曲库、或升级前从未成功落过指纹）时返回
  /// [DataUpdateCheck.unknown] —— 由界面如实告知「无法确认」并让用户决定，
  /// 不能静默跳过。
  Future<DataUpdateCheck> checkForUpdate() =>
      _probeStored(timeout: const Duration(seconds: 5));

  Future<DataUpdateCheck> _probeStored({required Duration timeout}) async {
    final directory = await _documentsDir();
    final marker = File('${directory.path}/dataset/songs.json.etag');
    UpstreamFingerprint stored;
    try {
      stored = UpstreamFingerprint.decode(await marker.readAsString());
    } on FileSystemException {
      return DataUpdateCheck.unknown;
    }
    // 存下来的线路不在已知清单里：不猜，交给用户决定。
    if (!dataBases.contains(stored.url)) return DataUpdateCheck.unknown;
    try {
      final response = await _client.head(Uri.parse(stored.url),
          headers: {'Cache-Control': 'no-cache'}).timeout(timeout);
      if (response.statusCode != 200) return DataUpdateCheck.failed;
      final remoteEtag = (response.headers['etag'] ?? '').trim();
      final remoteLength =
          int.tryParse((response.headers['content-length'] ?? '').trim()) ?? 0;
      final remoteModified = (response.headers['last-modified'] ?? '').trim();
      // 同源、同一种 ETag 口径才可比；跨线路的 ETag 一律不参与判断。
      if (stored.etag.isNotEmpty && remoteEtag.isNotEmpty) {
        return remoteEtag == stored.etag
            ? DataUpdateCheck.latest
            : DataUpdateCheck.available;
      }
      // 上游不发 ETag（或当初就没存下来）：退一步看字节数。
      // 只有「同为上游报的字节数」才可比 —— 本地那份是重新编码过的 JSON，
      // 和上游原文件不同源，拿它比会每次误报「有更新」。
      if (stored.contentLength > 0 && remoteLength > 0) {
        if (remoteLength != stored.contentLength) {
          return DataUpdateCheck.available;
        }
        // 字节数相同仍不足以证明内容相同，再看时间戳；
        // 两个可比的都没有，就只能如实说「不知道」。
        if (stored.lastModified.isNotEmpty && remoteModified.isNotEmpty) {
          return remoteModified == stored.lastModified
              ? DataUpdateCheck.latest
              : DataUpdateCheck.available;
        }
      }
      return DataUpdateCheck.unknown;
    } catch (_) {
      return DataUpdateCheck.failed;
    }
  }

  /// 清单协商的轻量替代。
  ///
  /// 用户确认、真正下载之前再探一次：只有能确定「同源且没变」才跳过整包，
  /// 其余情况（包括 unknown）照常下载 —— 宁可多下一次，不能漏更新。
  Future<bool> _upstreamUnchanged() async =>
      await _probeStored(timeout: const Duration(seconds: 15)) ==
      DataUpdateCheck.latest;

  /// 读本地曲库。两道关：**格式版本**与**条目数**。
  ///
  /// 版本关不是为了好看：旧版本装下的文件可能结构合法、条数也够，只是某些值算错了
  /// （2026-11-02 的定数 1.1 —— 条数、编码、结构全对，无从从文件本身分辨）。
  /// 而 ETag 协商在「上游没变」时会直接返回本地数据，**不拒绝这份坏文件就永远修不好**。
  Dataset _decodeStored(String contents) {
    final dataset = Dataset.fromJson(jsonDecode(contents));
    final schema = dataset.meta['schema'];
    if (schema != datasetSchemaVersion) {
      throw FormatException(
        '本地曲库格式版本不符（$schema → $datasetSchemaVersion），需要重新安装',
      );
    }
    if (dataset.songs.length < 500) {
      throw const FormatException('本地曲库条目不足，文件可能不完整');
    }
    return dataset;
  }

  Future<void> _recoverInterruptedInstall() async {
    // 这一步只是**清理半成品**，不是安装本身。清理失败不能让更新流程炸掉 ——
    // 真实故障（target 是非空目录时 `delete()` 删不掉、`rename()` 也抛）会让
    // 异常从这里逃逸出 fetchAndInstall 的开头，用户点「检查更新」直接崩。
    try {
      final target = await _file;
      final backup = File('${target.path}.bak');
      if (!await target.exists() && await backup.exists()) {
        await backup.rename(target.path);
        return;
      }
      // A valid target always wins; a leftover backup only means cleanup was
      // interrupted after a successful promotion.
      if (await target.exists() && await backup.exists()) {
        try {
          _decodeStored(await target.readAsString());
          await backup.delete();
        } catch (_) {
          await target.delete();
          await backup.rename(target.path);
        }
      }
    } catch (_) {
      // 清理半成品失败不外抛：留着现场让安装流程自己去覆盖或报错，
      // 都比把「检查更新」变成一个未捕获异常强。
    }
  }

  Future<Dataset?> loadLocal() async {
    try {
      await _recoverInterruptedInstall();
      final f = await _file;
      if (!await f.exists()) return null;
      return _decodeStored(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  Future<int> localBytes() async {
    try {
      return await (await _file).length();
    } catch (_) {
      return 0;
    }
  }

  Future<void> clear() async {
    final f = await _file;
    for (final file in [
      f,
      File('${f.path}.bak'),
      File('${f.path}.tmp'),
      await _etagFile,
    ]) {
      if (await file.exists()) await file.delete();
    }
  }

  /// 把响应字节解码成 JSON。
  ///
  /// 截断 / 乱码属于**传输**问题（换条线路可能就好了），所以转成 [HttpException]
  /// 走重试分支。否则 `jsonDecode` 的 FormatException 会和「上游字段改名」混在一起，
  /// 让下面「格式错误不重试」的判断把可恢复的失败也一起判死。
  Object? _decodePayload(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException catch (e) {
      throw HttpException('响应不是完整 JSON：${e.message}');
    }
  }

  Future<Dataset> fetchAndInstall({
    void Function(int, int, String)? onProgress,
  }) async {
    await _recoverInterruptedInstall();
    // 上游没变就直接返回本地数据，一次 HEAD 换掉整包下载。
    if (await _upstreamUnchanged()) {
      final local = await loadLocal();
      if (local != null) return CheckedDataset(local, updated: false);
    }
    Object? last;
    for (final url in dataBases) {
      try {
        final req = http.Request('GET', Uri.parse(url));
        final response =
            await _client.send(req).timeout(const Duration(seconds: 60));
        if (response.statusCode != 200) {
          throw HttpException('HTTP ${response.statusCode}');
        }
        final remoteEtag = response.headers['etag'] ?? '';
        final bytes = <int>[];
        final total = response.contentLength ?? 0;
        await for (final chunk in response.stream) {
          bytes.addAll(chunk);
          onProgress?.call(bytes.length, total, url);
        }
        // 落盘用**上游**的字节数（chunked 没有 content-length 时就是实际收到的
        // 长度）。本地重新编码后的 JSON 大小和它对不上，不能混用。
        final fingerprint = UpstreamFingerprint(
          url: url,
          etag: remoteEtag.trim(),
          contentLength: response.contentLength ?? bytes.length,
          lastModified: (response.headers['last-modified'] ?? '').trim(),
        );
        final raw = _decodePayload(bytes);
        final ds = Dataset.fromUpstream(raw);
        if (ds.songs.length < 500) {
          throw const FormatException('数据条目不足，拒绝覆盖本地曲库');
        }
        final local = await loadLocal();
        if (local != null &&
            jsonEncode(local.songs.map((s) => s.toJson()).toList()) ==
                jsonEncode(ds.songs.map((s) => s.toJson()).toList())) {
          // 内容一样：不覆盖、不刷新更新时间，但要把指纹刷新——
          // 上游可能只是换了 ETag 口径（换线路/换签名），下次据此直接判最新。
          await _writeFingerprint(fingerprint);
          return CheckedDataset(local, updated: false);
        }
        final dir = await _dir;
        final tmp = File('${dir.path}/songs.json.tmp');
        await tmp.writeAsBytes(
          utf8.encode(jsonEncode(ds.toJson())),
          flush: true,
        );
        final check = Dataset.fromJson(jsonDecode(await tmp.readAsString()));
        if (check.songs.length != ds.songs.length) {
          throw const FormatException('本地暂存校验失败');
        }
        final target = await _file;
        final backup = File('${target.path}.bak');
        var movedOldFile = false;
        try {
          if (await backup.exists()) await backup.delete();
          if (await target.exists()) {
            await target.rename(backup.path);
            movedOldFile = true;
          }
          await tmp.rename(target.path);
          // Verify the promoted file once more before discarding the backup.
          _decodeStored(await target.readAsString());
          if (movedOldFile && await backup.exists()) await backup.delete();
          // 装成了才写指纹：线路 + ETag + 字节数 + 时间戳。写入失败会抛，
          // 走下面的回滚 —— 宁可当这次没装成，也不能留下对不上的指纹。
          await _writeFingerprint(fingerprint);
          return CheckedDataset(ds, updated: true);
        } catch (_) {
          if (await target.exists()) await target.delete();
          if (movedOldFile && await backup.exists()) {
            await backup.rename(target.path);
          }
          rethrow;
        }
      } on FormatException catch (e) {
        // 格式问题（字段改名 / 条目不足 / 暂存校验失败）是**数据本身**坏了，
        // 换一条线路下的还是同一份文件。继续试剩下三条只会白下 4.8MB，
        // 而且末尾那句「所有曲库线路均失败」会把真实原因彻底埋掉。
        throw FormatException('上游数据不可用，已保留本地曲库：${e.message}');
      } catch (e) {
        last = e;
      } finally {
        final dir = await _dir;
        final tmp = File('${dir.path}/songs.json.tmp');
        if (await tmp.exists()) await tmp.delete();
      }
    }
    throw Exception('所有曲库线路均失败：$last');
  }

  Future<String> etag() async {
    try {
      final bytes = await (await _file).readAsBytes();
      return sha256.convert(bytes).toString();
    } catch (_) {
      return '';
    }
  }

  // 注意：不要在这里用普通 HTTP 预取曲绘来「预热缓存」。
  // cached_network_image 走自己的内存/磁盘缓存，HTTP 请求取到的字节进不去，
  // 只会白耗流量和连接；真正的预取应改用同一插件的 prefetch。

  static Future<Dataset?> loadBundled() async {
    try {
      return Dataset.fromJson(
        jsonDecode(await rootBundle.loadString('assets/songs-demo.json')),
      );
    } catch (_) {
      return null;
    }
  }
}
