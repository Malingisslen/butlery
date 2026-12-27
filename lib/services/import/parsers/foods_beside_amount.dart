import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/words_beside_amount.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/foods_over_list.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/run_together_signs.dart';
import 'package:butlery/services/tagging/match_certainty.dart';

/// The foods a sentence lists together with an amount: "Jag tar alltid 1 msk
/// senap, selleri och grädde" (BUT-2754).
///
/// Such a line is no row, so only its amount was read, and the recipe read as
/// free of the rest. A food named in a sentence with no amount in its list is
/// left out (Malin 2026-12-22: only the recipe's own rows count).
abstract final class FoodsBesideAmount {
  /// The rows of [line], or none when its list names no food beside those in
  /// the [read] rows. [cut] is what was read of the line before: a row that says
  /// the same amount of the same food takes its place, and the rest stay.
  static ({List<String> rows, List<String> replaced}) of(
    String line, {
    required List<String> cut,
    required List<String> read,
  }) {
    // Nothing beside the amount: "3 ägg" alone was judged as the row it is.
    if (!_between.hasMatch(line.trim()) && _itemIn(line)?.text == line.trim()) {
      return (rows: const [], replaced: const []);
    }
    final rows = <String>[];
    final replaced = <String>[];
    var isMissing = false;
    for (final sentence in _spelled(line).split(_sentenceEnd)) {
      final (:listed, :hasAmount) = _listedIn(sentence);
      final from = rows.length;
      for (final row in listed) {
        final same = cut
            .where(
              (c) =>
                  row.isKnown ? _saysAllOf(c, row.text) : _names(c, row.text),
            )
            .toList();
        final isNew = _isNew(row, [
          ...read,
          // A cut "1 tsk zhoug och" is dropped later as a fragment.
          ...row.isKnown ? cut : const [],
          ...rows,
        ]);
        isMissing |= isNew;
        replaced.addAll(same);
        if (isNew || same.isNotEmpty) rows.add(row.said);
      }
      if (!hasAmount) continue;
      final rest = _unread(sentence, [...read, ...cut, ...rows]).toList();
      isMissing |= rest.isNotEmpty;
      // In the order they were written: "Jordnötter.2 dl mjölk".
      final said = sentence.toLowerCase();
      int placeOf(String row) => said.indexOf(row.toLowerCase());
      for (final food in rest) {
        final at = placeOf(food);
        final after = at < 0
            ? const <String>[]
            : [
                for (final c in cut)
                  if (!replaced.contains(c) && placeOf(c) > at) c,
              ];
        replaced.addAll(after);
        for (final row in [food, ...after]) {
          final next = rows.indexWhere(
            (r) => placeOf(r) > placeOf(row),
            from,
          );
          rows.insert(next < 0 || at < 0 ? rows.length : next, row);
        }
      }
    }
    return isMissing
        ? (rows: rows, replaced: replaced)
        : (rows: const [], replaced: const []);
  }

  /// What the list ended before, "och sen grädde" or "tillsammans med selleri":
  /// a food that no row names and that could make the recipe read as free.
  static Iterable<String> _unread(String sentence, List<String> read) {
    return FoodsOverList.missingFrom([
      '',
      _withoutRefused(sentence),
    ], read).where(
      (food) => // "Doppa chokladbollen i 1 dl pärlsocker": the dish itself.
          !DishNameAllergens.addNothing(food, read) &&
          PostFoodWords.wordsOf(food).any(DishNameAllergens.mayHoldOne),
    );
  }

