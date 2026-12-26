// lib/services/menu/reheat_rule.dart

import 'package:butlery/models/recipe_unified.dart';

/// Whether a cooked dish is worth eating again a day or two later (BUT-2540):
/// stews, soups, bakes, curries. Asked before the app makes leftovers of a
/// dish on its own, so a dish it cannot place says no.
///
/// Reads the recipe as it is loaded and is never stored as a tag, so a change
/// here rewrites no recipe. The user's own correction of the `meal-prep` tag
/// wins either way.
class ReheatRule {
  ReheatRule._();

  static const String tag = 'meal-prep';

  static bool suits(Recipe recipe) {
    final overrides = recipe.tagOverrides;
    if (overrides != null) {
      if (overrides.getEffectiveTags(const {}).contains(tag)) return true;
      if (!overrides.getEffectiveTags(const {tag}).contains(tag)) return false;
    }
    return suitsText(
      title: recipe.title,
      lines: recipe.ingredients,
      tags: recipe.tagResult?.tags.toSet() ?? const {},
    );
  }

  /// The rule itself, on what a recipe says.
  static bool suitsText({
    required String title,
    required Iterable<String> lines,
    Set<String> tags = const {},
  }) {
    final name = title.toLowerCase();
    // What comes after "med" is beside the dish: "lax med currysås".
    final dish = name.split(_beside).first;
    if (tags.any(_neverTags.contains)) return false;
    if (_never.hasMatch(name) || _neverDish.hasMatch(dish)) return false;
    final rows = [
      for (final line in lines)
        line.toLowerCase().replaceAll(_seafoodSeasoning, ''),
    ];
    for (final row in rows) {
      if (_seafood.hasMatch(row) || _neverRow.hasMatch(row)) return false;
    }
    return _keeps.hasMatch(dish) ||
        tags.any(_keepTags.contains) ||
        _isSauced(dish, rows);
  }

  /// A dish whose name does not say what it is ("Krämig vardagsfavorit") is
  /// still a stew when meat or pulses lie in plenty of cream, coconut milk or
  /// crushed tomatoes, with nothing in it that goes soft or tough.
  static bool _isSauced(String dish, List<String> rows) {
    if (_driesOut.hasMatch(dish)) return false;
    if (rows.any(_softOrTough.hasMatch)) return false;
    return rows.any(_body.hasMatch) && rows.any(_isPlentyOfSauce);
  }

  static bool _isPlentyOfSauce(String row) {
    if (!_sauceBase.hasMatch(row)) return false;
    final amount = _amount.firstMatch(row);
    if (amount == null) return false;
    final count = double.parse(amount.group(1)!.replaceAll(',', '.'));
    return switch (amount.group(2)!) {
      'dl' => count >= 2,
      'g' || 'gram' || 'ml' => count >= 200,
      _ => count >= 1,
    };
  }

  static final _amount = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(dl|gram|g|ml|liter|l|burkar|burk|förp)(?![a-zåäö])',
  );

  static final _sauceBase = RegExp(
    r'(?:mat|matlagnings|visp|havre|soja)?grädde(?! ?fil)|kokosmjölk|'
    r'kokosgrädde|krossade tomater|passerade tomater|crème fraiche|creme fraiche',
  );

  static final _body = RegExp(
    r'kyckling(?!buljong|fond)|fläsk|högrev|grytbit|kött(?!buljong|fond)|skav|'
    r'älg|hjort|lamm|quorn|sojabit|bönor|linser|kikärt|korv',
  );

  /// Meat that is fried or roasted whole and served with its sauce beside it.
  static final _driesOut = RegExp(
    r'biff|järpar|kotlett|entrec|ryggbiff|\bhel\b|helstekt|rostad|ugnsrostad|'
    r'vingar|wings|spjäll|bröst|klubba|stek\b|bowl|taco|pasta|bakad potatis',
  );

  static final _softOrTough = RegExp(
    r'pasta(?!sås)|spag|penne|taglia|fettuc|makaron|gnocchi|rigato|lingui|'
    r'fusilli|farfalle|tortell|ravioli|(?<![a-zåäö])ägg(?!plant)|bröd|tortilla|panko|hel kyckling|'
    r'pommes|klyftpotatis|färs(?!k)|ströbröd|risoni|orzo|arborio',
  );

  /// Not the "och" of "kyckling- och broccolipaj", where the dish is last.
  static final _beside = RegExp(r'(?<!-)\s(?:med|och|samt|på|with|and)\s|\(');

  static const _keepTags = {'gryta', 'soppa', 'lasagne', 'curry'};

  static const _neverTags = {
    'fisk',
    'skaldjur',
    'fisk-och-skaldjur',
    'sallad',
    'wok',
    'pizza',
    'pannkaka',
    'hamburgare',
    'kall-rätt',
  };

  static const _seafoodWords =
      'fisk|lax|torsk|sej|kolja|rödspätt|spätta|strömming|sill|makrill|'
      'tonfisk|abborre|gös|hälleflundra|flundra|röding|forell|öring|'
      'räk|kräft|krabb|hummer|mussl|musslor|ostron|bläckfisk|scampi|calamar|'
      'vongole|salmon|shrimp|prawn|tuna|cod|mussel|squid|clam';

  static final _seafood = RegExp(_seafoodWords);

  /// Seasoning with fish or shellfish in it does not make a fish dish.
  static final _seafoodSeasoning = RegExp(
    r'fisksås|fiskbuljong|fiskfond|ostronsås|ostronsvamp|ostronskivling|'
    r'räkpasta|hummerfond|skaldjursfond|fish sauce|oyster sauce|'
    r'fiskgratängform',
  );

  /// Anywhere in the name: a crisp surface, a cold dish or a sauce that
  /// splits.
  static final _never = RegExp(
    '$_seafoodWords|sallad|krisp|friter|panera|airfry|carbonara|'
    r'sushi|poke|tartar|gazpacho|ramen|\bpho\b|nudel|tempura|pokébowl',
  );

  static final _neverDish = RegExp(
    r'\bstekt|wok|burgare|pizza|pann?kak|plätt|omelett|våffl|wrap|macka|'
    r'smörgås|toast|spett|grillad|schnitzel|nugget|frukt|glass|\bkall\b|'
    r'risotto|sufflé|äppel|bärs|blåbär|choklad|deg\b',
  );

  /// Noodles and egg stirred in at the end go soft or curdle.
  static final _neverRow = RegExp(
    r'nudlar|noodle|wonton|risoni som|filodeg|fylodeg',
  );

  static final _keeps = RegExp(
    r'gryta|grytan|soppa|soppan|\bsoup\b|\bstew\b|lasagne|gratäng|'
    r'curry(?!wurst|-)|\bchili(?: (?:con|sin|non)\b|$)|chiligryta|'
    r'stroganoff|stroganov|kalops|masala|korma|vindaloo|\bdal\b|\bdahl\b|\bdhal\b|'
    r'färssås|bolognese|\bragu\b|\bragù(?![a-zåäö])|pulled|moussaka|musaka|ratatouille|'
    r'paj\b|pajen\b|köttbullar|frikadeller|gulasch|goulash|tagine|tajine|'
    r'enchilad|cannelloni|frestelse|flygande jakob|köttfärslimp|kåldolm|kålpudding|pytt i panna i ugn|'
    r'boeuf bourguignon|bourguignon|coq au vin|osso ?buc?co|jambalaya|'
    r'cassoulet|dillkött|pepparrotskött|sjömansbiff|slottsstek|grytstek|'
    r'rotmos|ärtsoppa|minestrone|ribollita|borsjtj|borsch|gumbo|rendang',
  );
}
