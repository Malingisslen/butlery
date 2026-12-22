import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/parsing/parsers/swedish_line_classifier.dart';
import 'package:butlery/services/parsing/swedish_units.dart';

/// Which lines stand in the recipe's ingredient list although the line
/// classifier called them something else (BUT-2632). It says "title" or
/// "noise" about a row it finds no known food or unit in, and a blank line
/// between the rows keeps the neighbours from correcting it.
///
/// **Safety hinge.** A row left out here is never read for allergens.
abstract final class IngredientBlock {
  /// The indices in [lines] to read as ingredient rows. [pageText] is what
  /// [PageTextRows.find] says of the same lines.
  static Set<int> rows(List<ClassifiedLine> lines, Set<int> pageText) {
    final found = <int>{};
    var open = false;
    var methodSeen = false;
    for (var i = 0; i < lines.length; i++) {
      final text = lines[i].text.trim();
      if (text.isEmpty) continue;
      if (_isMethodHeader(text)) {
        open = false;
        methodSeen = true;
        continue;
      }
      if (_isIngredientHeader(text)) {
        open = true;
        continue;
      }
      final measured = _statesAmountOfFood(lines[i]);
      // Below the method an amount alone can be a comment or a shop's offer. A new part needs a heading over it, the text path's rule.
      if (!methodSeen && measured) open = true;
      if (LineRoles.of(text).kind == LineRoleKind.heading &&
          HeadingWordLists.recipeTrailerKind(text) == null &&
          _nextStatesAmountOfFood(lines, i)) {
        open = true;
      }
      if (!open) {
        if (measured || _isBetweenAmounts(lines, i, pageText)) found.add(i);
        continue;
      }
      if (_isStep(lines[i])) {
        final goesOn = _listGoesOnAfter(lines, i);
        if (goesOn && _isShortFood(lines[i])) found.add(i);
        open = goesOn;
        methodSeen |= !goesOn;
        continue;
      }
      if (!pageText.contains(i) && _couldBeRow(lines, i)) found.add(i);
    }
    return found;
  }

  static bool _nextStatesAmountOfFood(List<ClassifiedLine> lines, int i) {
    final next = _neighbour(lines, i, 1);
    return next != null && _statesAmountOfFood(next);
  }

  /// "Räkor" right between "2 dl grädde" and "1 dl dill" is the writer's own
  /// row wherever on the page the three stand.
  static bool _isBetweenAmounts(
    List<ClassifiedLine> lines,
    int i,
    Set<int> pageText,
  ) {
    final above = _neighbour(lines, i, -1);
    return above != null &&
        _statesAmountOfFood(above) &&
        _nextStatesAmountOfFood(lines, i) &&
        !_isStep(lines[i]) &&
        !pageText.contains(i) &&
        _couldBeRow(lines, i);
  }

  static ClassifiedLine? _neighbour(
    List<ClassifiedLine> lines,
    int i,
    int step,
  ) {
    for (var at = i + step; at >= 0 && at < lines.length; at += step) {
      if (lines[at].text.trim().isNotEmpty) return lines[at];
    }
    return null;
  }

  static bool _couldBeRow(List<ClassifiedLine> lines, int i) {
    final line = lines[i];
    final text = line.text.trim();
    switch (LineRoles.of(text).kind) {
      case LineRoleKind.blockMarker:
        return false;
      // The caller groups on a heading and strips the colon off a row; for a
      // line labelled a section header it already does both.
      case LineRoleKind.heading:
      case LineRoleKind.ingredient:
        return line.type != LineType.sectionHeader;
      case LineRoleKind.undecided:
    }
    return _nameLike.hasMatch(text) &&
        !_isTimeOrYield(line) &&
        !_isLoneUnit(lines, i) &&
        HeadingWordLists.recipeTrailerKind(text) == null &&
        IngredientRowJudge.judge(text) != RowVerdict.noise;
  }

  /// A letter, or a picture of the food.
  static final _nameLike = RegExp(r'\p{L}|\p{So}', unicode: true);

