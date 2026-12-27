/// Recipe Section Detector - Section detection and scoring for recipe import.
/// Extracted from text_import_strategy.dart for better organization.
library;

import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// Provides section header detection, instruction scoring, and content
/// classification for Swedish and English recipe text.
class RecipeSectionDetector {
  /// Known recipe section headers in Swedish. This vocabulary is the ONLY way
  /// a colon-less single word is read as a heading: a bare word outside it
  /// ("ägg", "parmesanost", "tortillabröd") is an ingredient row whose
  /// quantity the writer left out, and reading it as a heading deletes it
  /// from the list allergen tagging reads. The caption-shaped headings a
  /// pasted recipe uses without a colon ("Dressing", "Garnering",
  /// "Tillbehör") are listed so they still leave the list.
  static const sectionHeaders = {
    // Ingredient sections
    'såsen',
    'sås',
    'biffen',
    'marinaden',
    'kycklingen',
    'grönsakerna',
    'övrigt',
    'fisken',
    'köttet',
    'gräddsåsen',
    ...NeverFoodRows.headings,
    'dressing',
    'fyllning',
    'deg',
    'topping',
    'glasyr',
    'frosting',
    'marinad',
    'montering',
    'pensling',
    'botten',
    'smet',
    'röra',
    'kryddblandning',
    // Instruction sections
    'gör så här',
    'tillagning',
    'instruktioner',
    'woka ihop',
    'servera',
  };

  /// Section headers that indicate INSTRUCTIONS (not ingredients)
  static const instructionSectionHeaders = {
    'woka ihop',
    'servera',
    'gör så här',
    'gör såhär', // variant without space
    'gör så',
    'tillagning',
    'tillaga',
    'förbered',
    'instruktioner',
    'steg',
    'övrigt', // often contains final instructions
  };

  /// Swedish unit tokens that, as a whole word, mark a line as a real
  /// ingredient rather than a component heading. A curated regex-safe subset
  /// of `swedish_units.dart`'s `kSwedishUnits` (kept explicit here so the
  /// heading heuristic never depends on a unit constant changing shape); if a
  /// new common unit is added there, mirror it here.
  ///
  /// BUT-1691: bounded with [SwedishWordBoundary], never ASCII `\b` — which
  /// treats å/ä/ö as non-word, so `\bl\b` matched the last letter of "Kål".
  static final _subHeadingUnitGuard = SwedishWordBoundary.boundedRegExp(
    r'dl|cl|ml|l|msk|tsk|krm|st|g|kg|hg|burk|pkt|påse|paket|förp|'
    r'nypa|knippe|kruka|bunt|klyfta|skiva|bit|näve|klick|droppe',
    caseSensitive: false,
  );

  /// Sequencing words that push a line towards "instruction" — see the
  /// boundary note at the use site in [instructionScore].
  static final _sequencingWords = SwedishWordBoundary.boundedRegExp(
    r'sedan|därefter|tills|medan|när|sen',
    caseSensitive: false,
  );

  static final _partLead = RegExp(r'^(?:och )?(?:så )?(?:till |för )?');
  static final _partNumber = RegExp(r' \d$');

