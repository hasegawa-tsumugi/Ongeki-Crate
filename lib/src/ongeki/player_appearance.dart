import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final playerTitleAssets = [
  for (final id in ['00', '01', '02', '03', '04'])
    'assets/ongeki_title/plate_$id.png',
];

class PlayerAppearance {
  const PlayerAppearance({this.title = '', this.plate, this.avatarPath});
  final String title;
  final int? plate;
  final String? avatarPath;
}

class PlayerAppearanceStore extends ValueNotifier<PlayerAppearance> {
  PlayerAppearanceStore({Future<Directory> Function()? documentsDirectory})
      : _directory = documentsDirectory ?? getApplicationDocumentsDirectory,
        super(const PlayerAppearance());
  static final instance = PlayerAppearanceStore();
  static const preferencesKey = 'ongeki.player.appearance.v1';
  final Future<Directory> Function() _directory;
  Future<void>? _loaded;

  Future<void> load() => _loaded ??= _load().catchError((Object error) {
        _loaded = null;
        throw error;
      });

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(preferencesKey);
    if (raw == null) return;
    try {
      final json = jsonDecode(raw) as Map;
      final plate = json['plate'];
      final avatar = json['avatar'] as String?;
      value = PlayerAppearance(
        title: json['title'] as String? ?? '',
        plate: plate is int && plate >= 0 && plate < 5 ? plate : null,
        avatarPath:
            avatar != null && RegExp(r'^avatar_\d+\.png$').hasMatch(avatar)
                ? '${(await _directory()).path}/player_appearance/$avatar'
                : null,
      );
    } on FormatException {
      value = const PlayerAppearance();
    } on TypeError {
      value = const PlayerAppearance();
    }
  }

  Future<void> save(
      {required String title,
      int? plate,
      Uint8List? avatarBytes,
      bool removeAvatar = false}) async {
    await load();
    final oldPath = value.avatarPath;
    String? path = removeAvatar ? null : oldPath;
    if (avatarBytes != null) {
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(avatarBytes),
        getTargetSize: (width, height) {
          final scale = 512 / (width > height ? width : height);
          return ui.TargetImageSize(
            width: scale < 1 ? (width * scale).round().clamp(1, 512) : width,
            height: scale < 1 ? (height * scale).round().clamp(1, 512) : height,
          );
        },
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final png =
              await frame.image.toByteData(format: ui.ImageByteFormat.png);
          final dir =
              Directory('${(await _directory()).path}/player_appearance');
          await dir.create(recursive: true);
          path =
              '${dir.path}/avatar_${DateTime.now().microsecondsSinceEpoch}.png';
          await File(path).writeAsBytes(png!.buffer.asUint8List(), flush: true);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(
          preferencesKey,
          jsonEncode({
            'title': title.trim(),
            'plate': plate,
            'avatar': path?.split('/').last,
          }))) {
        throw StateError('无法保存自定义资料');
      }
    } catch (_) {
      if (path != null && path != oldPath) await File(path).delete();
      rethrow;
    }
    value =
        PlayerAppearance(title: title.trim(), plate: plate, avatarPath: path);
    if (oldPath != null && oldPath != path) {
      try {
        await File(oldPath).delete();
      } on FileSystemException {/* 已丢失的头像无需清理。 */}
    }
  }
}

Future<Uint8List?> pickPlayerAvatar() =>
    const MethodChannel('com.tsumugi.ogkcrate/display')
        .invokeMethod<Uint8List>('pickPlayerAvatar');
