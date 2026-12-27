import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/import/prose_layout.dart';
import 'package:butlery/services/import/yield_layout.dart';
import 'package:butlery/services/parsing/yield_portions.dart';

/// Finds a recipe's title on a page block by where headings sit, not by which
/// line comes first.
///
/// A photographed cookbook page opens with the foot of the previous recipe, a
/// page header ("Potatis på flera sätt") or a caption, so the first line is
/// often not the title. The title is the heading closest above the recipe's
/// first ingredient row, with the introduction in between.
///
/// Pure function, shared by `TextImportStrategy` so that file does not grow.
class RecipeTitlePicker {
  RecipeTitlePicker._();

  /// Import option set on blocks cut from a photographed page.
  static const String photoPageOption = 'photoPage';

  /// How many lines the introduction between a title and the first
  /// ingredient may take. A reflowed intro paragraph is one or two lines.
  static const int _maxLinesAboveAnchor = 8;

  static const int _maxTitleWords = 6;

  /// A title label some pages print before the name ("Veckans recept: ...").
  static final _titleLabel = RegExp(
    r'^(?:(?:veckans|dagens|månadens|helgens|vårt)\s+)?recept\s*:\s*',
    caseSensitive: false,
  );

  /// The title a recipe should carry, or '' when [raw] is no title at all: a
  /// sentence cut off mid-way ("Och här kommer ännu ett...") or page furniture
  /// ("Början på sidans innehåll"). A leading "Veckans recept:" is dropped.
  static String cleanedTitle(String raw) {
    final t = raw.trim().replaceFirst(_titleLabel, '').trim();
    if (t.endsWith('...') || t.endsWith('…')) return '';
    final lower = t.toLowerCase();
    if (HeadingWordLists.isPageFurniture(t) ||
        HeadingWordLists.pageFurniture.contains(lower)) {
      return '';
    }
    return t;
  }

  /// "Kanelbullar - NEFF" from neff.example is "Kanelbullar": what stands
  /// after the dash goes when the address opens on the same name.
  static String withoutSiteName(String title, String url) {
    final at = title.lastIndexOf(_dash);
    final host = Uri.tryParse(url.trim())?.host.replaceFirst('www.', '');
    if (at < 1 || host == null) return title;
    final site = _asInAddress(title.substring(at + 3));
    return site.length > 2 && _asInAddress(host).startsWith(site)
        ? title.substring(0, at).trim()
        : title;
  }

  static final _dash = RegExp(r'\s[–—|-]\s');

  static String _asInAddress(String name) => name
      .toLowerCase()
      .replaceAll(RegExp('[åä]'), 'a')
      .replaceAll('ö', 'o')
      .replaceAll('é', 'e')
      .replaceAll(RegExp('[^a-z0-9]'), '');

  /// How far down a page the first method heading may sit when the page
  /// opens on ingredient rows.
  static const int _maxListLines = 45;

  static final _quantity = RegExp(
    r'(?:\d+(?:[,.]\d+)?\s*[½¼¾⅓⅔]?|[½¼¾⅓⅔])\s*'
    r'(dl|cl|ml|l|kg|hg|g|msk|tsk|st|krm|burk|pkt|påse|klyfta)\b',
    caseSensitive: false,
  );

  /// A row that opens with an amount is an ingredient even without a unit
  /// ("3 ägg"); a lone number is a folio.
  static final _leadingAmount = RegExp(r'^\s*\d+(?:[,.]\d+)?\s+\S');

  /// Picture and page references that sit beside a title but are not part of
  /// it ("Bild sidan 78", "Ovan t v", "recept sidan 76").
  static final _pageReference = RegExp(
    r'\b(sidan|sid\.|bild|foto|ovan|nedan)\b',
    caseSensitive: false,
  );

  /// Labels a recipe card or social post prints above its facts. They head a
  /// block of the page, never the recipe.
  static const _cardLabels = {
    'recept',
    'tillagningstid',
    'förberedelsetid',
    'tid',
    'portioner',
    'ingredienser',
    'näringsvärde',
    'svårighetsgrad',
  };

  static final _terminalPunctuation = RegExp(r'[.,:;!?]$');

