import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/refusal_words.dart';
import 'package:butlery/services/search/search_terms.dart';
import 'package:butlery/services/search/wish_text.dart';

/// Folded words a slip of the thumbs away from a food people are allergic to.
/// A guess from here may make a wish stricter, not looser.
/// Pure: no I/O.
class RiskSlip {
  RiskSlip(Lexicon lexicon) : _nouns = DeniedFood.allergenNouns(lexicon);

  final Map<String, String> _nouns;

  /// The foods the [word] after a no is nearest to: "mjokl" is "mjolk",
  /// "rkor" is "rakor". Empty for a word that is known as it is written.
  Set<String> near(String word) {
    if (word.length < 3 || isKnown(word)) return const {};
    final found = <int, Set<String>>{};
    for (final food in _foods) {
      final long = word.length > 6 && food.length > 6;
      final most = long && _usual.contains(food) ? 2 : 1;
      if ((word.length - food.length).abs() > most) continue;
      final away = DeniedFood.distance(word, food);
      if (away <= most) found.putIfAbsent(away, () => {}).add(food);
    }
    return found[1] ?? found[2] ?? const {};
  }

  /// The allergen food an unknown [word] after a no begins with, whatever is
  /// wrong in the rest: "sojabomor", "mjolkprodukretr". Null for a known word.
  String? startOf(String word) {
    if (isKnown(word) || word.startsWith('smorgas')) return null;
    final starts = _usual.where(
      (food) => _isLongEnough(food) && word.startsWith(food),
    );
    return starts.isEmpty
        ? null
        : starts.reduce((a, b) => b.length > a.length ? b : a);
  }

  static bool _isLongEnough(String food) =>
      food.length > 4 || _short.contains(food);

  /// The one allergen all of [foods] name, or null. A food only made of one
  /// ("rakor") gives none: the app then asks without a guess.
  String? allergenOf(Iterable<String> foods) {
    final all = {for (final food in foods) _nouns[food]};
    return all.length == 1 ? all.single : null;
  }

  /// The food in a [word] that begins with a no the space is missing after,
  /// or has a key beside the space bar in its place: "utannotter",
  /// "utanvagg". Null when there is none.
  String? gluedNo(String word) {
    final rest = _glued.firstMatch(word)?.group(1);
    if (rest == null) return null;
    for (final food in [
      rest,
      if (_besideSpace.hasMatch(rest)) rest.substring(1),
    ]) {
      if (_isRisk(food)) return food;
    }
    // "utanbotter": the space is missing and the food has a slip too.
    return rest.length < 5 ? null : near(rest).firstOrNull;
  }

  /// Whether [text] says "unga nötter", a no with the wrong first letter that
  /// is a word of its own.
  static bool isYoungNo(String text, String food) => RegExp(
    '(?<![a-zåäö])unga +${RegExp.escape(food)}(?![a-zåäö])',
  ).hasMatch(text);

  static final _glued = RegExp(r'^(?:utan|inga|ingen|inget|inte|ej)(.{3,})$');
  static final _besideSpace = RegExp('^[cvbnm].{3}');

  bool _isRisk(String word) =>
      _foods.contains(word) || DeniedFood.allergenNamed(word, _nouns) != null;

  /// The allergen in a [word] one slip away from "notfritt" or "notallergi",
  /// two in a long word. Null when there is none or more than one.
  String? nearAllergyWord(String word) {
    final found = <int, Set<String>>{};
    for (final MapEntry(:key, :value) in _allergyWords.entries) {
      final most = word.length > 11 && key.length > 11 ? 2 : 1;
      if ((word.length - key.length).abs() > most) continue;
      final away = DeniedFood.distance(word, key);
      if (away <= most) found.putIfAbsent(away, () => {}).add(value);
    }
    final nearest = found[0] ?? found[1] ?? found[2];
    return nearest?.length == 1 ? nearest!.single : null;
  }

