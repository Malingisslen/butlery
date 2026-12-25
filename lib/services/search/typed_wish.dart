import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/menu_allergen_trust.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/refusal_reader.dart';
import 'package:butlery/services/search/side_food.dart';
import 'package:butlery/services/search/wish_text.dart';

/// A free text about recipes, split into what a dish must be and what to look
/// for. "Något snabbt med fisk utan nötter" demands at most 30 minutes and a
/// trusted nut-free verdict, and looks for "fisk". Pure.
///
/// A no is read by [RefusalReader] in a few fixed forms. One it cannot read
/// makes the text [unclear], and then no recipe is allowed.
class TypedWish {
  TypedWish._({
    required this.words,
    required this.unclear,
    required ParsedMenuRequest parsed,
    required Set<String> avoid,
    required Set<String> without,
  }) : _parsed = parsed,
       _without = without,
       _demand = _demandOf(parsed, avoid);

  /// The words to look for, folded to plain letters.
  final List<String> words;

  /// What the app could not read for certain, or null.
  final String? unclear;

  final ParsedMenuRequest _parsed;
  final Set<String> _without;
  final RecipeConstraint _demand;

  /// Whether the text asks for more than words to look for.
  bool get hasDemands =>
      unclear != null || _without.isNotEmpty || !_demand.isUnconstrained;

  /// Whether [text] says no to something, readable or not.
  static bool saysNo(String text, Lexicon lexicon) =>
      RefusalReader.isIn(text, lexicon);

  factory TypedWish.read(String text, Lexicon lexicon) {
    final refused = saysNo(text, lexicon)
        ? RefusalReader.read(text, lexicon)
        : null;
    final wish = refused?.wish ?? WishText.prepare(text);
    final hyphened = WishText.hyphened(refused?.wish ?? text);
    final parsed = MenuConstraintParser.parse(
      wish,
      lexicon,
      readsSlips: false,
    );
    final nouns = DeniedFood.allergenNouns(lexicon);
    final avoid = <String>{...?refused?.allergens};
    final without = <String>{...?refused?.foods};
    var ask = refused?.unclear;

    // What the parser already took a stand on.
    final read = <String>{};
    for (final entry in parsed.trace.understood) {
      if (_demandCategories.contains(entry.category)) {
        read.addAll(WishText.tokens(entry.label).map(WishText.fold));
      }
    }
    for (final doubt in parsed.trace.allergyDoubts) {
      // "glutenfri fisk": the parser doubts a word it can read for certain,
      // and hears an allergy in the fish. The words are read below.
      final key = allergenFreeKey(doubt.phrase, lexicon);
      if (key != null) {
        avoid.add(key);
      } else if (looksLikeAllergyWord(doubt.phrase)) {
        ask ??= doubt.phrase;
      }
    }

    final parts = [
      for (final m in WishText.wordOrComma.allMatches(wish)) m.group(0)!,
    ];
    final words = <String>[];
    var hasNo = refused != null;
    for (final (i, raw) in parts.indexed) {
      final word = WishText.fold(raw);
      if (raw == ',' || _fillerWords.contains(word)) continue;
      if (isAllergyWord(raw, lexicon)) {
        final key =
            allergenFreeKey(raw, lexicon) ?? allergyCompoundKey(raw, lexicon);
        if (key == null) {
          ask ??= raw;
          continue;
        }
        avoid.add(key);
        hasNo = true;
        // "gluten, mjölk och äggfritt": the ending is about the whole list.
        for (final listed in _listedBefore(parts, i, hyphened)) {
          final food = WishText.fold(listed);
          final allergen = DeniedFood.allergenOf(food, nouns);
          if (!hyphened.contains(food)) {
            if (allergen == null) continue;
            // "fisk och glutenfritt" may be a wish for fish.
            if (SideFood.wishable.contains(allergen) ||
                !nouns.containsKey(food)) {
              ask ??= listed;
              break;
            }
          }
          words.remove(food);
          without.add(food);
          if (allergen != null) avoid.add(allergen);
        }
        continue;
      }
      if (read.contains(word) || _isDemand(raw, lexicon)) continue;
      if (parsed.weekMaxTimeMinutes != null && WishText.isTimeWord(word)) {
        continue;
      }
      words.add(word);
    }

    // "mindre gluten", "mjölk, nötallergi": beside another word or a no, an
    // allergen is more often refused than wished for. Only "med" makes it a
    // wish.
    if (words.length > 1 || hasNo) {
      for (final (i, raw) in parts.indexed) {
        final word = WishText.fold(raw);
        final isRefusal = hasNo
            ? SideFood.isRarelyWished(word, nouns)
            : nouns.containsKey(word) && SideFood.isRarelyWished(word, nouns);
        if (words.contains(word) &&
            isRefusal &&
            !SideFood.isInDish(parts, i, text, nouns, lexicon)) {
          ask ??= raw;
        }
      }
    }
    ask ??= PlainWish.unknownIn(wish, lexicon);

    return TypedWish._(
      words: ask == null ? words : const [],
      unclear: ask,
      parsed: parsed,
      avoid: avoid,
      without: without,
    );
  }

