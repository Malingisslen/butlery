import 'package:butlery/services/import/page_lines/optional_adds.dart';
import 'package:butlery/services/import/page_lines/serving_tips.dart';

/// The texts of a recipe without what does not count as food in it: serving
/// tips and what the step calls optional (Malin 2027-01-01 and 2027-01-02).
abstract final class CountedStepText {
  /// Stands between two tellings of the same steps, so that the last step is
  /// not read on into the first.
  static const again = '\u241E';

  /// [texts] in the order the recipe has them. The [title] names the dish, so
  /// "Lax med bearnaisesås" is kept whole.
  static List<String> of(List<String> texts, {required String title}) => [
    for (final (i, text) in texts.indexed)
      text == title
          ? text
          : without(
              text,
              next: texts
                  .skip(i + 1)
                  .takeWhile((t) => t != again)
                  .take(2)
                  .join('\n'),
              title: title,
            ),
  ];

  /// Both are read from [text] as it was written, since what one cuts out is
  /// what the other goes by.
  static String without(
    String text, {
    String next = '',
    String title = '',
  }) {
    final sections = [
      ...ServingTips.sectionsIn(text, next: next, title: title),
      ...OptionalAdds.sectionsIn(text),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final said = StringBuffer();
    var from = 0;
    for (final (:start, :end) in sections) {
      if (start >= from) said.write('${text.substring(from, start)} – ');
      if (end > from) from = end;
    }
    return '$said${text.substring(from)}';
  }
}
