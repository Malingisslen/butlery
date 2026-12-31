/// The two page-line questions of the structureRecipe Cloud Function: which
/// lines of a web page are the recipe, and what the lines it left out are.
/// Maps to `functions/src/llm/page-lines.ts` and `page-lines-call.ts`.
library;

import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/llm/pii_scrubber.dart';

class PageLinesRequest {
  const PageLinesRequest({
    required this.lines,
    required this.pageTitle,
    required this.sourceUrl,
  }) : chosen = null,
       asked = null;

  /// The second question: what [asked], left out of [chosen], are.
  const PageLinesRequest.skipped({
    required this.lines,
    required this.pageTitle,
    required this.sourceUrl,
    required List<int> this.chosen,
    required List<int> this.asked,
  });

  final List<String> lines;
  final String pageTitle;
  final String sourceUrl;
  final List<int>? chosen;
  final List<int>? asked;

  bool get isSecondQuestion => asked != null;

  static const _maxLines = 3000;
  static const _maxLineChars = 10000;
  static const _maxChars = 45000;
  static const _minChars = 20;

  /// The most lines the second question may ask about.
  static const maxAsked = 200;

  /// Whether the server would take these [lines]. It refuses a longer page
  /// and never cuts one, since a cut page can lose an ingredient unseen.
  static bool fits(List<String> lines) {
    if (lines.isEmpty || lines.length > _maxLines) return false;
    // Measured as sent: scrubbing changes the length both ways.
    final sent = scrubPayload({'lines': lines})['lines'] as List;
    for (final page in [lines, sent.cast<String>()]) {
      if (page.any((line) => line.length > _maxLineChars)) return false;
      var numbered = page.length - 1;
      var text = 0;
      for (final (i, line) in page.indexed) {
        numbered += '$i|'.length + line.length;
        text += line.length;
      }
      if (numbered > _maxChars || text < _minChars) return false;
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
    'mode': isSecondQuestion ? 'skippedLines' : 'pageLines',
    'text': '',
    'lines': lines,
    'pageTitle': pageTitle,
    'sourceUrl': sourceUrl,
    'chosenLines': ?chosen,
    'askedLines': ?asked,
  };
}

/// Words the AI copied out of a line that holds several ingredients.
class PointedQuote {
  const PointedQuote(this.text, this.lines);

  /// The AI's copy, never shown: the words are taken from the page.
  final String text;

  /// Where the page has the words; empty when it does not have them as copied.
  final List<int> lines;
}

/// One ingredient or step.
class PointedRow {
  const PointedRow(this.lines, [this.quotes = const [], this.head]);

  final int? head;

  final List<int> lines;
  final List<PointedQuote> quotes;
}

/// A group can have a head and no rows: a food taken for a heading ("Smör").
class PointedGroup {
  const PointedGroup(this.head, this.rows);

  final int? head;
  final List<PointedRow> rows;
}

/// Where on the page the recipe stands, as line numbers inside the page.
class PointedRecipe {
  const PointedRecipe({
    required this.groups,
    this.title = const [],
    this.portions,
    this.yieldLine,
    this.minutes,
    this.steps = const [],
    this.unplacedIngredients = 0,
  });

  final List<int> title;
  final int? portions;
  final int? yieldLine;
  final int? minutes;
  final List<PointedGroup> groups;
  final List<PointedRow> steps;

  /// Ingredients the AI pointed at that the server could not place.
  final int unplacedIngredients;
}

enum SkippedKind { recipe, duplicate, other }

class PageLinesResponse implements LlmAnswer {
  const PageLinesResponse({
    required this.success,
    required this.estimatedCost,
    this.recipe,
    this.skipped,
    this.commentsOmitted = false,
  });

  /// [json] of a page with [lineCount] lines. An answer without the shape this
  /// version asks for is no success, so a server from before the question
  /// (which ignores the mode) can never pass for a read page.
  factory PageLinesResponse.fromJson(
    Map<String, dynamic> json, {
    required int lineCount,
  }) {
    final read = _Reader(lineCount);
    final recipe = read.recipe(json['pageLines']);
    final skipped = read.skipped(json['skippedLines']);
    return PageLinesResponse(
      success: json['success'] == true && (recipe != null || skipped != null),
      estimatedCost: (json['estimatedCost'] as num?)?.toDouble() ?? 0,
      recipe: recipe,
      skipped: skipped,
      commentsOmitted: json['commentsOmitted'] == true,
    );
  }

  @override
  final bool success;
  @override
  final double estimatedCost;

  final bool commentsOmitted;

  /// The answer to the first question.
  final PointedRecipe? recipe;

  /// The answer to the second, by line.
  final Map<int, SkippedKind>? skipped;
}

/// The server checks its answer too. Read again here since a number outside
/// the page would point at nothing.
class _Reader {
  const _Reader(this.lineCount);

  final int lineCount;

  int? line(Object? raw) =>
      raw is num && raw == raw.toInt() && raw >= 0 && raw < lineCount
      ? raw.toInt()
      : null;

  List<int> lines(Object? raw) => [
    if (raw is List)
      for (final n in raw) ?line(n),
  ];

  static Object? _of(Object? raw, String key) => raw is Map ? raw[key] : null;

  int? count(Object? raw) {
    final count = _of(raw, 'count');
    return count is num && count >= 1 ? count.toInt() : null;
  }

  PointedRecipe? recipe(Object? raw) {
    if (raw is! Map || raw['groups'] is! List) return null;
    var unplaced = switch (raw['unplacedIngredients']) {
      final num n => n.toInt(),
      _ => 0,
    };
    final groups = <PointedGroup>[];
    for (final group in raw['groups'] as List) {
      final asked = _of(group, 'rows');
      final rows = [
        if (asked is List)
          for (final row in asked) ?this.row(row),
      ];
      unplaced += asked is List ? asked.length - rows.length : 1;
      groups.add(PointedGroup(line(_of(group, 'head')), rows));
    }
    if (groups.every((g) => g.rows.isEmpty)) return null;
    final steps = raw['steps'];
    return PointedRecipe(
      title: lines(raw['title']),
      portions: count(raw['portions']),
      yieldLine: line(raw['yieldLine']),
      minutes: count(raw['minutes']),
      groups: groups,
      steps: [
        if (steps is List)
          for (final step in steps) ?row(step),
      ],
      unplacedIngredients: unplaced,
    );
  }

  PointedRow? row(Object? raw) {
    final at = lines(_of(raw, 'lines'));
    final quotes = _of(raw, 'quotes');
    final head = line(_of(raw, 'head'));
    return at.isEmpty
        ? null
        : PointedRow(at, [
            if (quotes is List)
              for (final quote in quotes)
                if (_of(quote, 'text') case final String text)
                  PointedQuote(text, lines(_of(quote, 'lines'))),
          ], head != null && at.every((n) => head < n) ? head : null);
  }

  Map<int, SkippedKind>? skipped(Object? raw) => raw is! List
      ? null
      : {
          for (final verdict in raw)
            ?line(_of(verdict, 'line')): switch (_of(verdict, 'kind')) {
              'duplicate' => SkippedKind.duplicate,
              'other' => SkippedKind.other,
              _ => SkippedKind.recipe,
            },
        };
}
