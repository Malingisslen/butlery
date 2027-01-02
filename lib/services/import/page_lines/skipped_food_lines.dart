import 'package:butlery/services/import/page_lines/counted_step_text.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/page_lines/measured_foods.dart';
import 'package:butlery/services/import/page_lines/pointed_recipe.dart';
import 'package:butlery/services/import/page_lines/skipped_food_search.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/llm/llm_models.dart';

/// Food on the page that the AI's answer has no row for (BUT-2609). Judged per
/// food and not per line, with the app's own word lists: what is found here is
/// asked about once more, and doubt adds the row.
class SkippedFoodLines {
  SkippedFoodLines._(
    this._page,
    this._reading,
    this._found,
    this._inProse,
    this._unasked,
    this._phrases,
    this._food, {
    required this.isOverflow,
  });

  final List<String> _page;
  final PointedReading _reading;

  /// The rows each line would add, by line.
  final Map<int, List<PageRow>> _found;

  /// Those of [_found] measured in running text away from the recipe, which is
  /// a reader's comment as often as the recipe's own words.
  final Set<PageRow> _inProse;

  /// Whether so much was left out that it is the page's other recipes. Then
  /// nothing far from the chosen rows is asked about or added, and the recipe
  /// may never read as free from anything.
  final bool isOverflow;

  /// What may be a food of the recipe and stands in no line to ask about.
  final List<String> _unasked;

  /// What the method measures.
  final List<({String text, bool isKnown})> _phrases;

  final LeftOutFood _food;

  static const _maxSkipped = 40;

  List<int> get lines => _found.keys.toList()..sort();

  /// [ruled] is what the app's own rules read as ingredients on this page.
  static Future<SkippedFoodLines> find(
    List<String> page,
    PointedReading reading, {
    required LeftOutFood food,
    List<String> ruled = const [],
  }) async {
    final search = SkippedFoodSearch(page, reading)
      ..readPage()
      ..readRuled(ruled);
    final found = search.found;
    for (final row in search.unjudged) {
      if (await food.isFreeFromAll(row.text) ||
          MeasuredFoods.isCount(row.text) &&
              !await food.addsKnownAllergen(row.text, search.rowTexts)) {
        final ofLine = found[row.at]?..remove(row);
        if (ofLine?.isEmpty ?? false) found.remove(row.at);
      }
    }
    final far = found.keys
        .where(
          (i) => !search.near.contains(i) && !reading.stepLines.contains(i),
        )
        .toList();
    // Readers' comments are no sign of a second recipe.
    final skipped = far
        .where((i) => !found[i]!.every(search.inProse.contains))
        .length;
    final isOverflow =
        skipped > _maxSkipped || skipped > 2 * reading.rows.length;
    if (isOverflow) far.forEach(found.remove);
    // The server refuses more, and an overfull question answers nothing.
    final last = found.keys.toList()..sort();
    final isCut = last.length > PageLinesRequest.maxAsked;
    last.skip(PageLinesRequest.maxAsked).forEach(found.remove);
    return SkippedFoodLines._(
      page,
      reading,
      found,
      search.inProse,
      search.unasked,
      search.phrases,
      food,
      isOverflow: isOverflow || isCut,
    );
  }

  /// The recipe's rows with what [verdicts] calls the recipe's put in where it
  /// stands on the page. No verdict for a line counts as the recipe's, except
  /// for what running text elsewhere measures: that is in doubt and no row.
  Future<({List<PageRow> rows, bool mayLackFood})> withAnswer(
    Map<int, SkippedKind>? verdicts,
  ) async {
    final rows = [..._reading.rows];
    final refused = <PageRow>[];
    final doubted = <PageRow>[];
    bool isMissing(PageRow row) => ReadingCover.foodsMissing(row.text, [
      for (final r in rows) r.text,
    ]).isNotEmpty;

    // The prose last, so that it adds no food a skipped row already does.
    for (final ofProse in [false, true]) {
      for (final line in lines) {
        final said = [
          for (final row in _found[line]!)
            if (_inProse.contains(row) == ofProse &&
                (!ofProse || isMissing(row)))
              row,
        ];
        final kind = verdicts?[line];
        if (kind != null && kind != SkippedKind.recipe) {
          refused.addAll(said);
        } else if (kind == null && ofProse) {
          doubted.addAll(said);
        } else {
          final before = rows.lastIndexWhere((r) => r.at <= line);
          final section = _headingOver(line, rows, before);
          rows.insertAll(before + 1, [
            for (final row in said)
              PageRow(row.text, row.lines, section: section),
          ]);
        }
      }
    }
    final texts = [for (final row in rows) row.text];
    // In order and with its repeats: "Strö över." is about the step before it.
    final mentioned = [
      if (_reading.title.isNotEmpty) _reading.title,
      ..._reading.steps,
      CountedStepText.again,
      for (final i in _reading.stepLines.toList()..sort()) _page[i],
    ];
    return (
      rows: rows,
      mayLackFood:
          isOverflow ||
          doubted.isNotEmpty ||
          await _food.leavesDoubt([
            ..._unasked,
            for (final row in refused)
              if (_counts(row)) row.text,
          ], texts) ||
          await _food.phrasesLeaveDoubt(_phrases, texts) ||
          await _food.mentionsLeaveDoubt(mentioned, texts),
    );
  }

  /// Whether the lines [row] was read from still name its food without their
  /// serving tips and what they call optional.
  bool _counts(PageRow row) {
    final said = [for (final i in row.lines) _page[i]];
    final counted = [for (final line in said) CountedStepText.without(line)];
    if (said.join() == counted.join()) return true;
    final foods = PostFoodWords.foodsIn(row.text);
    return foods.isEmpty ||
        foods.any((food) => ReadingCover.foodsMissing(food, counted).isEmpty);
  }

  /// How far up a row's own heading is looked for.
  static const _headingWithin = 15;

  String? _headingOver(int line, List<PageRow> rows, int before) {
    final above = before < 0 ? -1 : rows[before].at;
    for (var i = line - 1; i > above && i >= line - _headingWithin; i--) {
      final label = RecipeSectionDetector.componentSubHeadingLabel(_page[i]);
      if (label != null) return label;
    }
    return before < 0 ? null : rows[before].section;
  }
}