  /// [sentence] without the foods it refuses: the one right after the no, and
  /// those joined to it as "selleri, grädde eller ägg". All else is read, since
  /// a food too many can be taken away and a lost one reads as free.
  static String _withoutRefused(String sentence) {
    final words = _word.allMatches(sentence).toList();
    String wordAt(int i) =>
        i < 0 || i >= words.length ? '' : words[i][0]!.toLowerCase();
    bool isFoodAt(int i) => PostFoodWords.namesFood(wordAt(i));
    String gapBefore(int i) =>
        sentence.substring(words[i - 1].end, words[i].start).trim();
    var said = sentence;
    var isDenied = false;
    for (var i = 0; i < words.length; i++) {
      final isWithout = _without.contains(wordAt(i));
      if (!isWithout && !_no.contains(wordAt(i))) continue;
      // "Inte grädde utan selleri" puts the celery in.
      if (isWithout && isDenied) {
        said = said.replaceRange(
          words[i].start,
          words[i].end,
          ' ' * wordAt(i).length,
        );
        continue;
      }
      isDenied = !isWithout;
      if (_urges.contains(wordAt(i - 1)) || _softens.contains(wordAt(i + 1))) {
        continue;
      }
      var at = i + 1;
      while (at < words.length &&
          gapBefore(at).isEmpty &&
          !isFoodAt(at) &&
          !_without.contains(wordAt(at)) &&
          _saysNoFood(wordAt(at))) {
        at++;
      }
      if (at >= words.length || gapBefore(at).isNotEmpty || !isFoodAt(at)) {
        continue;
      }
      var last = at;
      for (var next = at + 1; next < words.length;) {
        if (_or.contains(wordAt(next)) && isFoodAt(next + 1)) {
          last = next + 1;
          next += 2;
        } else if (gapBefore(next) == ',' && isFoodAt(next)) {
          next++;
        } else {
          break;
        }
      }
      final (from, to) = (words[at].start, words[last].end);
      said = said.replaceRange(from, to, ' ' * (to - from));
    }
    return said;
  }

  /// [line] with no full stop that ends an abbreviation and not a sentence.
  static String _spelled(String line) => line
      .replaceAll(WordsBesideAmount.forExample, ' ')
      .replaceAllMapped(_shortened, (m) => '${m[1]} ');

  /// Whether [line] was cut in two after its measure: "1 msk. Dijonsenap".
  static bool endsOnMeasure(String line) =>
      WordsBesideAmount.measureLast.hasMatch(line);

  static bool _saysAllOf(String cut, String row) =>
      _numbersOf(cut) == _numbersOf(row) &&
      PostFoodWords.foodsIn(
        row,
      ).toSet().containsAll(PostFoodWords.foodsIn(cut)) &&
      PostFoodWords.namesFood(cut);

  static String _numbersOf(String row) =>
      _number.allMatches(row).map((m) => m[0]).join(' ');

  /// "Zhoug sist.", "Dukkah på toppen": the form says that something is put in,
  /// also when no list knows the word.
  static bool isAddedLast(String line) {
    final what = _addedLast.firstMatch(line.trim())?.group(1);
    return what != null &&
        !IngredientRowJudge.opensOnVerb('$what,') &&
        !WordsBesideAmount.verb.hasMatch(what) &&
        !_refusal.hasMatch(what) &&
        what.split(' ').any((w) => !_saysNoFood(w));
  }

  static bool _isNew(_Item row, List<String> read) => row.isKnown
      ? FoodsOverList.missingFrom(['', row.text], read).isNotEmpty
      : !read.any((r) => _names(r, row.text));

  /// Whether [row] is of the unknown [food] alone. In a row that names another
  /// food as well the check can miss it: "1 msk senap samt zhoug".
  static bool _names(String row, String food) =>
      !PostFoodWords.namesFood(row) &&
      ' ${PostFoodWords.wordsOf(row).join(' ')} '.contains(
        ' ${PostFoodWords.wordsOf(food).join(' ')} ',
      );