  /// The title, or null when the block shows no heading above its first
  /// ingredient and the caller should fall back to its own rule.
  ///
  /// [lines] are the block's non-empty lines, trimmed.
  static String? pick(List<String> page, {required bool photoPage}) {
    final lines = photoPage
        ? [
            for (var i = 0; i < page.length; i++)
              if (!_besideTitle.hasMatch(page[i]) ||
                  i == 0 ||
                  !_isHeading(page[i - 1]))
                page[i],
          ]
        : page;
    if (photoPage) {
      return _titleOnPage(lines) ??
          _nearestHeading(lines, photoPage: true) ??
          _headingOverText(lines);
    }
    return _nearestHeading(lines, photoPage: false);
  }

  /// The heading closest above the first amount, or above the method.
  static String? _nearestHeading(
    List<String> lines, {
    required bool photoPage,
  }) {
    final anchor = _firstIngredientRow(lines);
    if (anchor < 0) return null;
    if (anchor == 0) return photoPage ? _titleBelowList(lines) : null;
    // Pasted text opens on its own title, so a first-line heading stands. Only
    // a photographed page can open on the foot of the previous recipe, and
    // there a heading in line one may be the page header instead.
    if (!photoPage && _isHeading(lines.first)) return null;
    final lowest = anchor - _maxLinesAboveAnchor;
    var found = -1;
    for (var i = anchor - 1; i >= 0 && i >= lowest; i--) {
      if (!(photoPage ? _isPageHeading(lines, i) : _isHeading(lines[i]))) {
        continue;
      }
      found = i;
      break;
    }
    if (found < 0) return photoPage ? _titleBelowList(lines) : null;
    // A short heading right over the first row ("Smuldeg") names a part of the
    // recipe when the recipe's own title sits above an introduction.
    if (_endOfHeading(lines, found, anchor) == anchor) {
      final title = _titleAboveIntroduction(lines, found, lowest);
      if (title >= 0) found = title;
    }
    return _withContinuation(lines, found, anchor);
  }

  /// Some cookbooks print the ingredient lists at the top of the page and each
  /// recipe's title above its method further down. The title is then the first
  /// heading that is followed by running text.
  static String? _titleBelowList(List<String> lines) {
    final last = lines.length - 1;
    for (var i = 1; i < last && i <= _maxListLines; i++) {
      if (!_isPageHeading(lines, i)) continue;
      final next = _endOfHeading(lines, i, lines.length);
      if (next >= lines.length) return null;
      if (_isIntroduction(lines[next]) ||
          RecipeSectionDetector.instructionScore(lines[next]) >= 2) {
        return _withContinuation(lines, i, lines.length);
      }
    }
    return null;
  }

  static int _titleAboveIntroduction(
    List<String> lines,
    int group,
    int lowest,
  ) {
    var sawIntroduction = false;
    for (var i = group - 1; i >= 0 && i >= lowest; i--) {
      if (_isIntroduction(lines[i])) {
        sawIntroduction = true;
      } else if (sawIntroduction && _isHeading(lines[i])) {
        return i;
      }
    }
    return -1;
  }

  static bool _isIntroduction(String line) {
    final t = line.trim();
    return t.split(RegExp(r'\s+')).length >= 7 || t.endsWith('.');
  }

  static int _endOfHeading(List<String> lines, int at, int anchor) {
    var next = at + 1;
    while (next < anchor && _isContinuation(lines[next])) {
      next++;
    }
    return next;
  }

  /// A heading set on two lines ("Nordtysk" / "lapskojs") reads as one title.
  static String _withContinuation(List<String> lines, int at, int anchor) {
    final title = StringBuffer();
    // "Sachsiska" / "Kesokakor": both lines may open with a capital.
    if (at > 0 && _origin.hasMatch(lines[at - 1].trim())) {
      title.write('${lines[at - 1].trim()} ');
    }
    title.write(lines[at].trim());
    var next = at + 1;
    while (next < anchor && _isContinuation(lines[next])) {
      title.write(' ${lines[next].trim()}');
      next++;
    }
    return title.toString();
  }

