import 'package:butlery/services/import/parsers/bare_food_row.dart';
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
    var opened = false;
    var methodSeen = false;
    // The line above ends a step, or is a row right below one.
    var belowStep = false;
    // Between a method heading and the first line that is no row: "Steg 1"
    // can head a part of the list (BUT-2699).
    var belowMethodHeader = false;
    for (var i = 0; i < lines.length; i++) {
      final text = lines[i].text.trim();
      if (text.isEmpty) continue;
      if (_isMethodHeader(text)) {
        open = false;
        methodSeen = true;
        belowStep = false;
        belowMethodHeader = true;
        continue;
      }
      if (_isIngredientHeader(text)) {
        open = true;
        opened = true;
        continue;
      }
      final measured = _statesAmountOfFood(lines[i]);
      if (!methodSeen && measured && !opened) {
        found.addAll(_aboveFirstAmount(lines, i, pageText));
      }
      // Below the method an amount alone can be a comment or a shop's offer. A new part needs a heading over it, the text path's rule.
      if (!methodSeen && measured) open = true;
      if (LineRoles.of(text).kind == LineRoleKind.heading &&
          HeadingWordLists.recipeTrailerKind(text) == null &&
          _nextStatesAmountOfFood(lines, i)) {
        // A heading over the first amount can stand inside the list: the
        // rows over it are the recipe's (BUT-2697, BUT-2699).
        if (!methodSeen && !opened) {
          found.addAll(_aboveFirstAmount(lines, i, pageText));
        }
        open = true;
      }
      opened |= open;
      if (!open) {
        // The classifier calls "2 nötkluster" a step for the steps above it.
        final counted =
            methodSeen &&
            belowStep &&
            !pageText.contains(i) &&
            PageTextRows.countsFood(text) &&
            !_goesOnInLowerCase(lines, i);
        final underHeader =
            belowMethodHeader &&
            !pageText.contains(i) &&
            BareFoodRow.matches(text);
        if (measured ||
            counted ||
            underHeader ||
            !pageText.contains(i) &&
                isFoodsAfterPart(
                  text,
                  above: _neighbour(lines, i, -1)?.text,
                ) ||
            _isBetweenAmounts(lines, i, pageText) ||
            methodSeen && _isFoodBesideAmount(lines, i, pageText)) {
          found.add(i);
        } else {
          belowMethodHeader = false;
          belowStep = _isFinishedStep(lines, i);
        }
        continue;
      }
      if (!pageText.contains(i) && _isStep(lines[i])) {
        final goesOn = _listGoesOnAfter(lines, i);
        if (_isShortFood(lines[i]) && (goesOn || _isUpToThreeWords(text))) {
          found.add(i);
        }
        open = goesOn;
        methodSeen |= !goesOn;
        belowStep = !goesOn && _isFinishedStep(lines, i);
        continue;
      }
      if (!pageText.contains(i) && _couldBeRow(lines, i)) found.add(i);
    }
    return found;
  }

  static Set<int> _aboveFirstAmount(
    List<ClassifiedLine> lines,
    int first,
    Set<int> pageText,
  ) {
    final title = lines.indexWhere((line) => line.type == LineType.title);
    // A page's own title is "Pannkakor - Sajten", and the dish stands again
    // over the recipe.
    final dish = title < 0
        ? null
        : lines[title].text.split(_siteName).first.trim().toLowerCase();
    return PageTextRows.aboveFirstAmount(
      [for (final line in lines) line.text],
      first,
      isTitle: (i) => i == title || lines[i].text.trim().toLowerCase() == dish,
      endsList: (i) =>
          pageText.contains(i) ||
          _isStep(lines[i]) ||
          (!LineRoles.isPartHeading(lines[i].text) && !_couldBeRow(lines, i)),
      isPartHeading: LineRoles.isPartHeading,
    );
  }

  static final _siteName = RegExp(r'\s[-–|·]\s');

  /// A step that ends as a sentence or stands a blank line apart: what
  /// follows is not the rest of it.
  static bool _isFinishedStep(List<ClassifiedLine> lines, int i) =>
      (_isStep(lines[i]) || _isRowAmongSteps(lines[i])) &&
      (_sentenceEnd.hasMatch(lines[i].text.trim()) ||
          (i + 1 < lines.length && lines[i + 1].text.trim().isEmpty));

  /// "2 dadlar" over "och en nypa salt": one sentence broken over two lines.
  static bool _goesOnInLowerCase(List<ClassifiedLine> lines, int i) =>
      i + 1 < lines.length &&
      _lowerCaseStart.hasMatch(lines[i + 1].text.trim());

  static final _lowerCaseStart = RegExp(r'^\p{Ll}', unicode: true);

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

  /// "grovt hackade valnötter" two lines under "1 päron", in the list of a
  /// variant that stands below the method. A sentence or a line that
  /// cannot be a row ends the list.
  static bool _isFoodBesideAmount(
    List<ClassifiedLine> lines,
    int i,
    Set<int> pageText,
  ) {
    bool isRow(int at) =>
        !pageText.contains(at) &&
        !_isStep(lines[at]) &&
        !_sentenceEnd.hasMatch(lines[at].text.trim()) &&
        _couldBeRow(lines, at);
    if (!isRow(i) ||
        !PageTextRows.namesFood(lines[i].text) ||
        SwedishLineClassifier.firstTimeOrYield(lines[i].text) != null) {
      return false;
    }
    for (final step in const [-1, 1]) {
      final end = (i + step * _longestVariant).clamp(-1, lines.length);
      for (var at = i + step; at != end; at += step) {
        if (lines[at].text.trim().isEmpty) continue;
        if (_statesAmountOfFood(lines[at])) return true;
        if (!isRow(at)) break;
      }
    }
    return false;
  }

  /// "Fyllning 1: 150 g mandelmassa", or "Mandelmassa, vispgrädde" under
  /// "Fyllning till semlorna". Below a line that closed the list the part's
  /// name is all that says these are rows.
  static bool isFoodsAfterPart(String text, {required String? above}) {
    if (_sentenceEnd.hasMatch(text)) return false;
    final label = _partLabel.firstMatch(text)?.group(0);
    if (label != null) {
      return LineRoles.isPartHeading(label.replaceFirst(_partNumber, ':')) &&
          PageTextRows.opensWithAmountOfFood(text.substring(label.length));
    }
    final parts = text.split(RegExp(r',\s+'));
    return above != null &&
        LineRoles.isPartHeading(above.trim().replaceFirst(_ofWhat, '')) &&
        parts.where(PageTextRows.namesFood).length >= 2 &&
        parts.every((part) => part.split(' ').length <= 4) &&
        !IngredientRowJudge.opensOnVerb(text) &&
        !IngredientRowJudge.hasInnerVerb(text);
  }

  static final _partLabel = RegExp(r'^\p{L}[^:.!?,]{2,40}:\s*', unicode: true);
  static final _ofWhat = RegExp(
    r'(?<=^\p{L}+)\s+(?:till|för|for)(?:\s+\p{L}+){1,3}$',
    unicode: true,
  );
  static final _partNumber = RegExp(r'\s*\d*\s*:\s*$');

  /// In lines, blank ones too.
  static const _longestVariant = 40;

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
        !_photoCredit.hasMatch(text) &&
        HeadingWordLists.recipeTrailerKind(text) == null &&
        IngredientRowJudge.judge(text) != RowVerdict.noise;
  }

  static final _photoCredit = RegExp(
    r'^foto(?:graf)?\s*:',
    caseSensitive: false,
  );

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

  /// What the line is called with no neighbours to judge it by.
  static LineType _ownType(ClassifiedLine line) =>
      SwedishLineClassifier.instance.classifyLine(line.text).type;

  static bool _isTimeOrYield(ClassifiedLine line) {
    if (line.type != LineType.metadata) return false;
    final text = line.text.trim();
    final stated = SwedishLineClassifier.firstTimeOrYield(text);
    // The lines around it alone made it a time or a yield (BUT-2699).
    if (stated == null && _ownType(line) != LineType.metadata) return false;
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
    if (line.type == LineType.instruction) return !_isRowAmongSteps(line);
    if (verdict != RowVerdict.step) return false;
    // "Rapsolja och lite smör till stekning av fisken" is long, and "Smör,
    // gärna rumsvarmt till formen" has a word sentences use, but both are
    // rows. A sentence has a verb and ends as one, or opens on the verb.
    final ends = _sentenceEnd.hasMatch(line.text.trim());
    return IngredientRowJudge.opensOnVerb(line.text) ||
        !PageTextRows.namesFood(line.text) ||
        (ends && IngredientRowJudge.hasInnerVerb(line.text));
  }

  /// "Räkor" and "3 ägg" a blank line below the other rows: with no heading
  /// over the method, the steps right under them make the classifier call
  /// them steps too (BUT-2699).
  static bool _isRowAmongSteps(ClassifiedLine line) =>
      _ownType(line) != LineType.instruction &&
      (BareFoodRow.matches(line.text) || PageTextRows.countsFood(line.text));

  static final _sentenceEnd = RegExp(r'[.!?]$');

  /// "Smält smör" can end the list with no method heading below it, and a row
  /// too many costs less than a food nobody reads (BUT-2699).
  static bool _isUpToThreeWords(String text) =>
      text.split(' ').length <= 3 && !_sentenceEnd.hasMatch(text);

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
    r'^(?:(?:gör (?:\p{L}+ )?så ?här|så gör du|så ?här gör du|så (?:här )?gjorde (?:jag|vi)|instruktion(?:er)?|'
    r'instructions|method|directions)(?!\p{L})(?:[^.!]{0,30})$|'
    r'steg\s*\d+(?!\p{L}))',
    caseSensitive: false,
    unicode: true,
  );

  static String _label(String text) =>
      text.toLowerCase().replaceFirst(RegExp(r'\s*[:.]$'), '');
}