  static ({List<_Item> listed, bool hasAmount}) _listedIn(String sentence) {
    final parts = sentence.split(_between);
    final items = List<_Item?>.filled(parts.length, null);
    final label = _partLabel.firstMatch(sentence);
    for (var at = 0; at < parts.length; at++) {
      if (items[at] != null) continue;
      final start = at == 0 && label != null
          ? label.end
          : _amountOfFoodIn(parts[at]);
      if (start == null || start > parts[at].length) continue;
      // "Till degen - blanda smöret" is a step.
      final own = _itemIn(parts[at].substring(start));
      if (own == null) continue;
      items[at] = own;
      _readAfter(parts, at, items);
      if (parts[at].substring(0, start).trim().isEmpty) {
        _readBefore(parts, at, items);
      }
    }
    // "1 tsk zhoug och 1 msk senap", and "1 tsk zhoug och ajvar" with no food
    // a list knows in it.
    final isAnyKnown = items.any((i) => i != null);
    for (final (at, part) in parts.indexed) {
      for (final m in RunTogetherSigns.wordStart.allMatches(part)) {
        final said = part.substring(m.start);
        if (items[at] != null || !_hasMeasure(said)) break;
        if (_amountAt(said) == null) continue;
        if (isAnyKnown) {
          items[at] = _unknownIn(said);
        } else if (WordsBesideAmount.unitFirst.hasMatch(said) &&
            !_word
                .allMatches(said)
                .any((w) => PostFoodWords.namesFood(w[0]!))) {
          items[at] = _unknownIn(said);
          if (items[at] != null) _readAfter(parts, at, items);
        }
      }
    }
    final listed = items.nonNulls.where((i) => i != _Item.water).toList();
    final isBesideWater = items.contains(_Item.water);
    final hasAmount = listed.isNotEmpty || parts.any(_hasMeasure);
    // "Forma 16 biffar", "koka i 3 dl vatten": one food alone is a row only
    // when leaving it out could make the recipe read as free of something.
    final counts =
        listed.length > 1 ||
        listed.any(
          (i) =>
              isBesideWater && !i.isKnown ||
              !WordsBesideAmount.cookingWater.hasMatch(i.text) &&
                  PostFoodWords.wordsOf(
                    i.text,
                  ).any(DishNameAllergens.mayHoldOne),
        );
    return (listed: counts ? listed : const [], hasAmount: hasAmount);
  }

  static void _readAfter(List<String> parts, int at, List<_Item?> items) {
    int? unknownAt;
    for (var i = at + 1; i < parts.length; i++) {
      if (parts[i].trim().isEmpty) continue;
      // "citronsaft i både biffar och sås": the pair says where it goes.
      final said = parts[i].trim().split(_goesOn);
      if (WordsBesideAmount.opensPair.hasMatch(parts[i - 1])) break;
      final after = said.first.replaceFirst(WordsBesideAmount.next, '');
      if (_ends(after)) break;
      // "senap, i min gryta, och grädde".
      if (said.first.isEmpty) {
        if (_ends(parts[i])) break;
        continue;
      }
      final item = _itemIn(parts[i]);
      if (item != null) {
        items[i] = item;
        // An unknown word between two foods is a food as well.
        if (unknownAt != null) {
          items[unknownAt] = _unknownIn(parts[unknownAt]);
        }
        unknownAt = null;
        // "grädde om du har", "grädde så blir det gott".
        if (_ends(parts[i])) break;
        continue;
      }
      if (_unknownIn(after) == null) {
        if (_onlyDescribes(parts[i])) continue;
        break;
      }
      if (unknownAt != null || WordsBesideAmount.state.hasMatch(parts[i - 1])) {
        break;
      }
      unknownAt = i;
    }
    // "Senap och zhoug": a word that nothing here knows as a step, a tool or a
    // description is a food the recipe cannot be read as free without.
    if (unknownAt != null) {
      items[unknownAt] ??= _unknownIn(
        parts[unknownAt].trim().replaceFirst(WordsBesideAmount.next, ''),
      );
    }
  }

  static void _readBefore(List<String> parts, int at, List<_Item?> items) {
    for (var i = at - 1; i >= 0 && items[i] == null; i--) {
      final part = parts[i].trim();
      if (_refusal.hasMatch(part)) return;
      final words = part.split(_spaces);
      final foods = PostFoodWords.foodsAt(PostFoodWords.wordsOf(part));
      // "Jag tar zhoug och 1 msk senap".
      final taken = foods.isEmpty
          ? WordsBesideAmount.takes.firstMatch(part)?.end
          : null;
      if (taken != null) items[i] = _unknownIn(part.substring(taken));
      if (foods.isEmpty ||
          !part.toLowerCase().endsWith(foods.last.food) ||
          foods.last.food.split(' ').length > words.length) {
        return;
      }
      var from = words.length - foods.last.food.split(' ').length;
      while (from > 0 && _saysNoFood(words[from - 1])) {
        from--;
      }
      items[i] = _Item(words.sublist(from).join(' '), isKnown: true);
      if (from > 0) return;
    }
  }