  late final Map<String, String> _allergyWords = {
    for (final MapEntry(key: noun, :value) in _nouns.entries)
      if (noun.length > 2 && !DeniedFood.isNoAllergen(value))
        for (final link in const ['', 's'])
          for (final end in const [
            'fri', 'fritt', 'fria', //
            'allergi', 'allergisk', 'allergiker', 'intolerant', 'intolerans',
          ])
            '$noun$link$end': value,
    for (final word in const ['celiaki', 'celiakisk']) word: 'gluten',
  };

  /// The foods most often refused. Two slips from a rare fish ("vitling")
  /// lie too many ordinary words.
  late final Set<String> _usual = {
    for (final MapEntry(key: noun, :value) in _nouns.entries)
      if (!DeniedFood.isNoAllergen(value)) noun,
    ..._others,
  };

  late final Set<String> _foods = {
    ..._usual,
    ..._named,
    ..._rest,
  }.where(_isLongEnough).toSet();

  static final Set<String> _named = {
    for (final name in KnownIngredients.seafood.followedBy(
      KnownIngredients.nutsAndSeeds,
    ))
      if (!name.contains(' ')) WishText.fold(WishText.plain(name)),
  };

  /// Allergen foods the lists above do not hold as one word.
  static final _others = _words(
    'mejeri mejerier komjolk smor gradde yoghurt vete vetemjol '
    'dinkel aggvita aggula rakor raka scampi kraftor krabba hummer '
    'musslor blackfisk ostron mandel mandlar cashew cashewnotter '
    'valnotter hasselnotter pistage pekannotter pinjenotter '
    'paranotter macadamia jordnotssmor sojasas sesamfron sesamolja '
    'tahini dijonsenap svaveldioxid',
  );

  /// Allergen names two slips from which lie too many ordinary words: the
  /// English ones, and made foods.
  static final _rest = _words(
    'butter cheese cream yogurt lactose wheat barley semolina bread '
    'salmon shrimp shrimps prawn prawns lobster crayfish shellfish '
    'mussels clams oysters scallops squid octopus almond almonds walnut '
    'walnuts hazelnut hazelnuts pistachio pistachios pecans cashews peanut '
    'peanuts celery celeriac mustard sesame lupin sulfites marsipan marzipan '
    'nougat majonnas kaviar ansjovis parmesan fetaost halloumi mozzarella '
    'ricotta bulgur couscous havre seitan tempeh edamame rotselleri filmjolk',
  );

  /// The short names a slip is looked for in. One letter away from any other
  /// name of three or four ("al", "id", "uni") lies half the language.
  static const _short = {'agg', 'soja', 'fisk', 'lax', 'vete', 'raka', 'smor'};

  /// Whether the [word] is a word of its own, so no slip.
  static bool isKnown(String word) =>
      _ordinary.contains(word) ||
      SearchTerms.isWritten(word) ||
      RefusalWords.isNamed(word) && !_noForm.contains(word);

  /// The word lists take these for forms of a food ("kott", the mushroom
  /// "riska"), but after a no they are more likely slips.
  static const _noForm = {'kotter', 'ramor', 'soj', 'risk'};

  /// Words of their own beside the foods above, everyday ones and foods no
  /// other list has.
  static final _ordinary = _words(
    'aga ags aka alla anga arg bete dag disk diska dolja fana fara '
    'farna folja frisk friska fusk fuska gradda grupper handel '
    'handla handlar handlat hoja kallar kallas klyftor knappar '
    'knappen koja kring lad ladda lag laga lam langa langd lange '
    'langst langt lank lanka lapp lar las lasa lat lata laxa linje '
    'listade lov malet mandag mandagar max mor natter nummer pinne '
    'prata raa radda rakna rakt ratt ring ringa rotter sakna saknar '
    'sena skaka skor sluten smal soka sova stor strommen tagg tors '
    'tung tunga tungt tunna unga vagg varna veta veto bakor chiafro '
    'flax glassas grillkol hampafro havsalt havssalt hotter kakor '
    'kesam kola kolasas nutella pumpafro soba soda sopa sopor '
    'valling',
  );

  static Set<String> _words(String list) => list.split(' ').toSet();
}