  static int _firstIngredientRow(List<String> lines) {
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].trim();
      if (_quantity.hasMatch(t) ||
          _leadingAmount.hasMatch(t) ||
          YieldLayout.isYieldLine(t) ||
          RecipeSectionDetector.isIngredientHeader(t.toLowerCase())) {
        return i;
      }
    }
    return -1;
  }

  /// The first name on the page with running text under it.
  static String? _headingOverText(List<String> lines) {
    for (var i = 0; i < lines.length - 1; i++) {
      if (!_isPageHeading(lines, i)) continue;
      final next = _endOfHeading(lines, i, lines.length);
      if (next < lines.length && _isIntroduction(lines[next])) {
        return _withContinuation(lines, i, next);
      }
    }
    return null;
  }

  /// The title over the line that opens the ingredient list, on a page that may
  /// begin with the end of another recipe and its amounts.
  static String? _titleOnPage(List<String> lines) {
    for (var at = 1; at < lines.length; at++) {
      if (!isYieldHeading(lines[at]) &&
          !_needsHeading.hasMatch(lines[at]) &&
          !RecipeSectionDetector.isIngredientHeader(lines[at])) {
        continue;
      }
      final small = _smallLetterTitle(lines, at);
      if (small != null) return small;
      for (var i = at - 1; i >= 0 && i >= at - _maxLinesAboveAnchor; i--) {
        if (_isPageHeading(lines, i)) {
          return _withContinuation(lines, _overSubtitle(lines, i), at);
        }
      }
      break;
    }
    // A book that prints its titles in small letters sets them over the first
    // ingredient, or over the method when the list stands beside it.
    final row = _firstIngredientRow(lines);
    final small = row > 0 ? _smallLetterTitle(lines, row) : null;
    if (small != null) return small;
    for (var i = 1; i < lines.length; i++) {
      if (RecipeSectionDetector.instructionScore(lines[i]) >= 2 &&
          lines[i].split(_space).length > _maxTitleWords) {
        return _smallLetterTitle(lines, i, belowList: true);
      }
    }
    return null;
  }

  /// "kycklingsoppa" / "med avokado" / "& chipotlechili" right over line [at].
  static String? _smallLetterTitle(
    List<String> lines,
    int at, {
    bool belowList = false,
  }) {
    var from = at;
    while (from > 0 && at - from < _maxSmallTitleLines) {
      final line = lines[from - 1].trim();
      if (!_isSmallLetterName(line)) break;
      from--;
      final joined =
          _joinsOn.hasMatch(line) ||
          (from > 0 && _leadsOn.hasMatch(lines[from - 1].trim()));
      if (!joined) break;
    }
    if (from == at || _joinsOn.hasMatch(lines[from].trim())) return null;
    if (from > 0) {
      final above = lines[from - 1].trim();
      // Under a list a line in small letters is the rest of a row ("och
      // borstade") unless something finished stands above it.
      if (belowList &&
          !above.endsWith('.') &&
          !YieldLayout.isYieldLine(above) &&
          !_folioHeader.hasMatch(above)) {
        return null;
      }
      if (_leadsOn.hasMatch(above) || above.endsWith(',')) return null;
      // The second half of a name that opens with a capital ("Janssons" /
      // "frestelse").
      if (_isHeading(above)) return null;
    }
    final title = lines.sublist(from, at).map((l) => l.trim()).join(' ');
    return title[0].toUpperCase() + title.substring(1);
  }

  static bool _isSmallLetterName(String line) {
    final t = line.replaceAll(_inParenthesis, '').trim();
    if (t.isEmpty || t.split(_space).length > _maxTitleWords) return false;
    return (_joinsOn.hasMatch(t) || t[0] != t[0].toUpperCase()) &&
        !t.contains(RegExp(r'[\d,:]')) &&
        t.contains(RegExp(r'[a-zåäöé]{4}')) &&
        !_terminalPunctuation.hasMatch(t) &&
        !isSentencePiece(t) &&
        !RecipeSectionDetector.isSectionHeader(t) &&
        !RecipeSectionDetector.isInstructionHeader(t) &&
        RecipeSectionDetector.instructionScore(t) < 2;
  }

  /// A name set over its translation or byline ("Burgundisk gryta" / "Boeuf
  /// bourguignon") when running text stands above both. The heading at the top
  /// of a page is the chapter instead.
  static int _overSubtitle(List<String> lines, int at) =>
      at >= 2 &&
          _isPageHeading(lines, at - 1) &&
          _isIntroduction(lines[at - 2]) &&
          at + 1 < lines.length &&
          _isIntroduction(lines[at + 1])
      ? at - 1
      : at;

  /// A heading that is not the first line of a broken sentence. "Kyckling med"
  /// is judged with the "jordärtskockor" on the line below.
  static bool _isPageHeading(List<String> lines, int at) =>
      _isHeading(lines[at]) &&
      !isSentencePiece(_withContinuation(lines, at, lines.length));

  /// "Klicka smeten i smord och mjölad", "En god och festlig tårta att bjuda",
  /// "för året. Ibland är potati-": lines of running text, never a name.
  static bool isSentencePiece(String line) {
    final t = line.trim();
    return t.endsWith('-') ||
        t.contains(RegExp(r'[.!?]\s')) ||
        _leadsOn.hasMatch(t) ||
        _sentenceOpening.hasMatch(t) && t.split(_space).length >= 5 ||
        IngredientRowJudge.opensOnVerb(t) ||
        IngredientRowJudge.hasInnerVerb(t);
  }

  static const int _maxSmallTitleLines = 4;
  static final _space = RegExp(r'\s+');
  static final _inParenthesis = RegExp(r'\([^)]*\)');

  /// "10 soppor, sallader och snacks": the page number and its chapter.
  static final _folioHeader = RegExp(
    r'^\d{1,3}\s+[a-zåäö]{4,}(?:,\s[a-zåäö]+)*\soch\s[a-zåäö]+$',
  );

  static final _besideTitle = RegExp(
    r'^(?:bild(?:en)?(?:er)?\s+(?:på\s+)?(?:sidan|sid|s|härintill|ovan|nedan)\.?(?:\s*\d+)?|'
    r'grundrecept|recept\s+för\s+många)$',
    caseSensitive: false,
  );

  static final _needsHeading = RegExp(
    r'^(?:det\s+här|detta)\s+(?:behövs|behöver\s+du)\s*:?$',
    caseSensitive: false,
  );

  static final _origin = RegExp(r'^[A-ZÅÄÖ][a-zåäö]{3,}ska?$');

  static final _joinsOn = RegExp(
    r'^(?:med|och|eller|samt|på|i|från|à|a|&|\+)\s',
    caseSensitive: false,
  );
  static final _leadsOn = RegExp(
    r'(?:^|\s)(?:med|och|eller|samt|på|i|från|till|av|för|som|att|om|en|ett|'
    r'den|det|de|är|kan|även|ska|à|&|\+)$',
    caseSensitive: false,
  );
  static final _sentenceOpening = RegExp(
    r'^(?:en|ett|den|det|de|här|när|om|utom|så|då|att|som|man|vi|jag|'
    r'klicka|lossa|smält)\s',
    caseSensitive: false,
  );

  static bool _isHeading(String line) {
    final t = line.trim();
    if (t.length < 3 || t.length > 60) return false;
    if (t.split(RegExp(r'\s+')).length > _maxTitleWords) return false;
    if (t.contains(RegExp(r'[\d:]'))) return false;
    if (!t.contains(RegExp(r'[A-Za-zÅÄÖåäöÉé]{4}'))) return false;
    if (ProseLayout.isTailLabel(t)) return false;
    if (_cardLabels.contains(t.toLowerCase())) return false;
    if (HeadingWordLists.isPageFurniture(t) ||
        HeadingWordLists.looksLikeHandle(t)) {
      return false;
    }
    if (_terminalPunctuation.hasMatch(t)) return false;
    if (_pageReference.hasMatch(t)) return false;
    final first = t[0];
    if (first != first.toUpperCase() || first == first.toLowerCase()) {
      return false;
    }
    final letters = t.replaceAll(RegExp(r'[^A-Za-zÅÄÖåäöÉé]'), '');
    if (letters.length >= 2 && t == t.toUpperCase()) return false;
    final lower = t.toLowerCase();
    return !RecipeSectionDetector.isSectionHeader(t) &&
        !RecipeSectionDetector.isIngredientHeader(lower) &&
        !RecipeSectionDetector.isInstructionHeader(lower) &&
        RecipeSectionDetector.instructionScore(t) < 2;
  }

  static bool _isContinuation(String line) {
    final t = line.trim();
    if (t.isEmpty || t.split(RegExp(r'\s+')).length > 4) return false;
    if (t.contains(RegExp(r'\d')) || _terminalPunctuation.hasMatch(t)) {
      return false;
    }
    final first = t[0];
    if (first != first.toLowerCase() || first == first.toUpperCase()) {
      return false;
    }
    return RecipeSectionDetector.instructionScore(t) < 2;
  }
}
