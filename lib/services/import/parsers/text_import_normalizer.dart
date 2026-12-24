/// Text Import Normalizer - Text preprocessing utilities for recipe import.
/// Extracted from text_import_strategy.dart for better organization.

import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/layout/line_reflow.dart';
import 'package:butlery/services/import/parsers/ingredient_line_splitter.dart';
import 'package:butlery/services/import/parsers/inline_bullet_list_splitter.dart';
import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// Provides text normalization, decimal protection, sentence splitting,
/// and social media cleanup for recipe text parsing.
class TextImportNormalizer {
  // HIGH-10: Use Private Use Area characters for markers to avoid collision
  // with any possible user input (PUA characters are guaranteed not in normal text)
  static const _decimalMarker = '\uE000'; // PUA char for decimal protection
  // Stands in for a blank line while the splitters run, so the paragraph
  // break the writer typed survives the line-break collapse at the end. A
  // colon-less heading ("Ostsås") is told apart from a quantity-less
  // ingredient row by whether it opens a paragraph.
  static const _paragraphMarker = '\uE002';
  static const _abbreviationMarker =
      '\uE001'; // PUA char for abbreviation protection
  // One PUA char per numbered step whose text is set aside while the
  // splitters run.
  static const _stepTextBase = 0xE100;
  static const _stepTextLimit = 0x800;
  static final _stepTextSlot = RegExp('[\uE100-\uE8FF]');
  // Only a whole line is skipped: `TextImportStrategy` drops a time line
  // entirely, so text after the time would be lost with it. The `ca`
  // spelling matches what that strategy reads as a time.
  static final _timeAfterLabel = RegExp(
    r'[ \t]*:[ \t]*(?:ca\.?[ \t]*)?\d+(?:[ \t]*[-–][ \t]*\d+)?[ \t]*'
    r'(?:min[a-zåäö]*|tim[a-zåäö]*|h)\.?[ \t]*(?:\n|$)',
    caseSensitive: false,
  );
  // A step kept whole still gets the space OCR dropped after a period.
  static final _gluedSentence = RegExp(
    r'([a-z\u00E5\u00E4\u00F6])\.([A-Z\u00C5\u00C4\u00D6])',
  );

  /// Protect decimal numbers from being corrupted by sentence splitting.
  /// Example: "0.75 dl" → "0[PUA]75 dl" (protected)
  static String protectDecimals(String text) {
    return text.replaceAllMapped(
      RegExp(r'(\d)\.(\d)'),
      (m) => '${m.group(1)}$_decimalMarker${m.group(2)}',
    );
  }

  /// Restore protected decimals back to normal.
  /// Example: "0[PUA]75 dl" → "0.75 dl"
  static String restoreDecimals(String text) {
    return text.replaceAll(_decimalMarker, '.');
  }

  /// Smart sentence splitting that respects decimals and Swedish patterns.
  /// Splits at periods ONLY when followed by sentence boundaries.
  static String smartSentenceSplit(String text) {
    // Step 1: Protect decimals FIRST
    String result = protectDecimals(text);

    // Step 2: Also protect common abbreviations (HIGH-10: use PUA marker)
    result = result.replaceAll('ca.', 'ca$_abbreviationMarker');
    result = result.replaceAll('ev.', 'ev$_abbreviationMarker');
    result = result.replaceAll('st.', 'st$_abbreviationMarker');
    result = result.replaceAll(
      't.ex.',
      't${_abbreviationMarker}ex$_abbreviationMarker',
    );

    // Step 3: Split at period + space + capital letter (new sentence)
    result = result.replaceAllMapped(
      RegExp(r'\.(\s*)([A-ZÅÄÖ])'),
      (m) => '.\n${m.group(2)}',
    );

    // Step 4: Split at period followed immediately by Swedish action verbs
    // These indicate a new instruction is starting
    const actionWords =
        'stek|koka|blanda|rör|häll|lägg|skär|servera|värm|vispa|grädda|fräs|'
        'sjud|tillsätt|smaksätt|strö|vänd|ta|låt|förvärm|sätt|börja|gör|ställ|'
        'skala|hacka|riv|strimla|marinera|krydda|toppa|garnera';
    result = result.replaceAllMapped(
      RegExp('\\.($actionWords)', caseSensitive: false),
      (m) => '.\n${m.group(1)}',
    );

    // Step 5: Restore protected abbreviations (HIGH-10: use PUA marker)
    result = result.replaceAll('ca$_abbreviationMarker', 'ca.');
    result = result.replaceAll('ev$_abbreviationMarker', 'ev.');
    result = result.replaceAll('st$_abbreviationMarker', 'st.');
    result = result.replaceAll(
      't${_abbreviationMarker}ex$_abbreviationMarker',
      't.ex.',
    );

    // Step 6: Restore decimals
    result = restoreDecimals(result);

    return result;
  }

