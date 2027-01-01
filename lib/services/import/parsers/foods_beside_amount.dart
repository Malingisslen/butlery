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
  /// [hasRows] says that the recipe has a row already.
  static ({List<String> rows, List<String> replaced}) of(
    String line, {
    required List<String> cut,
    required List<String> read,
    bool hasRows = true,
    bool Function(String) mayHoldOne = DishNameAllergens.mayHoldOne,
  }) {
    const none = (rows: <String>[], replaced: <String>[]);
    if (!hasRows) {
      const opens = DishNameAllergens.mayOpenList;
      if (of(line, cut: cut, read: read, mayHoldOne: opens).rows.isEmpty) {
        return none;
      }
    }
    // Nothing beside the amount: "3 ägg" alone was judged as the row it is.
    if (!WordsBesideAmount.between.hasMatch(line.trim()) &&
        _itemIn(line)?.text == line.trim()) {
      return none;
    }
    final rows = <String>[];
    final replaced = <String>[];
    var isMissing = false;
    for (final sentence in _spelled(
      line,
    ).split(WordsBesideAmount.sentenceEnd)) {
      final (:listed, :hasAmount) = _listedIn(sentence, mayHoldOne);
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
      final known = [...read, ...cut, ...rows];
      final rest = _unread(sentence, known, mayHoldOne).toList();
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
    return isMissing ? (rows: rows, replaced: replaced) : none;
  }

  /// What the list ended before, "och sen grädde" or "tillsammans med selleri":
  /// a food that no row names and that could make the recipe read as free.
  static Iterable<String> _unread(
    String sentence,
    List<String> read,
    bool Function(String) mayHoldOne,
  ) {
    return FoodsOverList.missingFrom([
      '',
      _withoutRefused(sentence),
    ], read).where(
      (food) => // "Doppa chokladbollen i 1 dl pärlsocker": the dish itself.
          !DishNameAllergens.addNothing(food, read) &&
          PostFoodWords.wordsOf(food).any(mayHoldOne),
    );
  }

  /// [sentence] without the foods it refuses: the one right after the no, and
  /// those joined to it as "selleri, grädde eller ägg". All else is read, since
  /// a food too many can be taken away and a lost one reads as free.
  static String _withoutRefused(String sentence) {
    final words = WordsBesideAmount.word.allMatches(sentence).toList();
    String wordAt(int i) =>
        i < 0 || i >= words.length ? '' : words[i][0]!.toLowerCase();
    bool isFoodAt(int i) => PostFoodWords.namesFood(wordAt(i));
    String gapBefore(int i) =>
        sentence.substring(words[i - 1].end, words[i].start).trim();
    var said = sentence;
    var isDenied = false;
    for (var i = 0; i < words.length; i++) {
      final isWithout = WordsBesideAmount.without.contains(wordAt(i));
      if (!isWithout && !WordsBesideAmount.no.contains(wordAt(i))) continue;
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
      if (WordsBesideAmount.urges.contains(wordAt(i - 1)) ||
          WordsBesideAmount.softens.contains(wordAt(i + 1))) {
        continue;
      }
      var at = i + 1;
      while (at < words.length &&
          gapBefore(at).isEmpty &&
          !isFoodAt(at) &&
          !WordsBesideAmount.without.contains(wordAt(at)) &&
          _saysNoFood(wordAt(at))) {
        at++;
      }
      if (at >= words.length || gapBefore(at).isNotEmpty || !isFoodAt(at)) {
        continue;
      }
      var last = at;
      for (var next = at + 1; next < words.length;) {
        if (WordsBesideAmount.or.contains(wordAt(next)) && isFoodAt(next + 1)) {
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
      .replaceAllMapped(WordsBesideAmount.shortened, (m) => '${m[1]} ');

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
      WordsBesideAmount.number.allMatches(row).map((m) => m[0]).join(' ');

  /// "Zhoug sist.", "Dukkah på toppen": the form says that something is put in,
  /// also when no list knows the word.
  static bool isAddedLast(String line) {
    final what = WordsBesideAmount.addedLast.firstMatch(line.trim())?.group(1);
    return what != null &&
        !IngredientRowJudge.opensOnVerb('$what,') &&
        !WordsBesideAmount.verb.hasMatch(what) &&
        !WordsBesideAmount.refusal.hasMatch(what) &&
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

  static ({List<_Item> listed, bool hasAmount}) _listedIn(
    String sentence,
    bool Function(String) mayHoldOne,
  ) {
    final parts = sentence.split(WordsBesideAmount.between);
    final items = List<_Item?>.filled(parts.length, null);
    final label = WordsBesideAmount.partLabel.firstMatch(sentence);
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
            !WordsBesideAmount.word
                .allMatches(said)
                .any((w) => PostFoodWords.namesFood(w[0]!))) {
          items[at] = _unknownIn(said);
          if (items[at] != null) _readAfter(parts, at, items);
        }
      }
    }
    final listed = [
      for (final (at, item) in items.indexed) ...[
        if (item != null && item != _Item.water) item,
        if (isAnyKnown) ?_unknownBeside(parts[at], item),
      ],
    ];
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
                  ).any(mayHoldOne),
        );
    return (listed: counts ? listed : const [], hasAmount: hasAmount);
  }

  static void _readAfter(List<String> parts, int at, List<_Item?> items) {
    int? unknownAt;
    for (var i = at + 1; i < parts.length; i++) {
      if (parts[i].trim().isEmpty) continue;
      // "citronsaft i både biffar och sås": the pair says where it goes.
      final part = parts[i].replaceFirst(WordsBesideAmount.next, '');
      final said = part.trim().split(WordsBesideAmount.goesOn);
      if (WordsBesideAmount.opensPair.hasMatch(parts[i - 1])) break;
      final after = said.first;
      if (_ends(after)) break;
      // "senap, i min gryta, och grädde".
      if (said.first.isEmpty) {
        if (_ends(part)) break;
        continue;
      }
      final item = _itemIn(part);
      if (item != null) {
        items[i] = item;
        // An unknown word between two foods is a food as well.
        if (unknownAt != null) {
          items[unknownAt] = _unknownIn(parts[unknownAt]);
        }
        unknownAt = null;
        // "grädde om du har", "grädde så blir det gott".
        if (_ends(part)) break;
        continue;
      }
      if (_unknownIn(after) == null) {
        if (_onlyDescribes(part)) continue;
        break;
      }
      if (WordsBesideAmount.state.hasMatch(parts[i - 1])) break;
      // "Giardiniera och zhoug": two in a row are two foods.
      if (unknownAt != null) items[unknownAt] = _unknownAfter(parts[unknownAt]);
      unknownAt = i;
    }
    // "Senap och zhoug": not a step, a tool or a description, so a food.
    if (unknownAt != null) {
      items[unknownAt] ??= _unknownAfter(parts[unknownAt]);
    }
  }

  /// "1 msk senap med zhoug", and "rör ner zhoug" after a measured food: what
  /// no list knows and the walk from the amount stops before.
  static _Item? _unknownBeside(String part, _Item? item) {
    final said = part.trim();
    final opens = item == null
        ? WordsBesideAmount.putsIn.firstMatch(said)
        : item.isKnown
        ? WordsBesideAmount.beside.firstMatch(said)
        : null;
    if (opens == null) return null;
    final rest = said.substring(opens.end);
    return PostFoodWords.namesFood(rest) ||
            WordsBesideAmount.refusal.hasMatch(said)
        ? null
        : _unknownIn(rest);
  }

  static _Item? _unknownAfter(String part) =>
      _unknownIn(part.trim().replaceFirst(WordsBesideAmount.next, ''));

  static void _readBefore(List<String> parts, int at, List<_Item?> items) {
    final unknown = <int, _Item>{};
    for (var i = at - 1; i >= 0 && items[i] == null; i--) {
      final part = parts[i].trim();
      if (part.isEmpty) continue;
      if (WordsBesideAmount.refusal.hasMatch(part)) return;
      final words = part.split(WordsBesideAmount.spaces);
      final foods = PostFoodWords.foodsAt(PostFoodWords.wordsOf(part));
      // "Jag tar zhoug och 1 msk senap", "blanda zhoug och 1 msk senap".
      final taken = foods.isEmpty
          ? (WordsBesideAmount.takes.firstMatch(part) ??
                    WordsBesideAmount.putsIn.firstMatch(part))
                ?.end
          : null;
      if (taken != null) {
        items[i] = _unknownIn(part.substring(taken));
        if (items[i] != null) {
          unknown.forEach((place, food) => items[place] = food);
        }
        return;
      }
      if (foods.isEmpty && !_ends(part)) {
        final own = _unknownIn(part);
        if (own == null) return;
        unknown[i] = own;
        continue;
      }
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
      unknown.forEach((place, food) => items[place] = food);
      unknown.clear();
      if (from > 0) return;
    }
    // "Zhoug och 1 msk senap": the sentence opens on them.
    unknown.forEach((place, food) => items[place] = food);
  }

  /// The food [part] opens on, with its amount and what is said of it: "lite
  /// riven selleri" of "lite riven selleri i min gryta".
  static _Item? _itemIn(String part) {
    final text = part.trim().split(WordsBesideAmount.goesOn).first.trim();
    final amount = _amountAt(text) ?? 0;
    final what = text
        .substring(amount)
        .replaceFirst(WordsBesideAmount.signs, '');
    if (_ends(what)) return null;
    // "2 förkoka pastan" is a numbered step, "2 dl hemgjord sås" is not.
    final mayBeUnknown =
        amount == 0 || !WordsBesideAmount.isCount.hasMatch(text) ? 1 : 0;
    final words = WordsBesideAmount.word
        .allMatches(text)
        .where((m) => m.start >= amount);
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
    final text = part.trim().split(WordsBesideAmount.goesOn).first.trim();
    // "Och 1 tsk zhoug", "och två skedar zhoug".
    final amount = _amountAt(text) ?? 0;
    // "A drizzle of zhoug" is no step.
    final measured = WordsBesideAmount.measured.firstMatch(text)?.end ?? 0;
    final from = amount > measured ? amount : measured;
    final words = [
      for (final m in WordsBesideAmount.word.allMatches(text.substring(from)))
        m[0]!,
    ];
    final said = words.where((w) => !_describes(w)).toList();
    if (said.isEmpty ||
        from == 0 &&
            !WordsBesideAmount.article.contains(words.first.toLowerCase()) &&
            WordsBesideAmount.opensStep(said.first) ||
        WordsBesideAmount.isThing(said) ||
        !said.any(WordsBesideAmount.onlyLetters.hasMatch)) {
      return null;
    }
    return _Item(
      said.join(' ').toLowerCase(),
      isKnown: false,
      amount: text.substring(0, from).trim(),
    );
  }

  static bool _onlyDescribes(String part) =>
      part.trim().split(WordsBesideAmount.spaces).every(_describes);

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
      WordsBesideAmount.refusal.hasMatch(part);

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
        return _amountAt(said) != null &&
            !WordsBesideAmount.isCount.hasMatch(said);
      });

  static int? _amountAt(String text) =>
      RunTogetherSigns.amount.firstMatch(text)?.end ??
      WordsBesideAmount.spelledOut.firstMatch(text)?.end;
}

class _Item {
  const _Item(this.text, {required this.isKnown, this.amount = ''});

  /// "The pasta water": no row, and what is listed beside it is read.
  static const water = _Item('', isKnown: true);

  final String text;

  /// The amount of an unknown food; a known one has it in [text].
  final String amount;

  String get said => '$amount $text'.trim();
  final bool isKnown;
}
