import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/import/page_lines/page_words.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/ingredient_line_splitter.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/parsing/yield_portions.dart';

/// An ingredient in the page's own words, and the lines it came from.
class PageRow {
  const PageRow(this.text, this.lines, {this.section});

  final String text;
  final List<int> lines;
  final String? section;

  int get at => lines.first;
}

/// The recipe the AI pointed at, in the page's own words (BUT-2609).
class PointedReading {
  const PointedReading({
    required this.rows,
    required this.steps,
    required this.stepLines,
    this.stepSections,
    required this.headLines,
    required this.groupHeads,
    required this.titleLines,
    required this.title,
    required this.portions,
    required this.makes,
    required this.minutes,
    required this.mayLackFood,
  });

  final List<PageRow> rows;
  final List<String> steps;
  final List<String>? stepSections;
  final Set<int> stepLines;

  /// Lines the AI took for group headings over no rows and that are no sure
  /// food either.
  final Set<int> headLines;

  /// Lines the AI took for group headings over rows.
  final Set<int> groupHeads;

  /// Where the page says what the dish is called and how much it makes.
  final Set<int> titleLines;
  final String title;
  final int? portions;
  final String? makes;
  final int? minutes;

  /// Whether an ingredient the AI pointed at could not be found, so the recipe
  /// must never read as free from anything.
  final bool mayLackFood;

  /// A line longer than this is prose: kept whole it would be a paragraph
  /// among the ingredients.
  static const maxRowChars = 120;

  /// A yield says how much in a few words; a longer line is a step.
  static const _maxYieldChars = 80;

  /// More than a fortnight of cooking is a misread number.
  static const _maxMinutes = 14 * 24 * 60;

  factory PointedReading.of(PointedRecipe pointed, List<String> page) {
    final rows = <PageRow>[];
    final emptyHeads = <int>{};
    var lost = pointed.unplacedIngredients > 0;
    final taken = <String>{};

    void add(String text, List<int> lines, String? section) {
      for (final piece in IngredientLineSplitter.process(text).split('\n')) {
        final row = piece.replaceFirst(_bullet, '').trim();
        // The AI may name one row twice; two rows alike on two lines are two.
        if (row.isEmpty ||
            NeverFoodRows.matches(row) ||
            !taken.add('${lines.join(',')}|${row.toLowerCase()}')) {
          continue;
        }
        rows.add(PageRow(row, lines, section: section));
      }
    }

    final groupHeads = <int>{};
    for (final group in pointed.groups) {
      final head = group.head;
      final heading = head == null
          ? null
          // "Garnering: 2 dl vispgrädde" is heading and row at once.
          : group.rows.any((row) => row.lines.contains(head))
          ? _labelBefore(page[head])
          : _heading(page[head]);
      if (head != null && group.rows.isNotEmpty) groupHeads.add(head);
      if (group.rows.isEmpty && head != null) {
        if (BareFoodRow.matches(page[head]) ||
            PageTextRows.opensWithAmountOfFood(page[head])) {
          add(page[head], [head], null);
        } else {
          emptyHeads.add(head);
        }
      }
      for (final row in group.rows) {
        if (row.quotes.isEmpty) {
          add(joined(row.lines, page), row.lines, heading);
          continue;
        }
        var whole = false;
        for (final quote in row.quotes) {
          final at = quote.lines.isEmpty ? row.lines : quote.lines;
          final words = PageWords.of(quote.text, joined(at, page));
          if (words != null) {
            add(words, at, heading);
          } else {
            lost = whole = true;
          }
        }
        final line = joined(row.lines, page);
        if (whole && line.length <= maxRowChars) add(line, row.lines, heading);
      }
    }

    final steps = <String>[];
    final sections = <String>[];
    final seenSteps = <(String, String)>{};
    final stepLines = <int>{};
    for (final step in pointed.steps) {
      stepLines.addAll(step.lines);
      final head = step.head;
      final heading = head == null ? '' : _heading(page[head]).orEmpty();
      final line = joined(step.lines, page);
      final said = [
        for (final quote in step.quotes)
          PageWords.of(
                quote.text,
                quote.lines.isEmpty ? line : joined(quote.lines, page),
              ) ??
              line,
      ];
      for (final text in step.quotes.isEmpty ? [line] : said) {
        final clean = text.replaceFirst(_stepNumber, '').trim();
        if (clean.isNotEmpty && seenSteps.add((heading, clean))) {
          steps.add(clean);
          sections.add(heading);
        }
      }
    }

    final yieldLine = pointed.yieldLine;
    final read = yieldLine == null || page[yieldLine].length > _maxYieldChars
        ? null
        : readYield(page[yieldLine]);
    final portions = pointed.portions ?? read?.portions;
    final minutes = pointed.minutes;
    return PointedReading(
      rows: rows,
      steps: steps,
      stepSections: sections.any((s) => s.isNotEmpty) ? sections : null,
      stepLines: stepLines,
      headLines: emptyHeads,
      groupHeads: groupHeads,
      titleLines: {...pointed.title, ?pointed.yieldLine},
      // A title the page ends on dots reads as cut off further on.
      title: joined(pointed.title, page).replaceFirst(_endDots, ''),
      portions: portionsBesideYield(portions, read?.makes),
      makes: read?.makes,
      minutes: minutes != null && minutes <= _maxMinutes ? minutes : null,
      mayLackFood: lost,
    );
  }

  /// [lines] as one text. An amount that stands under its food goes first, as
  /// the app reads a row.
  static String joined(List<int> lines, List<String> page) {
    final parts = [for (final i in lines) page[i]];
    if (parts.length == 2 && isOnlyAmount(parts[1]) && !_digit(parts[0])) {
      return '${parts[1]} ${parts[0]}';
    }
    return parts.join(' ');
  }

  static bool _digit(String text) => text.contains(RegExp(r'\d'));

  /// "2 dl", "3" or "½ msk": how much, and not of what.
  static bool isOnlyAmount(String line) => _onlyAmount.hasMatch(line.trim());

  static final _onlyAmount = RegExp(
    r'^(?:(?:ca\.?|cirka)\s*)?(?:\d[\d\s.,/⁄–-]*[½¼¾⅓⅔⅛]?|[½¼¾⅓⅔⅛])\s*'
    r'(?:kg|hg|g|gram|dl|cl|ml|l|liter|msk|tsk|krm|st|burk|burkar|paket|pkt|'
    r'förp|klyfta|klyftor|skivor|cups?|tbsp|tsp|tablespoons?|teaspoons?|oz|'
    r'ounces?|lbs?|pounds?|cloves?|cans?)?\.?$',
    caseSensitive: false,
  );

  static String? _heading(String line) {
    final text = line.replaceFirst(_bullet, '').trim();
    final label = text.endsWith(':')
        ? text.substring(0, text.length - 1).trim()
        : text;
    // A heading that long is a sentence.
    return label.isEmpty || label.length > 80 ? null : label;
  }

  static String? _labelBefore(String line) {
    final colon = line.indexOf(':');
    return colon < 0 ? null : _heading(line.substring(0, colon));
  }

  static final _endDots = RegExp(r'\s*(?:…|\.{3})\s*$');
  static final _bullet = RegExp(r'^[•*·▢☐□✓✔➤►–-]\s+|^[•▢☐□✓✔➤►]');
  static final _stepNumber = RegExp(r'^\d{1,2}[.)]\s+');
}