  /// The one audited "is this a component sub-heading?" heuristic, shared by
  /// the rule-based line classifier and the schema.org import tier. Returns
  /// the group label ("Deg", "Fyllning", "Till servering") for a heading line,
  /// or null when the line is a generic block marker OR looks even slightly
  /// like an ingredient.
  ///
  /// **Safety hinge of the whole sections feature.** A false positive strips
  /// an allergen-bearing line out of the flat ingredient list that tagging
  /// reads — the one direction we must never err. So every uncertain line
  /// returns null (→ stays an ingredient). A heading must clear ALL of: not a
  /// generic ingredient/instruction block marker, no digit, no unit token,
  /// label length ≤ 40, and be either colon-terminated OR in the curated
  /// [sectionHeaders] vocabulary.
  static String? componentSubHeadingLabel(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return null;
    final lower = clean.toLowerCase();

    // Generic block markers ("Ingredienser:", "Gör så här:") are not groups.
    // Using the loose header checks here is safe: a false positive only means
    // "not a component group" → the line stays an ingredient (the safe side).
    if (isIngredientHeader(lower) || isInstructionHeader(lower)) return null;

    final hasColon = clean.endsWith(':');
    final label = hasColon
        ? clean.substring(0, clean.length - 1).trim()
        : clean;
    if (label.isEmpty || label.length > 40) return null;

    // Generic block markers keep their colon-terminated forms out of the
    // component-group space ("Metod:", "Så gör du:") — they clear the group.
    if (HeadingWordLists.genericBlockMarkers.contains(label.toLowerCase())) {
      return null;
    }

    // "Till fyllning 1", "Till pensling": a heading word with what binds it.
    final part = label
        .toLowerCase()
        .replaceFirst(_partLead, '')
        .replaceFirst(_partNumber, '');
    if (sectionHeaders.contains(part)) return label;

    // Any digit or unit token ⇒ treat as an ingredient, never a heading.
    if (RegExp(r'\d').hasMatch(label)) return null;
    if (_subHeadingUnitGuard.hasMatch(label)) return null;

    // BUT-1714: a lone GLUTEN word plus a colon stays an ingredient. The
    // colon-wins contract below is right for "Deg:"/"Fyllning:", but "Mjöl:"
    // and "Öl:" are indistinguishable from an OCR'd ingredient row whose
    // quantity landed in another column — and a heading is pulled OUT of the
    // flat list tagging reads, so guessing "heading" loses the gluten. Guessing
    // "ingredient" only adds a noisy row. Recorded in ACCEPTED_DEVIATIONS.md.
    if (HeadingWordLists.isBareGlutenWord(label)) return null;

    // Strong-signal gate: a trailing colon, or a curated-vocabulary hit for
    // colon-less lines. A bare word outside the curated set stays an
    // ingredient.
    final inVocabulary = sectionHeaders.contains(label.toLowerCase());
    if (!hasColon && !inVocabulary) return null;

    return label;
  }

  /// The ingredient text to KEEP for a line the BUT-1714 carve-out at
  /// [componentSubHeadingLabel] refuses — a LONE gluten word, with or without
  /// its trailing colon — or null when [text] is not such a line. A caller with
  /// no ingredient fallback asks here instead of reading intent out of a null.
  ///
  /// COLON-STRIPPED, deliberately: lookup folds diacritics but strips no
  /// punctuation, so re-inserting "Mjöl:" queries `mjol:`, matches no registry
  /// document and takes every allergen verdict on the recipe to UNKNOWN rather
  /// than resolving gluten to YES. Measured both ways in ACCEPTED_DEVIATIONS.md.
  static String? bareGlutenIngredientLabel(String text) {
    final clean = text.trim();
    final label = clean.endsWith(':')
        ? clean.substring(0, clean.length - 1).trim()
        : clean;
    return HeadingWordLists.isBareGlutenWord(label) ? label : null;
  }

  /// A block title ("Ingredienser", "Gör så här:", "Ingredients") that a site
  /// emitted as an entry of its ingredient list. [componentSubHeadingLabel]
  /// answers null for these because they are not component groups, and a
  /// caller that reads that null as "ingredient" forwards the title to the
  /// parser, where no registry row matches it and every allergen verdict on
  /// the recipe turns UNKNOWN. Exact, colon-stripped vocabulary plus the
  /// anchored ingredient-header check; the loose `contains` form of
  /// [isInstructionHeader] is deliberately not consulted, so an ingredient
  /// row that merely contains one of its words stays a row.
  static bool isGenericBlockMarker(String text) {
    final clean = text.trim();
    final label = clean.endsWith(':')
        ? clean.substring(0, clean.length - 1).trim()
        : clean;
    final lower = label.toLowerCase();
    if (lower.isEmpty) return false;
    // A title that runs into the first row ("Ingredienser: 2 dl mjölk") is a
    // row, and this runs before the sub-heading guard that would say so.
    if (RegExp(r'\d').hasMatch(label)) return false;
    if (_subHeadingUnitGuard.hasMatch(label)) return false;
    return HeadingWordLists.genericBlockMarkers.contains(lower) ||
        isIngredientHeader(lower);
  }

