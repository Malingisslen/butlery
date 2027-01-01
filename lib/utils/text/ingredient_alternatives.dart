import 'package:butlery/constants/preparation_words.dart';
import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// The alternatives one ingredient line offers: "smör eller margarin",
/// "smör/margarin", "majsmjöl alt. vetemjöl", "olja, t.ex. rapsolja",
/// "margarin (eller smör)". An allergen verdict has to see every one of them,
/// since the cook may pick any (BUT-2549).
abstract final class IngredientAlternatives {
  static const _b = SwedishWordBoundary.before;
  static const _a = SwedishWordBoundary.after;
  static const _sep = '\u0001';

  static const _example =
      '${_b}t\\.\\s?ex\\.?|${_b}t\\s?ex$_a|'
      '${_b}till exempel$_a|${_b}exempelvis$_a|${_b}ex\\.|${_b}typ$_a|'
      '${_b}såsom$_a';

  // Text that ends on a word offering a choice: "smör eller (margarin)".
  static final RegExp _afterChoice = RegExp(
    '(?:$_b(?:eller|el\\.|alt\\.|alternativt)|/)\\s*\$',
  );

  // "och/eller" first, so the slash rule below does not leave "och" behind.
  static const _choiceSeparators = [
    r'\s*,?\s*och\s*/\s*eller\s+',
    '\\s*,?\\s+$_b(?:eller|or)$_a\\s*',
    // "el." only after a word: "2 el. smör" is two tablespoons.
    '(?<=[a-zåäö])\\s*,?\\s+${_b}el(?:\\.\\s*|$_a\\s*)',
    '\\s*,?\\s+${_b}alt(?:\\.\\s*|$_a\\s*)',
    '\\s*,?\\s+${_b}alternativt$_a\\s*',
    '\\s*,?\\s+(?:som\\s+)?(?:$_example)\\s*',
    r'(?<=[a-zåäöéè])\s*/\s*(?=[a-zåäöéè])',
  ];

  // "olja, ev. smör" and "salt + peppar" add a food rather than offer one in
  // place of another, so they split a line without making it a choice.
  static const _addingSeparators = [
    '\\s*,\\s*(?:${_b}ev\\.|${_b}ev$_a|${_b}eventuellt$_a)\\s*',
    r'(?<=[a-zåäöéè])\s*\+\s*(?=[a-zåäöéè])',
    // "half and half" is one food.
    r'(?<=[a-z])(?<!\bhalf)\s+and\s+(?=[a-z])',
  ];

  static final RegExp _inline = RegExp(
    [..._choiceSeparators, ..._addingSeparators].join('|'),
  );
  static final RegExp _inlineChoice = RegExp(_choiceSeparators.join('|'));

  static final RegExp _parenthesis = RegExp(r'\(([^()]*)\)');

  // A parenthesis that offers another ingredient, as against "(saften)" or
  // "(rumstempererat)", which say something about this one.
  static const _offerWords =
      'eller|or|el\\.|alt\\.|alternativt|t\\.\\s?ex\\.?|t\\s?ex|till exempel|'
      'exempelvis|typ|gärna|eller gärna|'
      'kan bytas(?: ut)? mot|byt(?: gärna)? mot|ersätt med|kan ersättas med|'
      'går (?:även|också) bra med|funkar (?:även|också) med';
  static final RegExp _offerBefore = RegExp(
    '^(?:$_offerWords|ev\\.|ev|eventuellt|optional|e\\.\\s?g\\.?|for example)\\s+(.+)\$',
  );
  static final RegExp _offerBeforeChoice = RegExp(
    '^(?:$_offerWords)\\s+(.+)\$',
  );
  static final RegExp _parenAddition = RegExp(r'^(?:och|samt|and)\s+(.+)$');
  static final RegExp _offerAfter = RegExp(
    r'^(.+?)\s+(?:funkar|fungerar|går)\s+(?:också|även)(?:\s+bra)?$|'
    r'^(.+?)\s+istället$',
  );

  static final RegExp _optional = RegExp(
    '^(?:${_b}eller$_a\\s*|${_b}ev\\.\\s*|${_b}ev$_a\\s*|${_b}eventuellt$_a\\s*|'
    '${_b}optional$_a\\s*|${_b}gärna$_a\\s*|${_b}valfritt$_a\\s*)+',
  );