  /// The food [part] opens on, with its amount and what is said of it: "lite
  /// riven selleri" of "lite riven selleri i min gryta".
  static _Item? _itemIn(String part) {
    final text = part.trim().split(_goesOn).first.trim();
    final amount = _amountAt(text) ?? 0;
    final what = text.substring(amount).replaceFirst(_signs, '');
    if (_ends(what)) return null;
    // "2 förkoka pastan" is a numbered step, "2 dl hemgjord sås" is not.
    final mayBeUnknown = amount == 0 || !_isCount.hasMatch(text) ? 1 : 0;
    final words = _word.allMatches(text).where((m) => m.start >= amount);
    var unknown = 0;
    int? end;
    for (final word in words) {
      final names = PostFoodWords.namesFood(word[0]!);
      if (names) {
        end = word.end;
        continue;
      }
      if (end != null) continue;
      if (!_saysNoFood(word[0]!) && ++unknown > mayBeUnknown) return null;
    }
    if (end != null && WordsBesideAmount.itsWater.hasMatch(text)) {
      return _Item.water;
    }
    return end == null ? null : _Item(text.substring(0, end), isKnown: true);
  }

  /// What [part] names when it is no food any list knows. All but a step, a
  /// tool and a description is one, since a food that is missed reads as free
  /// and a word too many only as unknown.
  static _Item? _unknownIn(String part) {
    final text = part.trim().split(_goesOn).first.trim();
    // "Och 1 tsk zhoug", "och två skedar zhoug".
    final amount = _amountAt(text) ?? 0;
    // "A drizzle of zhoug" is no step.
    final measured = WordsBesideAmount.measured.firstMatch(text)?.end ?? 0;
    final from = amount > measured ? amount : measured;
    final words = [
      for (final m in _word.allMatches(text.substring(from))) m[0]!,
    ];
    final said = words.where((w) => !_describes(w)).toList();
    if (said.isEmpty ||
        from == 0 &&
            !WordsBesideAmount.article.contains(words.first.toLowerCase()) &&
            WordsBesideAmount.opensStep(said.first) ||
        WordsBesideAmount.isThing(said) ||
        !said.any(_onlyLetters.hasMatch)) {
      return null;
    }
    return _Item(
      said.join(' ').toLowerCase(),
      isKnown: false,
      amount: text.substring(0, from).trim(),
    );
  }

  static bool _onlyDescribes(String part) =>
      part.trim().split(_spaces).every(_describes);

  /// More than [_saysNoFood], for a word that would be a food nobody knows.
  static bool _describes(String word) =>
      _saysNoFood(word) || WordsBesideAmount.describes(word);

  static bool _saysNoFood(String word) {
    final w = word.toLowerCase();
    return WordsBesideAmount.filler.contains(w) ||
        WordsBesideAmount.participle.hasMatch(w) ||
        RunTogetherSigns.prepared.hasMatch(w) ||
        MatchCertainty.describes(w) ||
        MatchCertainty.describesInEnglish(w);
  }

  static bool _ends(String part) =>
      IngredientRowJudge.opensOnVerb('${part.trim()},') ||
      WordsBesideAmount.verb.hasMatch(part) ||
      WordsBesideAmount.isStep(part) ||
      _refusal.hasMatch(part);

  /// Where in [part] an amount of food begins.
  static int? _amountOfFoodIn(String part) {
    for (final m in RunTogetherSigns.wordStart.allMatches(part)) {
      final said = part.substring(m.start);
      if (_amountAt(said) != null) {
        return _itemIn(said) == null ? null : m.start;
      }
    }
    return null;
  }

  /// "1 msk", also where what follows is no list: "1 msk senap utan socker".
  static bool _hasMeasure(String part) =>
      RunTogetherSigns.wordStart.allMatches(part).any((m) {
        final said = part.substring(m.start);
        return _amountAt(said) != null && !_isCount.hasMatch(said);
      });

  static int? _amountAt(String text) =>
      RunTogetherSigns.amount.firstMatch(text)?.end ??
      _spelledOut.firstMatch(text)?.end;

  static RegExp _re(String s) => RunTogetherSigns.signOf(s);

