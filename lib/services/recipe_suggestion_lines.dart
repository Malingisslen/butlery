import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/realtime/realtime_types.dart';

/// An ingredient or a step, with the heading it is read under ('' for none).
typedef SuggestionLine = ({String heading, String text});

/// The ingredients or the steps of a suggestion beside the recipe's own. The
/// heading belongs to the line, so a line that only moves to another heading,
/// or whose heading is renamed, counts as changed.
class SuggestionLinesDiff extends ConflictFieldDiff {
  SuggestionLinesDiff({
    required super.fieldKey,
    required this.now,
    required this.suggested,
  }) : super(localText: textOf(suggested), remoteText: textOf(now));

  final List<SuggestionLine> now;
  final List<SuggestionLine> suggested;

  /// The lists that differ between [current] and [after].
  static List<SuggestionLinesDiff> between(Recipe current, Recipe after) => [
    for (final (key, linesOf) in [
      ('ingredients', ingredientsOf),
      ('instructions', stepsOf),
    ])
      if (!_same(linesOf(current), linesOf(after)))
        SuggestionLinesDiff(
          fieldKey: key,
          now: linesOf(current),
          suggested: linesOf(after),
        ),
  ];

  static List<SuggestionLine> ingredientsOf(Recipe r) => _lines(
    r.ingredients,
    [for (final entry in r.structuredIngredients) entry.section],
  );

  static List<SuggestionLine> stepsOf(Recipe r) =>
      _lines(r.instructions, r.core.alignedInstructionSections);

  /// [lines] as plain text, each heading on a row of its own.
  static String textOf(List<SuggestionLine> lines) {
    final rows = <String>[];
    var above = '';
    for (final (:heading, :text) in lines) {
      if (heading != above && heading.isNotEmpty) {
        rows.add(heading.endsWith(':') ? heading : '$heading:');
      }
      rows.add(text);
      above = heading;
    }
    return rows.join('\n');
  }

  static List<SuggestionLine> _lines(
    List<String> texts,
    List<String?>? sections,
  ) {
    final headings = sections == null
        ? null
        : RecipeSuggestionChanges.readHeadings(sections);
    return [
      for (final (i, text) in texts.indexed)
        if (text.trim().isNotEmpty)
          (heading: (headings?[i]).orEmpty(), text: text),
    ];
  }

  static bool _same(List<SuggestionLine> a, List<SuggestionLine> b) =>
      a.length == b.length && a.indexed.every((e) => e.$2 == b[e.$1]);
}