  /// Every alternative in [line], in the order written, each still carrying
  /// its own amount ("smör eller ½ dl olja" gives "smör" and "½ dl olja").
  /// A line without alternatives comes back as itself. An optional marker
  /// ("ev. jordnötter") is dropped from the front of each, since an optional
  /// ingredient is still one the cook may add.
  ///
  /// [isKnown] says whether a name is a food the app knows; it decides where
  /// "lime- eller citronsaft" cuts "citronsaft" to make "limesaft".
  static List<String> split(
    String line, {
    bool Function(String)? isKnown,
    bool choicesOnly = false,
  }) {
    var text = line.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return const [];

    final offered = <String>[];
    // Innermost first, so a parenthesis inside another one is read before
    // the one around it.
    for (var before = ''; before != text;) {
      before = text;
      text = text.replaceAllMapped(_parenthesis, (m) {
        final inner = m.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
        final offer = _offerIn(inner, choicesOnly: choicesOnly);
        final prefix = m.input.substring(0, m.start);
        final nested =
            '('.allMatches(prefix).length > ')'.allMatches(prefix).length;
        if (nested) return offer == null ? ' $inner ' : ' eller $offer ';
        if (offer != null) {
          offered.add(offer);
          return ' ';
        }
        if (!choicesOnly) {
          final addition = _parenAddition.firstMatch(inner)?.group(1);
          if (addition != null && !describesOnly(addition)) {
            offered.add(addition);
            return ' ';
          }
        }
        // "smör eller (margarin)": the parenthesis is the alternative.
        if (_afterChoice.hasMatch(prefix)) return ' $inner ';
        // Any other parenthesis describes the food before it and stays
        // out, so "(tärning + vatten)" is not read as two alternatives.
        return ' ';
      });
    }
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    final parts = <String>[
      ..._splitInline(text, choicesOnly),
      for (final offer in offered) ..._splitInline(offer, choicesOnly),
    ];
    return _withHeads(parts, isKnown ?? (_) => false).toSet().toList();
  }

  /// The alternatives [line] offers in place of one another, or null when it
  /// offers none, or when it also ADDS a food ("smör + olja", "olja, ev.
  /// smör", "sallad (ev. valnötter)"): such a line may be cooked with more
  /// than one of its parts, so no single part stands for it.
  static List<String>? choices(String line, {bool Function(String)? isKnown}) {
    final all = split(line, isKnown: isKnown);
    if (all.length < 2) return null;
    final offered = split(line, isKnown: isKnown, choicesOnly: true);
    if (offered.length != all.length) return null;
    for (var i = 0; i < all.length; i++) {
      if (offered[i] != all[i]) return null;
    }
    return all;
  }

  static String? _offerIn(String inner, {bool choicesOnly = false}) {
    final before = (choicesOnly ? _offerBeforeChoice : _offerBefore).firstMatch(
      inner,
    );
    if (before != null) return before.group(1);
    final after = _offerAfter.firstMatch(inner);
    return after?.group(1) ?? after?.group(2);
  }

  /// The parentheses in [line] that offer another ingredient, as written:
  /// "(eller smör)" in "margarin (eller smör)", "(margarin)" in "smör eller
  /// (margarin)", but not "(saften)".
  static List<String> offers(String line) => [
    for (final m in _parenthesis.allMatches(line))
      if (_offerIn(m.group(1)!.trim().toLowerCase()) != null ||
          _afterChoice.hasMatch(line.substring(0, m.start).toLowerCase()))
        m.group(0)!,
  ];

  static List<String> _splitInline(String text, bool choicesOnly) => [
    for (final part
        in text
            .replaceAll(choicesOnly ? _inlineChoice : _inline, _sep)
            .split(_sep))
      if (_clean(part).isNotEmpty) _clean(part),
  ];

  static String _clean(String part) => part
      .replaceFirst(RegExp(r'^[^:]*:\s+(?=\S)'), '')
      .trim()
      .replaceFirst(RegExp(r'^[,;:]+\s*'), '')
      .replaceFirst(RegExp(r'\s*[,;:]+$'), '')
      .replaceFirst(_optional, '')
      .trim();