  /// Not at "eller" and "/": a choice is one row, read as a choice.
  static final _between = _re(
    r'\s*[,;]\s+|\s*[()]\s*|\s+[+&]\s+|(?:^|\s+)(?:och|samt|and|plus)\s+',
  );

  /// A small letter after the full stop goes on from "el." or "inkl.".
  static final _sentenceEnd = RunTogetherSigns.signOf(
    r'(?<=[\p{L})][.!?])\s+(?!\p{Ll})',
    cs: true,
  );
  static final _partLabel = _re(
    r'^\s*(?:till|för|for)\s+(?:the\s+)?\p{L}+\s*(?::|\s[–-])\s*(?!\d)',
  );
  static final _spelledOut = _re(
    r'^(?:(?:en|ett|två|tre|fyra|fem|sex|ett par|någon|något|några|a|an|a couple of|a few|one|two|three|four|'
    r'five|six|half a)\s+(?:\p{L}+\s+){0,2}'
    r'(?:(?:mat|te)?sked(?:ar)?|spoon(?:ful)?s?|deciliter|näve|nävar|handfull|skvätt|klick|klunk|'
    r'handfuls?|pinch|splash|dollop|knob|'
    '${RunTogetherSigns.unit})(?!\\p{L})(?:\\s+of(?!\\p{L}))?|'
    r'(?:(?:två|tre|fyra|fem|sex|two|three|four|five|six)\s+|'
    r'(?:ett|en|an|one)\s+(?=ägg|egg)))',
  );

  /// Where what is said of the food goes over into the rest of the sentence.
  static final _goesOn = _re(
    r'[.!?:]|(?:^|\s)(?:i|på|till|för|som|när|så|innan|tills|om|per|in|on|to|for|'
    r'into|when|until|as|if|ur|från|from|which|brukar)(?!\p{L})|\sthat(?!\p{L})',
  );

  static final _refusal = _re(
    r'(?<!\p{L})(?:utan|inte|ej|aldrig|ingen|inga|inget|men|istället|stället|'
    r'mot|without|not|no|never|but|instead)(?!\p{L})',
  );

  static const _no = {
    'inte', 'ej', 'aldrig', 'ingen', 'inga', 'inget', 'not', 'no', 'never', //
  };
  static const _without = {'utan', 'without'};
  static const _or = {'eller', 'or'};

  /// "Glöm inte grädden", "varför inte lite selleri".
  static const _urges = {'glöm', 'missa', 'varför', 'why'};

  /// "Inte bara senap", "inte för mycket selleri".
  static const _softens = {
    'bara', 'minst', 'för', 'så', 'mycket', 'glömma', 'only', 'just', 'too', //
    'much', 'forget',
  };
  static final _shortened = _re(
    r'(?<!\p{L})(ca|ev|msk|tsk|krm|dl|cl|ml|st|kg|hg|g|gr|pkt|förp|tbsp|tsp|'
    r'oz|lbs?)\.(?=\s*[\p{L}\d(])',
  );
  static final _addedLast = _re(
    r'^((?:lite\s+)?\p{L}{3,}(?:\s\p{L}{3,})?)\s+(?:(?:allra\s|till\s)?sist|'
    r'till\s(?:servering|garnering|topping)|på\stoppen|efter\ssmak|'
    r'on\stop|to\sserve|to\staste|to\sgarnish)\.?$',
  );
  static final _onlyLetters = _re(r'\p{L}{3}');
  static final _word = _re(r"\p{L}+(?:[-'’]\p{L}+)*");
  static final _signs = _re(r'^[^\p{L}]+');
  static final _isCount = _re(
    '^(?:${RunTogetherSigns.about}${RunTogetherSigns.num})\\s+(?!${RunTogetherSigns.unit}(?!\\p{L}))',
  );
  static final _number = RegExp(r'\d+');
  static final _spaces = RegExp(r'\s+');
}

class _Item {
  const _Item(this.text, {required this.isKnown, this.amount = ''});

  /// "The pasta water": no row, and what is listed beside it is read.
  static const water = _Item('', isKnown: true);

  final String text;

  /// The amount of an unknown food; a known one has it in [text].
  final String amount;

  String get said => '$amount $text'.trim();

  /// Whether a word list knows the food.
  final bool isKnown;
}
