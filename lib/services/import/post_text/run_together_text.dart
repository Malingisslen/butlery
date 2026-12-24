import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_splitter.dart';

/// A caption without line breaks, written out as the text parser reads a
/// recipe: one row per line under headings.
class RunTogetherText {
  const RunTogetherText._(this.text, this.rows, this.steps);

  final String text;

  /// How many ingredients [text] lists. A read that found another number lost
  /// or invented one.
  final int rows;

  /// Everything the split put below the list.
  final String steps;

  /// Null when the split is in doubt.
  static RunTogetherText? of(String caption) {
    final split = RunTogetherSplitter.split(caption);
    if (split.doubt != null) return null;
    // "Sojasås" over the next amount may be a row and not a group's name, and
    // a name is never read for allergens.
    if (split.rows.any(
      (r) =>
          RunTogetherSplitter.isHeading(r) &&
          !r.endsWith(':') &&
          PostFoodWords.namesFood(r),
    )) {
      return null;
    }
    final title = split.before
        .replaceFirst(_listHeading, '')
        .split(_sentenceEnd)
        .first
        .trim();
    final heads = split.rows.where(RunTogetherSplitter.isHeading).length;
    return RunTogetherText._(
      [
        if (title.length <= _maxTitle) title,
        if (split.portions.isNotEmpty) split.portions,
        '',
        'Ingredienser:',
        for (final row in split.rows)
          RunTogetherSplitter.isHeading(row) && !row.endsWith(':')
              ? '$row:'
              : row,
        if (split.steps.isNotEmpty) ...[
          '',
          'Gör så här:',
          ..._stepsOf(split.steps),
        ],
      ].join('\n'),
      split.rows.length - heads,
      split.steps,
    );
  }

  static const _maxTitle = 80;
  static const _shortStep = 40;

  static Iterable<String> _stepsOf(String steps) {
    final numbered = steps.split(_beforeStepNumber);
    if (numbered.length >= 3) return numbered.map((s) => s.trim());
    final out = <String>[];
    for (final sentence in steps.split(_sentenceEnd)) {
      // "Rör om. Smaka av." reads as one step.
      if (out.isNotEmpty && out.last.length < _shortStep) {
        out.last = '${out.last} $sentence';
      } else if (sentence.trim().isNotEmpty) {
        out.add(sentence.trim());
      }
    }
    return out;
  }

  static final _listHeading = RegExp(
    r'[\s\W]*(?:ingrediens(?:er)?|ingredients|du\s+behöver)'
    r'(?:\s*\([^)]*\))?[^\p{L}]*$',
    caseSensitive: false,
    unicode: true,
  );
  static final _sentenceEnd = RegExp(
    r'(?<=[^\d\s][.!?])\s+(?=\p{Lu})',
    unicode: true,
  );
  static final _beforeStepNumber = RegExp(
    r'(?<=^|\s)(?=\d{1,2}[.)]\s*\p{L})',
    unicode: true,
  );
}
