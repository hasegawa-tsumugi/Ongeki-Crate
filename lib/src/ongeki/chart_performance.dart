import 'dart:math' as math;

import 'music_db.dart';
import 'player_binding.dart';
import 'rating.dart';

const chartAssetRoot = 'assets/ongeki_chart';

String chartBadgeAsset(String badge) =>
    '$chartAssetRoot/UI_SLC_MusicSelect_HornorBadge_${switch (badge) {
      'SSS+' => 'SSSplus',
      'AB+' => 'ABPlus',
      _ => badge,
    }}.png';

/// 技术分评级图（SB_RES_ScoreRank_*），与 [rankOf] 的档位一一对应。
String chartRankAsset(String rank) => '$chartAssetRoot/SB_RES_ScoreRank_$rank.png';

class ChartPerformance {
  const ChartPerformance(
      {this.score,
      this.platinum,
      this.stars,
      this.fc = false,
      this.fb = false,
      this.ab = false});

  final int? score, platinum, stars;
  final bool fc, fb, ab;

  List<String> get lamps => [
        if (fc) 'FC',
        if (fb) 'FB',
        if (ab) (score ?? 0) >= ongekiMaxScore ? 'AB+' : 'AB',
      ];

  bool get hasData =>
      score != null || platinum != null || stars != null || fc || fb || ab;
}

ChartPerformance? chartPerformanceFor(
    PlayerBindingSnapshot? snapshot, int? musicId, int difficulty) {
  if (snapshot == null || musicId == null) return null;
  final diff = switch (difficulty) {
    0 || 1 || 2 || 3 => difficulty,
    4 => lunaticDiff,
    _ => null,
  };
  if (diff == null) return null;
  int? score, platinum, stars;
  var fc = false, fb = false, ab = false;
  void add({int? tech, int? p, int? star, bool? combo, bool? bell, bool? all}) {
    if (tech != null && tech > (score ?? 0)) score = tech;
    if (p != null && p > (platinum ?? 0)) platinum = p;
    if (star != null && star <= 6 && star > (stars ?? 0)) stars = star;
    fc |= combo == true;
    fb |= bell == true;
    ab |= all == true;
  }

  for (final record in snapshot.records) {
    if (record.musicId != musicId || record.diff != diff) continue;
    add(
        tech: math.max(record.score, record.bestScore),
        p: record.platinum,
        star: record.stars,
        combo: record.fc,
        bell: record.fb,
        all: record.ab);
  }
  final machine = snapshot.machineBase;
  if (machine != null) {
    for (final entries in [machine.best, machine.newBest, machine.platinum]) {
      for (final entry in entries) {
        if (entry.musicId == musicId && entry.diff == diff) {
          add(tech: entry.score, p: entry.platinumMax, star: entry.stars);
        }
      }
    }
  }
  final otogame = snapshot.otogame;
  if (otogame != null) {
    for (final frame in otogame.frames) {
      for (final entries in [frame.entries, frame.candidates]) {
        for (final entry in entries) {
          if (entry.musicId == musicId && entry.difficulty == diff) {
            add(
                tech: entry.score,
                p: entry.platinum,
                star: entry.stars,
                combo: entry.fc,
                bell: entry.fb,
                all: entry.ab);
          }
        }
      }
    }
  }
  final result = ChartPerformance(
      score: score, platinum: platinum, stars: stars, fc: fc, fb: fb, ab: ab);
  return result.hasData ? result : null;
}