  /// The words listed right before [index] by comma, "och", "eller", "samt",
  /// or by their own hyphen ("mjölk- äggfritt").
  static Iterable<String> _listedBefore(
    List<String> parts,
    int index,
    Set<String> hyphened,
  ) sync* {
    var i = index;
    while (true) {
      var end = i;
      while (end > 0 && _joiners.contains(parts[end - 1])) {
        end--;
      }
      if (end == 0) return;
      final word = parts[end - 1];
      if (end == i && !hyphened.contains(WishText.fold(word))) return;
      yield word;
      i = end - 1;
    }
  }

  /// Whether [recipe] meets every demand. An allergen needs a trusted FREE,
  /// so a recipe the app does not know about is left out.
  bool allows(Recipe recipe) =>
      unclear == null &&
      WeekWish([_parsed]).keepsOut(recipe) &&
      MenuService.matchesConstraint(recipe, _demand) &&
      !_without.any((word) => DeniedFood.isIn(recipe, word));

  /// Whether the app knows that [recipe] breaks a no in the text.
  bool isBrokenBy(Recipe recipe) =>
      _demand.allergenFree.any(
        (allergen) =>
            MenuAllergenTrust.effectiveAllergenStatus(recipe, allergen) ==
            TriState.contains,
      ) ||
      _without.any((word) => DeniedFood.isIn(recipe, word, inTitle: false));

  static RecipeConstraint _demandOf(ParsedMenuRequest p, Set<String> avoid) {
    final parts = [
      for (final slot in p.slotRequests) ...slot.subRequests,
      for (final pin in p.dayPins) pin.constraint,
    ];
    var demand = RecipeConstraint(
      count: 1,
      allergenFree: {
        ...avoid,
        ...p.globalAllergenAvoid,
        for (final part in parts) ...part.allergenFree,
      },
    ).withWeek(p.globalDietaryRequire, p.weekMaxTimeMinutes);
    for (final part in parts) {
      demand = demand.withWeek(part.dietaryFree, part.maxTimeMinutes);
    }
    return demand;
  }

  static bool _isDemand(String word, Lexicon lexicon) => !_demandOf(
    MenuConstraintParser.parse(word, lexicon, readsSlips: false),
    const {},
  ).isUnconstrained;

  static const _joiners = {'och', 'eller', 'samt', ','};

  static const _demandCategories = {
    TraceCategory.dietary,
    TraceCategory.allergen,
    TraceCategory.time,
  };

  /// Words that say nothing about which recipe is meant.
  static const _fillerWords = {
    'nagot',
    'nat',
    'nanting',
    'nagon',
    'nagra',
    'allt',
    'mat',
    'ratt',
    'ratter',
    'recept',
    'middag',
    'med',
    'och',
    'eller',
    'samt',
    'men',
    'som',
    'en',
    'ett',
    'till',
    'vill',
    'ha',
    'har',
    'jag',
    'vi',
    'pa',
    'av',
    'i',
    'for',
    'sa',
    'att',
    'det',
    'ar',
    'mot',
    'an',
    'gott',
    'god',
    'goda',
    'bra',
    'tack',
    'garna',
    'helst',
    'hellre',
    'ater',
    'ikvall',
    'idag',
  };
}
