/// Text Import Strategy - Parses structured/unstructured text into recipes (social media, manual input).

import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:clock/clock.dart';
import 'package:uuid/uuid.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/tagging/composite_food.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/foods_over_list.dart';
import 'package:butlery/services/import/post_text/list_tip.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/post_ingredient_block.dart';
import 'package:butlery/services/import/recipe_title_picker.dart';
import 'package:butlery/services/import/layout/line_reflow.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/foods_beside_amount.dart';
import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/text_import_normalizer.dart';
import 'package:butlery/services/import/parsers/unread_line_detector.dart';
import 'package:butlery/services/import/parsers/ingredient_row_joiner.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/parsers/recipe_time_extractor.dart';
import 'package:butlery/services/import/post_text/post_text_cleaner.dart';
import 'package:butlery/services/import/post_text/run_on_listed_rows.dart';
import 'package:butlery/services/import/post_text/run_on_recipe_text.dart';
import 'package:butlery/services/import/post_text/styled_letters.dart';
import 'package:butlery/services/import/post_text/run_on_sentence.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/services/import/post_text/unknown_words.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/parsers/ingredient_block.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/services/shopping/english_ingredient_names.dart';
import 'package:butlery/utils/text/ingredient_alternatives.dart';
import 'package:butlery/utils/text/ingredient_processor.dart';
import 'package:butlery/utils/text/ocr_error_corrector.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Strategy for importing recipes from text (social media, manual input, structured/unstructured text).
/// Uses TextImportNormalizer for text preprocessing and RecipeSectionDetector for section classification.
class TextImportStrategy extends ImportStrategy with ImportValidationMixin {
  /// Import option: the text stands under a post or a video, so its junk is
  /// taken out first.
  static const String postTextOption = 'postText';

  /// Import option: nothing of the text itself may be kept (YouTube's terms).
  /// The recipe carries no copy of it, no description, and no snapshot to
  /// compare the user's edits with.
  static const String unstoredTextOption = 'unstoredText';

  /// Import option: the recipe's title, when it stands outside the text. No
  /// line of the text is then read as one.
  static const String titleOption = 'title';

  static const _uuid = Uuid();

  // BUT-1501: the shared CRF → BERT NER ingredient cascade (the same one URL
  // imports get via RecipeParserService). Resolved lazily and best-effort:
  // absent (tests / early boot) → fall back to the deterministic regex deriver.
  TextImportStrategy({
    IngredientParsingStrategy? Function() ingredientStrategy = _noStrategy,
    ParsedRecipeCache? Function() parsedRecipeCache = _noCache,
    @visibleForTesting this.breaksLines = true,
  }) : _lookUpIngredientStrategy = ingredientStrategy,
       _lookUpParsedRecipeCache = parsedRecipeCache;

  /// Off, the text is read as before lines were broken: what it then gives is
  /// what no breaking may lose.
  final bool breaksLines;

  static IngredientParsingStrategy? _noStrategy() => null;

  static ParsedRecipeCache? _noCache() => null;

  final ParsedRecipeCache? Function() _lookUpParsedRecipeCache;

  final IngredientParsingStrategy? Function() _lookUpIngredientStrategy;
  bool _strategyResolved = false;
  IngredientParsingStrategy? _cachedStrategy;
  IngredientParsingStrategy? get _ingredientStrategy {
    if (_strategyResolved) return _cachedStrategy;
    _strategyResolved = true;
    try {
      _cachedStrategy = _lookUpIngredientStrategy();
    } catch (_) {
      _cachedStrategy = null;
    }
    return _cachedStrategy;
  }

  @override
  String get strategyName => 'Text Import';

  @override
  String get description =>
      'Import recipes from text content (social media posts, manual input)';

  @override
  String get inputExample =>
      'Pannkakor\nIngredienser: 3 ägg, 5 dl mjölk...\nGör så här: 1. Vispa ihop...';

  @override
  bool canHandle(String input) {
    final normalized = normalizeText(input);

    // Check for recipe-like content
    return normalized.length > 20 &&
        (RecipeSectionDetector.hasIngredientKeywords(normalized) ||
            RecipeSectionDetector.hasInstructionKeywords(normalized) ||
            RecipeSectionDetector.hasRecipeStructure(normalized));
  }

