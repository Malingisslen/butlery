/// Reads a recipe page that was copied off a website and pasted as text.
///
/// Sites print a list for the eye, not for copying: the amount on a line of
/// its own above or below its food, buttons between the rows, a menu above the
/// title. Read line by line, an amount then lands on the food next to it, so
/// the rows are put back together here before anything is parsed.
///
/// Pure function. It speaks only when the text has one ingredient list with a
/// heading, one method heading after it, and either split rows or the site's
/// buttons; any other text is returned as it came.
library;

import 'package:butlery/services/import/parsers/heading_word_lists.dart';
import 'package:butlery/services/parsing/yield_portions.dart';

abstract final class PastedPageText {
  static const int _minAmounts = 2;
  static const int _minPageLines = 1;

  /// Past this the text is a collection, and each heading costs a scan of it.
  static const int _maxListHeadings = 12;

  /// Lines above the list when the copying began at the recipe, not at the
  /// site's menu.
  static const int _shortHead = 25;

  /// How far down a heading such as "Fler recept" still names other recipes.
  static const int _otherRecipesReach = 60;

  static String clean(String text) {
    final lines = [
      for (final l in text.replaceAll('\r', '').split('\n'))
        l.replaceAll('\u00a0', ' '),
    ];
    final span = _span(lines);
    if (span == null) return text;
    final (:list, :method) = span;
    if (_holdsRecipe(lines.sublist(0, list))) return text;

    final printed = _withoutPageText(
      _joinedPortions(lines.sublist(list + 1, method)),
    );
    final rows = _joinedAmounts(printed);
    if (rows == null) return text;
    final split = !_sameLines(rows, printed);
    if (!split && !_hasPageAround(lines)) return text;
    final known = {for (final r in rows) _key(r)}..remove('');
    final below = lines.sublist(method + 1);
    final kept = _untilPageTail(below);
    if (_holdsRecipe(below.sublist(kept.length), comments: true)) return text;
    final steps = [
      for (final l in kept)
        if (!_button.hasMatch(l.trim()) &&
            !(_amountRow.hasMatch(l.trim()) && known.contains(_key(l))))
          l,
    ];
    final head = _joinedPortions(lines.sublist(0, list));
    final title = _title(head, rows);
    return [
      if (title != null) ...[title, ''],
      for (final l in head)
        if (l.trim() != title && _isFact(l)) l.trim(),
      if (portionsInText(lines[list]) case final n?) 'Portioner: $n',
      'Ingredienser',
      ...rows,
      '',
      'Gör så här',
      ..._withoutLoneNumbers(steps),
    ].join('\n');
  }

  /// Where the list and the method open. Tab labels ("INGREDIENSER" / "GÖR SÅ
  /// HÄR" over each other) have no amounts between them. Two lists mean two
  /// recipes, which the splitter reads.
  static ({int list, int method})? _span(List<String> lines) {
    final headings = lines.where((l) => _listHeading.hasMatch(l.trim())).length;
    if (headings > _maxListHeadings) return null;
    ({int list, int method})? found;
    for (var i = 0; i < lines.length; i++) {
      if (!_listHeading.hasMatch(lines[i].trim())) continue;
      var amounts = 0;
      for (var j = i + 1; j < lines.length; j++) {
        final line = lines[j].trim();
        if (_listHeading.hasMatch(line)) {
          // A tab label under the list, or the next list.
          if (!_hasAmountsBeforeMethod(lines, j)) continue;
          // Only a tab label has nothing but buttons under it.
          final between = lines.sublist(i + 1, j).map((l) => l.trim());
          if (between.every((l) => l.isEmpty || _button.hasMatch(l))) break;
          return null;
        }
        if (_methodHeading.hasMatch(line)) {
          if (amounts < _minAmounts) break;
          if (found != null) return null;
          found = (list: i, method: j);
          break;
        }
        if (_opensOnAmount.hasMatch(line)) amounts++;
      }
    }
    return found;
  }

  /// Whether the site's own buttons came along. A recipe someone typed has none
  /// and keeps every line, the notes above its list too.
  static bool _hasPageAround(List<String> lines) =>
      lines.map((l) => l.trim()).where(_button.hasMatch).length >=
      _minPageLines;

