part of 'foods_beside_amount.dart';

/// The unknown foods a sentence still holds once its list is read, wherever in
/// it they stand: "Zhoug, rör om, och 1 msk senap" (BUT-2816). The list is
/// walked from its amount and stops at a step or an aside, and what stands on
/// the other side was lost.
abstract final class _LeftInSentence {
  static Iterable<_Item> of(String sentence, List<String> read) sync* {
    if (!_measuresFood(sentence)) return;
    final said = _ServingTip.without(sentence)
        .replaceAll(WordsBesideAmount.lastOver, '')
        .replaceAll(WordsBesideAmount.aside, ' , ')
        .replaceAll(WordsBesideAmount.label, ' , ');
    var isState = false;
    final parts = [
      for (final part in said.split(WordsBesideAmount.between)) part.trim(),
    ];
    for (final (at, text) in parts.indexed) {
      // "Until the batter is smooth and pale": the state goes on, up to
      // "and top with zhoug".
      isState |= WordsBesideAmount.state.hasMatch(text);
      if (text.isEmpty) continue;
      // "Tvätta och skala 1 kilo morötter": two steps, and not a food.
      final isStep =
          at == 0 &&
          !text.contains(' ') &&
          at + 1 < parts.length &&
          WordsBesideAmount.joins(said, text) &&
          FoodsBesideAmount._ends(parts[at + 1]);
      if (_foodPutInBy(text) ??
              _foodWithKnown(text) ??
              (isState || isStep ? null : _foodAloneIn(text))
          case final item?
          when item.text.split(' ').length <= _mostWords &&
              !WordsBesideAmount.saysNoFood.hasMatch(item.text) &&
              !read.any((row) => FoodsBesideAmount._names(row, item.text))) {
        yield item;
      }
    }
  }

  /// "Zhoug", "lite zhoug", between two steps or asides.
  static _Item? _foodAloneIn(String text) {
    if (FoodsBesideAmount._ends(text) || PostFoodWords.namesFood(text)) {
      return null;
    }
    final item = FoodsBesideAmount._unknownIn(text);
    // "13 röster": a count of something no list knows is no food.
    return item != null &&
            item.amount.isEmpty &&
            WordsBesideAmount.number.hasMatch(text)
        ? null
        : item;
  }

  /// "Toppa den gärna med zhoug", "ringla över zhoug".
  static _Item? _foodPutInBy(String text) {
    if (WordsBesideAmount.refusal.hasMatch(text)) return null;
    for (final m in WordsBesideAmount.putsInLate.allMatches(text)) {
      final rest = text.substring(m.end);
      final head = rest.split(WordsBesideAmount.goesOn).first;
      if (PostFoodWords.namesFood(head)) continue;
      if (FoodsBesideAmount._unknownIn(rest) case final item?) return item;
    }
    return null;
  }

  /// "Pannkakor med zhoug": what a known food is served with.
  static _Item? _foodWithKnown(String text) {
    if (WordsBesideAmount.refusal.hasMatch(text)) return null;
    for (final m in WordsBesideAmount.withWord.allMatches(text)) {
      final words = PostFoodWords.wordsOf(text.substring(0, m.start));
      final foods = PostFoodWords.foodsAt(words);
      if (foods.isEmpty || !words.join(' ').endsWith(foods.last.food)) continue;
      final rest = text.substring(m.end);
      if (PostFoodWords.namesFood(rest.split(WordsBesideAmount.goesOn).first)) {
        continue;
      }
      if (FoodsBesideAmount._unknownIn(rest) case final item?) return item;
    }
    return null;
  }

  /// More words than this that no list knows are a clause and not a food.
  static const _mostWords = 2;

  static bool _measuresFood(String sentence) => sentence
      .split(WordsBesideAmount.between)
      .any(
        (part) => RunTogetherSigns.wordStart.allMatches(part).any((m) {
          final said = part.substring(m.start);
          final amount = FoodsBesideAmount._amountAt(said);
          return amount != null &&
              (WordsBesideAmount.unitFirst.hasMatch(said) ||
                  WordsBesideAmount.word
                      .allMatches(said, amount)
                      .take(_wordsToFood)
                      .any((w) => PostFoodWords.namesFood(w[0]!)));
        }),
      );

  /// "2 dl riktigt god grädde" has its food within this many words.
  static const _wordsToFood = 4;
}

/// "Servera med zhoug": what a dish is served with is a tip and no food in it
/// (Malin 2027-01-01). Whatever may lie on the dish or go into it is read: a
/// food too many can be taken away, and a lost one reads as free.
abstract final class _ServingTip {
  static String without(String sentence) {
    final said = StringBuffer();
    var from = 0;
    for (final m in WordsBesideAmount.servesWith.allMatches(sentence)) {
      if (m.start < from) continue;
      final end = _endOf(sentence, m.end);
      // "Servera i skålar och avsluta med grädde": the "med" is another step's.
      if (WordsBesideAmount.goesToStep.hasMatch(m[0]!) ||
          WordsBesideAmount.onTheDish.hasMatch(
            sentence.substring(m.start, end),
          )) {
        continue;
      }
      said.write('${sentence.substring(from, m.start)} , ');
      from = end;
    }
    return '$said${sentence.substring(from)}';
  }

  /// Up to the first step after the tip: "… med ris och rör ner zhoug".
  static int _endOf(String sentence, int from) {
    final rest = sentence.substring(from);
    var end = WordsBesideAmount.putsInLate.firstMatch(rest)?.start;
    final marks = WordsBesideAmount.goesToStep.allMatches(rest).toList();
    for (final (at, mark) in marks.indexed) {
      if (end != null && end <= mark.start) break;
      final next = at + 1 < marks.length ? marks[at + 1].start : rest.length;
      if (FoodsBesideAmount._ends(rest.substring(mark.end, next))) {
        end = mark.end;
      }
    }
    return from + (end ?? rest.length);
  }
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
