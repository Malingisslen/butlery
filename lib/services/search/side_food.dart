import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/free_words.dart';
import 'package:butlery/services/search/wish_text.dart';

/// Which foods beside a no are more often refused as well than wished for:
/// "mjölk, nötallergi", "smör, nötallergi". Pure.
class SideFood {
  const SideFood._();

  /// What a person may well ask for beside something it must be free from.
  static const wishable = {
    'fisk',
    'skaldjur',
    'kräftdjur',
    'blötdjur',
    'ägg',
    'kött',
    'fläsk',
    'nötkött',
  };

  /// Butter, cheese and sauces: what goes into a dish and is no dinner.
  /// "Köttfärssås", "frukost", "kycklingbröst" and "grillost" are not.
  static final _addition = RegExp(
    '^(?:[a-z]*(?:smor|gradde|yoghurt|yogurt|kvarg|filmjolk|graddfil|'
    '(?<!fars)sas|dressing|majonnas|margarin|buljong)'
    '|(?:creme|fraiche|farskost|(?!grill|fru|hus)[a-z]*(?<![krpm]|br)ost)'
    '|fil|aioli|pesto|ketchup|tamari|miso|parmesan|mozzarella|cheddar|feta|'
    'mascarpone|ricotta|keso|kesella)'
    r'(?:n|en|et|er|ar|or|arna|erna|orna)?$',
  );

  static bool isRarelyWished(String word, Map<String, String> nouns) {
    final allergen = DeniedFood.allergenNamed(word, nouns);
    return allergen != null && !wishable.contains(allergen) ||
        _addition.hasMatch(word);
  }

  /// [unsure], when it is a food that a search for something else to be free
  /// from may refuse too: "smör, nötfritt", but not "pannkakor mjölk", nor
  /// "ost och glutenfritt" and "laktosfri mjölk", which are what they say.
  static String? refusedIn(
    String text,
    String? unsure,
    Map<String, String> nouns,
    Lexicon lexicon,
  ) {
    if (unsure == null || !isRarelyWished(WishText.fold(unsure), nouns)) {
      return null;
    }
    final parts = [
      for (final m in WishText.wordOrComma.allMatches(WishText.prepare(text)))
        m.group(0)!,
    ];
    if (!parts.any((word) => isAllergyWord(word, lexicon))) return null;
    if (FreeWords.isAskedFor(text, unsure)) return null;
    final at = parts.indexOf(unsure);
    final before = at > 0 ? parts[at - 1] : '';
    final isKind =
        RegExp(r'fria?$').hasMatch(before) &&
        allergenFreeKey(before, lexicon) != null;
    return isKind ? null : unsure;
  }

  /// Whether the food at [i] of [parts] (words and commas of [text]) is wished
  /// for all the same: "med ost", "pasta med ost och grädde", "pesto utan
  /// nötter", "äggfri majonnäs". An allergen by its own name needs "med" right
  /// before it.
  static bool isInDish(
    List<String> parts,
    int i,
    String text,
    Map<String, String> nouns,
    Lexicon lexicon,
  ) {
    if (i > 0 && parts[i - 1] == 'med') return true;
    if (DeniedFood.allergenNamed(WishText.fold(parts[i]), nouns) != null) {
      return false;
    }
    // [parts] may have lost the "med" to the no before it: "utan nötter, med
    // ost".
    final typed = ' ${WishText.prepare(text)} ';
    final before = parts.sublist(parts.sublist(0, i).lastIndexOf(',') + 1, i);
    return before.any(const {'med', 'gärna', 'hellre'}.contains) ||
        before.isNotEmpty && allergenFreeKey(before.last, lexicon) != null ||
        typed.contains(' med ${parts[i]}') ||
        typed.contains('${parts[i]} utan ');
  }
}