  /// Split concatenated ingredient text that lacks line breaks.
  /// Common in Instagram captions where ingredients run together.
  /// Example: "oystersås2 msk japansk soya1 msk" → "oystersås\n2 msk japansk soya\n1 msk"
  static String splitConcatenatedIngredients(String text) {
    // CRITICAL: Protect decimals before ANY regex processing
    String result = protectDecimals(text);

    // Pattern 1: Split before measurements when preceded by word characters
    // Match: letters followed directly by digit + measurement unit
    // Example: "oystersås2 msk" → "oystersås\n2 msk"
    // HIGH-10: Use PUA character for decimal marker in regex
    result = result.replaceAllMapped(
      RegExp(
        // swedish-boundary-ok: the interpolation sits inside a character class, away from \b, which follows ASCII 'klyft'
        '([a-zåäöA-ZÅÄÖ]{2,})(\\d+(?:[$_decimalMarker,]\\d+)?\\s*(?:dl|cl|ml|msk|tsk|krm|g|kg|hg|st|burk|pkt|påse|bit|skiva|klyfta|klyft)\\b)',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}\n${m.group(2)}',
    );

    // Pattern 2: Split before Swedish recipe section headers that run straight
    // on from the previous word. Only a CAPITALISED header counts: matched
    // case-insensitively this tore "sojasås" into "soja"/"sås" and "fisksås"
    // into "fisk"/"sås", and the import gate recorded both rows as dropped.
    result = result.replaceAllMapped(
      RegExp(
        r'([a-zåäö])(Sås|Såsen|Biffen|Övrigt|Marinaden|Gräddsåsen|Till servering|Kycklingen|Fisken|Köttet|Grönsakerna|Woka ihop|Servera)',
      ),
      (m) => '${m.group(1)}\n${m.group(2)}\n',
    );

    // Pattern 3: Split before "X portioner" patterns mid-text
    result = result.replaceAllMapped(
      RegExp(r'([a-zåäö]{2,})\s*(\d+\s*portioner?\b)', caseSensitive: false),
      // "Till 4 portioner behövs:" is one heading, not a stray word "Till"
      // above a yield line.
      (m) => const {'till', 'för'}.contains(m.group(1)!.toLowerCase())
          ? m.group(0)!
          : '${m.group(1)}\n${m.group(2)}',
    );

    // Pattern 3b: Split AFTER "X portioner" when followed by uppercase (section header)
    // Case-sensitive on the capital: matched case-insensitively, `portioner?`
    // backtracked and "2 portioner" became "2 portione" + "r".
    result = result.replaceAllMapped(
      RegExp(r'(\d+\s*[Pp]ortioner?)\s*([A-ZÅÄÖ])'),
      (m) => '${m.group(1)}\n${m.group(2)}',
    );

    // Pattern 4: Split when a digit+unit is immediately followed by another digit
    result = result.replaceAllMapped(
      RegExp(
        r'(\d+\s*(?:dl|cl|ml|msk|tsk|krm|g|kg|hg|st|burk|pkt)\s+[a-zåäöA-ZÅÄÖ]+)(\d+\s*(?:dl|cl|ml|msk|tsk|krm|g|kg|hg|st|burk|pkt)\b)',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}\n${m.group(2)}',
    );

    // Pattern 5: Split ALL CAPS section header from following content
    result = result.replaceAllMapped(
      RegExp(r'([A-ZÅÄÖ]{2,15}(?:\s+[A-ZÅÄÖ]+)?)([A-ZÅÄÖ])([a-zåäö])'),
      (m) => '${m.group(1)}\n${m.group(2)}${m.group(3)}',
    );

    // Restore decimals at the end
    result = restoreDecimals(result);

    return result;
  }

  /// Clean up common social media formatting issues
  static String cleanSocialMediaFormatting(String text) {
    String processed = text;

    // Remove emoji separators but keep recipe emojis
    processed = processed.replaceAll(RegExp(r'[🔥💥✨🌟⭐]+'), '');

    // Clean up excessive punctuation
    processed = processed.replaceAll(RegExp(r'[!]{2,}'), '!');
    processed = processed.replaceAll(RegExp(r'[.]{3,}'), '...');

    // Remove hashtags (explicit Swedish chars since \w doesn't cover å,ä,ö)
    processed = processed.replaceAll(RegExp(r'#[a-zåäöA-ZÅÄÖ\w]+'), '');

    // Clean up multiple spaces
    processed = processed.replaceAll(RegExp(r' {2,}'), ' ');

    // Remove Instagram/Facebook line separators
    processed = processed.replaceAll(
      RegExp(r'^[-_=]{3,}$', multiLine: true),
      '',
    );

    return processed;
  }