  /// Whether lines about to be left out hold a list or a method of their own.
  /// A row lost here never reaches the allergen tags.
  /// In [comments] a reader may name one measure ("2 dl mer mjölk").
  static bool _holdsRecipe(
    Iterable<String> region, {
    bool comments = false,
  }) {
    final lines = [
      for (final l in region)
        if (l.trim().isNotEmpty) l.trim().replaceFirst(_rowLead, ''),
    ];
    var rows = 0;
    for (final (i, line) in lines.indexed) {
      final next = i + 1 < lines.length ? lines[i + 1] : '';
      // A shop's menu prints "230 g" under the name of a product.
      final split = _amountOnly.hasMatch(line) && _lowercase.hasMatch(next);
      final row = split ? '$line $next' : line;
      if (_amountOnly.hasMatch(row)) continue;
      if (_measuredFood.hasMatch(row)) {
        rows += comments ? 1 : _minAmounts;
      } else if (_countedFood.hasMatch(row)) {
        rows++;
      }
      if (rows >= _minAmounts) return true;
      if (_methodHeading.hasMatch(line) && _isProse(next)) return true;
    }
    return false;
  }

  static bool _sameLines(List<String> a, List<String> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i] == b[i].trim()].every((s) => s);

  static bool _hasAmountsBeforeMethod(List<String> lines, int from) => lines
      .skip(from + 1)
      .map((l) => l.trim())
      .takeWhile((l) => !_methodHeading.hasMatch(l))
      .any(_opensOnAmount.hasMatch);

  /// The method down to where the site goes on with ratings, comments and
  /// other recipes. A line that says so above the first step is a button.
  static List<String> _untilPageTail(List<String> lines) {
    var steps = 0;
    for (var i = 0; i < lines.length; i++) {
      final t = lines[i].trim();
      if (steps > 0 &&
          (_pageTail.hasMatch(t) ||
              _maybeTail.hasMatch(t) && !_hasRowsBeforeTail(lines, i + 1))) {
        return lines.sublist(0, i);
      }
      if (t.split(_space).length >= 3 && !_button.hasMatch(t)) steps++;
    }
    return lines;
  }

  static bool _hasRowsBeforeTail(List<String> lines, int from) => lines
      .skip(from)
      .map((l) => l.trim())
      .takeWhile((l) => !_pageTail.hasMatch(l))
      .any(_kitchenRow.hasMatch);

  /// "Portioner" / "4 - 6", the label and its number on lines of their own.
  static List<String> _joinedPortions(List<String> lines) {
    final full = [
      for (final l in lines)
        if (l.trim().isNotEmpty) l,
    ];
    final joined = <String>[];
    for (var i = 0; i < full.length; i++) {
      final next = i + 1 < full.length ? full[i + 1].trim() : '';
      if (_portionWord.hasMatch(full[i].trim())) {
        if (_count.hasMatch(next) &&
            !(i + 2 < full.length && _count.hasMatch(full[i + 2].trim()))) {
          joined.add('Portioner: $next');
          i++;
        }
        continue;
      }
      joined.add(full[i]);
    }
    return joined;
  }

  static List<String> _withoutPageText(List<String> lines) {
    final kept = <String>[];
    var selector = 0;
    var afterList = false;
    for (final (i, line) in lines.indexed) {
      final t = line.trim();
      if (_portionSelector.hasMatch(t)) {
        selector = _selectorValues(lines.skip(i + 1));
        continue;
      }
      if (selector > 0) {
        selector--;
        continue;
      }
      if (_belowList.hasMatch(t)) afterList = true;
      if (_button.hasMatch(t) || _belowList.hasMatch(t)) continue;
      if (_listHeading.hasMatch(t)) continue;
      if (afterList && _conversion.hasMatch(t)) continue;
      kept.add(line);
    }
    return kept;
  }

  /// How many of [lines] are the choices of a portion selector: "2 4 6 8", or
  /// one number. A number after that is the first food's amount.
  static int _selectorValues(Iterable<String> lines) {
    final numbers = lines
        .map((l) => l.trim())
        .takeWhile(RegExp(r'^\d{1,2}$').hasMatch)
        .map(int.parse)
        .toList();
    var rising = numbers.isEmpty ? 0 : 1;
    while (rising < numbers.length && numbers[rising] > numbers[rising - 1]) {
      rising++;
    }
    return rising >= 3 ? rising : numbers.take(1).length;
  }

  /// [rows] with every amount on a line of its own put before its food.
  ///
  /// A cell of a copied table keeps its tab, and there the food comes first.
  /// Null when the lines do not say which food an amount belongs to: a wrong
  /// guess moves every amount in the list one food along.
  static List<String>? _joinedAmounts(List<String> rows) {
    final lines = <String>[];
    var inCell = <bool>[];
    for (final row in rows) {
      final cells = [
        for (final c in row.split('\t'))
          if (c.trim().isNotEmpty) c.trim(),
      ];
      if (cells.isEmpty) continue;
      if (cells.length == 2 &&
          _amountOnly.hasMatch(cells.last) &&
          !_amountOnly.hasMatch(cells.first)) {
        lines.add('${cells.last} ${cells.first}');
        inCell.add(false);
        continue;
      }
      lines.add(cells.join(' '));
      inCell.add(row.startsWith('\t') && _digit.hasMatch(row));
    }
    final table = inCell.where((c) => c).length >= _minAmounts;
    if (!table) inCell = List.filled(lines.length, false);
    bool amount(int i) =>
        i >= 0 &&
        i < lines.length &&
        (table ? inCell[i] : _amountOnly.hasMatch(lines[i]));
    bool food(int i) =>
        i >= 0 &&
        i < lines.length &&
        !amount(i) &&
        !lines[i].endsWith(':') &&
        (table || !_opensOnAmount.hasMatch(lines[i])) &&
        portionsInText(lines[i]) == null;
    final at = [
      for (var i = 0; i < lines.length; i++)
        if (amount(i)) i,
    ];
    final bool above;
    if (table || at.isEmpty) {
      above = table;
    } else {
      final side = _foodIsAbove(
        lines,
        fitsAbove: at.every((i) => food(i - 1)),
        fitsBelow: at.every((i) => food(i + 1)),
        first: at.first,
        last: at.last,
        below: [
          for (final i in at)
            if (i + 1 < lines.length) lines[i + 1],
        ],
      );
      if (side == null) return null;
      above = side;
    }
    final joined = <String>[];
    for (var i = 0; i < lines.length; i++) {
      if (above && food(i) && amount(i + 1)) {
        joined.add('${lines[i + 1]} ${lines[i]}');
        i++;
      } else if (!above && amount(i) && food(i + 1)) {
        joined.add('${lines[i]} ${lines[i + 1]}');
        i++;
      } else {
        joined.add(lines[i]);
      }
    }
    return joined;
  }

  /// Whether the amounts stand under their food. When both sides fit, the
  /// line left over tells: "salt" has no amount of its own, and a heading such
  /// as "Dressing" is written with a capital over foods that are not.
  static bool? _foodIsAbove(
    List<String> lines, {
    required bool fitsAbove,
    required bool fitsBelow,
    required int first,
    required int last,
    required List<String> below,
  }) {
    if (!fitsAbove && !fitsBelow) return null;
    if (fitsAbove != fitsBelow) return fitsAbove;
    final over = lines[first - 1];
    final overUnmeasured = _unmeasured.hasMatch(over);
    final underUnmeasured = _unmeasured.hasMatch(lines[last + 1]);
    if (overUnmeasured != underUnmeasured) return underUnmeasured;
    final capitals = below.where(_capital.hasMatch).length;
    if (_capital.hasMatch(over) && capitals * 2 < below.length) return false;
    return null;
  }

  /// The name among the lines above the list: a menu and links to other
  /// recipes can stand there too.
  static String? _title(List<String> head, List<String> rows) {
    final stems = {
      for (final r in rows)
        for (final w in _words(r))
          if (w.length >= 4) w.substring(0, w.length > 6 ? 6 : w.length),
    };
    final crumbs = {
      for (final l in head)
        if (_crumb.firstMatch(l.trim()) case final m?) m.group(1)!,
    };
    final fromTitle = head.length <= _shortHead;
    String? best;
    var bestScore = 0;
    var elsewhere = -_otherRecipesReach;
    for (var i = 0; i < head.length; i++) {
      final t = head[i].trim();
      if (t.isEmpty) continue;
      if (_otherRecipes.hasMatch(t)) elsewhere = i;
      if (_otherRecipesEnd.hasMatch(t)) elsewhere = -_otherRecipesReach;
      if (!_isName(t)) continue;
      final below = [
        for (final l in head.skip(i + 1))
          if (l.trim().isNotEmpty) l.trim(),
      ].take(3);
      final shared = _words(
        t,
      ).where((w) => stems.any((s) => w.contains(s))).toSet().length;
      final score =
          (below.any((l) => _underTitle.hasMatch(l) || _isProse(l)) ? 2 : 0) +
          (shared > 2 ? 2 : shared) +
          (fromTitle && best == null && i < 3 ? 2 : 0) +
          (!fromTitle && i >= head.length - _shortHead ? 2 : 0) +
          (crumbs.contains(t) ? 3 : 0) +
          (below.isEmpty ? 2 : 0) -
          (i - elsewhere < _otherRecipesReach ? 3 : 0);
      if (score > bestScore) {
        best = t;
        bestScore = score;
      }
    }
    return best;
  }

  static bool _isName(String t) =>
      t.length >= 4 &&
      t.length <= 80 &&
      !_isProse(t) &&
      !_isFact(t) &&
      !_button.hasMatch(t) &&
      !_menu.hasMatch(t) &&
      !_listHeading.hasMatch(t) &&
      !_methodHeading.hasMatch(t) &&
      !_underTitle.hasMatch(t) &&
      !t.endsWith('?') &&
      !t.endsWith('röst!') &&
      !t.contains(' / ') &&
      !t.contains('»') &&
      !t.contains('›') &&
      RegExp('^["”]?[A-ZÅÄÖÉ]').hasMatch(t) &&
      HeadingWordLists.recipeTrailerKind(t) == null &&
      !HeadingWordLists.isPageFurniture(t);

  static bool _isProse(String t) =>
      t.split(_space).length >= 7 && RegExp(r'[.!?]').hasMatch(t);

  /// Servings and times printed above the list.
  static bool _isFact(String line) {
    final t = line.trim();
    return t.isNotEmpty &&
        t.length <= 40 &&
        (portionsInText(t) != null || _time.hasMatch(t));
  }

  static List<String> _withoutLoneNumbers(List<String> lines) {
    final numbers = lines
        .where((l) => _loneNumber.hasMatch(l.trim()))
        .map((l) => int.parse(l.trim().replaceAll('.', '')))
        .toList();
    final counts =
        numbers.length >= 2 &&
        [for (var i = 0; i < 2; i++) numbers[i]].join() == '12';
    return [
      for (final l in lines)
        if (!counts || !_loneNumber.hasMatch(l.trim())) l,
    ];
  }

  static Iterable<String> _words(String s) => RegExp(
    '[a-zåäöéèü]+',
  ).allMatches(s.toLowerCase()).map((m) => m.group(0)!);

  static String _key(String s) =>
      s.toLowerCase().replaceAll(RegExp('[^a-z0-9åäö½¼¾]'), '');

  static final _capital = RegExp('^[A-ZÅÄÖÉ]');
  static final _unmeasured = RegExp(
    r'^(?:(?:svart|vit)?peppar|(?:fling|havs?|grov)?salt)(?![a-zåäö])|'
    r'salt\s+och\s+(?:svart|vit)?peppar|efter\s+smak|till\s+servering',
    caseSensitive: false,
  );
  static final _space = RegExp(r'\s+');
  static final _lowercase = RegExp('^[a-zåäöé]');
  static final _digit = RegExp(r'[\d½¼¾⅓⅔⅛]');
  static final _portionWord = RegExp(
    r'^(?:portioner|antal)\s*:?$',
    caseSensitive: false,
  );
  static final _count = RegExp(r'^\d{1,2}(?:\s*[-–]\s*\d{1,2})?$');
  static final _loneNumber = RegExp(r'^\d{1,2}\.?$');

  static final _listHeading = RegExp(
    r'^(?:ingredienser|ingredients|(?:det\s+här\s+)?(?:du\s+behöver|behöver\s+du))'
    r'(?:\s+(?:till|för)\s+\d+(?:\s*[-–]\s*\d+)?\s+(?:portioner|personer))?\s*[:.]?$',
    caseSensitive: false,
  );
  static final _methodHeading = RegExp(
    r'^(?:(?:gör\s+så\s+här|så\s*här\s+gör\s+du|så\s+gör\s+du|tillagning|'
    r'instruktioner|tillredning|gör\s+såhär|instructions|method|'
    r'så\s*(?:här\s+)?gjorde\s+(?:jag|vi))'
    r'(?:\s*[·•|-]\s*\d+\s+steg)?|'
    r'så\s+här\s+tillagar\s+du\s+receptet(?:\s*\([^)]*\))?)\s*[:.]?$',
    caseSensitive: false,
  );

  static const _number =
      r'(?:\d+(?:[.,]\d+)?(?:\s+\d/\d|\s?[½¼¾⅓⅔⅛])?|\d/\d|[½¼¾⅓⅔⅛])';
  static const _unit =
      r'(?:dl|cl|ml|l|liter|g|gram|kg|kilo|hg|msk|matsked(?:ar)?|tsk|'
      r'tesked(?:ar)?|krm|kryddmått|st|styck(?:en)?|paket|pkt|förp\.?|'
      r'frp|nät|förpackning(?:ar)?|burk(?:ar)?|klyft(?:a|or)|stjälk(?:ar)?|'
      r'skiv(?:a|or)|kruk(?:a|or)|påse|påsar|knippen?|kvist(?:ar)?|nyp(?:a|or)|'
      r'näv(?:e|ar)|ask(?:ar)?|tub(?:er)?|flask(?:a|or)|bit(?:ar)?|bunt(?:ar)?|'
      r'blad|huvud|cm)';
  static final _amountOnly = RegExp(
    '^(?:ca\\.?\\s+|ev\\.?\\s+)?$_number(?:\\s*[-–]\\s*$_number)?'
    '(?:\\s*$_unit)?\$',
    caseSensitive: false,
  );
  static final _opensOnAmount = RegExp(
    '^(?:ca\\.?\\s+|ev\\.?\\s+)?$_number(?![\\d.,]|\\s*(?:min|tim|port|ingredienser|betyg|%))',
    caseSensitive: false,
  );
  static final _amountRow = RegExp('^$_number', caseSensitive: false);
  static final _kitchenRow = RegExp(
    '^$_number\\s*(?:dl|msk|tsk|krm|st|cl|kg|g|förp\\.?|burk(?:ar)?|klyft(?:a|or))(?![a-zåäö])',
    caseSensitive: false,
  );

  static final _measuredFood = RegExp(
    '^$_number(?:\\s*[-–]\\s*$_number)?\\s*$_unit(?![a-zåäö])\\.?\\s+\\S*[a-zåäöé]',
    caseSensitive: false,
  );

  /// "2 ägg", not "18 ingredienser", "12 röster" or "29 augusti".
  static final _countedFood = RegExp(
    '^(?!\\d{4})$_number\\s+'
    '(?!ingrediens|röst|betyg|kommentar|recept|månad|stjärn|följ|comment|'
    '(?:min|minut|minuter|tim|timme|timmar|h|port|portion|portioner|pers|'
    'person|personer|steg|svar|sida|sidor|år|dag|dagar|vecka|veckor|jan|'
    'januari|feb|februari|mars|apr|april|maj|juni?|juli?|aug|augusti|sept?|'
    'september|okt|oktober|nov|november|dec|december|likes?|gillar|tips|av|'
    'bild|bilder|kcal|kj)(?![a-zåäö]))'
    '[a-zåäö]{2,}(?:\\s+\\S+){0,3}\$',
    caseSensitive: false,
  );

  /// What can stand before the amount of a row: a bullet, "ca", "ev.".
  static final _rowLead = RegExp(
    r'^(?:[•·*–—-]\s*)?(?:(?:ca|cirka|ev|eventuellt)\.?\s+)?',
    caseSensitive: false,
  );

  /// "120 g vetemjöl är ca 2 dl": a converter under the list repeats its rows.
  static final _conversion = RegExp(
    r'^≈|^beräknat\s+från\s|^ingår\.?$|är\s+ca\s|kcal|protein|kolhydrat|fibrer|\d\s*g\s+(?:fett|salt)$',
    caseSensitive: false,
  );
  static final _portionSelector = RegExp(
    r'^antal\s+portioner:?$',
    caseSensitive: false,
  );
  static final _belowList = RegExp(
    r'^(?:måttomvandlare|(?:mät|väg)\s+i\s+stället|näring(?:sinnehåll|svärden?)?'
    r'(?:\s+per\s+portion)?$|receptet\s+har\s+lagts\s+till)',
    caseSensitive: false,
  );

  /// Whole lines a site prints as buttons, adverts and switches.
  static final _button = RegExp(
    r'^(?:minska|öka|klar|annons|återställ|reset|spara|dela|skriv\s+ut|'
    r'fortsättning\s+efter\s+annonsen|visa\s+alla|\d+\s+ingredienser|'
    r'håll\s+skärmen\s+tänd|undvik\s+att\s+skärmen\s+släcks|'
    r'(?:öppna|starta)\s+(?:matlagningsläget?|lagaläget?)|'
    r'handla\s+via\s+\S+|läs\s+mer\s+om\s.*|se\s+receptet|'
    r'(?:spara)?\s*lägg\s+(?:till\s+|alla\s+)?i\s+inköpslistan?|'
    r'se\s+dina\s+inköpslistor|ha\s+med\s+dig\s+inköpslistan.*|'
    r'se\s+ingredienser\s+och\s+tillagningssteg.*|'
    r'dela\s+recept(?:et)?|(?:lägg\s+till\s+)?timer|\d+\s+sats(?:er)?|'
    r'insert\s+a\s+number.*|observera:\s+ändring.*|när\s+du\s+ändrar\s+antalet.*|'
    r'räkna\s+om\s.*mått.*|stäng\s+meny|kokaihop|start|startsida|hem|om\s+mig|'
    r'recept\s+a\s*[-–]\s*ö)$',
    caseSensitive: false,
  );

  /// What follows the method on a recipe site.
  static final _pageTail = RegExp(
    r'^(?:har\s+du\s+lagat\s+receptet|markera\s+(?:receptet\s+)?som\s+tillagat|'
    r'vad\s+tyckte\s+du|skapa\s+anteckning|bli\s+medlem$|'
    r'kommentarer(?:\s*\(\d+\))?:?$|\d+\s+kommentar(?:er)?$|inga\s+kommentarer|'
    r'(?:lämna|skriv|skicka)\s+(?:en\s+kommentar|ett\s+svar)|'
    r'(?:liknande|fler|upptäck\s+fler)\s+(?:\S+\s+)?recept|prova\s+även|om\s+du\s+gillade|fråga\s+\p{Lu}\p{L}+$|notis\s+om|'
    r'tags$|taggar$|etiketter:|upplagd\s+av|share\s+on|trackbacks|'
    r'skriv\s+ut\s+\S|tipsa\s+en\s+vän|spara\s+till\s+inköpslista|'
    r'har\s+du\s+några\s+frågor|få\s+de\s+senaste\s+nyheterna|save\s+recipe)',
    caseSensitive: false,
    unicode: true,
  );

  /// A site prints these after the method, and so may the one who wrote the
  /// recipe, with more of it below.
  static final _maybeTail = RegExp(
    r'^(?:kommentar:?$|näringsvärden?(?:$|[\s,:])|'
    r'näring\s+per\s+portion)',
    caseSensitive: false,
  );

  static final _time = RegExp(
    r'^(?:(?:tid|total\s*tid|tillagningstid)\s*:?\s*)?(?:ca\s+|under\s+|över\s+)?'
    r'\d+(?:\s*[-–]\s*\d+)?\s*(?:min(?:uter)?|tim(?:mar|me)?|h)(?![a-zåäö])\.?'
    r'(?:\s*\d+\s*min(?:uter)?)?$',
    caseSensitive: false,
  );

  /// What sites print right under a recipe's name.
  static final _underTitle = RegExp(
    r'^(?:betyg|recept\s*av|av:|från:?\s|kommentarer|\d+(?:[.,]\d+)?\s+betyg|'
    r'\(\d+\)$|\d+\s+röster|0\s+from|betygsätt|rösta\s+på|under\s+\d+\s+min|'
    r'\d+\s*(?:min|tim)(?![a-zåäö]))',
    caseSensitive: false,
  );
  static final _menu = RegExp(
    r'^(?:(?:alla\s+)?recept|recept\s*&\s*mat|favoriter|logga\s+in|inspiration|kundforum|'
    r'(?:hoppa|fortsätt|gå)\s+(?:direkt\s+)?till\s.*|sök(?:\s+.*)?|meny|tillbaka)$',
    caseSensitive: false,
  );

  /// The page's place in the site, "Hem / Recept / Waldorfsallad".
  static final _crumb = RegExp(r'^(?:.+\s[/›>]\s|(?:\.\.\.|…)\s?)(\S.{3,})$');
  static final _otherRecipes = RegExp(
    r'^(?:upptäck\s+fler|liknande\s+recept|fler\s+recept|populära)',
    caseSensitive: false,
  );
  static final _otherRecipesEnd = RegExp(
    r'^(?:recept\s*&\s*mat|fler\s+recept\s*[›>»]?)$',
    caseSensitive: false,
  );
}