  /// "Port" is a drink too, so it is a unit only under a bare number.
  static bool _isLoneUnit(List<ClassifiedLine> lines, int i) {
    final word = lines[i].text.trim().toLowerCase();
    if (word != 'port') return kSwedishUnits.contains(word);
    final above = _neighbour(lines, i, -1);
    return above != null && _bareNumber.hasMatch(above.text.trim());
  }

  static final _bareNumber = RegExp(r'^[\d\s.,½–-]+$');

  static bool _isTimeOrYield(ClassifiedLine line) {
    if (line.type != LineType.metadata) return false;
    final text = line.text.trim();
    final stated = SwedishLineClassifier.firstTimeOrYield(text);
    if (stated != null) {
      final before = text.substring(0, stated.start);
      // "2 portabellosvampar för 4 personer", not "8 - 10 portioner".
      if (_amountOfSomething.hasMatch(before)) return false;
    }
    // "Räknudlar för 4 personer" stays a row; the caller reads its yield too.
    return !PageTextRows.namesFood(text);
  }

  static final _amountOfSomething = RegExp(
    r'^[\d½¼¾⅓⅔⅛][^\p{L}]*'
    r'(?!(?:port(?:ion\p{L}*)?|pers(?:on\p{L}*)?)(?!\p{L}))\p{L}',
    caseSensitive: false,
    unicode: true,
  );

  static bool _statesAmountOfFood(ClassifiedLine line) =>
      !_isTimeOrYield(line) &&
      !_isStep(line) &&
      HeadingWordLists.recipeTrailerKind(line.text) == null &&
      PageTextRows.opensWithAmountOfFood(line.text);

  static bool _isStep(ClassifiedLine line) {
    if (line.type == LineType.metadata) return false;
    final verdict = IngredientRowJudge.judge(line.text);
    if (verdict == RowVerdict.ingredient) return false;
    if (line.type == LineType.instruction) return true;
    if (verdict != RowVerdict.step) return false;
    // "Rapsolja och lite smör till stekning av fisken" is long, and "Smör,
    // gärna rumsvarmt till formen" has a word sentences use, but both are
    // rows. A sentence has a verb and ends as one, or opens on the verb.
    final ends = _sentenceEnd.hasMatch(line.text.trim());
    return IngredientRowJudge.opensOnVerb(line.text) ||
        !PageTextRows.namesFood(line.text) ||
        (ends && IngredientRowJudge.hasInnerVerb(line.text));
  }

  static final _sentenceEnd = RegExp(r'[.!?]$');

  /// "Smält smör": labelled a step for the word it opens on, but as short as
  /// a row.
  static bool _isShortFood(ClassifiedLine line) =>
      IngredientRowJudge.judge(line.text) != RowVerdict.step &&
      PageTextRows.namesFood(line.text);

  /// Whether the step at [i] is a remark inside the list and not the start of
  /// a method with no heading: a measured row or the method's own heading
  /// comes before the next step.
  static bool _listGoesOnAfter(List<ClassifiedLine> lines, int i) {
    for (final line in lines.skip(i + 1)) {
      final text = line.text.trim();
      if (text.isEmpty) continue;
      if (_isMethodHeader(text) || _statesAmountOfFood(line)) return true;
      if (_isStep(line)) return false;
    }
    return false;
  }

  /// "Ingredienser", also with the yield on the same line.
  static bool _isIngredientHeader(String text) =>
      !_sentenceEnd.hasMatch(text) &&
      (RecipeSectionDetector.isIngredientHeader(text) ||
          HeadingWordLists.ingredientBlockMarkers.contains(_label(text)));

  static bool _isMethodHeader(String text) =>
      HeadingWordLists.instructionBlockMarkers.contains(_label(text)) ||
      _methodHeader.hasMatch(text);

  static final _methodHeader = RegExp(
    r'^(?:(?:gör så ?här|så gör du|så här gör du|instruktion(?:er)?|'
    r'instructions|method|directions)(?!\p{L})(?:[^.!]{0,30})$|'
    r'steg\s*\d+(?!\p{L}))',
    caseSensitive: false,
    unicode: true,
  );

  static String _label(String text) =>
      text.toLowerCase().replaceFirst(RegExp(r'\s*:$'), '');
}