  /// Check if text is a section header (like "biffen", "såsen").
  ///
  /// Vocabulary only. This used to greenlight ANY lowercase single word under
  /// 15 characters as a component name, and because [isGarbage] and
  /// [isValidIngredient] both defer here, every quantity-less ingredient row
  /// ("ägg", "smör", "parmesanost") was dropped as a heading. A heading
  /// outside the vocabulary is recognised by its SHAPE in the text import
  /// strategy, which can see the lines around it; this function cannot.
  static bool isSectionHeader(String text) {
    return sectionHeaders.contains(text.toLowerCase().trim());
  }

  /// Check if a section header indicates instruction content
  static bool isInstructionSectionHeader(String header) {
    final clean = header.toLowerCase().trim();
    return instructionSectionHeaders.contains(clean);
  }

  /// Detect garbage/invalid text fragments
  static bool isGarbage(String text) {
    final clean = text.trim();

    // Too short
    if (clean.length < 3) return !HeadingWordLists.isTwoLetterFood(clean);

    // Just "na" or punctuation fragments (common Instagram artifact). Whole
    // words, so "Naan" stays (BUT-2636).
    if (RegExp(
      r'^(?:(?:na|n|a)(?![a-zåäö])|[.\s,])+$',
      caseSensitive: false,
    ).hasMatch(clean)) {
      return true;
    }

    // Malformed metadata like "Ingrediens 32"
    if (RegExp(r'^ingrediens\s*\d+$', caseSensitive: false).hasMatch(clean)) {
      return true;
    }

    // "Instruktion" alone or with just numbers
    if (RegExp(r'^instruktion\s*\d*$', caseSensitive: false).hasMatch(clean)) {
      return true;
    }

    if (NeverFoodRows.isUtensil(clean)) return true;

    // Section headers that are too short (orphaned)
    if (isSectionHeader(clean) && clean.length < 20) return true;

    // "X portioner" should not be an ingredient, nor with the buttons a page
    // sets around it ("- 4 portioner +").
    if (RegExp(
      r'^(?:[-–−+]\s*)?\d+\s*(?:portioner?|port\.?)(?:\s*[-–−+]){0,2}$',
      caseSensitive: false,
    ).hasMatch(clean)) {
      return true;
    }

    return HeadingWordLists.isPageFurniture(clean);
  }

  /// Check if following text looks like instructions (for section header detection)
  static bool followingTextIsInstruction(List<String> lines, int currentIndex) {
    // Look at next 1-3 non-empty, non-header lines
    for (
      int j = currentIndex + 1;
      j < lines.length && j < currentIndex + 4;
      j++
    ) {
      final nextLine = lines[j].trim();
      if (nextLine.isEmpty) continue;
      if (isSectionHeader(nextLine)) continue;

      // Check if this looks like instruction text
      final score = instructionScore(nextLine);
      if (score >= 2) return true;
      if (nextLine.length > 50) return true; // Long text = likely instruction

      break; // Only check first substantive line
    }
    return false;
  }

  static bool _startsWithWord(String lower, String word) {
    if (!lower.startsWith(word)) return false;
    if (lower.length == word.length) return true;
    return !_swedishLetter.hasMatch(lower[word.length]);
  }

  static bool _isProseLength(String lower) =>
      lower.trim().split(RegExp(r'\s+')).length > 4;

  static final _swedishLetter = RegExp(r'[a-zåäöéü]');

