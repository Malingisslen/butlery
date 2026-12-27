import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/constants/preparation_words.dart';
import 'package:butlery/services/parsing/swedish_units.dart';
import 'package:butlery/services/parsing/parsers/ingredient_block.dart';
import 'package:butlery/services/parsing/parsers/viterbi_context_processor.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';

/// Classification result for a single line of text.
enum LineType {
  /// Ingredient line (e.g., "2 dl mjölk").
  ingredient,

  /// Instruction/step (e.g., "Vispa ihop mjölk och ägg").
  instruction,

  /// Recipe title.
  title,

  /// Metadata like time or portions (e.g., "4 portioner", "30 min").
  metadata,

  /// Section header (e.g., "Ingredienser:", "Gör så här:").
  sectionHeader,

  /// Empty or whitespace-only line.
  empty,

  /// Noise or irrelevant content.
  noise,
}

/// Classification of a single line with confidence.
class ClassifiedLine {
  /// The original line text.
  final String text;

  /// The classified type.
  final LineType type;

  /// Confidence in the classification (0.0-1.0).
  final double confidence;

  /// Secondary type if ambiguous.
  final LineType? secondaryType;

  const ClassifiedLine({
    required this.text,
    required this.type,
    required this.confidence,
    this.secondaryType,
  });

  @override
  String toString() =>
      'ClassifiedLine(${type.name}, conf: ${(confidence * 100).toInt()}%): "$text"';
}

/// A section of recipe content (ingredients or instructions).
class RecipeSection {
  /// The section type.
  final LineSectionType type;

  /// Lines in this section.
  final List<ClassifiedLine> lines;

  const RecipeSection({required this.type, required this.lines});

  @override
  String toString() => 'RecipeSection(${type.name}, ${lines.length} lines)';
}

/// Types of recipe sections.
enum LineSectionType {
  /// Title/intro section.
  title,

  /// Ingredients section.
  ingredients,

  /// Instructions section.
  instructions,

  /// Mixed/unknown content.
  mixed,
}

/// Swedish line classifier for unstructured recipe text.
///
/// Handles text from Instagram, TikTok, YouTube descriptions, and other
/// unstructured sources. Classifies each line and groups them into sections.
class SwedishLineClassifier {
  /// Singleton instance.
  static final SwedishLineClassifier instance = SwedishLineClassifier._();

  SwedishLineClassifier._();

  final _viterbi = const ViterbiContextProcessor();

  /// Patterns for ingredient section headers.
  static final _ingredientHeaders = [
    RegExp(
      r'^ingrediens(er)?(?:\s+(?:för|till)\s+\d{1,2}(?:\s*[-–]\s*\d{1,2})?'
      r'(?:\s+(?:personer|portioner|pers\.?|port\.?))?)?:?\s*$',
      caseSensitive: false,
    ),
    RegExp(r'^du behöver:?\s*$', caseSensitive: false),
    RegExp(r'^detta behövs:?\s*$', caseSensitive: false),
    RegExp(r'^det här behöver du:?\s*$', caseSensitive: false),
  ];

  /// Patterns for instruction section headers.
  static final _instructionHeaders = [
    RegExp(
      // Also "Gör såsen så här:", over the steps of one part.
      r'^(gör\s+(?:\p{L}+\s+)?så\s*här|så\s+gör\s+du|så\s*här\s+gör\s+du|'
      r'så\s*(?:här\s+)?gjorde\s+(?:jag|vi))'
      r'\s*:?\s*$',
      caseSensitive: false,
      unicode: true,
    ),
    RegExp(r'^instruktion(er)?:?\s*$', caseSensitive: false),
    RegExp(r'^tillagnin(g|gssätt)[:.]?\s*$', caseSensitive: false),
    RegExp(r'^framställning:?\s*$', caseSensitive: false),
    RegExp(r'^steg:?\s*$', caseSensitive: false),
    RegExp(r'^metod:?\s*$', caseSensitive: false),
    RegExp(
      '^(?:${HeadingWordLists.nordicMethodHeadings.join('|')}):?\\s*\$',
      caseSensitive: false,
    ),
  ];

  /// Swedish measurement units for ingredient detection — shared with the
  /// parsing pipeline (see `swedish_units.dart`).
  static const _swedishUnits = kSwedishUnits;

  /// Food words for ingredient detection — unified from KnownIngredients (~329 entries).
  // ignore: prefer_const_declarations
  static final _swedishFoodWords = KnownIngredients.all;

  /// Swedish cooking verbs — delegates to shared PreparationWords constant.
  static const _swedishCookingVerbs = PreparationWords.cookingVerbs;

  /// Whitespace split pattern (shared across scoring methods).
  static final _whitespaceSplit = RegExp(r'\s+');