  @override
  bool validateInput(String input) {
    if (input.trim().isEmpty || input.trim().length < 10) return false;
    return canHandle(input);
  }

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    final unstored = options?[unstoredTextOption] == true;
    try {
      final post = options?[postTextOption] == true;
      final written =
          (post ? PostTextCleaner.clean(input) : StyledLetters.plain(input))
              .replaceAll(
                '\r\n',
                '\n',
              );
      var result = await _readBroken(written, options, isPost: post);
      if (result != null && breaksLines) {
        // A tip that was read as a row is the last step (BUT-2746), where the
        // rest is read whole: as a row it also keeps the recipe from reading as
        // free of a food that was left out.
        final (:text, :tips) = ListTip.outOf(
          written,
          result.recipe.ingredients,
        );
        final list = tips.isEmpty
            ? null
            : await _readBroken(text, options, isPost: post);
        if (list != null &&
            list.isWhole &&
            list.recipe.ingredients.isNotEmpty) {
          result = (
            recipe: list.recipe.copyWith(
              instructions: [
                ...list.recipe.instructions,
                ...tips.map(_parseInstructionLine).nonNulls,
              ],
            ),
            confidences: list.confidences,
            length: result.length,
            isWhole: true,
          );
        }
      }

      if (result == null) {
        return ImportResult.failure(
          'Could not parse recipe from text. Please check the format.',
          errorCode: ImportErrorCode.noRecipeContent,
        );
      }

      // BUT-922: persist the original pasted text as the source artefact
      // so re-extract can reparse without asking the user to repaste.
      final read = post
          ? result.recipe.copyWith(
              title: PostTextCleaner.cleanTitle(result.recipe.title),
            )
          : result.recipe;
      final recipe = unstored
          ? read.copyWith(description: '')
          : read.copyWith(
              sourceArtefact: SourceArtefact(
                type: SourceArtefactType.textPaste,
                payload: input,
                fetchedAt: clock.now(),
              ),
            );

      final warnings = <String>[];
      if (!isValidRecipeName(recipe.title)) {
        warnings.add('Recipe name seems too short or empty');
      }
      if (!isValidIngredients(recipe.ingredients)) {
        warnings.add('No valid ingredients found');
      }
      if (!isValidInstructions(recipe.instructions)) {
        warnings.add('No valid instructions found');
      }

      // BUT-1469: capture a pre-edit snapshot so text-import corrections feed
      // the parser feedback loop. Photo delegates here and then re-tags the
      // snapshot with its own source (same recipe id, last write wins).
      // BUT-2158: the per-line confidences ride along, so the form reviews
      // the lines the reader was unsure of.
      if (!unstored) {
        ImportCorrectionSnapshot.capture(
          recipe,
          source: ImportSource.text,
          confidences: result.confidences,
          cache: _lookUpParsedRecipeCache(),
        );
      }

      return ImportResult.success(
        recipe,
        warnings: warnings.isNotEmpty ? warnings : null,
        metadata: {
          'strategy': strategyName,
          'textLength': input.length,
          'preprocessedLength': result.length,
        },
      );
    } catch (e) {
      return ImportResult.failure(
        // An error from a parser can quote the text it stopped at.
        unstored ? 'Error parsing text' : 'Error parsing text: $e',
        errorCode: ImportErrorCode.parsingFailed,
        metadata: {'strategy': strategyName},
      );
    }
  }

  /// Reads [text] as it stands. No ingredient cascade: only the rows are used.
  static final _asWritten = TextImportStrategy(breaksLines: false);

  /// Reads [written] with the lines of its list broken.
  Future<_Reading?> _readBroken(
    String written,
    Map<String, dynamic>? options, {
    required bool isPost,
  }) async {
    final split = breaksLines
        ? RunOnRecipeText.split(
            written,
            keepsRefused: options?[unstoredTextOption] == true,
          )
        : (
            text: written,
            rows: const <String>[],
            over: const <String>[],
            refused: const <String>[],
          );
    // Breaking the lines may cost no food, so the rows are held against
    // those the text gives as it was written.
    final uncut = split.text == written && split.rows.isEmpty
        ? null
        : await _asWritten._read(written, options);
    return _read(
      split.text,
      options,
      listed: split.rows,
      over: isPost ? const [] : split.over,
      refused: split.refused,
      uncut: uncut?.recipe.ingredients ?? const [],
    );
  }

  Future<_Reading?> _read(
    String text,
    Map<String, dynamic>? options, {
    List<String> listed = const [],
    List<String> over = const [],
    List<String> refused = const [],
    List<String> uncut = const [],
  }) async {
    final normalized = normalizeText(
      text,
    ).replaceAllMapped(_misreadMethodHeading, (m) => 'Gör så här${m[1]}');
    final preprocessed = TextImportNormalizer.preprocessText(normalized);

    // Title from `normalized` (pre-preprocess), NOT `preprocessed`: the
    // ingredient/instruction splitters in preprocessText can cut a line
    // apart. The original first line is the real title; the body still
    // parses from `preprocessed`.
    final result = await _parseTextToRecipe(
      preprocessed,
      // A title the page broke at a hyphen ("Roquefort-" / "potatis") reads
      // whole here, as it does in the body, so the body copy of it is
      // recognised and consumed instead of becoming an ingredient.
      joinHyphenatedWords(normalized),
      // Raw input: normalizeText strips ★ with the rest of the symbol
      // block, so a rating written as stars is gone afterwards.
      rating: extractRating(text),
      photoPage: options?[RecipeTitlePicker.photoPageOption] == true,
      givenTitle: options?[titleOption] as String?,
      post: options?[postTextOption] == true,
      listed: listed,
      over: over,
      refused: refused,
      uncut: uncut,
    );
    return result == null
        ? null
        : (
            recipe: result.recipe,
            confidences: result.confidences,
            length: preprocessed.length,
            isWhole: result.isWhole,
          );
  }

  /// "Gör så här" alone on its line with the wrong marks over its vowels, as
  /// a photo reader prints it. Unread, it is a step and opens no method.
  static final _misreadMethodHeading = RegExp(
    r'^[ \t]*g[öo]r s[åäa] h[äåa]r([ \t]*[:.]?[ \t]*)$',
    caseSensitive: false,
    multiLine: true,
  );

  /// Extract just the ingredient name without measurement for deduplication
  String _extractIngredientNameOnly(String ingredient) {
    final withoutMeasure = ingredient.replaceFirst(
      RegExp(
        r'^\d+(?:[,\.]\d+)?(?:\s*[-–]\s*\d+(?:[,\.]\d+)?)?\s*'
        r'(dl|cl|ml|msk|tsk|krm|g|kg|hg|st|burk|pkt|påse|bit|skiva|klyfta|nypa)?\s*',
        caseSensitive: false,
      ),
      '',
    );
    return withoutMeasure.trim();
  }

  // A yield/portioning label ("2 PORTIONER", "12 STYCKEN") — never a title.
  static final _yieldLabel = RegExp(
    r'^\s*(?:ca\.?\s*)?(?:\d+\s*[-–]\s*)?\d*\s*'
    r'(portion\w*|port\b|stycken\w*|pers\w*|bitar|skivor)\b',
    caseSensitive: false,
  );

  // "Tid: 25 min", "Förberedelse: ca 10 min".
  static final _timeMetadataLine = RegExp(
    r'^(?:tid|total tid|förberedelse(?:stid)?|tillagning(?:stid)?)\s*:\s*(?:ca\.?\s*)?\d',
    caseSensitive: false,
  );

  static final _cookingWater = RegExp(
    r'(?:pasta|spad|kok|potatis|nudel)vatten',
    caseSensitive: false,
  );

  // "Portioner: 30", read from the whole text as the time is.
  static final _portionsLine = RegExp(
    r'^(?:antal\s+)?portioner\s*:\s*(?:ca\.?\s*)?\d+(?:\s*[-–]\s*\d+)?(?:\s*st)?\.?$',
    caseSensitive: false,
  );

  // A measurement line ("100 g grönkål", "4 dl mjölk") — an ingredient, not a
  // title. Cookbook OCR routinely surfaces these as the first line.
  static final _measurementLine = RegExp(
    r'\d+\s*(dl|cl|ml|l|kg|hg|g|msk|tsk|krm|st)\b',
    caseSensitive: false,
  );

  // A line that OPENS with a quantity ("1 medelstor morot", "2 boveteflingor",
  // "ca 8 tilapiafiléer") is an ingredient/count line even when the unit is
  // missing or OCR-mangled — the leading "[ca] <number><space>" is the tell,
  // not the unit. Compound numeric titles keep the digit attached
  // ("5-minuters bröd") and so survive.
  static final _leadingQuantity = RegExp(
    r'^\s*(?:ca|cirka|c:a)?\s*\d+(?:[.,/]\d+)?(?:\s*[-–]\s*\d+)?\s+\S',
    caseSensitive: false,
  );

  /// True when a candidate line cannot be a recipe title: a yield label, a
  /// measurement, a quantity-leading line, or an ALL-CAPS label. Surfaced by
  /// the cookbook gold-corpus (the detector kept grabbing "2 PORTIONE",
  /// "100 g grönkål", "1 medelstor morot", "SOM TILLBEHÖR", "CA 12 BITAR").
  /// OCR-corrected first so a misread unit ("2 di" → "2 dl") is still caught.
  bool _looksLikeYieldOrMeasurement(
    String line, {
    bool capsMayBeTitle = false,
  }) {
    final t = OcrErrorCorrector.correctLine(line.trim());
    // ALL-CAPS lines in cookbooks are labels/sub-headers ("SOM TILLBEHÖR",
    // "TILL FÖRRÄTT", "CA 12 BITAR"), never titles — real titles are Title-Case.
    if (!capsMayBeTitle && _isAllCapsLabel(t)) return true;
    return _leadingQuantity.hasMatch(t) ||
        _yieldLabel.hasMatch(t) ||
        isYieldLine(t) ||
        _measurementLine.hasMatch(t);
  }

  /// A line that is all-uppercase letters (≥2 letters, no lowercase). Cookbook
  /// section labels are set in caps; recipe titles are not.
  bool _isAllCapsLabel(String s) {
    final letters = s.replaceAll(RegExp(r'[^a-zåäöA-ZÅÄÖ]'), '');
    return letters.length >= 2 && s == s.toUpperCase() && s != s.toLowerCase();
  }

  static const _titleSearchLines = 8;

  static final _pictograph = RegExp(
    r'[\u{1F1E6}-\u{1F1FF}\u{1F300}-\u{1FAFF}]',
    unicode: true,
  );

  /// Page text above a title. A section header is not one: it means the
  /// recipe body has started and there is no title line to find.
  bool _isLeadingPageLine(String line) {
    final lower = line.toLowerCase();
    if (RecipeSectionDetector.isIngredientHeader(lower) ||
        RecipeSectionDetector.isInstructionHeader(lower)) {
      return false;
    }
    return RecipeSectionDetector.isGarbage(line) ||
        HeadingWordLists.looksLikeHandle(line) ||
        HeadingWordLists.isClockTime(line) ||
        // A like count left over from a screenshot ("155").
        !_letter.hasMatch(line) ||
        (_isAllCapsLabel(line) && !_pictograph.hasMatch(line));
  }

  static final _letter = RegExp(r'[A-Za-zÅÄÖåäöÉé]');

  /// A lower-case dish name typed without capitals ("korvstroganoff") has
  /// the shape of an account name.
  bool _isTitleAboveRows(List<String> lines, int index) =>
      HeadingWordLists.looksLikeHandle(lines[index]) &&
      !lines[index].contains(_handleOnlyChar) &&
      _isQuantityRow(lines[index + 1]);

  static final _handleOnlyChar = RegExp(r'[_.\d@]');

  /// Comparison key for the leading-title-fragment skip: letters/digits only,
  /// lower-cased, so "Köttbullar med grädd" + "sås" re-joins to the same key as
  /// "Köttbullar med gräddsås" regardless of the spaces/colons preprocessing
  /// left behind.
  String _titleKey(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9åäö]'), '');

  /// Extract title from Instagram-style text
  String _extractTitleFromText(String text, {bool photoPage = false}) {
    final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return '';

    final headingAboveIngredients = RecipeTitlePicker.pick([
      for (final l in lines) l.trim(),
    ], photoPage: photoPage);
    if (headingAboveIngredients != null) return headingAboveIngredients;

    // BUT-2455: a pasted web or magazine page opens with its furniture
    // ("Hoppa till recept", a breadcrumb, an issue number, a section word in
    // caps), so the title is the first line that is none of those.
    var index = 0;
    while (index < lines.length - 1 &&
        index < _titleSearchLines &&
        _isLeadingPageLine(lines[index].trim()) &&
        !_isTitleAboveRows(lines, index)) {
      index++;
    }
    String firstLine = lines[index].trim();

    // Remove common Instagram username patterns at start of line
    firstLine = firstLine.replaceFirst(
      RegExp(r'^[a-z_][a-z0-9_\.]*\s+', caseSensitive: true),
      '',
    );

    // BUT-2365: a pictographic emoji or flag on the first line marks a typed
    // post, where an ALL-CAPS line is a shouted title rather than a cookbook
    // section label.
    final capsMayBeTitle = _pictograph.hasMatch(firstLine);

    // Remove emojis, including flags (regional-indicator pairs) and the
    // variation selector and joiner that glue emoji sequences together.
    firstLine = firstLine
        .replaceAll(RegExp(r'[\u{1F300}-\u{1F9FF}]', unicode: true), '')
        .replaceAll(RegExp(r'[\u{1FA70}-\u{1FAFF}]', unicode: true), '')
        .replaceAll(RegExp(r'[\u{1F1E6}-\u{1F1FF}]', unicode: true), '')
        .replaceAll(RegExp(r'[\u{2600}-\u{26FF}]', unicode: true), '')
        .replaceAll(RegExp(r'[\u{2700}-\u{27BF}]', unicode: true), '')
        .replaceAll(RegExp(r'[\u{FE0F}\u{200D}]', unicode: true), '')
        .trim();

    // Take text before first dash (hyphen, en-dash, or em-dash)
    // Not the hyphen of a shared compound ("Potatis- och purjolökssoppa").
    // Nor one inside a word ("One-pot pasta").
    final dashPattern = RegExp(
      r'(?:[\u2013\u2014]|(?<=\s)-|-(?=\s))(?!\s+(?:och|eller)\s)',
    );
    final dashMatch = dashPattern.firstMatch(firstLine);
    if (dashMatch != null && dashMatch.start > 5 && dashMatch.start < 80) {
      firstLine = firstLine.substring(0, dashMatch.start).trim();
    }

    // Cut at common Instagram intros
    final introPatterns = ['om du', 'spara och', 'prova detta', 'testa detta'];
    for (final pattern in introPatterns) {
      final idx = firstLine.toLowerCase().indexOf(pattern);
      if (idx > 5) {
        firstLine = firstLine.substring(0, idx).trim();
        break;
      }
    }

    // BUT-1727: a RESCUED GLUTEN ROW is never the recipe title. The headerless
    // fallback loop below already skips these, but THIS path runs first and
    // every heuristic here misses them: the gluten carve-out deliberately
    // stops "Mjöl:" being a sub-heading. Any such word of 5+ characters ("Mjöl:",
    // "Havregryn:", every *mjöl: compound) would otherwise be consumed as the
    // title AND skipped in STAGE 3, so the gluten row never reaches the flat
    // list the allergen tagging reads.
    //
    // Deliberately NOT also skipping `_ingredientSubHeading` here, even though
    // the fallback loop does: the predicate accepts a dish name, so
    // "Kladdkaka:" opening a caption would lose its title and become a
    // component group named after the dish. It is kept as the title, colon
    // stripped (BUT-1754).
    if (_colonIngredient(firstLine) != null) {
      return '';
    }
    // No title is asked for in the form; half a sentence would have to be
    // noticed first.
    if (photoPage && RecipeTitlePicker.isSentencePiece(firstLine)) return '';

    // Validate: reasonable length, not a section header
    if (firstLine.length >= 5 &&
        firstLine.length <= 100 &&
        !_looksLikeYieldOrMeasurement(
          firstLine,
          capsMayBeTitle: capsMayBeTitle,
        ) &&
        !RecipeSectionDetector.isIngredientHeader(firstLine.toLowerCase()) &&
        !RecipeSectionDetector.isInstructionHeader(firstLine.toLowerCase()) &&
        !RecipeSectionDetector.isSectionHeader(firstLine)) {
      return _ingredientSubHeading(firstLine) ?? firstLine;
    }

    return '';
  }

  static final _stepNumber = RegExp(r'^\d{1,2}[.)]$');

  /// A list written on one line ("1 gul lök, 2 burkar krossade tomater, …,
  /// salt") is one row per item: read as a single line, only the items with
  /// a unit were found and "lök" and "salt" were lost. A line is such a list
  /// when its first comma-separated item and at least one more open with an
  /// amount. A seasoning list ("Salt, svartpeppar, oregano") stays one row,
  /// and so does a step ("Tillsätt 2 dl mjölk, 1 dl vatten, 1 tsk salt").
  List<String> _inlineRows(String line) {
    final text = line.trim();
    if (text.endsWith('.')) return [line];
    final items = text.split(_itemSeparator);
    if (items.length < 3) return [line];
    final measured = items.where(_leadingQuantity.hasMatch).length;
    final short = items.every(
      (item) => item.isNotEmpty && item.split(_whitespace).length <= 6,
    );
    if (measured < 2 || !short || !_leadingQuantity.hasMatch(items.first)) {
      return [line];
    }
    final rows = <String>[];
    for (final item in items) {
      if (rows.isNotEmpty && _itemNote.hasMatch(item)) {
        rows[rows.length - 1] = '${rows.last}, $item';
      } else {
        rows.add(item);
      }
    }
    return rows;
  }

  // What follows an item to say how it is prepared ("skuren i tärningar",
  // "helst kallt") belongs to that item, not to a row of its own. A participle
  // alone ("riven ost", "choklad", "lagerblad") is an ingredient and stays a
  // row, so the participle only counts when a preposition follows it.
  static final _itemNote = RegExp(
    r'^(?:(?:skuren|skurna|riven|rivna|kokt|kokta|stekt|stekta|hackad|'
    r'hackade|skalad|skalade|krossad|krossade)\s+(?:i|till|på|med|och)\s|'
    r'(?:helst|gärna|ev|eventuellt)(?:\s|$))',
  );

  static final _itemSeparator = RegExp(r',\s+');
  static final _whitespace = RegExp(r'\s+');

  // A sentence opening on an imperative ("Koka pastan.") after the rows is
  // where the method starts when the writer put no heading over it. The whole
  // first word must be the verb: a row such as "Riven parmesan" or
  // "Strösocker att toppa med" only shares its first letters.
  static final _imperativeOpening = RegExp(
    r'^(?:stek|koka|blanda|rör|häll|lägg|skär|servera|värm|vispa|grädda|'
    r'fräs|sjud|tillsätt|smaksätt|strö|vänd|ta|låt|förvärm|sätt|börja|gör|'
    r'ställ|skala|hacka|riv|strimla|marinera|krydda|toppa|garnera|pressa|'
    r'skölj|dela|mixa|pensla|forma|baka|rosta|grilla|fyll|kavla|hetta|'
    r'skiva|tärna|bryn|smaka|mät|arbeta|kärna|rensa|bryt|smula|fördela|mosa|'
    r'passera|sila|tryck|ansa|sänk|klicka|lyft|vispa|fortsätt|sprid|kör|'
    r'ringla|skumma|täck|dra|skjut|stäng|öppna|tillaga|lös)'
    r'(?=[\s,.!?]|$)',
    caseSensitive: false,
  );

  // Opening on a preposition or conjunction means the line continues a
  // sentence; "Smör till stekning." opens on its ingredient and stays a row,
  // so its allergen is still tagged.
  static final _sentenceContinuation = RegExp(
    r'^(?:och|eller|med|samt|till|i|på|av|för|att|som|då|så|men|över|under|'
    r'tills|när|om|efter|innan|utan|sedan|därefter|dessutom)\s',
    caseSensitive: false,
  );

  /// A line that ends its sentence and carries no amount is method text a
  /// column break cut loose ("och peppar.", "med lite salt och svartpeppar."),
  /// never a row, however many ingredient words it holds. Before the first
  /// row it is the page's own prose and is left alone.
  bool _isSentenceTail(String line, {required bool rowsSeen}) {
    final text = line.trim();
    return rowsSeen &&
        _sentenceContinuation.hasMatch(text) &&
        text.endsWith('.') &&
        !text.contains(RegExp(r'\d')) &&
        text.split(_whitespace).length >= 3;
  }

  bool _opensMethod(String line) {
    final text = line.trim();
    if (!_imperativeOpening.hasMatch(text) || _isQuantityRow(text)) {
      return false;
    }
    return text.endsWith('.') || text.split(RegExp(r'\s+')).length >= 3;
  }

  /// Which of [lines] belong to the recipe (BUT-2455). After a heading that
  /// ends the recipe ("Kommentarer", "Fler recept") only rows [_isRowOfFood]
  /// accepts are read; after a box heading ("Näringsvärde", "Visste du att")
  /// the same holds until a step comes.
  /// Neither counts before an ingredient row and a step have been seen, so a
  /// nutrition box above the list stops nothing. An ingredient header, or a
  /// component heading over a quantity row, opens the recipe again: a second
  /// component, or a second recipe on the same page.
  ///
  /// A button or an ad ("Prenumerera", "Visa alla") can stand inside the
  /// recipe (BUT-2633).
  List<bool> _recipeLines(List<String> lines) {
    final inRecipe = List<bool>.filled(lines.length, true);
    var seenIngredient = false;
    var seenStep = false;
    RecipeTrailerKind? outside;
    // The lines since a button, while it is open whether the recipe goes on.
    List<int>? sinceButton;
    late final pageText = PageTextRows.find(lines);
    var inMethod = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      final opensIngredients =
          _isIngredientMarker(line) ||
          (_ingredientSubHeading(line) != null &&
              i + 1 < lines.length &&
              _isQuantityRow(lines[i + 1]));
      final isStep = _looksLikeStep(line);
      if (outside != null) {
        final button = HeadingWordLists.canStandInsideRecipe(line);
        final trailer = HeadingWordLists.recipeTrailerKind(line);
        if (!button && trailer == RecipeTrailerKind.end) {
          outside = RecipeTrailerKind.end;
          sinceButton = null;
        }
        final isRow = _isRowOfFood(line);
        final resumes =
            !button &&
            (opensIngredients ||
                (outside == RecipeTrailerKind.box && isStep) ||
                (sinceButton != null && (isRow || _isCookingStep(line))));
        if (!resumes) {
          inRecipe[i] =
              isRow ||
              (sinceButton != null &&
                  !inMethod &&
                  trailer == null &&
                  !pageText.contains(i) &&
                  (_isQuantityRow(line) || PageTextRows.namesFood(line)));
          if (trailer == null) sinceButton?.add(i);
          continue;
        }
        for (final held in sinceButton ?? const <int>[]) {
          inRecipe[held] = !pageText.contains(held);
        }
        sinceButton = null;
        outside = null;
      }
      if (seenIngredient && seenStep) {
        outside = HeadingWordLists.recipeTrailerKind(line);
        if (outside != null) {
          sinceButton = HeadingWordLists.canStandInsideRecipe(line) ? [] : null;
          inRecipe[i] = false;
          continue;
        }
      }
      if (opensIngredients) {
        inMethod = false;
      } else if (_opensMethodBlock(line)) {
        inMethod = true;
      }
      if (opensIngredients || _isQuantityRow(line)) seenIngredient = true;
      if (isStep) seenStep = true;
    }
    return inRecipe;
  }

  /// Food by its own form, and not the nutrition table's "18 g fett".
  bool _isRowOfFood(String line) =>
      !line.contains(RegExp(r'[.!?]$')) &&
      !(_nutrientAmount.hasMatch(line) && !_kitchenMeasure.hasMatch(line)) &&
      PageTextRows.opensWithAmountOfFood(line);

  /// "1 tsk salt" and "2 dl socker" stand in no nutrition table.
  static final _kitchenMeasure = RegExp(
    r'\d\s*(?:dl|msk|tsk|krm|kg|hg|st|nypa|nypor|påse|paket|pkt)\s',
    caseSensitive: false,
  );

  static final _nutrientAmount = RegExp(
    r'\s(?:kcal|kj|protein|fett|kolhydrater?|(?:kost)?fibr?er|salt|'
    r'socker|sockerarter|mättat fett)$',
    caseSensitive: false,
  );

  bool _opensMethodBlock(String line) =>
      _isMethodHeading(line) || _stepNumber.hasMatch(line);

  /// [RecipeSectionDetector.isInstructionHeader] finds its words anywhere on
  /// the line, and a heading is dropped. "2 ägg till steg 2" is a row.
  bool _isMethodHeading(String line, {bool inList = false}) =>
      RecipeSectionDetector.isInstructionHeader(line.toLowerCase()) &&
      (!breaksLines ||
          !PageTextRows.opensWithAmountOfFood(line) &&
              !(inList &&
                  !_opensOnMethodWord.hasMatch(line) &&
                  PageTextRows.namesFood(line)));

  static final _opensOnMethodWord = RegExp(
    r'^[^a-zåäö]*(?:så|gör|instru[ck]tion|tillredning|steg|method|directions)',
    caseSensitive: false,
  );

  /// Stricter than [_looksLikeStep]: "Ta del av våra erbjudanden" under a
  /// button opens on a verb too.
  bool _isCookingStep(String line) =>
      _opensMethodBlock(line) ||
      (IngredientRowJudge.opensOnVerb(line) &&
          RecipeSectionDetector.instructionScore(line) >= 2 &&
          (!_everydayVerb.hasMatch(line) ||
              line.contains(RegExp(r'\d')) ||
              PageTextRows.namesFood(line)));

  static final _everydayVerb = RegExp(
    r'^(?:ta|gör|låt|sätt|ställ|börja|lägg)(?=[\s,])',
    caseSensitive: false,
  );

  bool _isIngredientMarker(String line) {
    final lower = line.toLowerCase();
    return RecipeSectionDetector.isIngredientHeader(lower) ||
        HeadingWordLists.ingredientBlockMarkers.contains(
          lower.replaceFirst(RegExp(r'\s*:$'), ''),
        );
  }

  bool _looksLikeStep(String line) =>
      _opensMethodBlock(line) ||
      RecipeSectionDetector.instructionScore(line) >= 2;

  // One word of letters (a hyphen allowed inside), no digit, no colon: the
  // shape of both a quantity-less ingredient row ("ägg", "sojasås") and a
  // colon-less component heading ("Ostsås"). The two are told apart by
  // their surroundings, never by the word itself.
  static final _bareWord = RegExp(r'^[a-zåäöéA-ZÅÄÖÉ][a-zåäöéA-ZÅÄÖÉ-]*$');

  static final _bulletPrefix = RegExp(r'^[•\-\*]+\s*');

  /// A capitalised bare word opening a block, with a quantity-led row right
  /// under it ("Parmesanost" above "2 dl grädde"). Malin, 2026-10-06: that
  /// word is an ingredient, not a heading.
  bool _opensIngredientParagraph(
    List<String> lines,
    int i,
    List<bool> startsBlock,
  ) {
    if (!startsBlock[i] || i + 1 >= lines.length) return false;
    final line = lines[i].trim();
    if (!_bareWord.hasMatch(line)) return false;
    final first = line[0];
    if (first == first.toLowerCase()) return false;
    if (RecipeSectionDetector.looksLikeIngredient(line)) return false;
    return _isQuantityRow(lines[i + 1]);
  }

  /// Which [lines] stand as rows over a measured row in a list with no
  /// ingredient header ([PageTextRows.aboveFirstAmount]). Over each of them and
  /// not only the first: "1 tsk salt" can stand above "senap", "Zhoug" and
  /// "3 ägg".
  Set<int> _aboveFirstAmount(
    List<String> lines,
    String titleKey,
    List<bool> startsBlock,
  ) {
    final pageText = PageTextRows.find(lines);
    bool isPartHeading(String line) =>
        LineRoles.isPartHeading(line) || _isTillHeading(line);
    final measured = {
      for (var i = 0; i < lines.length; i++)
        if (_isMeasuredFood(lines[i])) i,
    };
    bool isTitle(int i) => _titleKey(lines[i]) == titleKey;
    final bareLists = measured.isEmpty
        ? _bareLists(lines, startsBlock)
        : const <({int start, int end})>[];
    return {
          for (final list in bareLists)
            for (var i = list.start; i < list.end; i++)
              // "Pasta" over a list that holds "pasta" is only the first.
              if (!isTitle(i) || i > list.start && _isBareListFood(lines[i])) i,
          for (final at in [
            ...measured,
            for (final list in bareLists) list.end,
          ])
            ...PageTextRows.aboveFirstAmount(
              lines,
              at,
              isTitle: isTitle,
              endsList: (i) =>
                  measured.contains(i) ||
                  _isIngredientMarker(lines[i]) ||
                  pageText.contains(i) ||
                  (_isAllCapsLabel(lines[i]) &&
                      !PageTextRows.isOnlyFood(lines[i])) ||
                  _metadataLabel.hasMatch(lines[i].trim()) ||
                  _byline.hasMatch(lines[i].trim()) ||
                  RecipeSectionDetector.isInstructionHeader(
                    lines[i].toLowerCase(),
                  ) ||
                  IngredientRowJudge.opensOnVerb(lines[i]),
              isPartHeading: isPartHeading,
            ),
        }
        .where(
          (i) => !NeverFoodRows.matches(lines[i]) && !isPartHeading(lines[i]),
        )
        .toSet();
  }

  /// The lists of bare names in a text that measures nothing and has no
  /// heading over its list: "senap", "lax", "honung" (BUT-2781). Each goes from
  /// its first line up to `end`, the line below it.
  ///
  /// Two rows of food under each other are a list, and so are three short names
  /// with no blank line between them when one of them is food. The word lists
  /// know little English, so three names right over a step are one too:
  /// "mustard", "salmon", "butter".
  List<({int start, int end})> _bareLists(
    List<String> lines,
    List<bool> startsBlock,
  ) {
    if (lines.any(_isIngredientMarker)) return const [];
    final isFood = [for (final line in lines) _isBareListFood(line)];
    bool isName(int i) =>
        isFood[i] ||
        _shortPhrase.hasMatch(lines[i].trim()) &&
            !_opensMethod(lines[i]) &&
            !RecipeSectionDetector.isInstructionHeader(
              lines[i].toLowerCase(),
            ) &&
            !IngredientRowJudge.opensOnVerb(lines[i]);
    // "Överbliven stek eller korv", where "stek" is no verb.
    bool couldBeRow(int i) =>
        lines[i].trim().split(_whitespace).length < 9 &&
        !_sentenceMark.hasMatch(lines[i].trim()) &&
        !IngredientRowJudge.opensOnVerb(lines[i]);
    bool isBetweenNames(int i) =>
        i + 1 < lines.length &&
        !startsBlock[i] &&
        !startsBlock[i + 1] &&
        isName(i + 1) &&
        couldBeRow(i);
    // The first row of a paragraph, below the title.
    bool opensBlockOver(int i) =>
        i > 1 &&
        !startsBlock[i] &&
        startsBlock[i - 1] &&
        couldBeRow(i - 1) &&
        !IngredientRowJudge.hasInnerVerb(lines[i - 1]);
    final lists = <({int start, int end})>[];
    final overStep = <({int start, int end})>[];
    var start = 0;
    for (var i = 0; i <= lines.length; i++) {
      final goesOn =
          i < lines.length &&
          (i > start && isBetweenNames(i) ||
              isName(i) &&
                  (i == start ||
                      !startsBlock[i] ||
                      isFood[i] && isFood[i - 1]));
      if (goesOn) continue;
      final foods = isFood.getRange(start, i).where((food) => food).length;
      if (foods > 1 || foods == 1 && i - start > 2) {
        lists.add((start: opensBlockOver(start) ? start - 1 : start, end: i));
      } else if (i - start > 2 &&
          i < lines.length &&
          (_sentenceMark.hasMatch(lines[i].trim()) ||
              RecipeSectionDetector.isInstructionHeader(
                lines[i].toLowerCase(),
              ))) {
        overStep.add((start: start, end: i));
      }
      start = i < lines.length && isName(i) ? i : i + 1;
    }
    return [...lists, ...overStep];
  }

  /// "Till såsen".
  static bool _isTillHeading(String line) {
    final lower = line.trim().toLowerCase();
    return lower.startsWith('till ') &&
        !lower.contains(': ') &&
        _isPartHeading(lower);
  }

  /// Whether the line at [i], which gave the title, is also a row: a text can
  /// lack a title, and then "senap" or "Kesella" in the list was picked.
  /// Only a row of food above it says so: "24 Hembakat" is a page's number.
  /// In a [bareList] the first of "Senap", "Lax", "Honung" is one too, while
  /// "Pannkakor" over "Ägg" and "Mjölk" is the dish.
  bool _isTitleInList(
    List<String> lines,
    int i, {
    required bool Function(int) bareList,
    Iterable<String> listRows = const [],
  }) =>
      _isBareListFood(lines[i]) &&
      (lines
              .take(i)
              .any(
                (l) =>
                    _isMeasuredFood(l) || PageTextRows.opensWithAmountOfFood(l),
              ) ||
          _opensInLowerCase.hasMatch(lines[i]) &&
              i + 1 < lines.length &&
              (_isQuantityRow(lines[i + 1]) || _isBareListFood(lines[i + 1])) ||
          i == 0 &&
              lines.length > 1 &&
              bareList(1) &&
              !_opensInLowerCase.hasMatch(lines[1]) &&
              (!CompositeFood.isNamedIn(_titleKey(lines[0])) ||
                  DishNameAllergens.addsOne(
                    lines[0].toLowerCase(),
                    listRows,
                  )) &&
              !lines.skip(1).any((l) => _titleKey(l) == _titleKey(lines[0])) ||
          i == 0 && _isFoodNoRowHas(lines));

  /// "Lax" over "smör" and "vitlök": one food alone is no name of a dish when
  /// the list below has the allergen nowhere, so it is the list's first row
  /// (BUT-2819). "Pannkakor" over its list is the dish.
  bool _isFoodNoRowHas(List<String> lines) {
    final title = _titleKey(lines[0]);
    final below = lines.skip(1);
    if (CompositeFood.isNamedIn(title) ||
        below.any((l) => _titleKey(l) == title)) {
      return false;
    }
    final rows = below
        .where((l) => _isMeasuredFood(l) || _isBareListFood(l))
        .toList();
    return rows.isNotEmpty &&
        DishNameAllergens.addsOne(lines[0].toLowerCase(), rows);
  }

  /// Whether [line] is a bare food name in Swedish ([BareFoodRow]) or English,
  /// so a titleless English list keeps its first row too (BUT-2781). Whole
  /// names only: "Salmon bake" and "Pancakes" stay titles.
  static bool _isBareListFood(String line) {
    if (BareFoodRow.matches(line)) return true;
    final text = line
        .trim()
        .toLowerCase()
        .replaceFirst(_bulletPrefix, '')
        .replaceFirst(_trailingPunctuation, '')
        .trim();
    if (text.isEmpty || IngredientRowJudge.opensOnVerb(text)) return false;
    return englishIngredientNames.containsKey(text) ||
        _extraBareFoods.contains(text);
  }

  static final _trailingPunctuation = RegExp(r'(?<![.,;!*])[.,;!*]+$');
  static final _bareLead = RegExp(
    r'^(?:lite|litet|några|gärna|ev\.?|eventuellt|'
    r'en\s+(?:nypa|näve|skvätt|klick)|'
    r'(?:a\s+)?(?:little|pinch\s+of|handful\s+of|splash\s+of|dash\s+of)|'
    r'some|optional)\s+',
    caseSensitive: false,
    unicode: true,
  );
  static final _bareTail = RegExp(
    r'(?:,?\s+(?:to\s+taste|for\s+(?:serving|garnish)|optional))$',
    caseSensitive: false,
  );

  static bool _isBareRowBelowMethod(String line) {
    if (_isBareListFood(line)) return true;
    final stripped = line
        .trim()
        .replaceFirst(_bulletPrefix, '')
        .replaceFirst(_bareLead, '')
        .replaceFirst(_bareTail, '')
        .trim();
    return stripped != line.trim() && _isBareListFood(stripped);
  }

  static const _extraBareFoods = {
    'wheat',
    'wheat flour',
    'barley',
    'rye',
    'oat',
    'oats',
    'spelt',
    'bread',
    'noodle',
    'noodles',
    'baguette',
    'baguettes',
    'ciabatta',
    'ciabattas',
    'croissant',
    'croissants',
    'fish',
    'fish sauce',
    'trout',
    'eel',
    'plaice',
    'perch',
    'anchovy',
    'anchovies',
    'sardine',
    'sardines',
    'mackerel',
    'prawn',
    'prawns',
    'shrimp',
    'shrimps',
    'crab',
    'crabs',
    'crab sauce',
    'lobster',
    'lobsters',
    'mussel',
    'mussels',
    'oyster',
    'oysters',
    'oyster sauce',
    'clam',
    'clams',
    'squid',
    'octopus',
    'scallop',
    'scallops',
    'peanut',
    'peanuts',
    'peanut butter',
    'peanut sauce',
    'jordnötssås',
    'krabbsås',
    'sesamsås',
    'walnut',
    'walnuts',
    'hazelnut',
    'hazelnuts',
    'almond',
    'almonds',
    'cashew',
    'cashews',
    'pistachio',
    'pistachios',
    'pecan',
    'pecans',
    'sesame',
    'tahini',
    'soy',
    'soya',
    'soy milk',
    'tofu',
    'miso',
    'tempeh',
    'lupin',
    'celeriac',
    'salt',
    'pepper',
    'sugar',
    'oil',
    'parmesan',
    'mozzarella',
    'cheddar',
    'feta',
    'halloumi',
    'ricotta',
    'mascarpone',
    'yoghurt',
    'mayo',
    'dijon',
    'buttermilk',
    'egg white',
    'egg whites',
    'egg yolk',
    'egg yolks',
  };

  /// "2 dl yoghurt", "3 ägg", and not the numbered step "2 Stek fisken".
  bool _isMeasuredFood(String line) =>
      _isRowOfFood(line) &&
      (IngredientRowJudge.judge(line) == RowVerdict.ingredient ||
          PageTextRows.countsFood(line));

  /// Whether the heading at [i], below the method, opens the list of a new
  /// part: a measured row of food stands right under it.
  bool _opensListBelowMethod(List<String> lines, int i) {
    final line = lines[i].trim();
    return i + 1 < lines.length &&
        _isMeasuredFood(lines[i + 1]) &&
        (_ingredientSubHeading(line) != null ||
            (RecipeSectionDetector.isSectionHeader(line) &&
                !RecipeSectionDetector.isInstructionSectionHeader(line)));
  }

  /// Whether the line at [i], right below a step or another such row, is an
  /// ingredient and not more of the method: it counts food or is only food,
  /// and the line under it does not go on with the sentence.
  bool _isRowBelowMethod(
    List<String> lines,
    int i,
    List<bool> startsBlock, {
    required bool Function(String) isRow,
  }) {
    final line = lines[i].trim();
    if (RecipeSectionDetector.isSectionHeader(line) || !isRow(line)) {
      return false;
    }
    if (i + 1 >= lines.length || startsBlock[i + 1]) return true;
    final next = lines[i + 1].trim();
    return isRow(next) || !_opensInLowerCase.hasMatch(next);
  }

  static final _opensInLowerCase = RegExp(r'^[a-zåäöéü]');

  static bool _isOnlyFoodRow(String line) =>
      PageTextRows.isOnlyFood(line) || PageTextRows.countsFood(line);

  /// Food by its words or its amount, where a heading already said that a list
  /// stands here: "Riven ost", "Rostade hasselnötter.", "3 ägg".
  bool _isFoodRow(String line) {
    final text = line.trim();
    if (_isOnlyFoodRow(text) || _isMeasuredFood(text)) return true;
    return !IngredientRowJudge.opensOnVerb(text) &&
        !_isMethodLine(text.replaceFirst(RegExp(r'\.$'), '')) &&
        !IngredientRowJudge.hasInnerVerb(text) &&
        text.split(_whitespace).length <= (text.endsWith('.') ? 3 : 5) &&
        PageTextRows.namesFood(text);
  }

  /// A row the shorter rules take for a sentence or find too long
  /// (BUT-2699): "blandade nötter som hasselnötter och mandel som du hackar
  /// själv". Under "Ingredienser" it is enough that the line names food and
  /// does not open or end as a step. A photo puts the method's lines among the
  /// rows, so there only a line that would be left out is taken.
  bool _isWordyRow(
    String line,
    RowVerdict verdict, {
    required bool underHeading,
    required bool afterRow,
    required bool rowBelow,
    required bool photoPage,
  }) {
    final fits = RecipeSectionDetector.isValidIngredient(line);
    if (verdict == RowVerdict.ingredient || fits && photoPage) return false;
    if (PageTextRows.isLongRow(line)) return true;
    if (IngredientRowJudge.opensOnVerb(line)) return false;
    if (BareFoodRow.opensOnFood(line)) return underHeading || afterRow;
    if (fits && verdict != RowVerdict.step) return false;
    return (underHeading || afterRow && rowBelow) &&
        !_sentenceMark.hasMatch(line) &&
        PageTextRows.namesFood(line) &&
        (underHeading && !fits ||
            !IngredientRowJudge.hasInnerVerb(BareFoodRow.opening(line)));
  }

  static final _sentenceMark = RegExp(r'[.!?]$');

  /// Food right under another row, in a list with no heading over it:
  /// "Crème fraîche", "1-2 räkor", "Garnering: räkor". Below a blank line
  /// "Ostsås" can be a heading, so there only a [BareFoodRow] counts.
  bool _isFoodInList(String line, bool startsBlock) =>
      BareFoodRow.matches(line) ||
      (!startsBlock &&
          !_saidToReader.hasMatch(line) &&
          _isFoodRow(line) &&
          PageTextRows.namesFood(line.split(_purpose).first));

  // "Passar till fisk", "Byt mjölet", "Glutenfritt?".
  static final _saidToReader = RegExp(
    r'^(?:passar|byt|prova|pröva|testa)\s|\?$',
    caseSensitive: false,
  );
  static final _purpose = RegExp(r'\s(?:till|för)\s');

  /// Below a step that ended the list again, a full stop is a step's.
  bool _isFoodRowAfterPart(String line) =>
      _isOnlyFoodRow(line) || (!line.trim().endsWith('.') && _isFoodRow(line));

  /// A row over the method that no shorter rule knows, in a list with no
  /// heading over it: "1 Tbsp red wine vinegar", "Bread for dunking". Not taken
  /// here it becomes the description, and its allergens go unread. The word
  /// lists know little English, so the form of the line is enough too.
  bool _isRowOverMethod(
    String line, {
    required bool afterRow,
    required bool rowBelow,
  }) {
    if (_sentenceMark.hasMatch(line) ||
        _saidToReader.hasMatch(line) ||
        _isTillHeading(line) ||
        _englishStep.hasMatch(line.replaceFirst(_itemMark, '')) ||
        IngredientRowJudge.opensOnVerb(line) ||
        IngredientRowJudge.hasInnerVerb(line)) {
      return false;
    }
    final counts =
        _leadingQuantity.hasMatch(line.replaceFirst(_bulletPrefix, '')) &&
        (!_opensOnTime.hasMatch(line) || PageTextRows.namesFood(line)) &&
        // "4 portionsbitar lax" counts portions of food.
        (!_yieldLabel.hasMatch(line) || PageTextRows.namesFood(line));
    if (counts) return afterRow || rowBelow;
    return afterRow &&
        (rowBelow || _rowRemark.hasMatch(line) || PageTextRows.namesFood(line));
  }

  /// "grovt hackade valnötter" under "1 päron", and "Mandelmassa, vispgrädde"
  /// under "Fyllning till semlorna", in a list that stands below the method.
  /// Read as a step it is never read for allergens.
  bool _isFoodBelowMethod(List<String> lines, int i, int? lastRow) {
    final line = lines[i].trim();
    var above = i - 1;
    while (above >= 0 && lines[above].trim().isEmpty) {
      above--;
    }
    if (IngredientBlock.isFoodsAfterPart(
      line,
      above: above < 0 ? null : lines[above],
    )) {
      return true;
    }
    final below = lines.skip(i + 1).where((l) => l.trim().isNotEmpty);
    return (lastRow != null && lastRow == above ||
            PageTextRows.opensWithAmountOfFood(line) &&
                below.isNotEmpty &&
                PageTextRows.namesFood(below.first) &&
                !_isMethodLine(below.first) ||
            below.isNotEmpty &&
                PageTextRows.opensWithAmountOfFood(below.first) &&
                !_isMethodLine(below.first)) &&
        PageTextRows.namesFood(line) &&
        !_sentenceMark.hasMatch(line) &&
        !_isTillHeading(line) &&
        !_yieldLabel.hasMatch(line) &&
        !_isMethodLine(line) &&
        !_englishStep.hasMatch(line.replaceFirst(_itemMark, '')) &&
        !IngredientRowJudge.opensOnVerb(line) &&
        // "1 päron, gärna conference" has a word that sentences use.
        !IngredientRowJudge.hasInnerVerb(
          PageTextRows.opensWithAmountOfFood(line)
              ? line.split(',').first
              : line,
        );
  }

  static final _itemMark = RegExp(r'^(?:[•\-*]+|\d{1,2}[.)])\s*');

  static final _opensOnTime = RegExp(
    r'^(?:ca\.?\s+)?\d+(?:\s*[-–]\s*\d+)?\s*'
    r'(?:min|minut|minuter|minutes?|mins|timm(?:e|ar)|tim|hours?|hrs?)\b',
    caseSensitive: false,
  );

  static final _englishStep = RegExp(
    // Not "brown", "toast" or "top": "Brown sugar, for sprinkling" is a row.
    r'^(?:add|bake|beat|boil|bring|chop|combine|cook|cover|cut|drain|fold|fry|'
    r'heat|in (?:a|the)|knead|let|mash|melt|mix|peel|place|pour|preheat|put|'
    r'remove|saute|sauté|serve|simmer|slice|spread|sprinkle|stir|toss|'
    r'transfer|turn|whisk|once|when|while|meanwhile,?|'
    // "Roast beef" is a row.
    r'(?:grill|rinse|roast|season)\s+(?:both|for|in|on|the|until|with))\s',
    caseSensitive: false,
  );

  static final _rowRemark = RegExp(
    r'\b(?:to taste|as needed|optional|for (?:\w+ing|garnish)|'
    r'efter smak|valfritt)\b|\((?:see )?notes?\b',
    caseSensitive: false,
  );

  /// A step, the rest of a sentence, or a wish to the reader.
  bool _isMethodLine(String line) {
    final text = line.trim();
    return IngredientRowJudge.opensOnVerb(text) ||
        text.endsWith('.') ||
        text.endsWith('!') ||
        _sentenceContinuation.hasMatch(text) ||
        _greeting.hasMatch(text);
  }

  static final _greeting = RegExp(
    r'^(?:smaklig|njut|lycka till|hoppas|varsågod|väl bekomme)(?![a-zåäö])',
    caseSensitive: false,
  );

  /// "(Ål)" is a row of its own and not a remark on one, and the line parser
  /// drops every parenthesis.
  static String _withoutOuterParentheses(String line) {
    final inner = _allInParentheses.firstMatch(line)?.group(1);
    return inner != null && PageTextRows.isOnlyFood(inner) ? inner : line;
  }

  static final _allInParentheses = RegExp(r'^\(([^()]+)\)$');

  int _rowsAbove(List<String> lines, int i) =>
      lines.take(i).where(_isQuantityRow).length;

  /// A row with a measured row right above and right below it: the writer's
  /// own list, so its name is not a fragment of something else.
  bool _betweenQuantityRows(List<String> lines, int i) =>
      i > 0 &&
      i + 1 < lines.length &&
      _isQuantityRow(lines[i - 1]) &&
      _isQuantityRow(lines[i + 1]);

  /// A row that opens with a count or amount ("12 lasagneplattor",
  /// "1 rund formfranska", "- 2 tomater"), whether or not a unit follows.
  /// Yield labels ("4 portioner") are not rows, and a sentence that happens
  /// to start with a number ("12 nya recept i veckan") is kept out by its
  /// word count, length and full stop.
  bool _isQuantityRow(String line) {
    final t = line.trim().replaceFirst(_bulletPrefix, '');
    return t.length <= 60 &&
        !t.endsWith('.') &&
        t.split(RegExp(r'\s+')).length <= 4 &&
        _leadingQuantity.hasMatch(t) &&
        !_yieldLabel.hasMatch(t);
  }

  // Up to three words of letters and nothing else: "ägg", "riven ost",
  // "rostade solroskärnor", "salt och peppar".
  static final _shortPhrase = RegExp(
    r'^[a-zåäöéA-ZÅÄÖÉ-]+(?:\s+[a-zåäöéA-ZÅÄÖÉ-]+){0,2}$',
  );

  /// A quantity-less row continuing an ingredient block in a recipe with no
  /// "Ingredienser" marker: the previous classified line was part of the
  /// list, and this one is a short phrase that is neither a block-opening
  /// capitalised word nor a "Till …" group label.
  bool _isBareRowInIngredientBlock(
    String line,
    bool startsBlock,
    bool afterIngredientRow,
  ) {
    if (!afterIngredientRow) return false;
    final t = line.trim();
    if (t.length > 30 || !_shortPhrase.hasMatch(t)) return false;
    if (t.toLowerCase().startsWith('till ')) return false;
    return !startsBlock || t[0] == t[0].toLowerCase() || BareFoodRow.matches(t);
  }

  // "Av Lisa Andersson | 12 mars 2024", "Recept: Maria Lind", "Foto: Johan
  // Berg". Only the description skips these: an ingredient or step line is
  // never matched against it.
  static final _byline = RegExp(
    r'^(?:[Aa]v|[Rr]ecept|[Tt]ext|[Ff]oto|[Bb]ild)\s*:?\s+[A-ZÅÄÖ][a-zåäöé]+(?:\s+[A-ZÅÄÖ][a-zåäöé]+)+\s*(?:[|·,–-].*)?$',
  );

  // "30 min" alone, or the ": 30 min" the splitter leaves of "Tillagning:
  // 30 min".
  static final _bareTimeLine = RegExp(
    r'^[:\s]*(?:ca\.?\s*)?(?:\d+\s*[-–]\s*)?\d+\s*(?:min|timm|tim)\w*\.?$',
    caseSensitive: false,
  );

  // A recipe card's field name on a line of its own ("Tillagningstid").
  static final _metadataLabel = RegExp(
    r'^(?:recept|tid|total tid|tillagningstid|förberedelsetid|portioner|'
    r'svårighetsgrad)\s*:?$',
    caseSensitive: false,
  );

  /// Page text that is never the recipe's description: a section label, an
  /// account name, a yield or time line, a byline.
  bool _isPageMetadata(String line) =>
      _isAllCapsLabel(line) ||
      _metadataLabel.hasMatch(line.trim()) ||
      HeadingWordLists.looksLikeHandle(line) ||
      _yieldLabel.hasMatch(line) ||
      isYieldLine(line) ||
      _timeMetadataLine.hasMatch(line) ||
      _bareTimeLine.hasMatch(line) ||
      _byline.hasMatch(line);

  /// Extract ingredients using measurement-first approach, each tagged with
  /// the index in [lines] it was read from.
  List<_IngredientRow> _extractIngredientsByMeasurement(List<String> lines) {
    final ingredients = <_IngredientRow>[];

    final measurementPattern = RegExp(
      r'(\d+(?:[,\.]\d+)?(?:\s*[-–]\s*\d+(?:[,\.]\d+)?)?)\s*'
      r'(dl|cl|ml|msk|tsk|krm|g|kg|hg|st|burk|pkt|påse|bit|skiva|klyfta)\s+'
      r'([a-zåäöA-ZÅÄÖ][a-zåäöéèüA-ZÅÄÖÉ\s\-]{1,40})',
      caseSensitive: false,
    );

    // Process LINE BY LINE (not over the whole blob) so we can:
    //   1. OCR-correct each line — this stage matches a UNIT ALLOWLIST, so a
    //      misread unit ("8 di" → "8 dl") would make the ingredient invisible
    //      (corpus: Grötbas lost "8 di dinkelflingor"/"8 di rågflingor").
    //   2. SKIP instruction lines — their embedded measurement ("Blanda 1 dl
    //      grötbas per portion med 2 1/2 dl vatten") is not an ingredient.
    //      Correcting the unit un-blocks those too, so without this skip the
    //      fix above would just trade missed ingredients for hallucinated ones.
    for (var i = 0; i < lines.length; i++) {
      final line = OcrErrorCorrector.correctLine(lines[i].trim());
      if (line.isEmpty) continue;
      if (RecipeSectionDetector.instructionScore(line) >= 2) continue;

      for (final match in measurementPattern.allMatches(line)) {
        final quantity = match.group(1)!.replaceAll(RegExp(r'\s'), '');
        final unit = match.group(2);
        final name = _cleanIngredientName(match.group(3)!.trim());
        if (name.isNotEmpty) {
          ingredients.add(_IngredientRow(i, '$quantity $unit $name'));
        }
      }
    }

    return ingredients;
  }

  /// Clean ingredient name by removing trailing instruction fragments
  String _cleanIngredientName(String name) {
    name = name.replaceAll(RegExp(r'\d+$'), '').trim();

    final instructionCutoff = RegExp(
      r'\s*(att\s+|gör\s+så|för\s+att|till\s+att|sedan\s+|sen\s+|'
      r'stek|koka|blanda|rör|häll|lägg|skär|servera|värm|vispa|grädda|fräs|'
      r'pensla|strö|toppa|garnera|tillsätt|smält|lös\s+upp|'
      r'degen|smeten|såsen|blandningen)',
      caseSensitive: false,
    );

    final cutoffMatch = instructionCutoff.firstMatch(name);
    if (cutoffMatch != null && cutoffMatch.start > 2) {
      name = name.substring(0, cutoffMatch.start).trim();
    }

    final trailingActions = RegExp(
      r'\s+(stek|koka|blanda|och\s+\w+|i\s+\w+|på\s+\w+|med\s+\w+)$',
      caseSensitive: false,
    );
    name = name.replaceAll(trailingActions, '').trim();
    name = name.replaceAll(RegExp(r'[,\.]+$'), '').trim();

    if (name.length > 25) {
      final spaceIdx = name.lastIndexOf(' ', 25);
      if (spaceIdx > 5) {
        name = name.substring(0, spaceIdx).trim();
      }
    }

    return name;
  }

  /// [text] is the preprocessed body used for ingredient/instruction parsing.
  /// [titleSource] is the pre-preprocess text used ONLY for the title, so the
  /// ingredient/instruction splitters can't truncate a compound title.
  /// [listed] is what [RunOnRecipeText] found in a list it broke into lines,
  /// [over] what stood over that list, [refused] the sentences there whose food
  /// is no row, [uncut] the rows the text gives without
  /// it.
  Future<({Recipe recipe, List<ParseConfidence>? confidences, bool isWhole})?>
  _parseTextToRecipe(
    String text,
    String titleSource, {
    List<String> listed = const [],
    List<String> over = const [],
    List<String> refused = const [],
    List<String> uncut = const [],
    double? rating,
    bool photoPage = false,
    String? givenTitle,
    bool post = false,
  }) async {
    // Blank lines are dropped from `lines`, but WHERE they were is kept: a
    // line that opens a block after a blank is how a colon-less heading
    // ("Ostsås", "Montering") tells itself apart from a quantity-less
    // ingredient row inside a block.
    final pageLines = <String>[];
    final pageStartsBlock = <bool>[];
    var afterBlank = true;
    for (final raw in withoutMakesLines(text).split('\n')) {
      if (raw.trim().isEmpty) {
        afterBlank = true;
        continue;
      }
      for (final row in _inlineRows(raw)) {
        pageLines.add(row);
        pageStartsBlock.add(afterBlank);
        afterBlank = false;
      }
    }

    // Only ingredients and steps are read from the recipe's own lines.
    // Portions, time and meal type still read the whole page.
    final inRecipe = _recipeLines(pageLines);
    final lines = [
      for (var i = 0; i < pageLines.length; i++)
        if (inRecipe[i]) pageLines[i],
    ];
    final startsBlock = [
      for (var i = 0; i < pageLines.length; i++)
        if (inRecipe[i]) pageStartsBlock[i],
    ];

    if (lines.isEmpty) return null;

    final titleText = withoutMakesLines(titleSource);
    final titleLines = titleText
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .toList();

    String recipeName = '';
    String description = '';
    final List<String> instructions = [];

    // STAGE 1: MEASUREMENT-FIRST INGREDIENT EXTRACTION
    final ingredients = _extractIngredientsByMeasurement(lines);

    // STAGE 2: EXTRACT TITLE (from titleSource — the un-mangled original)
    recipeName =
        givenTitle ??
        RecipeTitlePicker.cleanedTitle(
          _extractTitleFromText(titleText, photoPage: photoPage),
        );
    // A heading claimed as a last-resort title still groups the rows under
    // it, so STAGE 3 must not consume its line as the title. A title from
    // outside the text takes no line of it either.
    var titleIsAlsoGroup = givenTitle != null;

    if (recipeName.isEmpty && givenTitle == null) {
      // BUT-1754: the first sub-group heading skipped below, claimed as the
      // title only when nothing else qualifies — "Deg" beats no title at all.
      String? skippedSubHeading;
      for (int i = 0; i < titleLines.length && i < 3; i++) {
        final line = titleLines[i].trim();
        final lowerLine = line.toLowerCase();

        if (line.isEmpty || RecipeSectionDetector.isGarbage(line)) continue;
        if (HeadingWordLists.looksLikeHandle(line)) continue;
        if (photoPage && RecipeTitlePicker.isSentencePiece(line)) continue;
        if (RecipeSectionDetector.isIngredientHeader(lowerLine) ||
            RecipeSectionDetector.isInstructionHeader(lowerLine)) {
          break;
        }
        if (RecipeSectionDetector.looksLikeIngredient(line)) break;
        // Skip a sub-group heading ("Deg:") so it flows to STAGE 3 and is
        // captured as a section. Needed because
        // isSectionHeader ignores it, so without this skip a headerless
        // caption whose real title was rejected above would accept "Deg:" as
        // the title at the guard below.
        final subHeading = _ingredientSubHeading(line);
        if (subHeading != null) {
          skippedSubHeading ??= subHeading;
          continue;
        }
        // BUT-1727: the gluten carve-out makes "Råg:" stop being a sub-heading,
        // but it is an INGREDIENT row — never the recipe title. Skip it here
        // too, so refusing the heading can't promote it to a title.
        if (_colonIngredient(line) != null) continue;

        if (line.length > 2 &&
            line.length < 100 &&
            !RecipeSectionDetector.isSectionHeader(line) &&
            !_looksLikeYieldOrMeasurement(line)) {
          final cleaned = RecipeTitlePicker.cleanedTitle(line);
          if (cleaned.isEmpty) continue;
          recipeName = cleaned;
          break;
        }
      }
      if (recipeName.isEmpty && skippedSubHeading != null) {
        recipeName = skippedSubHeading;
        titleIsAlsoGroup = true;
      }
    }

    final readsAsRecipe =
        lines
            .where(
              (l) =>
                  _isQuantityRow(l) ||
                  IngredientRowJudge.judge(l) == RowVerdict.ingredient,
            )
            .length >=
        3;

    // STAGE 3: LINE-BY-LINE CLASSIFICATION WITH SCORING
    bool inIngredients = false;
    bool inInstructions = false;
    final seenIngredientSections = <String>{};

    // Current ingredient sub-group heading ("Deg", "Fyllning"), stamped on
    // each row taken under it. Heading text lives ONLY here / on the
    // structured entry, never in the flat `ingredients` list that allergen
    // tagging reads (safety invariant).
    String? currentSection;

    // The heading with no colon the rows stand under: a row under it is not a
    // repeat of the same row above it.
    String? part;

    // The heading the user sees over the rows, with a colon or without. Kept
    // apart from [currentSection] and [part], which decide what is a repeat, so
    // that showing a heading never changes which rows are kept.
    String? shown;
    // A heading with no colon, until the rules below have had their say about
    // its line.
    ({int line, String text})? openHeading;

    // One row per source line, so a line is never counted twice. The
    // whole-line reading replaces what STAGE 1's pattern cut out of it,
    // unless that was the same ingredient: STAGE 1 keeps a written range
    // ("0,5-1 dl") that the line parser's preprocessing narrows.
    void takeIngredient(
      int line,
      String text, {
      bool rescued = false,
      bool vouched = false,
    }) {
      final measured = [
        for (final r in ingredients)
          if (r.line == line) r,
      ];
      if (measured.length == 1 &&
          _extractIngredientNameOnly(measured.single.text.toLowerCase()) ==
              _extractIngredientNameOnly(text.toLowerCase().trim())) {
        ingredients[ingredients.indexOf(measured.single)] = _IngredientRow(
          line,
          measured.single.text,
          section: currentSection,
          part: part,
          shown: shown,
          listed: true,
        );
        return;
      }
      ingredients
        ..removeWhere((r) => r.line == line)
        ..add(
          _IngredientRow(
            line,
            text,
            section: currentSection,
            part: part,
            shown: shown,
            listed: true,
            rescued: rescued,
            vouched: vouched,
          ),
        );
    }

    // The title now comes from the un-mangled `titleSource`, but the body still
    // carries the preprocessed title — possibly split into fragments
    // ("Köttbullar med grädd" + "sås"). Consume those leading fragments so they
    // don't leak into the description/ingredients: while no real content has
    // been seen, skip lines that keep spelling out the title (letters/digits
    // only, case- and whitespace-insensitive). Bounded to the top, so it can
    // never eat a mid-recipe ingredient that merely echoes a title word.
    final titleKey = _titleKey(recipeName);
    final titleBuffer = StringBuffer();
    bool titleConsumed = titleKey.isEmpty || titleIsAlsoGroup;
    var titleLineSeen = false;

    // Whether the last classified line belonged to the ingredient list (a
    // row, a heading over rows, or the "Ingredienser" marker). A bare word
    // right after one is a row whose quantity the writer left out, not a
    // heading and not noise.
    bool afterIngredientRow = false;
    // Step-like prose above the first ingredient row or step marker is held
    // back: the page's intro if a list follows it, the steps if none does.
    bool listStarted = false;
    final introLines = <String>[];
    final passedTips = <int>[];
    final stepLines = <String>{};
    final aboveFirstAmount = _aboveFirstAmount(lines, titleKey, startsBlock);
    final postRows = post
        ? PostIngredientBlock.rowsOf(lines, startsBlock)
        : const <int>{};
    // The last line taken as a row right below the method.
    int? rowBelowMethod;
    // "Rör om." is a step too short to be kept, and rows can follow it.
    var shortStep = false;
    var listReopened = false;
    var partBelowMethod = false;
    void takeStep(int at, String line, String instruction) {
      // "Spara 1 dl pastavatten" adds nothing to buy. Another food in a step
      // ("Toppa med 50 g parmesan") may be written nowhere else and stays.
      ingredients.removeWhere(
        (r) => r.line == at && _cookingWater.hasMatch(r.text),
      );
      instructions.add(instruction);
      stepLines.add(line);
      // A heading over the ingredient rows does not reach past the method.
      currentSection = null;
      shown = null;
    }

    for (int i = 0; i < lines.length; i++) {
      final line = _withoutOuterParentheses(lines[i].trim());
      final lowerLine = line.toLowerCase();
      listStarted |= inIngredients || inInstructions || afterIngredientRow;

      if (openHeading case final heading?) {
        openHeading = null;
        // A line kept as a row has set its heading already, if it is one.
        if (!ingredients.any((r) => r.line == heading.line)) {
          shown = inInstructions || stepLines.contains(heading.text)
              ? null
              : _withoutEndDot(heading.text);
        }
      }

      if (line.isEmpty) continue;
      // The post repeats the title it was given above its text.
      if (givenTitle != null && i == 0 && _titleKey(line) == titleKey) {
        continue;
      }
      final isRowInBareList = titleLineSeen && aboveFirstAmount.contains(i);
      if (!titleIsAlsoGroup && line == recipeName && !isRowInBareList) {
        titleLineSeen = true;
        if (givenTitle == null &&
            _isTitleInList(
              lines,
              i,
              bareList: (at) =>
                  !startsBlock[at] &&
                  aboveFirstAmount.contains(at) &&
                  !lines.any(_isMeasuredFood),
              listRows: [
                for (var k = i + 1; k < lines.length; k++)
                  if (aboveFirstAmount.contains(k)) lines[k],
              ],
            )) {
          final ingredient = _parseIngredientLine(line);
          if (ingredient != null) {
            takeIngredient(i, ingredient, vouched: true);
            afterIngredientRow = true;
          }
        }
        continue;
      }
      // The title line in its colon form, until the title line has been
      // seen: a later "Pannkakor:" under the title "Pannkakor" is a real
      // group heading.
      if (!titleIsAlsoGroup && !titleLineSeen && line == '$recipeName:') {
        titleLineSeen = true;
        continue;
      }

      // "Pasta" right under "Pasta pesto" is the first row.
      if (!titleConsumed && !isRowInBareList) {
        final lineKey = _titleKey(line);
        if (lineKey.isEmpty) continue; // punctuation-only leftover (":", ".")
        final candidate = titleBuffer.toString() + lineKey;
        if (titleKey == candidate || titleKey.startsWith(candidate)) {
          titleBuffer.write(lineKey);
          if (titleBuffer.toString() == titleKey) {
            titleConsumed = true;
            titleLineSeen = true;
          }
          continue;
        }
        titleConsumed = true; // first non-title line — fall through to parse it
      }

      // "Servera:" can introduce a group. A bare final "Servera" after
      // cooking directions is the direction itself.
      if ((inInstructions || instructions.isNotEmpty) &&
          i == lines.length - 1 &&
          (lowerLine == 'servera' || lowerLine == 'serve')) {
        takeStep(i, line, _parseInstructionLine(line)!);
        continue;
      }

      // Check section headers BEFORE isGarbage. The garbage detector
      // filters short section-header-like strings ("Steg", "Instruktion")
      // as orphan fragments, but that also catches legitimate
      // "Instructions:" / "Ingredients:" markers. Consuming them as
      // section flips first preserves the inIngredients / inInstructions
      // state machine that the rest of the loop depends on.
      if (RecipeSectionDetector.isIngredientHeader(lowerLine)) {
        inIngredients = true;
        inInstructions = false;
        listReopened = false;
        afterIngredientRow = true;
        // A fresh ingredient block ("Ingredienser:") clears any sub-group
        // carried over from an earlier block.
        currentSection = null;
        shown = null;
        part = null;
        continue;
      }

      if (_isMethodHeading(line, inList: inIngredients)) {
        inIngredients = false;
        inInstructions = true;
        listReopened = false;
        partBelowMethod = false;
        afterIngredientRow = false;
        continue;
      }

      // A block marker the header checks above do not catch ("Så gör du:",
      // "Detta behövs:", "Så här gör du") switches block instead of becoming
      // a component group or a row.
      if (!inInstructions &&
          LineRoles.of(line).kind == LineRoleKind.blockMarker) {
        final marker = lowerLine.endsWith(':')
            ? lowerLine.substring(0, lowerLine.length - 1).trim()
            : lowerLine;
        final ingredientSide = HeadingWordLists.ingredientBlockMarkers.contains(
          marker,
        );
        inIngredients = ingredientSide;
        inInstructions = !ingredientSide;
        listReopened = false;
        if (!ingredientSide) partBelowMethod = false;
        afterIngredientRow = ingredientSide;
        currentSection = null;
        shown = null;
        part = null;
        continue;
      }

      // Capture an ingredient sub-group heading ("Deg:", "Fyllning:") so
      // pasted-caption imports keep the same grouping the LLM/OCR tiers
      // produce. Gated on !inInstructions (not inIngredients) because captions
      // routinely omit the top-level "Ingredienser:" marker and jump straight
      // to "Deg:". Stored only in currentSection (stamped onto the structured
      // entries below) — the heading line is dropped here via `continue`, so it
      // never reaches the flat `ingredients` list that allergen tagging reads.
      if (!inInstructions) {
        final subHeading = _ingredientSubHeading(line);
        if (subHeading != null) {
          currentSection = subHeading;
          shown = subHeading;
          part = null;
          afterIngredientRow = true;
          continue;
        }

        // BUT-1727: the carve-out's other half — keep the refused gluten line
        // as an ingredient instead of letting the garbage/orphan-fragment
        // filters below swallow it. Guessing "ingredient" only adds a noisy
        // row; guessing "heading" loses the gluten from the tagging input.
        final colonIngredient = _colonIngredient(line);
        if (colonIngredient != null) {
          takeIngredient(i, colonIngredient, rescued: true);
          afterIngredientRow = true;
          continue;
        }
      }

      if (_isPartHeading(lowerLine)) {
        part = _withoutEndDot(lowerLine);
        if (_groupsRowsBelow(lines, i)) {
          openHeading = (line: i, text: line);
          // "Kolasås" over "2 dl socker" stays a row (BUT-2242) and is the
          // heading as well: the recipe form has no way to end a group, so the
          // rows below would otherwise stand under the heading above.
          if (_startsNewPart(lines, i)) shown = _withoutEndDot(line);
        }
      }

      if (!inInstructions && ListTip.goingOn(line) != null) passedTips.add(i);

      if (aboveFirstAmount.contains(i) || postRows.contains(i)) {
        final ingredient = _parseIngredientLine(line, post: post);
        if (ingredient != null) {
          takeIngredient(
            i,
            ingredient,
            vouched: true,
            rescued:
                postRows.contains(i) ||
                BareFoodRow.matches(line) ||
                BareFoodRow.opensOnFood(line),
          );
          afterIngredientRow = true;
          if (inInstructions) rowBelowMethod = i;
          continue;
        }
      }

      // Rows below the method (BUT-2636).
      if (!inIngredients &&
          (instructions.isNotEmpty || shortStep || rowBelowMethod != null)) {
        final above = lines[i - 1].trim();
        final belowStep =
            rowBelowMethod == i - 1 ||
            above.endsWith('.') ||
            above.endsWith('!') ||
            (startsBlock[i] && stepLines.contains(above)) ||
            (partBelowMethod &&
                (startsBlock[i] || !_opensInLowerCase.hasMatch(line)));
        final colonIngredient = belowStep ? _colonIngredient(line) : null;
        if (colonIngredient != null) {
          takeIngredient(i, colonIngredient, rescued: true);
          rowBelowMethod = i;
          continue;
        }
        if (inInstructions && _opensListBelowMethod(lines, i)) {
          inIngredients = true;
          inInstructions = false;
          listReopened = true;
          partBelowMethod = true;
          currentSection = _ingredientSubHeading(line);
          shown = currentSection;
          afterIngredientRow = true;
          continue;
        }
        if (belowStep &&
            _isRowBelowMethod(
              lines,
              i,
              startsBlock,
              isRow: partBelowMethod ? _isFoodRowAfterPart : _isOnlyFoodRow,
            )) {
          final ingredient = _parseIngredientLine(line);
          if (ingredient != null) {
            takeIngredient(i, ingredient, vouched: true);
            rowBelowMethod = i;
            continue;
          }
        }
        // "Lite sojasås", "A little soy sauce" right under "2 dl grädde" (BUT-2716).
        if (rowBelowMethod == i - 1 &&
            !startsBlock[i] &&
            !RecipeSectionDetector.isSectionHeader(line) &&
            _isBareRowBelowMethod(line)) {
          final ingredient = _parseIngredientLine(line);
          if (ingredient != null) {
            takeIngredient(i, ingredient, vouched: true, rescued: true);
            rowBelowMethod = i;
            continue;
          }
        }
      }

      // A bare step number ("1.") is what the sentence splitter leaves of
      // "1. Blötlägg ärtorna": the steps have started, whatever the next
      // line scores. Not inside an "Ingredienser" block, where a numbered
      // list ("1. Mjölk 5 dl") is the rows themselves.
      if (!inIngredients && _stepNumber.hasMatch(line)) {
        inIngredients = false;
        inInstructions = true;
        afterIngredientRow = false;
        continue;
      }

      if (RecipeSectionDetector.isGarbage(line)) continue;
      if (NeverFoodRows.isLabel(line)) continue;
      // "Tid: 25 min" is read into the time from the whole text, not a step.
      if (_timeMetadataLine.hasMatch(line)) continue;
      if (_portionsLine.hasMatch(line) ||
          isYieldLine(line) ||
          isCountOfNothing(lines, i)) {
        continue;
      }

      if (RecipeSectionDetector.isSectionHeader(line)) {
        final headerKey = lowerLine.trim();

        if (RecipeSectionDetector.isInstructionSectionHeader(lowerLine)) {
          inIngredients = false;
          inInstructions = true;
          listReopened = false;
          partBelowMethod = false;
          afterIngredientRow = false;
          continue;
        }

        if (seenIngredientSections.contains(headerKey)) {
          inIngredients = false;
          inInstructions = true;
          afterIngredientRow = false;
          continue;
        }

        if (RecipeSectionDetector.followingTextIsInstruction(lines, i)) {
          inIngredients = false;
          inInstructions = true;
          afterIngredientRow = false;
          continue;
        }

        if (inIngredients) {
          seenIngredientSections.add(headerKey);
        }
        afterIngredientRow = true;
        continue;
      }

      var verdict = IngredientRowJudge.judge(line);
      if (verdict == RowVerdict.noise) continue;
      if (inInstructions &&
          !photoPage &&
          _isFoodBelowMethod(lines, i, rowBelowMethod)) {
        final ingredient = _parseIngredientLine(line);
        if (ingredient != null && _isValidRow(line)) {
          takeIngredient(i, ingredient, vouched: true);
          rowBelowMethod = i;
          continue;
        }
      }
      // "Zhoug (koriander, chili, vitlök, olivolja, citron)" is no sentence for
      // what the parenthesis lists.
      final rowBelow = i + 1 < lines.length && _isQuantityRow(lines[i + 1]);
      // A line like "Foto: Anna Berg" between two rows ends no list before the
      // method has begun, for a line that is food and nothing else.
      final foodInList =
          (afterIngredientRow ||
              listStarted && !inInstructions && instructions.isEmpty) &&
          BareFoodRow.matches(line);
      final inList =
          inIngredients || afterIngredientRow || rowBelow || foodInList;
      final outside = inList ? _outsideParentheses(line) : line;
      if (verdict == RowVerdict.step &&
          outside != line &&
          PageTextRows.namesFood(line) &&
          IngredientRowJudge.judge(outside) != RowVerdict.step) {
        verdict = RowVerdict.undecided;
      }
      // "mjölk så det räcker" has a verb and is a row.
      if (verdict == RowVerdict.step && foodInList) {
        verdict = RowVerdict.undecided;
      }
      if (!inInstructions &&
          _isWordyRow(
            line,
            verdict,
            underHeading: inIngredients && !listReopened,
            afterRow: afterIngredientRow && (!startsBlock[i] || rowBelow),
            rowBelow: rowBelow,
            photoPage: photoPage,
          )) {
        final ingredient = _parseIngredientLine(line);
        if (ingredient != null) {
          takeIngredient(i, ingredient, rescued: true);
          afterIngredientRow = true;
          continue;
        }
      }
      if (!inIngredients &&
          !inInstructions &&
          instructions.isEmpty &&
          // A photo leaves loose words and halves of steps among the rows.
          !(photoPage &&
              (verdict == RowVerdict.step || !PageTextRows.namesFood(line))) &&
          // The first line of a step the page broke in two.
          !(i + 1 < lines.length &&
              !startsBlock[i + 1] &&
              _opensInLowerCase.hasMatch(lines[i + 1].trim()) &&
              !_isFoodRow(lines[i + 1])) &&
          _isValidRow(line) &&
          _isRowOverMethod(
            line,
            afterRow: afterIngredientRow,
            rowBelow:
                rowBelow ||
                i + 1 < lines.length &&
                    (_isFoodRow(lines[i + 1]) ||
                        PageTextRows.opensWithAmountOfFood(lines[i + 1])),
          )) {
        final ingredient = _parseIngredientLine(line);
        if (ingredient != null) {
          takeIngredient(i, ingredient, vouched: true);
          afterIngredientRow = true;
          continue;
        }
      }
      if (listReopened &&
          inIngredients &&
          !_isFoodRow(line) &&
          (_isMethodLine(line) ||
              (startsBlock[i] &&
                  !(i + 1 < lines.length && _isFoodRow(lines[i + 1]))))) {
        inIngredients = false;
        inInstructions = true;
        listReopened = false;
        afterIngredientRow = false;
      }
      // Prose the photo's columns put among the rows is a step wherever it
      // sits, and it does not end the ingredient list around it. Only a page
      // that already reads as a recipe gets it: a page of plain prose with one
      // quantity line in it is not a method.
      if (verdict == RowVerdict.step && !_isQuantityRow(line)) {
        if (listStarted &&
            (instructions.isNotEmpty ||
                (readsAsRecipe && _rowsAbove(lines, i) >= 2))) {
          final instruction = _parseInstructionLine(line);
          if (instruction != null && _isInstruction(instruction)) {
            takeStep(i, line, instruction);
          }
          afterIngredientRow = false;
          if (listReopened) {
            inIngredients = false;
            inInstructions = true;
            listReopened = false;
          }
          continue;
        }
      }
      if (verdict == RowVerdict.ingredient) {
        final ingredient = _parseIngredientLine(line);
        if (ingredient != null && _isValidRow(ingredient)) {
          takeIngredient(i, ingredient);
          afterIngredientRow = true;
          if (inInstructions) rowBelowMethod = i;
        }
        continue;
      }

      var structuralRow = false;
      // "Ströbröd till formen och till paneringen" does not open on "strö".
      final score = inList && BareFoodRow.matches(line)
          ? 0
          : RecipeSectionDetector.instructionScore(
              verdict == RowVerdict.step ? line : outside,
            );
      // The sentence splitter cuts one step into several, and a plain
      // sentence once the method has begun ("Forma till biffar och stek
      // hastigt för yta.") is more of it.
      final stepGoesOn =
          instructions.isNotEmpty &&
          score >= 1 &&
          !RecipeSectionDetector.looksLikeIngredient(line) &&
          !_isQuantityRow(line);

      if (inIngredients && _opensMethod(line)) {
        inIngredients = false;
        inInstructions = true;
        afterIngredientRow = false;
      }

      if (inIngredients) {
        if (_isValidRow(line)) {
          final ingredient = _parseIngredientLine(line);
          if (ingredient != null) {
            takeIngredient(i, ingredient, vouched: true);
            afterIngredientRow = true;
          }
        }
        continue;
      }

      if (inInstructions) {
        // "Steg 1" can head a part of the list. Food below it, before any
        // step, is a row, and is too short to be kept as a step (BUT-2699).
        if (instructions.isEmpty &&
            (BareFoodRow.matches(line) || _isOnlyFoodRow(line))) {
          final ingredient = _parseIngredientLine(line);
          if (ingredient != null) {
            takeIngredient(i, ingredient, vouched: true);
            rowBelowMethod = i;
            continue;
          }
        }
        final instruction = _parseInstructionLine(line);
        if (instruction != null && _isInstruction(instruction)) {
          takeStep(i, line, instruction);
        } else {
          shortStep |= line.endsWith('.');
        }
        continue;
      }

      if (score >= 2 && !listStarted) {
        introLines.add(line);
      } else if (score >= 2 ||
          stepGoesOn ||
          // Under rows with no heading over them, "Skiva löken och stek den
          // mjuk i smör." is a step that ends on an ingredient word.
          (listStarted && _opensMethod(line)) ||
          _isSentenceTail(line, rowsSeen: listStarted)) {
        final instruction = _parseInstructionLine(line);
        if (instruction != null && _isInstruction(instruction)) {
          takeStep(i, line, instruction);
        }
        afterIngredientRow = false;
      } else if (verdict != RowVerdict.step &&
          ((structuralRow =
                  _opensIngredientParagraph(lines, i, startsBlock) ||
                  PageTextRows.isLongRow(line) ||
                  foodInList ||
                  (afterIngredientRow &&
                      _isFoodInList(line, startsBlock[i]))) ||
              RecipeSectionDetector.looksLikeIngredient(line) ||
              _isQuantityRow(line) ||
              _isBareRowInIngredientBlock(
                line,
                startsBlock[i],
                afterIngredientRow,
              ))) {
        final ingredient = _parseIngredientLine(line);
        if (ingredient != null && _isValidRow(ingredient)) {
          takeIngredient(
            i,
            ingredient,
            // "zhoug" right under a row. A photo's reading leaves loose words
            // there, also in the middle of a sentence, and page text
            // ("Facebook") opens with a capital.
            vouched:
                structuralRow ||
                (!photoPage &&
                    !startsBlock[i] &&
                    _opensInLowerCase.hasMatch(line) &&
                    _shortPhrase.hasMatch(line) &&
                    !(i + 1 < lines.length &&
                        _opensInLowerCase.hasMatch(lines[i + 1].trim()))) ||
                _betweenQuantityRows(lines, i),
          );
          afterIngredientRow = true;
        }
      } else if (description.isEmpty &&
          instructions.isEmpty &&
          line.length > 10 &&
          score < 1 &&
          !_isPageMetadata(line)) {
        description = line;
        // As below: a short word opening a block does not end the list.
        afterIngredientRow &=
            startsBlock[i] && _shortPhrase.hasMatch(line.trim());
      } else if (line.contains(_letterOrDigit) &&
          !_isTillHeading(line) &&
          !(startsBlock[i] && _shortPhrase.hasMatch(line.trim()))) {
        // A line no rule claimed ends the list: a bare word after it is page
        // text, not a row the writer left the quantity off. A short word
        // opening a block ("Ostsås") does not end it.
        afterIngredientRow = false;
      }
    }

    listStarted |= inIngredients || inInstructions || afterIngredientRow;
    if (listStarted) {
      if (description.isEmpty) {
        description = introLines.firstWhere(
          (l) => !_isPageMetadata(l),
          orElse: () => '',
        );
      }
    } else {
      final introSteps = <String>[];
      for (final line in introLines) {
        final instruction = _parseInstructionLine(line);
        if (instruction != null && _isInstruction(instruction)) {
          introSteps.add(instruction);
          stepLines.add(line);
        }
      }
      instructions.insertAll(0, introSteps);
    }

    // A line no rule took whole keeps only what STAGE 1 cut out of it. When it
    // lists more food than that, it stays as it was written. The heading the
    // loop ended on is not its own.
    currentSection = null;
    part = null;
    shown = null;
    for (final at in {for (final r in ingredients) r.line}) {
      final cutOut = ingredients.where((r) => r.line == at);
      final line = lines[at].trim();
      if (!breaksLines || stepLines.contains(line)) continue;
      final isTaken = cutOut.any((r) => r.listed);
      final losesFood =
          !isTaken &&
          RunOnRecipeText.listsMoreThan(line, cutOut.map((r) => r.text));
      if (!losesFood && !RunOnSentence.opensOnLead(line)) continue;
      final parted = _rowsCutFrom(line);
      if (parted == null) {
        if (losesFood) {
          takeIngredient(at, _parseIngredientLine(line) ?? line, rescued: true);
        }
        continue;
      }
      final stoodAs = cutOut.first;
      ingredients
        ..removeWhere((r) => r.line == at)
        ..addAll([
          for (final row in parted)
            _IngredientRow(
              at,
              row,
              section: stoodAs.section,
              part: RunOnSentence.partIn(line) ?? stoodAs.part,
              shown: stoodAs.shown,
              listed: true,
              rescued: true,
            ),
        ]);
    }

    // STAGE 4: FINAL CLEANUP
    // STAGE 1 read the measured rows ahead of the rest; the page's order is
    // the recipe's.
    List<_IngredientRow> inOrder() => _deduplicateIngredients(
      _joinBrokenRows(
        ingredients..sort(
          (a, b) => a.line != b.line ? a.line - b.line : a.seq - b.seq,
        ),
      ),
    );
    var keptRows = inOrder();
    // A food in a list that was broken into lines is in a row, whatever its
    // line was taken for: a title, a heading, a sentence, a fragment.
    var from = 0;
    var isRescued = false;
    for (final row in listed) {
      final at = lines.indexWhere((l) => l.contains(row), from);
      if (at >= 0) from = at;
      if (!RunOnListedRows.namesMoreThan(row, keptRows.map((r) => r.text))) {
        continue;
      }
      isRescued = true;
      final parsed = _parseIngredientLine(row);
      final texts =
          _rowsCutFrom(row) ??
          [
            parsed == null || RunOnListedRows.namesMoreThan(row, [parsed])
                ? row
                : parsed,
          ];
      ingredients
        ..removeWhere(
          (r) =>
              r.line == at && row.toLowerCase().contains(r.text.toLowerCase()),
        )
        ..addAll([
          for (final text in texts)
            _IngredientRow(
              from,
              text,
              part: RunOnSentence.partIn(row),
              listed: true,
              rescued: true,
            ),
        ]);
    }
    if (isRescued) keptRows = inOrder();
    final listLines = _listLines(lines, ingredients);
    // Against every row read: a line that is no row of the list still lists
    // food beside its amount (BUT-2754). It can only add.
    if (breaksLines &&
        _takeFoodsBesideAmounts(
          lines,
          ingredients,
          stepLines,
          titleKey,
          hasList: listLines.isNotEmpty,
          hasRows: keptRows.isNotEmpty,
        )) {
      keptRows = inOrder();
    }
    keptRows = [
      ...keptRows,
      for (final row in RunOnListedRows.lostFrom(
        uncut,
        keptRows.map((r) => r.text),
      ))
        _IngredientRow(lines.length, row),
    ];
    // "Tips: servera med bröd Till såsen: sojasås" may go on as the list it
    // stands under. It opens none: one row makes the recipe read as free of
    // every food that was left out.
    if (breaksLines) {
      for (final at in passedTips) {
        if (!keptRows.any((r) => r.line <= at)) continue;
        // By name, since the tagger reads nothing after "till såsen".
        keptRows.addAll([
          for (final food in RunOnListedRows.foodsMissing(
            ListTip.goingOn(lines[at].trim())!,
            keptRows.map((r) => r.text),
          ))
            _IngredientRow(at, food),
        ]);
      }
    }
    // Last, so that it can only add to the rows. On top, since the form shows a
    // row at the end under the heading above it.
    keptRows = [
      for (final row in FoodsOverList.missingFrom(
        over,
        keptRows.map((r) => r.text),
      ))
        _IngredientRow(0, row.toLowerCase()),
      ...keptRows,
    ];
    final rowTexts = [for (final row in keptRows) row.text];
    // Whether every food the text names outside its steps is in a row. A dish
    // name counts for the allergen it has, unless a parenthesis says more of
    // its food, "margarin (lätt)", or it stands first in the list.
    final isWhole = lines.indexed.every((l) {
      final line = l.$2.trim();
      if (stepLines.contains(line) && !_isBareRowBelowMethod(line)) return true;
      final isTitle =
          _titleKey(line) == titleKey &&
          !line.contains('(') &&
          (l.$1 == 0 ||
              !RunOnListedRows.wholeHead.hasMatch(lines[l.$1 - 1].trim()));
      return isTitle
          ? !PostFoodWords.wordsOf(
              line,
            ).any((w) => DishNameAllergens.addsOne(w, rowTexts))
          : !RunOnListedRows.namesMoreThan(line, rowTexts) &&
                !(_mayList(line) && UnknownWords.areIn(line));
    });
    // Last, so that the word decides nothing about which lines are rows.
    final cleanedIngredients = [
      for (final row in keptRows)
        !breaksLines
            ? row.text
            : _withLightSaid(
                row.line < lines.length ? lines[row.line] : text,
                row.text,
              ),
    ];
    final sections = [for (final row in keptRows) row.shown];
    final cleanedInstructions = _joinParagraphSteps(
      _dropRepeatedStepRuns(
        instructions
            .where(
              (i) => !RecipeSectionDetector.isGarbage(i) && _isInstruction(i),
            )
            .toList(),
      ),
      titleSource,
    );

    // A food that gives no row is read for allergens only where the recipe
    // names it, and one it names nowhere reads as free (BUT-2742).
    for (final said in {...refused, ...FoodsOverList.saidOnlyIn(over)}) {
      final named = {
        for (final kept in [
          recipeName,
          description,
          ...cleanedIngredients,
          ...cleanedInstructions,
        ])
          ...PostFoodWords.foodsIn(kept),
      };
      if (!named.containsAll(PostFoodWords.foodsIn(said))) {
        description = '$description $said'.trim();
      }
    }

    // CRIT-12: Log warning when no ingredients/instructions found instead of
    // inserting placeholder strings that confuse the tagging system
    if (cleanedIngredients.isEmpty) {
      AppLogger.warning(
        'CRIT-12: No ingredients extracted from text import',
        'TextImportStrategy',
      );
    }
    if (cleanedInstructions.isEmpty) {
      AppLogger.warning(
        'CRIT-12: No instructions extracted from text import',
        'TextImportStrategy',
      );
    }

    final portions = portionsInText(text);
    final yieldText = makesInText(text);
    // A LABELLED time beats a scavenged one. `_extractTime` reads a label in
    // its first pattern but falls through to an unanchored `(\d+)\s*min`, so
    // on a page with no clean label it takes a step timer, and on a page that
    // also states a resting time it can take that. The extractor refuses
    // waiting time, ranks a total above a phase whichever comes first, and
    // sums the composite form; it returns null rather than guessing, so
    // `_extractTime` still covers every page carrying no label at all.
    //
    // Deliberately NOT claiming a corpus delta here. The eval's time metric
    // moves on few pages, because most labelled lines were already read
    // correctly — see the class doc for what is genuinely new.
    final timeMinutes =
        RecipeTimeExtractor.extract(text) ??
        _extractTime(
          text,
          lines.where((l) => !stepLines.contains(l.trim())).join('\n'),
        );
    final mealType = _guessMealType(text);

    final structured = await _structuredIngredients(
      cleanedIngredients,
      sections.any((s) => s != null) ? sections : null,
    );
    final structuredIngredients = structured.ingredients;

    final recipe = Recipe(
      core: RecipeCore(
        id: _uuid.v4(),
        title: recipeName,
        description: description,
        // CRIT-12: Use empty list instead of fake placeholder
        // Tagging system will handle empty ingredients correctly via TagResult.empty()
        ingredients: cleanedIngredients,
        structuredIngredients: structuredIngredients,
        instructions: cleanedInstructions,
        imageUrls: [],
        mealType: mealType,
        portions: portions,
        yieldText: yieldText,
        timeMinutes: timeMinutes,
        rating: rating,
        sourceUrl: AppLocale.current.textImportSourceUrl,
        createdAt: clock.now(),
        updatedAt: clock.now(),
        createdBy: '',
        // Read out of the steps alone, a food no list knows can be missed,
        // and the recipe would read as free from what it holds (BUT-2842).
        embeddedParts:
            cleanedIngredients.isEmpty && cleanedInstructions.isEmpty ||
                listLines.any(
                  (l) => IngredientRowJudge.judge(l) != RowVerdict.step,
                )
            ? null
            : const [EmbeddedPart.unreadFood],
      ),
      type: RecipeType.personal,
    );
    return (
      recipe: recipe,
      confidences: structured.confidences,
      isWhole: isWhole,
    );
  }

  static bool _isStepLine(String line) =>
      RecipeSectionDetector.instructionScore(line.trim()) >= 2;

  /// The lines that gave rows and do not read as steps.
  static List<String> _listLines(
    List<String> lines,
    List<_IngredientRow> ingredients,
  ) => [
    for (final r in ingredients)
      if (r.listed &&
          !_isStepLine(lines[r.line]) &&
          !IngredientRowJudge.opensOnVerb(lines[r.line]))
        lines[r.line],
  ];

  /// Adds to [ingredients] what [FoodsBesideAmount] finds in the [lines] that
  /// are no row, and says whether it found any.
  bool _takeFoodsBesideAmounts(
    List<String> lines,
    List<_IngredientRow> ingredients,
    Set<String> stepLines,
    String titleKey, {
    required bool hasList,
    required bool hasRows,
  }) {
    final listedAt = {
      for (final r in ingredients)
        if (r.listed) r.line,
    };
    var isFound = false;
    for (var at = 0; at < lines.length; at++) {
      final line = lines[at].trim();
      // Food in the recipe's name is no row (Malin 2026-12-27, BUT-2742).
      if (_titleKey(line) == titleKey ||
          hasList && (listedAt.contains(at) || _isStepLine(line))) {
        continue;
      }
      final besideList = listedAt.contains(at - 1) || listedAt.contains(at + 1);
      final cut = [
        for (final r in ingredients)
          if (r.line == at) r.text,
      ];
      // Among the steps an amount is of what the rows already say, so only a
      // line something was read from is read to its end.
      if (hasList && stepLines.contains(line) && !besideList && cut.isEmpty) {
        continue;
      }
      final found = besideList && FoodsBesideAmount.isAddedLast(line)
          ? (rows: [line], replaced: cut)
          : FoodsBesideAmount.of(
              FoodsBesideAmount.endsOnMeasure(line) && at + 1 < lines.length
                  ? '$line ${lines[at + 1].trim()}'
                  : line,
              cut: cut,
              read: [
                for (final r in ingredients)
                  if (r.line != at) r.text,
              ],
              hasRows: hasRows || isFound,
            );
      if (found.rows.isEmpty) continue;
      isFound = true;
      ingredients
        ..removeWhere((r) => r.line == at && found.replaced.contains(r.text))
        ..addAll([
          for (final row in found.rows)
            _IngredientRow(
              at,
              _parseIngredientLine(row) ?? row,
              part: RunOnSentence.partIn(line),
              listed: true,
              rescued: true,
            ),
        ]);
    }
    return isFound;
  }

  /// [RunOnSentence.rowsIn] as rows read, each as it was written when the
  /// reading leaves out a word: "1 krm salt (och zhoug)".
  List<String>? _rowsCutFrom(String line) =>
      RunOnSentence.rowsIn(line)?.map((row) {
        final parsed = _parseIngredientLine(row);
        return parsed != null && RunOnSentence.keepsAllOf(row, parsed)
            ? parsed
            : row;
      }).toList();

  List<_IngredientRow> _joinBrokenRows(List<_IngredientRow> rows) {
    final joined = <_IngredientRow>[];
    for (final row in rows) {
      final above = joined.isEmpty ? null : joined.last;
      final text =
          above == null ||
              row.line - above.line > 1 ||
              IngredientRowJudge.endsMidSentence(above.text)
          ? null
          : above.section != row.section
          ? null
          : IngredientRowJoiner.join(above.text, row.text);
      if (text == null) {
        joined.add(row);
        continue;
      }
      joined[joined.length - 1] = _IngredientRow(
        row.line,
        text,
        section: above!.section,
        part: above.part,
        shown: above.shown,
        listed: above.listed,
        rescued: above.rescued,
        vouched: above.vouched,
      );
    }
    return joined;
  }

  /// Drops filtered-out rows and repeats of a row, keeping the fuller one.
  /// Only rows under the same heading are compared: a sauce's "Salt" and
  /// "1 tsk timjan" are not the patties' "salt o peppar" and "0,5 tsk
  /// timjan". Names must match whole — "Salt" is not a shorter "salt o
  /// peppar", and BUT-1727's rescued "Mjöl" is not a shorter "potatismjöl".
  /// A rescued row ([_IngredientRow.rescued]) also skips the garbage and
  /// orphan-fragment filters, so a bare gluten row survives them.
  List<_IngredientRow> _deduplicateIngredients(List<_IngredientRow> rows) {
    final kept = <_IngredientRow>[];
    final keptNames = <String>[];

    for (final row in rows) {
      if (!row.rescued &&
          !_formsToJudge(row.text).any(
            (text) =>
                !RecipeSectionDetector.isGarbage(text) &&
                RecipeSectionDetector.isValidIngredient(text) &&
                (row.vouched ||
                    IngredientRowJudge.isPlausibleBareRow(text) ||
                    PageTextRows.isOnlyFood(text)) &&
                !IngredientRowJudge.endsMidSentence(text),
          )) {
        continue;
      }

      final name = _extractIngredientNameOnly(row.text.toLowerCase().trim());
      // An amount with nothing named after it ("30 st" from "ca 30 st").
      if (name.isEmpty) continue;
      final at = [
        for (var i = 0; i < kept.length; i++)
          if (keptNames[i] == name &&
              kept[i].section == row.section &&
              !_inOtherPart(kept[i], row) &&
              !IngredientRowJudge.differentAmounts(kept[i].text, row.text))
            i,
      ];
      if (at.isEmpty) {
        kept.add(row);
        keptNames.add(name);
      } else if (row.text.length > kept[at.first].text.length) {
        kept[at.first] = row.shownUnder(row.shown ?? kept[at.first].shown);
      }
    }

    return kept;
  }

  /// An amount cut out of a step ("Pensla med 2 msk kanel") stands in no part
  /// of the list, so it stays a repeat of the row it names.
  static bool _inOtherPart(_IngredientRow a, _IngredientRow b) =>
      a.listed && b.listed && a.part != b.part;

  /// "Fyllning", "Kanelfyllning", "Till fyllningen": a line naming a part of
  /// the recipe. Only tells repeats apart, so the line itself is still read as
  /// before.
  static bool _isPartHeading(String line) {
    final lowerLine = _withoutEndDot(line);
    if (lowerLine.contains(_digit)) return false;
    if (lowerLine != 'övrigt' &&
        RecipeSectionDetector.isInstructionSectionHeader(lowerLine)) {
      return false;
    }
    if (RecipeSectionDetector.isSectionHeader(lowerLine)) return true;
    final words = lowerLine.split(_whitespace);
    if (words.length > 4) return false;
    return words.first == 'till' && words.length > 1 ||
        words.length == 1 && _partWordEnding.hasMatch(lowerLine);
  }

  /// Whether the part heading at [i] is one the user should see over the rows.
  /// "Till ..." opens page text and steps too ("Till startsidan", "Till sist"),
  /// so it groups only when food stands right under it. A heading with a colon
  /// is [_ingredientSubHeading]'s.
  bool _groupsRowsBelow(List<String> lines, int i) {
    if (lines[i].trim().endsWith(':')) return false;
    final lower = _withoutEndDot(lines[i].trim().toLowerCase());
    if (!lower.startsWith('till ')) return true;
    if (_tillNotAPart.hasMatch(lower)) return false;
    final below = _lineBelow(lines, i);
    return below != null && (_isQuantityRow(below) || _isFoodRow(below));
  }

  static String? _lineBelow(List<String> lines, int i) =>
      lines.skip(i + 1).where((l) => l.trim().isNotEmpty).firstOrNull;

  static final _tillNotAPart = RegExp(
    r'^till (?:sist|slut|exempel|startsidan|toppen|innehållet|varukorgen|kassan)(?![a-zåäö])|'
    r'(?<![a-zåäö])(?:pers|person|personer|portion|portioner)$',
  );

  /// What is bought ready-made: a row of the part it stands in, not a new part.
  static final _readyMade = RegExp(
    r'^(?:(?:soja|fisk|ostron|hoisin|chili|teriyaki|worcester|bbq)sås|(?:smör|filo)deg)$',
    caseSensitive: false,
  );

  /// Whether the part heading at [i] heads the rows below it also where it is
  /// kept as a row.
  bool _startsNewPart(List<String> lines, int i) {
    final line = _withoutEndDot(lines[i].trim());
    final below = _lineBelow(lines, i);
    return !_opensInLowerCase.hasMatch(line) &&
        !_readyMade.hasMatch(line) &&
        below != null &&
        _isQuantityRow(below);
  }

  static String _withoutEndDot(String line) =>
      line.endsWith('.') ? line.substring(0, line.length - 1).trim() : line;

  static final _digit = RegExp(r'\d');
  static final _letterOrDigit = RegExp(r'[\p{L}\d]', unicode: true);

  static final _partWordEnding = RegExp(
    r'(?:fyllning|deg|glasyr|frosting|marinad|botten|smet|topping|kräm|sås)(?:en)?$',
  );

  /// A colon-terminated ingredient sub-group heading ("Deg:", "Fyllning:",
  /// "Glasyr:") — the explicit caption form the LLM/OCR tiers already capture.
  /// Returns the cleaned label, or null when [line] is not such a heading.
  /// Deliberately narrow: requires the trailing colon and rejects anything
  /// numbered, measured, or that reads as an instruction cue, so the ingredient
  /// scoring below is untouched for every other line.
  String? _ingredientSubHeading(String line) {
    final trimmed = line.trim();
    if (!trimmed.endsWith(':')) return null;
    final label = trimmed.substring(0, trimmed.length - 1).trim();
    final lower = label.toLowerCase();
    // Text-path vetoes on top of the shared verdict: an instruction cue or a
    // real ingredient word is not a sub-group heading here.
    // "Övrigt:" can stand over rows too.
    if (lower != 'övrigt' &&
        RecipeSectionDetector.isInstructionSectionHeader(lower)) {
      return null;
    }
    if (RecipeSectionDetector.looksLikeIngredient(label)) return null;
    final role = LineRoles.of(trimmed);
    return role.kind == LineRoleKind.heading ? role.label : null;
  }

  /// BUT-1727: the ingredient text to KEEP for a colon-terminated line the
  /// carve-out in [_ingredientSubHeading] refuses ("Råg:" → "Råg"), or null
  /// when [line] is not one.
  ///
  /// Refusing the heading is not enough on its own: this re-injects the row
  /// directly, colon-STRIPPED — lookup folds
  /// diacritics but strips no punctuation, so "Mjöl:" would query `mjol:`,
  /// match no registry document and take every allergen verdict on the recipe
  /// to UNKNOWN. Colon-only by design: the accepted deviation covers the
  /// colon-terminated form.
  String? _colonIngredient(String line) {
    final trimmed = line.trim();
    if (!trimmed.endsWith(':')) return null;
    final role = LineRoles.of(trimmed);
    return role.kind == LineRoleKind.ingredient ? role.label : null;
  }

  /// BUT-1501: structured (amount/unit/name) form for the final cleaned
  /// ingredient strings. Runs the shared CRF → BERT NER cascade — the SAME
  /// parser URL imports get (BUT-1216) — when [IngredientParsingStrategy] is
  /// registered, so pasted and photo imports (which delegate here) reach
  /// model-quality parsing instead of only the regex deriver (BUT-1232).
  ///
  /// SAFETY: this only ever populates the ADDITIVE `structuredIngredients`
  /// field. The flat `ingredients` list that allergen tagging reads is passed
  /// through untouched by the caller — the cascade never sees it. The
  /// `raw == ingredients[i]` alignment invariant is preserved by forcing each
  /// entry's `raw` to the exact cleaned string, and sub-group sections are
  /// stamped identically to the deriver path. Best-effort: any absence or
  /// failure falls back to the deterministic, synchronous regex deriver, so
  /// behaviour is never worse than before.
  ///
  /// [confidences] is the reader's confidence per line, with a line
  /// [UnreadLineDetector] calls unread marked failed (BUT-2158). Null when the
  /// cascade did not run: the regex deriver measures nothing.
  Future<
    ({List<RecipeIngredient>? ingredients, List<ParseConfidence>? confidences})
  >
  _structuredIngredients(List<String> cleaned, List<String?>? sections) async {
    if (cleaned.isEmpty) return (ingredients: null, confidences: null);

    final strategy = _ingredientStrategy;
    if (strategy != null) {
      try {
        // Lines are already OCR-corrected during extraction — don't re-correct
        // (would drift `raw` off the flat `ingredients[i]` string).
        final field = await strategy.parseLines(cleaned);
        final parsed = field.value;
        if (parsed != null && parsed.length == cleaned.length) {
          // Fold in BERT NER for low-confidence CRF lines (mutates in place).
          final growable = List<ParsedIngredient>.from(parsed);
          await strategy.getUncertainLines(growable, cleaned);
          return (
            ingredients: [
              for (var i = 0; i < cleaned.length; i++)
                _structuredFrom(growable[i], cleaned[i], sections?[i]),
            ],
            confidences: [
              for (var i = 0; i < cleaned.length; i++)
                UnreadLineDetector.isUnread(cleaned[i])
                    ? ParseConfidence.failed
                    : growable[i].confidence,
            ],
          );
        }
      } catch (e) {
        AppLogger.debug('TextImportStrategy: CRF/NER cascade skipped: $e');
      }
    }

    return (
      ingredients: StructuredIngredientDeriver.deriveAll(
        cleaned,
        sections: sections,
      ),
      confidences: null,
    );
  }

  /// Convert one cascade result to a persisted entry, forcing [raw] to the
  /// exact flat-list string (alignment invariant) and stamping the caption
  /// [section] (authoritative over any section the parser inferred).
  RecipeIngredient _structuredFrom(
    ParsedIngredient parsed,
    String raw,
    String? section,
  ) {
    final base = RecipeIngredient.fromParsed(parsed);
    return RecipeIngredient(
      amount: base.amount,
      unit: base.unit,
      name: base.name,
      note: base.note,
      raw: raw,
      section: RecipeIngredient.normalizeSection(section),
    );
  }

  static final _parenthesis = RegExp(r'\(([^()]*)\)');
  static final _percent = RegExp(r'\d\s*(?:%|procent)');

  /// The word before "(lätt)" (also "(lätt, laktosfri)", "(unsalted, low fat)"),
  /// and the parenthesis.
  static final _light = RegExp(
    r'([^\s()]+)\s*(\(\s*(?:[^(),;/]*[,;/]\s*)*'
    r'(?:lätt|light|low[ -]fat|reduced[ -]fat)'
    r'(?:\s*[,;/][^()]*)?\s*\))',
    caseSensitive: false,
  );

  static final _margarine = RegExp(
    r'^\p{L}*margarin(?:et|e)?$',
    caseSensitive: false,
    unicode: true,
  );
  static final _saysMore = RegExp(
    r'^\s*(?!(?:och|eller|samt|till|för|and|or|for|to)(?!\p{L}))[\p{L}\d]',
    caseSensitive: false,
    unicode: true,
  );

  /// [row] with the "(lätt)" that the preprocessor drops from [line] back after
  /// its own food: "margarin (lätt)" often has milk, and at the end of a row
  /// with several foods it would be said of another (BUT-2716).
  static String _withLightSaid(String line, String row) {
    var text = row;
    var from = 0;
    for (final m in _light.allMatches(line)) {
      final food = text.toLowerCase().indexOf(m[1]!.toLowerCase(), from);
      if (food < 0) continue;
      final rest = text.substring(food + m[1]!.length);
      if (rest.trimLeft().toLowerCase().startsWith(m[2]!.toLowerCase())) {
        continue;
      }
      // The tagger can read no further than a parenthesis, so "margarin (lätt)
      // 1 pkt." would hide that it does not understand the rest.
      final said = !_saysMore.hasMatch(rest)
          ? '${text.substring(food, food + m[1]!.length)} ${m[2]}'
          : _margarine.hasMatch(m[1]!)
          ? 'lättmargarin'
          : m[1]!;
      text = '${text.substring(0, food)}$said$rest';
      from = food + said.length;
    }
    return text;
  }

  /// Whether [line] has an amount or is too short to be talk.
  static bool _mayList(String line) =>
      line.contains(RunTogetherSigns.number) || line.split(' ').length < 7;

  static final _measure = RegExp(
    r'^(?:ca\.?\s*|cirka\s+|à\s*)?\d+(?:[.,]\d+)?(?:\s*[-–]\s*\d+(?:[.,]\d+)?)?\s*'
    r'(?:g|gram|hg|kg|ml|cl|dl|l|liter|oz|lbs?|st|tärning(?:ar)?)$',
    caseSensitive: false,
  );

  String? _parseIngredientLine(String line, {bool post = false}) {
    String cleaned = line
        .replaceAll(RegExp(r'^[•\-\*]+\s*|^\d+\.\s*'), '')
        .trim();

    if (cleaned.isEmpty) return null;

    cleaned = cleaned.replaceAll(RegExp(r'^-\s*'), '');
    cleaned = cleaned.replaceAll(RegExp(r'^\*\s*'), '');
    // The preprocessor drops every parenthesis; one that offers another
    // ingredient ("(eller smör)") stays, or the recipe loses the choice and
    // its allergens with it (BUT-2549).
    // A weight or volume ("1 påse spenat (70 g)") says how much the row means.
    final kept = [
      ...IngredientAlternatives.offers(cleaned),
      for (final m in _parenthesis.allMatches(cleaned))
        if (_measure.hasMatch(m.group(1)!) ||
            // "1 påse kryddmix (senap, selleri)": the row's foods (BUT-2699).
            PageTextRows.namesFood(m.group(1)!) ||
            // "margarin (40 %)" is lättmargarin, which often has milk.
            m.group(1)!.contains(_percent) ||
            post && PostFoodWords.namesFood(m.group(1)!))
          m.group(0)!,
    ];
    // The preprocessor takes "till exempel hasselnötter" for what the row is
    // for and drops it (BUT-2699).
    cleaned = cleaned.replaceAll(_forExample, 't.ex.');
    cleaned = _withFoodCutOff(
      cleaned,
      IngredientProcessor.preprocessOnly(cleaned, keepRanges: true),
    );
    cleaned = cleaned.replaceAll(' ,', ',');
    if (kept.isNotEmpty) cleaned = '$cleaned ${kept.toSet().join(' ')}';
    // Repair systematic OCR misreads (e.g. "4 di" -> "4 dl"). Gate-safe: only
    // swaps a token when the result is a known unit/ingredient, so clean
    // manual/social input is left untouched.
    cleaned = OcrErrorCorrector.correctLine(cleaned);
    // The first pass needs "0lja" whole to read it as olja; a glued "2dI" only
    // becomes a unit token after the split, so it gets a second pass.
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'(\d+)([a-zA-ZåäöÅÄÖ|]+)'),
      (match) => '${match.group(1)} ${match.group(2)}',
    );
    cleaned = OcrErrorCorrector.correctLine(cleaned);

    cleaned = cleaned.replaceAll('1/2', '½');
    cleaned = cleaned.replaceAll('1/4', '¼');
    cleaned = cleaned.replaceAll('3/4', '¾');

    return cleaned;
  }

  /// [line] itself when all of it stands in parentheses.
  static String _outsideParentheses(String line) {
    if (!line.contains('(')) return line;
    final outside = _tidied(line.replaceAll(_parenthesis, ' '));
    return outside.contains(_letterOrDigit) ? outside : line;
  }

  static bool _isValidRow(String row) =>
      _formsToJudge(row).any(RecipeSectionDetector.isValidIngredient);

  /// [row] whole, and without the parentheses and the purposes that
  /// [_parseIngredientLine] keeps for the foods in them. What it keeps must not
  /// make the row too long to be one (BUT-2699).
  static Iterable<String> _formsToJudge(String row) {
    final short = _tidied(row.replaceAll(_parenthesis, ' '));
    return {row, short, _tidied(short.replaceAll(_cutPurpose, ' '))};
  }

  static String _tidied(String text) =>
      text.replaceAll(_whitespace, ' ').replaceAll(_spaceBeforeMark, '').trim();

  static final _spaceBeforeMark = RegExp(r' (?=[,.])');

  /// The preprocessor cuts what a food is for, and "1 ägg till pensling +
  /// sesamfrön" has a food after that. It also cuts a very long row short
  /// (BUT-2699).
  String _withFoodCutOff(String line, String cleaned) {
    final whole = line
        .replaceAll(_parenthesis, ' ')
        .replaceAll(_whitespace, ' ')
        .trim();
    final cutsFood =
        whole.length > _preprocessorCap ||
        // "till såsen 3 ägg 1,5 dl mjölk": more rows, cut off mid-number.
        breaksLines &&
            _cutPurpose.allMatches(whole).any((m) => m[0]!.contains(_digit)) ||
        _cutPurpose
            .allMatches(whole)
            .map((cut) => _oneMore.firstMatch(cut.group(0)!)?.group(1))
            .any((more) => more != null && PageTextRows.namesFood(more));
    return cutsFood ? whole : cleaned;
  }

  static const _preprocessorCap = 500;
  static final _cutPurpose = RegExp(r'\still\s[^,;]*', caseSensitive: false);
  static final _oneMore = RegExp(
    r'(?:\s*[+&/]\s*|\s(?:och|samt|eller|alt\.?|alternativt)\s+)(.+)$',
  );
  static final _forExample = RegExp(
    r'\btill\s+exempel\b',
    caseSensitive: false,
  );

  // Brief imperatives are complete directions. Keep the noise filter on
  // captions, labels and isolated food words.
  static final _shortAction = RegExp(
    r'^(?:smält|svalna|kyl|frys|jäs|njut|vila|sila|salta|peppra|'
    r'serve|stir|mix|bake|rest|chill|cool|fold|fry|whisk|drain|simmer|cook|let|enjoy)'
    r'(?=[\s.!?,]|$)',
    caseSensitive: false,
  );

  bool _isInstruction(String step) =>
      step.length > 10 ||
      _imperativeOpening.hasMatch(step) ||
      _shortAction.hasMatch(step);

  String? _parseInstructionLine(String line) {
    String cleaned = line.replaceAll(RegExp(r'^\d+\.\s*'), '').trim();
    cleaned = cleaned.replaceAll(RegExp(r'^[•\-\*]\s*'), '').trim();

    if (cleaned.isEmpty) return null;

    if (cleaned.isNotEmpty && cleaned[0] == cleaned[0].toLowerCase()) {
      cleaned = '${cleaned[0].toUpperCase()}${cleaned.substring(1)}';
    }

    if (!cleaned.endsWith('.') &&
        !cleaned.endsWith('!') &&
        !cleaned.endsWith('?')) {
      cleaned += '.';
    }

    return cleaned;
  }

  /// Two overlapping screenshots of one post repeat the steps where the
  /// pages meet. A run of two or more consecutive steps that recurs later,
  /// each long enough not to be a stock phrase, is dropped at its second
  /// occurrence; a lone repeated "Blanda väl." is kept.
  List<String> _dropRepeatedStepRuns(List<String> steps) {
    const minRun = 2;
    const minLength = 25;
    final keys = steps.map((s) => s.trim().toLowerCase()).toList();
    final drop = List<bool>.filled(steps.length, false);
    for (var i = 0; i < keys.length; i++) {
      for (var j = i + 1; j < keys.length; j++) {
        if (drop[j]) continue;
        var run = 0;
        while (j + run < keys.length &&
            i + run < j &&
            keys[i + run] == keys[j + run] &&
            keys[j + run].length >= minLength) {
          run++;
        }
        if (run >= minRun) {
          for (var k = 0; k < run; k++) {
            drop[j + k] = true;
          }
        }
      }
    }
    return [
      for (var i = 0; i < steps.length; i++)
        if (!drop[i]) steps[i],
    ];
  }

  /// One paragraph of method is one step, as a numbered step is (BUT-2455):
  /// the preprocessing cuts every line into sentences, so the sentences of a
  /// source line that holds nothing but steps are put back together. A line
  /// that also carries something else ("Tillagning: …", rows run together)
  /// keeps its sentences apart.
  List<String> _joinParagraphSteps(List<String> steps, String source) {
    final lineKeys = [
      for (final line in source.split('\n'))
        if (_stepKey(line).isNotEmpty) _stepKey(line),
    ];
    final keys = steps.map(_stepKey).toList();
    final joined = <String>[];
    var i = 0;
    while (i < steps.length) {
      var end = i + 1;
      for (final lineKey in lineKeys) {
        if (keys[i].isEmpty || !lineKey.startsWith(keys[i])) continue;
        var covered = keys[i].length;
        var j = i + 1;
        while (j < steps.length &&
            covered < lineKey.length &&
            keys[j].isNotEmpty &&
            lineKey.startsWith(keys[j], covered)) {
          covered += keys[j].length;
          j++;
        }
        if (covered == lineKey.length) {
          end = j;
          break;
        }
      }
      joined.add(steps.sublist(i, end).join(' '));
      i = end;
    }
    return joined;
  }

  static String _stepKey(String text) =>
      text.toLowerCase().replaceAll(_nonKeyChar, '');

  static final _nonKeyChar = RegExp(r'[^a-zåäöéü0-9]');

  /// [scavengeFrom] is the text without its step lines: a timer inside a
  /// step ("låt sjuda i 15 minuter") is not the recipe's time, so the
  /// unlabelled patterns never read one.
  int? _extractTime(String text, String scavengeFrom) {
    final patterns = [
      (RegExp(r'tid\s*:\s*(\d+)\s*min', caseSensitive: false), text),
      (RegExp(r'tillagning\s*:\s*(\d+)\s*min', caseSensitive: false), text),
      (RegExp(r'tid\s*:\s*(\d+)\s*timm?', caseSensitive: false), text),
      (RegExp(r'time\s*:\s*(\d+)\s*min', caseSensitive: false), text),
      (RegExp(r'(\d+)\s*min'), scavengeFrom),
      (RegExp(r'(\d+)\s*timm'), scavengeFrom),
    ];

    for (final (pattern, source) in patterns) {
      final match = pattern.firstMatch(source.toLowerCase());
      if (match != null) {
        final time = int.tryParse(match.group(1)!);
        if (pattern.pattern.contains('timm') && time != null) {
          return time * 60;
        }
        return time;
      }
    }

    return null;
  }

  String _guessMealType(String text) {
    final lowerText = text.toLowerCase();

    // Check label format first
    if (RegExp(
      r'typ\s*:\s*frukost',
      caseSensitive: false,
    ).hasMatch(lowerText)) {
      return 'Frukost';
    }
    // A "huvudrätt" is the dinner slot of the menu generator (Malin's
    // decision, 2026-10-05), and the recipe form offers no such value.
    if (RegExp(
      r'typ\s*:\s*huvudrätt',
      caseSensitive: false,
    ).hasMatch(lowerText)) {
      return 'Middag';
    }
    if (RegExp(r'typ\s*:\s*lunch', caseSensitive: false).hasMatch(lowerText)) {
      return 'Lunch';
    }
    if (RegExp(r'typ\s*:\s*middag', caseSensitive: false).hasMatch(lowerText)) {
      return 'Middag';
    }
    if (RegExp(
      r'typ\s*:\s*(dessert|efterrätt)',
      caseSensitive: false,
    ).hasMatch(lowerText)) {
      return 'Dessert';
    }
    if (RegExp(r'typ\s*:\s*fika', caseSensitive: false).hasMatch(lowerText)) {
      return 'Fika';
    }

    // Check inline text
    if (lowerText.contains('frukost') || lowerText.contains('fralla')) {
      return 'Frukost';
    }
    if (lowerText.contains('lunch')) return 'Lunch';
    if (lowerText.contains('middag')) return 'Middag';
    if (lowerText.contains('huvudrätt')) return 'Middag';
    if (lowerText.contains('dessert') || lowerText.contains('efterrätt')) {
      return 'Dessert';
    }
    if (lowerText.contains('fika') || lowerText.contains('kaka')) {
      return 'Fika';
    }

    // The menu generator matches a slot's meal type exactly, so a pasted
    // recipe that says nothing lands where the URL and file imports put
    // theirs; as 'Lunch' it was never picked for "7 middagar".
    return 'Middag';
  }
}

