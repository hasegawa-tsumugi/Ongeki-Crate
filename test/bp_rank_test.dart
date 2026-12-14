import 'package:flutter_test/flutter_test.dart';
import 'package:songquery_flutter/src/ongeki/bp_rank.dart';

void main() {
  test('25 档 BP 阈值及每个边界前后值', () {
    const thresholds = [
      0,
      200,
      500,
      1000,
      1500,
      2000,
      2500,
      3000,
      3500,
      4000,
      4500,
      5000,
      6000,
      7000,
      8000,
      9000,
      10000,
      11000,
      12000,
      13000,
      14000,
      15000,
      17000,
      19000,
      20000,
    ];
    const names = [
      '新入生',
      '十级',
      '九级',
      '八级',
      '七级',
      '六级',
      '五级',
      '四级',
      '三级',
      '二级',
      '一级',
      '初段',
      '二段',
      '三段',
      '四段',
      '五段',
      '六段',
      '七段',
      '八段',
      '九段',
      '十段',
      '奏伝',
      '奏華',
      '奏夢',
      '奏星',
    ];
    for (var i = 0; i < thresholds.length; i++) {
      final threshold = thresholds[i];
      expect(bpRank(threshold), names[i]);
      expect(bpRank(threshold + 1), names[i]);
      if (i > 0) {
        expect(bpRank(threshold - 1), names[i - 1]);
        expect(bpRank(threshold - 0.5), names[i - 1]);
      }
    }
    expect(bpRank(999999), '奏星');
  });

  test('缺失或非法 BP 不冒充零点新入生', () {
    for (final value in [
      null,
      -1,
      double.nan,
      double.infinity,
      double.negativeInfinity
    ]) {
      expect(bpRank(value), isNull);
    }
    expect(bpRank(0), '新入生');
  });
}