  /// "gul eller röd lök" and "lime- eller citronsaft" name one food twice
  /// and write it once: the first alternative borrows from the one after it
  /// ("gul lök", "limesaft"). Only a lone adjective or a word ending in "-"
  /// borrows, so "vetemjöl eller glutenfri mjölmix" keeps "vetemjöl" whole.
  static List<String> _withHeads(
    List<String> parts,
    bool Function(String) isKnown,
  ) {
    if (parts.length < 2) return parts;
    final out = <String>[];
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      final next = i < parts.length - 1 ? _head(parts[i + 1]) : null;
      if (next == null) {
        out.add(part);
      } else if (part.endsWith('-')) {
        final words = part.substring(0, part.length - 1).split(' ');
        final stem = words.removeLast();
        out.add([...words, _completed(stem, next, isKnown)].join(' '));
      } else if (describesOnly(part)) {
        out.add('$part $next');
      } else {
        out.add(part);
      }
    }
    return out;
  }

  /// [name] without the words in front that only describe it or say how
  /// much: "smält smör" is "smör", "eventuellt ½ dl grädde" is "½ dl
  /// grädde", "annan fisk" is "fisk". The last word always stays.
  static String withoutDescription(String name) {
    final words = name
        .toLowerCase()
        .replaceAll(RegExp('[,;:]'), ' ')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    var start = 0;
    while (start < words.length - 1 &&
        (_describes(words[start]) || _fillers.contains(words[start]))) {
      start++;
    }
    return words.sublist(start).join(' ');
  }

  /// The word the alternative before it shares: the first one after any
  /// adjectives ("grahams- eller grovt rågmjöl" shares "rågmjöl").
  static String _head(String part) {
    final words = part.split(' ');
    return words.firstWhere(
      (w) => !_describes(w) && RegExp('[a-zåäö]').hasMatch(w),
      orElse: () => words.last,
    );
  }

  /// "kokt, kall och pressad" before "eller mosad potatis": words that say
  /// how the food is, with no food among them.
  static bool describesOnly(String part) {
    final words = part
        .replaceAll(RegExp('[,;]'), ' ')
        .split(' ')
        .where((w) => w.isNotEmpty && w != 'och');
    return words.isNotEmpty && words.every(_describes);
  }

  static bool _describes(String word) =>
      _adjectives.contains(word) || PreparationWords.shouldRemove(word);

  /// [stem] joined to the end of [word] it shares: the longest ending that
  /// makes a known food with the stem, else the longest ending that is a
  /// known food on its own, else the stem alone.
  static String _completed(
    String stem,
    String word,
    bool Function(String) isKnown,
  ) {
    for (var cut = 1; cut <= word.length - 3; cut++) {
      if (isKnown('$stem${word.substring(cut)}')) {
        return '$stem${word.substring(cut)}';
      }
    }
    for (var cut = 2; cut <= word.length - 3; cut++) {
      if (isKnown(word.substring(cut))) return '$stem${word.substring(cut)}';
    }
    return stem;
  }

  // Descriptors that are never an ingredient on their own. A word missing
  // here stays its own alternative; unknown to the registry, it holds the
  // line at "ej kontrollerat" rather than letting it through.
  // dart format off
  static const _adjectives = {
    'gul', 'gula', 'röd', 'röda', 'vit', 'vita', 'grön', 'gröna', 'svart',
    'svarta', 'blå', 'brun', 'bruna', 'rosa', 'lila', 'vanlig', 'vanliga',
    'färsk', 'färska', 'fryst', 'frysta', 'djupfryst', 'djupfrysta', 'torkad',
    'torkade', 'torkat', 'konserverad', 'konserverade', 'stor', 'stora',
    'liten', 'små', 'mellan', 'medelstor', 'medelstora', 'mellanstor',
    'mellanstora', 'grov', 'grova', 'grovt', 'fin', 'fina', 'fint', 'hel',
    'hela', 'krossad', 'krossade', 'riven', 'rivet', 'rivna', 'hackad',
    'hackade', 'rökt', 'rökta', 'kokt', 'kokta', 'lätt', 'mager', 'magra',
    'söt', 'söta', 'stark', 'starka', 'mild', 'milda', 'ljus', 'ljusa', 'mörk',
    'mörka', 'turkisk', 'grekisk', 'naturell', 'osaltad', 'osaltat', 'saltat',
    'saltad', 'skivad', 'skivade', 'kall', 'kallt', 'kalla', 'smält',
    'smälta', 'avsvalnat', 'avsvalnad', 'rumsvarmt', 'rumsvarm', 'rumsvarma',
    'rumstempererat', 'rumstempererad', 'nypressad', 'nypressat',
    'färskpressad', 'benfri', 'benfria', 'grovmalen', 'finmalen', 'nymald',
    'svag', 'ljummet', 'mjölig', 'neutral', 'neutrala', 'mosad', 'pressad',
    'mald', 'siktat', 'siktad', 'siktade', 'klippt', 'klippta', 'färskriven',
    'färskrivet', 'färskrivna', 'färskpressat', 'magert', 'okokt', 'okokta',
    'jungfru', 'portionsbit', 'portionsbitar',
  };

  // Words for an amount or a choice that the parser leaves in a name.
  static const _fillers = {
    'ev', 'ev.', 'eventuellt', 'gärna', 'valfritt', 'valfri', 'lite', 'några',
    'få', 'droppar', 'knippa', 'nypa', 'stånd', 'annan', 'annat', 'andra',
    'hälften', 'motsvarande', 'mängd', 'per', 'person', 'bit', 'skvätt',
  };
  // dart format on
}