  static final _colonOpeningLine = RegExp(r'^[ \t]*:[ \t]*', multiLine: true);

  // A recipe page's columns, marked and shared: the count, then the food.
  static final _loneCount = RegExp(
    r'^[ \t]*(\d{1,2}|[½¼¾⅓⅔])[ \t]*\r?\n[ \t]*(?=([a-zåäöé][^\n]*))',
    multiLine: true,
  );
  static const _wordsInARow = 5;

  /// "3" over "ägg" as "3 ägg". A number over anything but a short row that
  /// names a food is a page's or a step's.
  static String _joinLoneCounts(String text) {
    final counts = _loneCount.allMatches(text).map((m) => m[1]).take(2);
    // 1, 2, …: the steps' own numbers.
    if (counts.join(' ') == '1 2') return text;
    return text.replaceAllMapped(_loneCount, (m) {
      final row = m.group(2)!;
      return row.trim().split(' ').length <= _wordsInARow &&
              PostFoodWords.namesFood(row)
          ? '${m[1]} '
          : m.group(0)!;
    });
  }

  static final _wordBefore = RegExp('[a-zåäöé] \$');
  static final _wordAfter = RegExp(' [a-zåäöé]');

  /// "Blanda alla torra ingredienser i en skål": the word is no heading there.
  static bool _isInsideSentence(Match match) {
    final word = match.group(0)!;
    if (word != 'ingredienser' && word != 'ingredients') return false;
    final from = match.start < 2 ? 0 : match.start - 2;
    return _wordBefore.hasMatch(match.input.substring(from, match.start)) &&
        _wordAfter.matchAsPrefix(match.input, match.end) != null;
  }

