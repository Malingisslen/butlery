import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/refusal_reader.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/wish_text.dart';

/// Writes what [RefusalReader] can read, and the menu's own negations cannot,
/// in words both read alike (BUT-2666). Pure.
class RefusalRewrites {
  const RefusalRewrites._();

  /// [text] without the opinions of a wished food: "fisk som inte är torr".
  /// For the menu, whose own negations would refuse "är".
  static String withoutOpinions(String text, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    return text.replaceAllMapped(_opinion, (m) {
      final isWish =
          RefusalWords.isFood(WishText.fold(m[1]!), nouns) &&
          RefusalWords.opinions.contains(WishText.fold(m[2]!));
      return isWish ? m[1]! : m[0]!;
    });
  }

  static final _opinion = RegExp(
    r'(?<![a-zåäö])([a-zåäö]+)\s+som\s+(?:inte|ej)\s+är\s+(?:(?:för|så)\s+)?'
    r'([a-zåäö]+)(?=\s*(?:[,.;]|$))',
  );

  /// [text] with "nötter tål vi inte" as "utan nötter", which the menu's own
  /// negations read. It stays, and is asked about, beside anything but counts,
  /// meals and days, since "laxpasta, lök tål vi inte" may refuse both.
  static String ourNoFirst(String text, Lexicon lexicon) {
    return text.replaceAllMapped(RegExp('[^,;]+'), (clause) {
      final said = _ourNo.firstMatch(clause[0]!);
      final isRead =
          said != null &&
          _isOnlyNo(clause[0]!, lexicon) &&
          _isCounts(text.substring(0, clause.start), lexicon) &&
          _isCounts(text.substring(clause.end), lexicon);
      return isRead ? ' utan ${said[1]}' : clause[0]!;
    });
  }

  /// Whether [clause] refuses nothing but allergens by their own names. "Utan
  /// tahini" leaves out that word alone, and who cannot have it may not have
  /// sesame at all, so every other food is asked about.
  static bool _isOnlyNo(String clause, Lexicon lexicon) {
    final nouns = DeniedFood.allergenNouns(lexicon);
    final read = RefusalReader.read(clause, lexicon);
    return read.unclear == null &&
        read.wish.isEmpty &&
        read.foods.isNotEmpty &&
        read.foods.every((food) {
          final allergen = DeniedFood.allergenNamed(food, nouns);
          return allergen != null && !DeniedFood.isNoAllergen(allergen);
        });
  }

  static bool _isCounts(String text, Lexicon lexicon) =>
      WishText.tokens(text).every((word) => _isCount(word, lexicon));

  static bool _isCount(String word, Lexicon lexicon) =>
      int.tryParse(word) != null ||
      const {'på', 'och'}.contains(word) ||
      const [
        LexiconCategory.numbers,
        LexiconCategory.mealStems,
        LexiconCategory.dayNames,
      ].any((c) => lexicon.of(c).containsKey(word));

  static final _ourNo = RegExp(
    r'^\s*(.+?)\s+(?:vill|tål|äter|gillar)\s+(?:vi|jag)\s+(?:inte|ej)'
    r'(?:\s+ha)?\s*$',
  );
}