  /// Calculate instruction likelihood score
  static int instructionScore(String text) {
    int score = 0;
    final lower = text.toLowerCase();

    // +3: Starts with Swedish action verb
    final actionVerbs = [
      'stek',
      'koka',
      'blanda',
      'rör',
      'häll',
      'lägg',
      'skär',
      'servera',
      'värm',
      'vispa',
      'grädda',
      'fräs',
      'sjud',
      'tillsätt',
      'smaksätt',
      'strö',
      'vänd',
      'ta',
      'låt',
      'förvärm',
      'sätt',
      'börja',
      'gör',
      'ställ',
      'skala',
      'hacka',
      'riv',
      'strimla',
      'marinera',
      'toppa',
    ];
    // A short phrase must open on the whole verb: "riven muskotnöt", "hackad
    // dill" and "strösocker" are ingredient rows, not the verbs they begin
    // with. A longer line keeps the stem match, since a sentence that opens
    // on a participle ("Vispad grädde kan ibland vara gott …") is method prose.
    final opensOnVerb = actionVerbs.any(
      (verb) =>
          lower.startsWith(verb) &&
          (_startsWithWord(lower, verb) || _isProseLength(lower)),
    );
    if (opensOnVerb) score += 3;

    // +2: Contains time indicator
    if (RegExp(
      r'\d+\s*(min|minut|tim|sek)',
      caseSensitive: false,
    ).hasMatch(lower)) {
      score += 2;
    }

    // +2: Contains temperature
    if (RegExp(r'\d+\s*(°|grad)', caseSensitive: false).hasMatch(lower)) {
      score += 2;
    }

    // +1: Contains sequencing words. BUT-1691: with ASCII `\b` the "sen"
    // alternative matched the tail of "såsen"/"gräsen", and this score is a
    // DROP gate at >= 2 — a phantom point deleted real ingredient rows.
    if (_sequencingWords.hasMatch(lower)) {
      score += 1;
    }

    // +1: Longer text (>40 chars suggests instruction)
    if (text.length > 40) score += 1;

    // -2: Contains measurement (likely ingredient)
    if (RegExp(
      r'\d+\s*(dl|msk|tsk|g|kg|cl|ml)',
      caseSensitive: false,
    ).hasMatch(lower)) {
      score -= 2;
    }

    return score;
  }

  /// Validate if text is a valid ingredient
  static bool isValidIngredient(String text) {
    // Must have reasonable length
    if (text.length < 3) return HeadingWordLists.isTwoLetterFood(text);
    // "1 paket färska jumboräkor från fiskdisken, skalade och …" is long, and
    // is a row all the same.
    final opensOnFood = PageTextRows.isLongRow(text);
    if (text.length > 100 && !opensOnFood) return false;

    // Reject if it contains instruction phrases
    if (RegExp(
      r'(gör\s+så|lös\s+upp)',
      caseSensitive: false,
    ).hasMatch(text)) {
      return false;
    }
    if (_worksOnDough.hasMatch(text) && !_isMeantForDough(text)) return false;

    // A lone unit token ("msk", "dl") is an OCR fragment, never an
    // ingredient. A lone short WORD is not rejected: a quantity-less row
    // ("ägg", "smör", "senap") carries its allergen, and dropping the row
    // loses the allergen with it.
    final trimmed = text.trim();
    if (!trimmed.contains(' ') && _subHeadingUnitGuard.hasMatch(trimmed)) {
      return false;
    }

    // Should contain a measurement OR be a simple ingredient like "salt, peppar"
    final hasMeasurement = RegExp(
      r'\d+(?:[,\.]\d+)?\s*(dl|cl|ml|msk|tsk|krm|g|kg|hg|st|burk|pkt|påse|bit|skiva|klyfta)',
      caseSensitive: false,
    ).hasMatch(text);

    // Simple ingredients: short, no periods suggesting sentences. Long
    // enough for a row such as "Riven parmesan till servering.".
    final isSimpleIngredient =
        text.length < 50 &&
        !text.replaceAll(_abbreviation, '').contains('. ') &&
        !isSectionHeader(text);

    // A bulleted row with no quantity ("- Smör och olivolja till stekning")
    // is a list item whatever its length; dropping it drops its allergen.
    final isBulletedRow =
        _bulletedRow.hasMatch(text) &&
        !text.contains('. ') &&
        !text.trimRight().endsWith('.');

    // "Salt, svartpeppar, paprikapulver, oregano": a seasoning list, every
    // item a word or two. The parser checks rows again after stripping the
    // bullet, so this is what keeps such a row past the second check.
    final parts = text.split(',');
    final isItemList =
        parts.length >= 3 &&
        !text.contains('.') &&
        parts.every((p) {
          final words = p.trim().split(RegExp(r'\s+'));
          return p.trim().isNotEmpty && words.length <= 2;
        });

    return hasMeasurement ||
        isSimpleIngredient ||
        isBulletedRow ||
        isItemList ||
        opensOnFood;
  }

