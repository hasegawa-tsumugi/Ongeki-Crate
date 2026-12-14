import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'music_db.dart';
import 'music_ids.dart';
import 'otogame_import.dart';
import 'player_binding.dart';
import 'rating.dart';

class OtogameBestView extends StatelessWidget {
  const OtogameBestView(
      {super.key, required this.snapshot, required this.musicIds});

  final PlayerBindingSnapshot snapshot;
  final Future<OngekiMusicIds> musicIds;

  @override
  Widget build(BuildContext context) => FutureBuilder<OngekiMusicIds>(
        future: musicIds,
        builder: (context, loaded) {
          final data = snapshot.otogame!;
          final rating = snapshot.serverRating;
          final candidates = data.frames
              .fold(0, (count, frame) => count + frame.candidates.length);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            children: [
              Text('Otogame · 本机缓存 · 非全曲成绩',
                  style: TextStyle(color: context.cardMuted)),
              const SizedBox(height: 14),
              Chamfer(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(snapshot.playerName,
                        style: TextStyle(color: context.cardMuted)),
                    Text(
                        'Rating  ${rating == null ? '未提供' : formatRating(rating)}',
                        style: const TextStyle(
                            fontSize: 26, fontWeight: FontWeight.bold)),
                    const Text('保留缓存中的站方名单与数值'),
                  ],
                ),
              ),
              if (loaded.hasError) const Text('本地曲库无法读取，显示导出曲名或编号。'),
              const SizedBox(height: 12),
              for (final frame in data.frames)
                _Frame(frame: frame, entries: frame.entries, ids: loaded.data),
              if (candidates > 0) ...[
                const SizedBox(height: 12),
                Text('候补 $candidates 张 · 未计入 Rating',
                    style: TextStyle(color: context.cardMuted)),
                for (final frame in data.frames)
                  if (frame.candidates.isNotEmpty)
                    _Frame(
                        frame: frame,
                        entries: frame.candidates,
                        ids: loaded.data,
                        candidate: true),
              ],
            ],
          );
        },
      );
}

class _Frame extends StatelessWidget {
  const _Frame(
      {required this.frame,
      required this.entries,
      this.ids,
      this.candidate = false});

  final OtogameFrame frame;
  final List<OtogameEntry> entries;
  final OngekiMusicIds? ids;
  final bool candidate;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: context.card,
          borderRadius: BorderRadius.circular(14),
          child: ExpansionTile(
            key: PageStorageKey('otogame-${frame.key}-$candidate'),
            title: Text(
                '${frame.label}${candidate ? ' 候补' : ''} · ${entries.length} 张'),
            subtitle: candidate
                ? null
                : Text(
                    '贡献 ${frame.contribution == null ? '未提供' : formatRating(frame.contribution!)}'),
            children: [
              if (entries.isEmpty) const ListTile(title: Text('没有已计入的谱面')),
              for (final (index, row) in entries.indexed)
                ListTile(
                  dense: true,
                  title: Text(
                      '${index + 1}. ${ids?[row.musicId]?.title ?? row.title ?? '曲目 #${row.musicId}'}'),
                  subtitle: Text([
                    ongekiDiffShort[diffIndex(row.difficulty)],
                    if (row.score != null) '技术分 ${row.score}',
                    if (row.platinum != null && frame.label == 'P50')
                      '白金分 ${row.platinum}',
                    if (row.stars != null && frame.label == 'P50')
                      '${row.stars} 星',
                    if (row.ab == true) 'AB' else if (row.fc == true) 'FC',
                    if (row.fb == true) 'FB',
                  ].join(' · ')),
                  trailing: row.rating == null
                      ? null
                      : Text(formatRating(row.rating!)),
                ),
            ],
          ),
        ),
      );
}