typedef _Reading = ({
  Recipe recipe,
  List<ParseConfidence>? confidences,
  int length,
  bool isWhole,
});

/// An ingredient row and the source line it was read from.
class _IngredientRow {
  _IngredientRow(
    this.line,
    this.text, {
    this.section,
    this.part,
    this.shown,
    this.listed = false,
    this.rescued = false,
    this.vouched = false,
  }) : seq = _next++;

  static var _next = 0;

  final int line;
  final String text;
  final String? section;

  /// Which part of the list the row stands in, also where the heading over it
  /// is not kept as a [section].
  final String? part;

  /// The heading shown over the row. Decides nothing about which rows are kept.
  final String? shown;

  _IngredientRow shownUnder(String? heading) => _IngredientRow(
    line,
    text,
    section: section,
    part: part,
    shown: heading,
    listed: listed,
    rescued: rescued,
    vouched: vouched,
  );

  /// Read as a row of the list, not only as an amount cut out of a line.
  final bool listed;

  /// BUT-1727: a bare gluten row kept by the colon carve-out.
  final bool rescued;

  /// Read under an explicit ingredient heading, where the writer vouches for
  /// every row, so a row with no amount and no food word still stays.
  final bool vouched;

  /// Insertion order: `List.sort` is not stable, and rows from one line keep
  /// the order they were read in.
  final int seq;
}
