/// What the readers of counted dishes share (BUT-2548): which words say what the
/// dishes are, which name them, and what no reader may move. Pure: no I/O.
library;

import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/clause_parser.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/phrase_taking.dart';

const _s = wordStart;
const _e = wordEnd;

/// A word that says which dishes and not how many: "10 goda, enkla middagar".
const dishKind =
    '(?:(?!(?:vuxna|vänner|hungriga|personer|portioner|små|stora|ungarna|barnen)$_e)'
    '(?:[a-zåäö]+[ae]|veg|vego|vegan|helt|riktigt|väldigt|extra|super|lite|ganska))';
const dishKindJoint = '(?:\\s*,\\s*|\\s+(?:och|men)\\s+|\\s+)';

/// The meals in plain form.
const mealNoun = '(?:middagar|luncher)';

/// What a number counts that is no dish.
const notDishes =
    '(?:barn|vux|pers|portion|gäst|år|min|tim|kr|veck|dag|dygn|helg|gång|kalori)';

const aboutWords =
    '(?:säg|typ|kanske|gärna|helst|ungefär|cirka|ca\\.?|runt|omkring|förslagsvis|totalt|'
    'sammanlagt|antal|åtminstone|närmare\\s+bestämt|about|maybe|around|say|like|så\\s+där|allt\\s+som\\s+allt|i\\s+alla\\s+fall|'
    'behövs|behöver\\s+vi|vill\\s+(?:jag|vi)\\s+ha)';

final weekPartBreak = RegExp('[.,;!?:\\n]|$_s(?:men|så)$_e');

final _pieces = RegExp(r'(?:ar|er|or|ägg)$');

/// Whether a number before [word] counts dishes: "4 soppor" and "3 fisk" do,
/// "10 korvar" and "8 ägg" are what is in the fridge.
bool isDishWord(String word, Lexicon lexicon) {
  final isFood =
      lookupFoodSearchTerm(word) != null ||
      lexicon.of(LexiconCategory.allergenNounStems).containsKey(word);
  final isDish = const [
    LexiconCategory.dietaryStems,
    LexiconCategory.cuisineStems,
    LexiconCategory.formatStems,
    LexiconCategory.themeStems,
  ].any((c) => lexicon.of(c).containsKey(word));
  // "12 bullar" is baking.
  if (lexicon.of(LexiconCategory.formatStems)[word] == 'bröd') return false;
  if (isFood && !isDish) return !_pieces.hasMatch(word);
  return isFood || hasAnyModifier(word, lexicon);
}

/// One way of rewriting the counts in a wish, and what it reads them by.
abstract class CountRewriter {
  CountRewriter(this.lexicon)
    : numbers = WishNumbers.of(lexicon),
      _isNo = refusalWordsOf(lexicon);

  final Lexicon lexicon;
  final WishNumbers numbers;
  final bool Function(String) _isNo;

  late final String n = '(?:${numbers.pattern})$_e';

  List<String Function(String)> get steps;

  String rewrite(String text) => steps.fold(text, (s, step) => step(s));

  late final _countLast = RegExp(
    '$_s(?!(?:en|ett|1)$_e)$n\\s*(?:(?:st\\.?|stycken)\\s+)?(?:$dishKind$dishKindJoint){0,4}\$',
  );

  /// Whether the last part of [before] ends in a number of dishes, which what
  /// comes next belongs to.
  bool endsInCount(String before) =>
      _countLast.hasMatch(before.split(weekPartBreak).last);

  static final _word = RegExp('[a-zåäö]+');

  /// Whether [part] holds a demand like "nötfria".
  bool demandsFree(String part) => _word
      .allMatches(part)
      .any((m) => allergenFreeKey(m.group(0)!, lexicon) != null);

  /// Whether [part] says no to something or names an allergy.
  bool saysNo(String part) => _word
      .allMatches(part)
      .map((m) => m.group(0)!)
      .any(
        (word) =>
            word != 'eller' && _isNo(word) ||
            isAllergyWord(word, lexicon) &&
                allergenFreeKey(word, lexicon) == null,
      );
}