  /// Pattern for quantity at line start (ingredient indicator).
  static final _quantityPattern = RegExp(
    r'^(\d+[\.,]?\d*|½|¼|¾|\d+\s*½|\d+\s*¼|\d+\s*¾|\d+/\d+)\s*',
    caseSensitive: false,
  );

  /// Pattern for step number at line start (instruction indicator).
  static final _stepPattern = RegExp(
    r'^(\d+[\.\):]|\d+\s*[\.\):]|steg\s*\d+)',
    caseSensitive: false,
  );

  /// Pattern for time metadata. The unit must be the whole word: "2 hg räkor",
  /// "2 hela ägg" and "3 timjankvistar" are rows, not hours.
  static final _timePattern = RegExp(
    r'(\d+)\s*(min(?:s|ut\p{L}*)?|tim(?:m\p{L}*|er?)?|h(?:rs?|ours?)?|'
    r'sek(?:und\p{L}*)?)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// Pattern for portions metadata.
  static final _portionsPattern = RegExp(
    r'(\d+)\s*(port(ion(er)?)?|pers(on(er)?)?)(\s|$)',
    caseSensitive: false,
  );

  /// "4 port." or "Ingredienser till 4 portioner.": a full stop also ends a
  /// step ("Dela degen i 16 portioner."), so nothing else may stand there.
  static final _portionsWithFullStop = RegExp(
    r'^(?:ingredienser\s+)?(?:(?:ca\.?|cirka|för|till|ger)\s+)*'
    r'(\d+)(?:\s*[-–]\s*\d+)?\s*(?:port(?:ion(?:er)?)?|pers(?:on(?:er)?)?)\.$',
    caseSensitive: false,
  );

  static Match? _portionsMatch(String text) =>
      _portionsPattern.firstMatch(text) ??
      _portionsWithFullStop.firstMatch(text.trim());

  /// Where [text] states a time or a yield, whichever comes first.
  static Match? firstTimeOrYield(String text) {
    final time = _timePattern.firstMatch(text);
    final servings = _portionsMatch(text);
    if (time == null || servings == null) return time ?? servings;
    return time.start < servings.start ? time : servings;
  }

  /// Classify a single line of text.
  ClassifiedLine classifyLine(String line) {
    final trimmed = line.trim();

    // Empty line
    if (trimmed.isEmpty) {
      return ClassifiedLine(text: line, type: LineType.empty, confidence: 1.0);
    }

    // Check for section headers first
    if (_isSectionHeader(trimmed)) {
      return ClassifiedLine(
        text: line,
        type: LineType.sectionHeader,
        confidence: 0.95,
      );
    }

    // Check for metadata (time, portions)
    if (_isMetadata(trimmed)) {
      return ClassifiedLine(
        text: line,
        type: LineType.metadata,
        confidence: 0.85,
      );
    }

    // Pre-compute shared text analysis for scoring methods
    final lower = trimmed.toLowerCase();
    final words = lower.split(_whitespaceSplit);
    final wordSet = words.toSet();

    // Calculate scores for ingredient vs instruction
    final ingredientScore = _scoreAsIngredient(trimmed, lower, words, wordSet);
    final instructionScore = _scoreAsInstruction(
      trimmed,
      lower,
      words,
      wordSet,
    );

    // Determine classification
    if (ingredientScore > 0.6 && ingredientScore > instructionScore) {
      return ClassifiedLine(
        text: line,
        type: LineType.ingredient,
        confidence: ingredientScore,
        secondaryType: instructionScore > 0.3 ? LineType.instruction : null,
      );
    }

    if (instructionScore >= 0.5 && instructionScore > ingredientScore) {
      return ClassifiedLine(
        text: line,
        type: LineType.instruction,
        confidence: instructionScore,
        secondaryType: ingredientScore > 0.3 ? LineType.ingredient : null,
      );
    }

    // Check if it could be a title (short, no numbers, capitalized)
    if (_couldBeTitle(trimmed)) {
      return ClassifiedLine(text: line, type: LineType.title, confidence: 0.6);
    }

    // Default to noise if no clear classification
    return ClassifiedLine(text: line, type: LineType.noise, confidence: 0.4);
  }

  /// Classify multiple lines and group into sections.
  ///
  /// Applies Viterbi post-processing so that sequential context (e.g. a run
  /// of ingredients) can resolve ambiguous lines that the per-line classifier
  /// cannot decide on its own.
  List<RecipeSection> classifyAndGroup(String text) {
    final lines = text.split(RegExp(r'\r?\n'));
    final classified = lines.map(classifyLine).toList();
    final contextual = _viterbi.classifyWithContext(classified);
    return groupIntoSections(contextual);
  }

  /// Extract classified lines by type with Viterbi context.
  List<ClassifiedLine> extractByType(String text, LineType type) {
    final lines = text.split(RegExp(r'\r?\n'));
    final classified = lines.map(classifyLine).toList();
    final contextual = _viterbi.classifyWithContext(classified);
    return contextual.where((c) => c.type == type).toList();
  }

  /// Get confidence-weighted recipe structure from text.
  ///
  /// [captureSubHeadings] threads the `ingredient_section_capture` kill switch
  /// down from the tier (ServiceLocator isn't reachable inside a background
  /// isolate, so the flag must arrive as a value). When false, component
  /// sub-heading lines ("Deg:") are RETAINED as ingredients rather than pulled
  /// out, matching the LLM/schema.org tiers. OFF means "no grouping" — it is
  /// NOT a full revert: a bare gluten line ("Mjöl:") is still kept, and kept
  /// colon-stripped, because losing an allergen is the one outcome the switch
  /// must never produce (BUT-1714).
  ParsedRecipeStructure parseStructure(
    String text, {
    bool captureSubHeadings = true,
  }) {
    final sections = classifyAndGroup(text);
    return extractStructureFromSections(
      sections,
      captureSubHeadings: captureSubHeadings,
    );
  }

  /// Extracts [ParsedRecipeStructure] from grouped sections.
  ///
  /// Shared between rule-based and neural classifiers. See [parseStructure]
  /// for [captureSubHeadings].
  static ParsedRecipeStructure extractStructureFromSections(
    List<RecipeSection> sections, {
    bool captureSubHeadings = true,
  }) {
    String? title;
    final ingredients = <String>[];
    final ingredientSections = <String?>[];
    final instructions = <String>[];
    int? portions;
    Duration? totalTime;

    // Sub-heading tracking: an INGREDIENT-side section header (e.g. "Deg:",
    // "Fyllning:") sets the current group for subsequent ingredient lines.
    // Instruction-side headers ("Gör så här:") clear it — the ingredient
    // list is over. The heading text itself is NEVER added as an ingredient
    // (the flat-list safety invariant lives here at the source).
    String? currentSection;

    final lines = [for (final section in sections) ...section.lines];
    final pageText = PageTextRows.find([for (final line in lines) line.text]);
    final listRows = IngredientBlock.rows(lines, pageText);
    final sentences = _sentencesBetweenSteps(lines);
    final prose = {
      for (final i in _introduction(lines, listRows)) i: LineType.noise,
      for (final i in _talkBelowSteps(lines))
        if (!listRows.contains(i)) i: LineType.noise,
    };
    var lineIndex = -1;
    final classifierRows = <String>[];

    for (final section in sections) {
      // A section whose type is instructions means we've left the ingredient
      // block; drop any lingering ingredient sub-heading.
      if (section.type == LineSectionType.instructions) {
        currentSection = null;
      }
      for (final line in section.lines) {
        lineIndex++;
        final numberedStep =
            sentences.contains(lineIndex) &&
            _numbered.hasMatch(line.text.trim());
        final rescued =
            line.type != LineType.ingredient &&
            listRows.contains(lineIndex) &&
            !numberedStep;
        final type =
            prose[lineIndex] ??
            (rescued
                ? LineType.ingredient
                : sentences.contains(lineIndex)
                ? LineType.instruction
                : line.type);
        switch (type) {
          case LineType.title:
            title ??= line.text.trim();
            break;
          case LineType.ingredient:
            if (pageText.contains(lineIndex)) break;
            final text = line.text.trim();
            if (rescued && line.type == LineType.metadata) {
              // "1 portion ris" states how much rice, not the yield.
              if (!text.startsWith(_onePortionOf)) {
                portions ??= _portionsIn(text);
              }
              totalTime ??= _timeIn(text);
            }
            // The Viterbi context often pulls a component sub-heading
            // ("Deg:", "Fyllning:") into the ingredient run. Detect it
            // conservatively and treat it as a group marker instead of an
            // ingredient — it was never a real ingredient, so dropping it
            // only removes a phantom "deg" row. The detector must err toward
            // "it's an ingredient" so a real allergen-bearing line is never
            // dropped from tagging input.
            // "Portioner:" beside its buttons heads no part.
            if (_portionsLabel.hasMatch(text) || _headsNoPart.hasMatch(text)) {
              break;
            }
            final role = LineRoles.of(text);
            if (role.kind == LineRoleKind.ingredient) {
              // BUT-1714: the colon-stripped label, so lookup can resolve it.
              ingredients.add(role.label!);
              ingredientSections.add(currentSection);
              if (!rescued) classifierRows.add(role.label!);
              break;
            }
            final subHeading =
                captureSubHeadings && role.kind == LineRoleKind.heading
                ? role.label
                : null;
            if (subHeading != null) {
              currentSection = subHeading;
            } else {
              // Capture off ⇒ the line stays an ingredient (never dropped),
              // so allergen tagging sees exactly the pre-feature input.
              ingredients.add(text);
              ingredientSections.add(currentSection);
              if (!rescued) classifierRows.add(text);
            }
            break;
          case LineType.instruction:
            final step = line.text.trim();
            // "Såsen kommer här:" is a heading over steps, not one.
            if (!_headsSteps(step)) instructions.add(step);
            break;
          case LineType.metadata:
            portions = _portionsIn(line.text) ?? portions;
            totalTime = _timeIn(line.text) ?? totalTime;
            break;
          case LineType.sectionHeader:
            // A classified section header: a generic block marker
            // ("Ingredienser:", "Gör så här:") clears the group; a genuine
            // component header ("Deg:") sets it. With capture off, no group
            // is tracked (sections aren't stamped anyway).
            final headerText = line.text.trim();
            final role = LineRoles.of(headerText);
            if (role.kind == LineRoleKind.ingredient) {
              // BUT-1714: the detector refused this line as a heading exactly
              // so the gluten row survives in the flat list tagging reads.
              // Unlike the ingredient branch above, a null here would DELETE
              // the line — the ONNX classifier labels a colon-terminated lone
              // word `sectionHeader`, so this is the live path for "Mjöl:".
              //
              // The COLON-STRIPPED label is what goes in, not the raw line:
              // ingredient lookup strips no punctuation, so "Mjöl:" would query
              // `mjol:`, match nothing, and take every allergen verdict on the
              // recipe to UNKNOWN. See [bareGlutenIngredientLabel].
              //
              // Deliberately NOT gated on [captureSubHeadings]: gating here
              // would make the kill switch drop the gluten line — the one
              // outcome the switch must never produce. Off means "no
              // grouping", never "lose an allergen".
              ingredients.add(role.label!);
              ingredientSections.add(currentSection);
              classifierRows.add(role.label!);
            } else {
              currentSection =
                  captureSubHeadings && role.kind == LineRoleKind.heading
                  ? role.label
                  : null;
            }
            break;
          case LineType.empty:
          case LineType.noise:
            break;
        }
      }
    }

    return ParsedRecipeStructure(
      title: title,
      ingredients: ingredients,
      ingredientSections: ingredientSections,
      instructions: _once(instructions),
      portions: portions,
      totalTime: totalTime,
      classifierRows: classifierRows,
    );
  }

  /// Whole sentences the scoring knew no cooking verb in ("Ha i vattnet och
  /// smöret."), when they stand between two steps under a method heading.
  /// Without the heading they stand below a row and a step, and open on a verb.
  static Set<int> _sentencesBetweenSteps(List<ClassifiedLine> lines) {
    final found = <int>{};
    var waiting = <int>[];
    var underHeading = false;
    var belowRow = false;
    var amongSteps = false;
    for (final (i, line) in lines.indexed) {
      final text = line.text.trim();
      bool saysWhatToDo() =>
          (underHeading || amongSteps) &&
          _sentence.hasMatch(text) &&
          text.split(_whitespaceSplit).length >= 3 &&
          IngredientRowJudge.opensOnVerb(text);
      switch (line.type) {
        case LineType.sectionHeader:
          underHeading = _instructionHeaders.any((h) => h.hasMatch(text));
          amongSteps = false;
          waiting = [];
        case LineType.instruction:
          found.addAll(waiting);
          waiting = [];
          amongSteps = belowRow;
        case LineType.noise || LineType.title:
          if (saysWhatToDo() ||
              underHeading && _seasonsOrServes.hasMatch(text) ||
              underHeading &&
                  _sentence.hasMatch(text) &&
                  text.split(_whitespaceSplit).length >= 3) {
            waiting.add(i);
          }
        case LineType.ingredient:
          belowRow = true;
          // "Strimla vitkålen, skiva löken och hacka chilin." is full of food,
          // which its neighbours can make a row of. Without a method heading it
          // stays one: steps are not read for allergens.
          if (underHeading && saysWhatToDo()) {
            waiting.add(i);
          }
        case LineType.metadata:
          // "Grädda i ugnen i 30–35 min." is a step, not the page's time.
          if (saysWhatToDo() ||
              underHeading &&
                  text.split(_whitespaceSplit).length >= 3 &&
                  IngredientRowJudge.opensOnVerb(text)) {
            found.add(i);
          }
        case LineType.empty:
      }
    }
    // "Bred röran på brödet." with nothing but talk below it is the last step.
    // One read as a row stays a row: steps are not read for allergens.
    final last = lines.lastIndexWhere((l) => l.type == LineType.instruction);
    if (last >= 0) {
      for (var i = last + 1; i < lines.length; i++) {
        final text = lines[i].text.trim();
        if (text.isEmpty) continue;
        if (lines[i].type == LineType.ingredient) break;
        if (!_seasonsOrServes.hasMatch(text) &&
            (!_sentence.hasMatch(text) ||
                !_cooksInOven(text) &&
                    (!IngredientRowJudge.opensOnVerb(text) ||
                        !PageTextRows.namesFood(text)))) {
          break;
        }
        found.add(i);
      }
    }
    // "8. Avsluta med en skvätt grädde" right under "7." is the eighth step,
    // whatever food it names.
    // "1." right over a step that says "2." is the first one.
    ({int number, bool step})? above;
    int? first;
    for (final (i, line) in lines.indexed) {
      final text = line.text.trim();
      if (text.isEmpty) continue;
      final match = _numbered.firstMatch(text);
      if (match == null) {
        above = null;
        first = null;
        continue;
      }
      final number = int.parse(match.group(1)!);
      if (first != null && number == 2 && line.type == LineType.instruction) {
        found.add(first);
      }
      first = number == 1 && line.type != LineType.ingredient ? i : null;
      final next =
          above != null &&
          above.step &&
          above.number > 1 &&
          number == above.number + 1;
      if (next) found.add(i);
      above = (
        number: number,
        step: next || line.type == LineType.instruction || found.contains(i),
      );
    }
    return found;
  }

  /// "Salt och peppar" and "Serveras med ris" among the steps.
  static final _seasonsOrServes = RegExp(
    r'^(?:salta?|peppar|peppra|krydda|smaka av|serveras?)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// "När degen har jäst formar du bullar. Grädda dem i 180 grader."
  static bool _cooksInOven(String text) => text
      .split(_sentenceEnd)
      .any((s) => _heat.hasMatch(s) && IngredientRowJudge.opensOnVerb(s));

  static final _sentenceEnd = RegExp(r'(?<=[.!?])\s+');
  static final _heat = RegExp(r'\d\s*(?:°|grader)', caseSensitive: false);

  /// "3. Rör om i grytan": a number and at least three words, no amount.
  static final _numbered = RegExp(
    r'^(\d{1,2})[.)]\s+(?=\p{Lu}\p{L}*(?:\s+\S+){2})',
    unicode: true,
  );

  static final _sentence = RegExp(r'^\p{Lu}.*\.$', unicode: true);

  /// The blogger's introduction above the list, which has verbs and foods in
  /// it and so reads as steps and rows.
  ///
  /// **Safety hinge.** Steps and page text are not read for allergens. A line
  /// that reads as a row is taken for introduction only when it is a whole
  /// paragraph, states no amount and stands above everything that says a list
  /// has begun. A sentence among the rows stays a row.
  static Iterable<int> _introduction(
    List<ClassifiedLine> lines,
    Set<int> listRows,
  ) {
    final texts = [for (final line in lines) line.text.trim()];
    bool isRow(int i) =>
        lines[i].type == LineType.ingredient || listRows.contains(i);
    bool isStep(int i) => lines[i].type == LineType.instruction;

    final first = texts.indexWhere(
      (text) =>
          _ingredientHeaders.any((h) => h.hasMatch(text)) ||
          PageTextRows.opensWithAmountOfFood(text),
    );
    if (first < 1) return const [];
    if ([for (var i = first; i < lines.length; i++) i].where(isStep).length <
        2) {
      return const [];
    }
    final above = [for (var i = 0; i < first; i++) i];
    // A page can also put its method above the list.
    if (above.any(
      (i) =>
          _instructionHeaders.any((h) => h.hasMatch(texts[i])) ||
          isStep(i) && IngredientRowJudge.opensOnVerb(texts[i]),
    )) {
      return const [];
    }
    return above.where((i) {
      final words = texts[i].split(_whitespaceSplit).length;
      return _proseSentence.hasMatch(texts[i]) &&
          IngredientRowJudge.judge(texts[i]) == RowVerdict.step &&
          (isRow(i)
              ? words >= 20 && !_statedAmount.hasMatch(texts[i])
              : isStep(i) && words >= 6);
    });
  }

  static final _statedAmount = RegExp(
    r'[\d½¼¾⅓⅔⅛]\s*(?:kg|hg|g|gram|dl|cl|ml|l|liter|msk|tsk|krm|st|burk|'
    r'paket|pkt)(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  /// What a blogger writes under the last step ("Klicka här", a row of
  /// hearts): lines that are steps only because they stand below some.
  static Iterable<int> _talkBelowSteps(List<ClassifiedLine> lines) {
    final steps = [
      for (final (i, line) in lines.indexed)
        if (line.type == LineType.instruction) i,
    ];
    bool isLink(int i) => _recipeElsewhere.hasMatch(lines[i].text.trim());
    final firstStep = steps.where((i) => !isLink(i)).firstOrNull;
    final links = {
      if (firstStep != null)
        for (var i = firstStep; i < lines.length; i++)
          if (lines[i].type != LineType.ingredient && isLink(i)) i,
    };
    final fromFirstLink = links.isEmpty
        ? const <int>{}
        : {...links, ...steps.where((i) => i > links.first)};
    if (links.length > 2 && links.length * 2 > fromFirstLink.length) {
      return fromFirstLink;
    }
    final found = <int>[];
    for (final i in steps.reversed) {
      final text = lines[i].text.trim();
      final isStep =
          instance.classifyLine(text).type == LineType.instruction ||
          IngredientRowJudge.opensOnVerb(text) ||
          _cooksInOven(text) ||
          _tip.hasMatch(text) ||
          _seasonsOrServes.hasMatch(text) ||
          text.split(_whitespaceSplit).length <= 12 &&
              PageTextRows.namesFood(text);
      if (isStep) return found;
      found.add(i);
    }
    return const [];
  }

  /// "Pannkakor är ju en klassiker! Receptet hittar ni här."
  static final _recipeElsewhere = RegExp(
    r'(?<!\p{L})recept(?:et)?(?:\s+(?:hittar|finns|ser|får)(?:\s+(?:du|ni|man))?)?'
    r'\s+här\s*[.!]?$',
    caseSensitive: false,
    unicode: true,
  );

  static final _tip = RegExp(
    r'^tips?(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  static final _proseSentence = RegExp(
    // A blogger ends on hearts and faces.
    r'^\p{Lu}.*[.!?…](?:\s*[\p{So}\p{Sk}\uFE0F\u200D])*$',
    unicode: true,
  );

  static final _portionsLabel = RegExp(
    r'^(?:antal )?portioner\s*:?$',
    caseSensitive: false,
  );

  /// "Så här gör jag mina bullar" over the list, "Ugn: 200 grader" in it.
  static final _headsNoPart = RegExp(
    r'^(?:så här (?:gör|bakar|lagar) (?:jag|vi|du|man)'
    r'(?: (?:min|mitt|mina|vår|vårt|våra|den|det|de)(?: [a-zåäöé]+){1,3})?:?'
    r'|ugn(?:en|svärme|stemperatur)?\s*:?\s*\d{2,3}\s*(?:°\s*c?|grader))$',
    caseSensitive: false,
  );

  static final _asFollows = RegExp(
    r'^\p{L}+(?: \p{L}+)? på följande sätt\s*[:.]?$',
    caseSensitive: false,
    unicode: true,
  );

  static bool _headsSteps(String text) =>
      _asFollows.hasMatch(text) ||
      text.endsWith(':') &&
          text.split(_whitespaceSplit).length <= 4 &&
          !IngredientRowJudge.opensOnVerb(text);

  /// A page built for both phone and computer, or with tabs, can hold its
  /// method twice. Two steps alike are the cook's own ("Vispa väl.").
  static List<String> _once(List<String> steps) {
    final kept = <String>[];
    var i = 0;
    while (i < steps.length) {
      final again = _repeatedFrom(steps, i, kept);
      if (again >= 3 || again >= 2 && again * 2 == steps.length) {
        i += again;
      } else {
        kept.add(steps[i++]);
      }
    }
    return kept;
  }

  /// How many steps from [i] on stand in the same order in [kept].
  static int _repeatedFrom(List<String> steps, int i, List<String> kept) {
    var longest = 0;
    for (var start = 0; start < kept.length; start++) {
      var n = 0;
      while (start + n < kept.length &&
          i + n < steps.length &&
          kept[start + n] == steps[i + n]) {
        n++;
      }
      if (n > longest) longest = n;
    }
    return longest;
  }

  static int? _portionsIn(String text) =>
      int.tryParse((_portionsMatch(text)?.group(1)).orEmpty());

  static final _onePortionOf = RegExp(
    r'1\s*port(?:ion)?(?!\p{L})',
    caseSensitive: false,
    unicode: true,
  );

  static Duration? _timeIn(String text) {
    final match = _timePattern.firstMatch(text);
    if (match == null) return null;
    final value = int.tryParse(match.group(1).orEmpty()) ?? 0;
    final unit = match.group(2).orEmpty().toLowerCase();
    // "499 SEK" is a price, and no recipe is done in seconds.
    if (unit.startsWith('sek')) return null;
    return unit.startsWith('tim') || unit.startsWith('h')
        ? Duration(hours: value)
        : Duration(minutes: value);
  }

  bool _isSectionHeader(String text) {
    for (final pattern in _ingredientHeaders) {
      if (pattern.hasMatch(text)) return true;
    }
    for (final pattern in _instructionHeaders) {
      if (pattern.hasMatch(text)) return true;
    }
    return false;
  }

  bool _isMetadata(String text) {
    // Short line with time or portions info
    if (text.length > 50) return false;
    return _timePattern.hasMatch(text) || _portionsMatch(text) != null;
  }

  double _scoreAsIngredient(
    String text,
    String lower,
    List<String> words,
    Set<String> wordSet,
  ) {
    var score = 0.0;

    // Quantity at start is strong indicator (but not step numbers like "1.")
    if (_quantityPattern.hasMatch(text) && !_stepPattern.hasMatch(text)) {
      score += 0.4;
    }

    // Swedish units are strong indicator
    for (final unit in _swedishUnits) {
      if (words.contains(unit) ||
          lower.contains(' $unit ') ||
          lower.contains(' $unit,') ||
          lower.endsWith(' $unit')) {
        score += 0.3;
        break;
      }
    }

    // Food words — use word-set matching to prevent substring false positives
    // (e.g. "ost" matching inside "rostad")
    var foodWordCount = 0;
    for (final food in _swedishFoodWords) {
      if (food.contains(' ')) {
        if (lower.contains(food)) foodWordCount++;
      } else {
        if (wordSet.contains(food)) foodWordCount++;
      }
    }
    score += (foodWordCount * 0.15).clamp(0.0, 0.3);

    // Short lines more likely ingredients
    if (text.length < 50) {
      score += 0.1;
    }

    // No cooking verbs at start (instructions usually start with verbs)
    final firstWord = words.isNotEmpty ? words.first : '';
    if (!_swedishCookingVerbs.contains(firstWord)) {
      score += 0.05;
    }

    return score.clamp(0.0, 1.0);
  }

  double _scoreAsInstruction(
    String text,
    String lower,
    List<String> words,
    Set<String> wordSet,
  ) {
    var score = 0.0;

    // Step number at start
    if (_stepPattern.hasMatch(text)) {
      score += 0.35;
    }

    // Cooking verb at start
    final firstWord = words.isNotEmpty ? words.first : '';
    if (_swedishCookingVerbs.contains(firstWord)) {
      score += 0.4;
    }

    // Cooking verbs anywhere
    var verbCount = 0;
    for (final verb in _swedishCookingVerbs) {
      if (wordSet.contains(verb)) {
        verbCount++;
      }
    }
    score += (verbCount * 0.1).clamp(0.0, 0.2);

    // Longer lines more likely instructions
    if (text.length > 40) {
      score += 0.1;
    }
    if (text.length > 80) {
      score += 0.1;
    }

    // Sentence structure (ends with period)
    if (text.endsWith('.')) {
      score += 0.1;
    }

    return score.clamp(0.0, 1.0);
  }

  bool _couldBeTitle(String text) {
    // Titles are usually short, no quantities, possibly capitalized
    if (text.length > 60 || text.length < 3) return false;
    if (_quantityPattern.hasMatch(text)) return false;
    if (_stepPattern.hasMatch(text)) return false;

    // Check if it looks like a food name — whole-word matching
    final lower = text.toLowerCase();
    final titleWords = lower.split(RegExp(r'\s+')).toSet();
    for (final food in _swedishFoodWords) {
      if (food.contains(' ')) {
        if (lower.contains(food)) return true;
      } else {
        if (titleWords.contains(food)) return true;
      }
    }

    // First letter capitalized
    if (text[0] == text[0].toUpperCase()) {
      return true;
    }

    return false;
  }

  /// Groups classified lines into recipe sections.
  ///
  /// Shared between rule-based and neural classifiers — both produce
  /// [ClassifiedLine] lists that need the same grouping logic.
  static List<RecipeSection> groupIntoSections(List<ClassifiedLine> lines) {
    final sections = <RecipeSection>[];
    var currentType = LineSectionType.mixed;
    var currentLines = <ClassifiedLine>[];

    for (final line in lines) {
      // Section headers change the current section
      if (line.type == LineType.sectionHeader) {
        // Save previous section if not empty
        if (currentLines.isNotEmpty) {
          sections.add(RecipeSection(type: currentType, lines: currentLines));
          currentLines = [];
        }

        // Determine new section type from header
        final headerLower = line.text.toLowerCase();
        if (_ingredientHeaders.any((p) => p.hasMatch(headerLower))) {
          currentType = LineSectionType.ingredients;
        } else if (_instructionHeaders.any((p) => p.hasMatch(headerLower))) {
          currentType = LineSectionType.instructions;
        }

        currentLines.add(line);
        continue;
      }

      // Skip empty lines between sections
      if (line.type == LineType.empty && currentLines.isEmpty) {
        continue;
      }

      // Add line to current section
      currentLines.add(line);

      // Auto-detect section type based on content if still mixed
      if (currentType == LineSectionType.mixed) {
        if (line.type == LineType.ingredient) {
          currentType = LineSectionType.ingredients;
        } else if (line.type == LineType.instruction) {
          currentType = LineSectionType.instructions;
        } else if (line.type == LineType.title) {
          currentType = LineSectionType.title;
        }
      }
    }

    // Add final section
    if (currentLines.isNotEmpty) {
      sections.add(RecipeSection(type: currentType, lines: currentLines));
    }

    return sections;
  }
}

/// Top-level worker for [compute()] — must be top-level so the Dart isolate
/// spawner can reference it without capturing any closure state.
///
/// Input is a primitive [Map] ('text' + 'captureSubHeadings') because
/// `compute` passes a single message and the kill-switch flag can't be read
/// from ServiceLocator inside the isolate — it must ride in. Returns a [Map]
/// of primitives so the result crosses the boundary without custom codecs.
Map<String, dynamic> parseStructureInIsolate(Map<String, dynamic> args) {
  final text = (args['text'] as String?).orEmpty();
  final capture = args['captureSubHeadings'] as bool? ?? true;
  return SwedishLineClassifier.instance
      .parseStructure(text, captureSubHeadings: capture)
      .toIsolateMap();
}

/// Parsed recipe structure from line classification.
class ParsedRecipeStructure {
  final String? title;
  final List<String> ingredients;

  /// Component group per ingredient ("Deg", "Fyllning", ...), index-aligned
  /// with [ingredients]; null entries are ungrouped. Empty when no sections
  /// were detected. NEVER contains heading text as its own ingredient.
  final List<String?> ingredientSections;
  final List<String> instructions;
  final int? portions;
  final Duration? totalTime;

  /// The [ingredients] the line classifier found itself, without the rows
  /// [IngredientBlock] added.
  final List<String> classifierRows;

  const ParsedRecipeStructure({
    this.title,
    required this.ingredients,
    this.ingredientSections = const [],
    required this.instructions,
    this.portions,
    this.totalTime,
    this.classifierRows = const [],
  });

  /// Encode to a [Map] of primitives that can cross an isolate [SendPort].
  /// [totalTime] is stored as integer minutes (null → absent key).
  Map<String, dynamic> toIsolateMap() => {
    'title': title,
    'ingredients': List<String>.from(ingredients),
    // Encoded as a same-length list; null survives a SendPort so groups round
    // trip when the rule-based tier runs the classifier in an isolate.
    if (ingredientSections.isNotEmpty)
      'ingredientSections': List<String?>.from(ingredientSections),
    'instructions': List<String>.from(instructions),
    'portions': portions,
    if (totalTime != null) 'totalTimeMinutes': totalTime!.inMinutes,
    'classifierRows': List<String>.from(classifierRows),
  };

  /// Reconstruct from the map returned by [toIsolateMap].
  factory ParsedRecipeStructure.fromIsolateMap(Map<String, dynamic> map) {
    final rawMinutes = map['totalTimeMinutes'] as int?;
    final rawSections = map['ingredientSections'] as List?;
    return ParsedRecipeStructure(
      title: map['title'] as String?,
      ingredients: List<String>.from(map['ingredients'] as List),
      ingredientSections: rawSections == null
          ? const []
          : rawSections.map((e) => e as String?).toList(),
      instructions: List<String>.from(map['instructions'] as List),
      portions: map['portions'] as int?,
      totalTime: rawMinutes != null ? Duration(minutes: rawMinutes) : null,
      classifierRows: List<String>.from(
        map['classifierRows'] as List? ?? const [],
      ),
    );
  }

  /// Overall confidence based on extracted data.
  double get confidence {
    var score = 0.0;
    if (title != null) score += 0.15;
    if (ingredients.isNotEmpty) score += 0.40;
    if (instructions.isNotEmpty) score += 0.30;
    if (portions != null) score += 0.10;
    if (totalTime != null) score += 0.05;
    return score;
  }

  /// Whether enough data was extracted for a valid recipe.
  bool get isValid => ingredients.isNotEmpty && instructions.isNotEmpty;

  @override
  String toString() =>
      'ParsedRecipeStructure(title: $title, '
      '${ingredients.length} ingredients, '
      '${instructions.length} instructions, '
      'portions: $portions, time: $totalTime)';
}