  /// Main preprocessing entry point.
  /// Combines all normalization steps for recipe text.
  static String preprocessText(String input) {
    String processed =
        IngredientLineSplitter.process(
          InlineBulletListSplitter.split(
            _joinLoneCounts(joinHyphenatedWords(input)),
          ),
        ).replaceAll(
          RegExp(r'\n[ \t]*\n(?:[ \t]*\n)*'),
          '\n$_paragraphMarker\n',
        );

    // A numbered step ("1. Smält smöret. Häll i grädden.") stays one step, so
    // its text sits out the splitters below. The marker keeps the line it
    // had: "1." still goes on its own line before a capital, as the sentence
    // split always put it. A pasted icon-font glyph in the slot range would be
    // read back as a step, so the range is cleared first.
    final steps = <String>[];
    processed = processed
        .replaceAll(_stepTextSlot, '')
        .split('\n')
        .map((line) {
          final text = line.trimLeft();
          final marker = stepMarker.matchAsPrefix(text);
          if (marker == null || steps.length >= _stepTextLimit) return line;
          final body = text.substring(marker.end).trim();
          if (body.isEmpty) return line;
          final head = text.substring(0, marker.end).trim();
          final gap = head.endsWith('.') && RegExp(r'^[A-ZÅÄÖ]').hasMatch(body)
              ? '\n'
              : ' ';
          steps.add(body);
          return '$head$gap${String.fromCharCode(_stepTextBase + steps.length - 1)}';
        })
        .join('\n');

    // Stage 1: Smart sentence splitting with decimal protection
    processed = smartSentenceSplit(processed);

    // Stage 2: Split concatenated ingredients (handles Instagram text without line breaks)
    processed = splitConcatenatedIngredients(processed);

    // Clean up social media formatting
    processed = cleanSocialMediaFormatting(processed);

    // Add line breaks after common ingredient headers. Word-bounded for the
    // same reason as the instruction headers below: unbounded, "ingredienser"
    // fired inside "ingredienserna" and cut a step in two.
    processed = processed.replaceAllMapped(
      SwedishWordBoundary.boundedRegExp(
        r'behöver är|ingredienser|du behöver|ingredients|what you need|shopping list',
        caseSensitive: false,
      ),
      (match) =>
          _isInsideSentence(match) ? match.group(0)! : '${match.group(0)}\n',
    );

    // Normalize instruction header variants before adding line breaks
    processed = processed.replaceAll(
      RegExp(r'gör\s*så\s*här', caseSensitive: false),
      'gör så här',
    );

    // Add line breaks after instruction headers.
    //
    // BOUNDED, and it has to be. Unbounded, `tillagning` matched INSIDE
    // `Tillagningstid`, cutting the label in half: the dish's own time left the
    // field and its tail joined the cooking steps. Counted 2026-08-05 across
    // `butlery-corpus`: 96 instruction lines beginning `Stid:` — capitalised,
    // because `_parseInstructionLine` upper-cases the first character after the
    // split — in 66 unverified `gold.json` seeds, all from the 2026-06-02
    // `potatisratter` shoot. (Not in `draft.json`: those were re-derived after
    // this fix, so the seeds are the surviving record.) Same trap for `steg`
    // (inside "stegvis"), `method` (inside "methodology") and `tillredning`.
    //
    // The INFLECTIONS are load-bearing, not tidiness. `RecipeSectionDetector.
    // isInstructionHeader` is still an unbounded `contains`, and
    // `text_import_strategy` DROPS any line it calls a header. So a bounded
    // pattern matching only the stem would leave "Instruktioner: Låt degen
    // jäsa" as one line, which that `contains` then classifies as a pure
    // header — deleting the step with it. Unbounded, the split used to cut
    // after "Instruktion" and the mangled remainder survived as a step. The
    // two predicates have to agree on the inflected forms or narrowing this
    // one silently loses content.
    //
    // They now agree on every BARE inflection, but NOT on compound TAILS: this
    // pattern leaves "Tillredningstid: 45 minuter" whole and that same
    // `contains` then drops it entirely, where the unbounded split at least
    // left half of it alive. Zero occurrences in 250 corpus pages, so it is a
    // known remaining gap rather than a closed one. The durable fix is bounding
    // `isInstructionHeader` itself, which belongs in its own change:
    // `recipe_section_detector.dart` is accepted-large and is the audited
    // heading/ingredient safety hinge.
    //
    // Dart's own `\b` cannot be used: it is ASCII-only, so it never fires after
    // å/ä/ö and fires spuriously beside them (BUT-1691). `caseSensitive: false`
    // is passed explicitly because SwedishWordBoundary defaults to true, and
    // dropping it would stop matching the capitalised headings every cookbook
    // page actually uses.
    processed = processed.replaceAllMapped(
      SwedishWordBoundary.boundedRegExp(
        r'gör så här|gör såhär|instruktion(?:erna|er|en)?|'
        r'tillredning(?:arna|ar|en)?|tillagning(?:en)?|steg(?:en|et)?|'
        r'instructions|method|directions|preparation',
        caseSensitive: false,
      ),
      // "Tillagning: ca 15 min" is the recipe's time, not a heading: cut
      // after the word, the label went missing and ": ca 15 min" was left
      // to be read as a step or an ingredient (BUT-2467).
      (match) =>
          match.group(0)!.toLowerCase().startsWith('tillagning') &&
              _timeAfterLabel.matchAsPrefix(match.input, match.end) != null
          ? match.group(0)!
          : '${match.group(0)}\n',
    );

    // A heading written with its colon ("Ingredienser: 1 gul lök, …") is cut
    // after the word, which leaves the colon opening the next line.
    processed = processed.replaceAll(_colonOpeningLine, '');

    // Add line breaks before common instruction words. Word-bounded: unbounded,
    // "skär" fired inside "solroskärnor" and "add" inside "graddsas", and the
    // fragment after the cut scored as an instruction, which ended the
    // ingredient block and dropped the quantity-less rows beneath it.
    // Case-sensitive: a new step starts with a capital, while the same verb in
    // lower case is the middle of a step ("Smält smöret och häll i smeten"),
    // and splitting there left "Smält smöret och." as a step of its own.
    processed = processed.replaceAllMapped(
      SwedishWordBoundary.boundedRegExp(
        r'Börja med|Sätt ugnen|Koka|Stek|Blanda|Häll|Lägg|Skär|Servera|Värm|Rör|Start by|Preheat|Cook|Fry|Mix|Pour|Add|Cut|Serve|Heat|Stir',
      ),
      (match) => '\n${match.group(0)}',
    );

    processed = processed.replaceAllMapped(
      _stepTextSlot,
      (m) => cleanSocialMediaFormatting(
        steps[m.group(0)!.codeUnitAt(0) - _stepTextBase],
      ).replaceAllMapped(_gluedSentence, (g) => '${g[1]}. ${g[2]}'),
    );

    // Fix measurement formatting (e.g., "2dl" -> "2 dl")
    processed = processed.replaceAllMapped(
      RegExp(r'(\d+(?:[,\.]\d+)?)(dl|cl|ml|kg|g|msk|tsk|st|krm)'),
      (match) => '${match.group(1)} ${match.group(2)}',
    );

    // Collapse the splitters' line breaks; only a typed paragraph break
    // comes back as a blank line.
    processed = processed.replaceAll(RegExp(r'\n+'), '\n');
    processed = processed.replaceAll('$_paragraphMarker\n', '\n');

    return processed.trim();
  }
}