  /// The full stop in "ev. räkor" ends no sentence.
  static final _abbreviation = RegExp(
    r'(?<![a-zåäö])(?:ev|ca|t\.ex|alt|inkl|bl\.a|resp)\.\s',
    caseSensitive: false,
  );

  static final _worksOnDough = RegExp(
    r'(degen|smeten|blandningen|efter\s+gräddning)',
    caseSensitive: false,
  );

  /// "Smör till degen", "2 ägg i smeten", "Florsocker efter gräddning": the
  /// row says what the food in front is for (BUT-2636). "Häll i smeten" and
  /// "Smeten ska vara slät" have a verb, and "Resten av smeten" names no
  /// purpose.
  static bool _isMeantForDough(String text) =>
      _purposeOnDough.hasMatch(text) &&
      !IngredientRowJudge.opensOnVerb(text) &&
      !IngredientRowJudge.hasInnerVerb(text);

  static final _purposeOnDough = RegExp(
    r'^[^\p{L}\p{N}]*[\p{L}\p{N}].*?\s(?:(?:till|i|för)\s(?:.*\s)?'
    r'(?:degen|smeten|blandningen)|efter\s+gräddning)',
    caseSensitive: false,
    unicode: true,
  );

  static final _bulletedRow = RegExp(r'^\s*[-•–*]\s+\S');

  /// Check if line looks like an ingredient header
  static bool isIngredientHeader(String line) {
    final clean = line.toLowerCase().trim();
    final headers = [
      'ingrediens',
      'ingredienser',
      'ingredienserna',
      'råvaror',
      'du behöver',
      'behöver är',
      'ingredients',
      'what you need',
    ];
    // Only match if line STARTS with header and is short (actual header)
    // This prevents matching "häll i resten av ingredienser" as a header
    return headers.any(
      (header) => clean.startsWith(header) && clean.length < header.length + 30,
    );
  }

  /// Check if line looks like an instruction header
  static bool isInstructionHeader(String line) {
    final headers = [
      'gör så här',
      'instruktion',
      'tillredning',
      'steg',
      'instructions',
      'method',
      'directions',
    ];
    return headers.any((header) => line.contains(header));
  }

  // Dart's ASCII word boundary never borders å/ä/ö, so wrapping a token like
  // "ägg" in one could never match, and every headerless "2 ägg" line was
  // silently dropped from the ingredient list (BUT-1661). This lookahead is
  // the Unicode-safe Swedish word ending used elsewhere in the codebase (see
  // `text_normalizer.dart`).
  //
  // Trailing edge ONLY, deliberately. A leading boundary as well would be
  // tighter than the old behaviour rather than merely correct: it drops the
  // compound-TAIL forms Swedish recipes are full of — "strösocker",
  // "råsocker", "råmjölk", "havssalt", "vetemjöl" — because the token sits at
  // the end of the word. For this function a false positive is the safe
  // direction (the line stays an ingredient), while a false negative deletes
  // the line outright: `text_import_strategy` has no fallback branch after
  // this check. "råmjölk" carries an allergen, so losing it is a safety
  // matter, not a tidiness one. The trailing edge is what keeps the real
  // false positives out ("äggröra", "mjölkchoklad", "riskaka", "vitlöksbröd").
  static const _noWordAfter = SwedishWordBoundary.after;

