import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'player_appearance.dart';

import '../theme.dart';
import 'bp_badge.dart';
import 'rating_art.dart';

/// Reference geometry, app theme. Original rank artwork is kept unchanged.
class PlayerCard extends StatelessWidget {
  const PlayerCard({
    super.key,
    this.rankIndex,
    this.rankName,
    this.playerName,
    this.level,
    this.battlePoint,
    this.rating = '未提供',
    this.maxRating = '未提供',
    this.flagWidth,
    this.details,
    this.sourceAction,
    this.appearance = const PlayerAppearance(),
    this.onEditAvatar,
    this.onEditTitle,
  });

  final int? rankIndex;
  final String? rankName;
  final String? playerName;
  final int? level;
  final int? battlePoint;
  final String rating;
  final String maxRating;
  final double? flagWidth;
  final Widget? details;
  final Widget? sourceAction;
  final PlayerAppearance appearance;
  final VoidCallback? onEditAvatar;
  final VoidCallback? onEditTitle;

  @override
  Widget build(BuildContext context) => Chamfer(
        padding: const EdgeInsets.all(12),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(builder: (context, box) {
                // Reference content x=44..1032: flag 150, gap 32, avatar 170,
                // gap 16, information 620. Ratios follow available width.
                final unit = box.maxWidth / 988;
                final avatarSize = 170 * unit;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (rankIndex != null) ...[
                      BpRankBadge(
                        level: rankIndex,
                        width: flagWidth ?? 150 * unit,
                        battlePoint: battlePoint,
                      ),
                      SizedBox(width: 32 * unit),
                    ],
                    Semantics(
                        button: onEditAvatar != null,
                        label: '编辑头像',
                        child: Tooltip(
                            message: '点击编辑头像',
                            child: InkWell(
                                onTap: onEditAvatar,
                                child: Container(
                                  key: const ValueKey('player-card-avatar'),
                                  width: avatarSize,
                                  height: avatarSize,
                                  decoration: BoxDecoration(
                                    border: Border.all(color: context.outline),
                                  ),
                                  child:
                                      PlayerAvatar(path: appearance.avatarPath),
                                )))),
                    SizedBox(width: 16 * unit),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                              button: onEditTitle != null,
                              label: '编辑称号',
                              child: Tooltip(
                                  message: '点击编辑称号',
                                  child: InkWell(
                                      onTap: onEditTitle,
                                      child: Container(
                                        key: const ValueKey('player-card-rank'),
                                        constraints: BoxConstraints(
                                            minHeight: 46 * unit),
                                        alignment: Alignment.center,
                                        padding: EdgeInsets.zero,
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                              color: context.outline),
                                        ),
                                        child: SizedBox(
                                            width: double.infinity,
                                            child: PlayerTitle(
                                                text: appearance.title,
                                                plate: appearance.plate,
                                                fontSize: (24 * unit)
                                                    .clamp(12, 24)
                                                    .toDouble())),
                                      )))),
                          SizedBox(height: 12 * unit),
                          _LevelAndName(
                              level: level,
                              name: playerName ?? '尚未登录',
                              unit: unit),
                          SizedBox(height: 14 * unit),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              RatingArt(text: rating, height: 40 * unit),
                              SizedBox(width: 16 * unit),
                              Text('(MAX $maxRating)',
                                  style: TextStyle(
                                      color: context.cardMuted,
                                      fontSize: 23 * unit)),
                            ]),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }),
              if (details != null) ...[
                const SizedBox(height: 14),
                Divider(
                    height: 1, color: context.outline.withValues(alpha: .35)),
                const SizedBox(height: 12),
                DefaultTextStyle.merge(
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      letterSpacing: 0,
                      wordSpacing: 0,
                      color: context.cardMuted),
                  child: details!,
                ),
              ],
              if (sourceAction != null)
                Align(alignment: Alignment.centerRight, child: sourceAction),
            ]),
      );
}

class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({super.key, this.path, this.bytes});
  final String? path;
  final Uint8List? bytes;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        Widget fallback() => Icon(Icons.person_outline_rounded,
            size: box.maxWidth * .48, color: context.cardFaint);
        if (bytes == null && path == null) return fallback();
        return Image(
            image: bytes != null
                ? MemoryImage(bytes!)
                : FileImage(File(path!)) as ImageProvider,
            fit: BoxFit.cover,
            width: box.maxWidth,
            height: box.maxHeight,
            errorBuilder: (context, error, stack) => fallback());
      });
}

class PlayerTitle extends StatelessWidget {
  const PlayerTitle(
      {super.key, required this.text, this.plate, this.fontSize = 12});
  final String text;
  final int? plate;
  final double fontSize;
  @override
  Widget build(BuildContext context) =>
      Stack(alignment: Alignment.center, children: [
        if (plate != null)
          Positioned.fill(
              child: Image.asset(playerTitleAssets[plate!], fit: BoxFit.fill)),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: plate == null
                        ? context.cardInk
                        : const Color(0xff24202b),
                    fontSize: fontSize,
                    fontWeight: FontWeight.w700))),
      ]);
}

class _LevelAndName extends StatelessWidget {
  const _LevelAndName(
      {required this.level, required this.name, required this.unit});
  final int? level;
  final String name;
  final double unit;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final chip = Container(
          width: 120 * unit,
          constraints: BoxConstraints(minHeight: 58 * unit),
          padding: EdgeInsets.all(5 * unit),
          decoration: BoxDecoration(border: Border.all(color: context.outline)),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Lv.',
                  style:
                      TextStyle(color: context.cardMuted, fontSize: 19 * unit)),
              SizedBox(width: 12 * unit),
              Text(level?.toString() ?? '—',
                  style:
                      TextStyle(color: context.cardInk, fontSize: 38 * unit)),
            ]),
          ),
        );
        final plate = Container(
          key: const ValueKey('player-card-name'),
          constraints: BoxConstraints(minHeight: 58 * unit),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: 6 * unit, vertical: 2),
          decoration: BoxDecoration(border: Border.all(color: context.outline)),
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: context.cardInk,
                  fontSize: (36 * unit).clamp(15, 24).toDouble(),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0)),
        );
        // Normal text preserves reference proportions; large text gets room.
        if (scale > 1.4 && box.maxWidth < 200) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(alignment: Alignment.centerLeft, child: chip),
                const SizedBox(height: 4),
                plate,
              ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          chip,
          SizedBox(width: 10 * unit),
          Expanded(child: plate),
        ]);
      });
}
