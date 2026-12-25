import 'package:material_ui/material_ui.dart';

const ratingArtNames = [
  '00Bule', '01Green', '02Orange', '03Red', '04Purple', '05Bronze',
  '06Silver', '07Gold', '08Platinum', '09Rainbow', '10Rainbow', '11Rainbow',
];

// RatingColorTableRecord.RatingStart, stored in thousandths.
int ratingArtIndex(double value) {
  const starts = [0, 4, 7, 9, 11, 13, 15, 17, 18, 19, 20, 21];
  for (var i = starts.length - 1; i > 0; i--) {
    if (value >= starts[i]) return i;
  }
  return 0;
}

/// Original sprites; no tint, replacement font or separate background.
class RatingArt extends StatelessWidget {
  const RatingArt({super.key, required this.text, required this.height});
  final String text;
  final double height;

  @override
  Widget build(BuildContext context) {
    final value = double.tryParse(text);
    if (value == null || !value.isFinite || value < 0) {
      return Text('RATING  $text');
    }
    final name = ratingArtNames[ratingArtIndex(value)];
    return Semantics(
      label: 'RATING  $text',
      child: ExcludeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: [
        Image.asset('assets/ongeki_rating/${name}_header.png',
            height: height * .60, filterQuality: FilterQuality.high),
        SizedBox(width: height * .22),
        for (final glyph in text.split(''))
          if ('0123456789+-.,'.contains(glyph))
            Padding(
              padding: EdgeInsets.only(right: height * .025),
              child: Image.asset(
                'assets/ongeki_rating/${name}_${'0123456789+-.,'.indexOf(glyph)}.png',
                height: height,
                filterQuality: FilterQuality.high,
              ),
            ),
      ])),
    );
  }
}