  /// Common ingredient words, matched against the lowercased line as a word
  /// ENDING. Pre-compiled so a per-line scan doesn't rebuild every pattern.
  static final _ingredientWordPatterns = <String>[
    'mjöl',
    'socker',
    'smör',
    'ägg',
    'mjölk',
    'grädde',
    'olja',
    'salt',
    'peppar',
    'lök',
    'vitlök',
    'tomat',
    'potatis',
    'kött',
    'kyckling',
    'fisk',
    'ris',
    'pasta',
    'flour',
    'sugar',
    'butter',
    'eggs',
    'milk',
    'cream',
    'oil',
    'pepper',
  ].map((w) => RegExp('$w$_noWordAfter')).toList(growable: false);

  // The remaining [looksLikeIngredient] patterns, hoisted for the same reason
  // as [_ingredientWordPatterns]: this runs once per line of every imported
  // recipe (and again per line per block in MultiRecipeSplitter), so building
  // them inline recompiled four regexes on every call.
  static final _swedishMeasurementPattern = RegExp(
    r'\d+(?:[,\.]\d+)?\s*(dl|cl|ml|kg|g|hg|msk|tsk|st|krm|bit|skiva|klyfta|burk|pkt|påse)',
  );
  static final _englishMeasurementPattern = RegExp(
    r'\d+(?:[,\.]\d+)?\s*(cup|cups|oz|tbsp|tsp|lb|lbs|pound|pounds|ounce|ounces)',
  );
  static final _fractionPattern = RegExp(r'[½¼¾]');
  static final _bulletPrefixPattern = RegExp(r'^[•\-\*]\s+');

  /// Check if line looks like an ingredient (has measurements or common ingredient words)
  static bool looksLikeIngredient(String line) {
    // Has common Swedish measurements
    if (_swedishMeasurementPattern.hasMatch(line)) {
      return true;
    }

    // Has common English measurements
    if (_englishMeasurementPattern.hasMatch(line)) {
      return true;
    }

    // Has fractions (½, ¼, ¾)
    if (_fractionPattern.hasMatch(line)) return true;

    // Common ingredient words, matched as a Unicode-safe word ending
    final lineLower = line.toLowerCase();
    if (_ingredientWordPatterns.any((re) => re.hasMatch(lineLower))) {
      return true;
    }

    // Short line with comma separators (common in ingredient lists like "Salt, peppar")
    if (line.contains(',') &&
        line.length > 3 &&
        line.length < 80 &&
        !HeadingWordLists.isPageFurniture(line)) {
      return true;
    }

    // Starts with bullet point or dash
    if (_bulletPrefixPattern.hasMatch(line)) return true;

    return false;
  }

  /// Check for ingredient keywords in text
  static bool hasIngredientKeywords(String text) {
    final keywords = [
      'ingrediens',
      'råvaror',
      'behöver',
      'du behöver är',
      'ingredients',
      'what you need',
    ];
    return keywords.any(
      (keyword) => text.toLowerCase().contains(keyword.toLowerCase()),
    );
  }

  /// Check for instruction keywords in text
  static bool hasInstructionKeywords(String text) {
    final keywords = [
      'gör så här',
      'instruktion',
      'tillredning',
      'steg',
      'börja med',
      'sätt ugnen',
      'instructions',
      'method',
      'koka',
      'stek',
      'blanda',
      'rör',
    ];
    return keywords.any(
      (keyword) => text.toLowerCase().contains(keyword.toLowerCase()),
    );
  }

  /// Check if text has recipe-like structure (numbered lists, bullets, measurements)
  static bool hasRecipeStructure(String text) {
    // Check for numbered lists (1., 2., etc.)
    if (RegExp(r'\d+\.\s+').hasMatch(text)) return true;

    // Check for bullet points
    if (RegExp(r'[•-]\s+').hasMatch(text)) return true;

    // Check for measurement patterns
    if (RegExp(r'\d+\s*(dl|cl|ml|kg|g|msk|tsk|st)').hasMatch(text)) return true;

    return false;
  }
}
