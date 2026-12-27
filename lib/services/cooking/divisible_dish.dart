import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

/// Whether one food in a dish can be cooked beside the rest of it, so that a
/// person who does not eat it gets another on their portion (BUT-2488, rule
/// 17). Reads the recipe's own words and answers no when they do not say.
abstract final class DivisibleDish {
  /// Dishes where the food ends up in what everybody eats.
  static final RegExp _oneDish = RegExp(
    'gryta|grytor|soppa|soppor|gratäng|lasagn|köttfärss|bolognes|bolognaise|'
    r'ragu|ragù|carbonara|färs|marin|wok|(?<![a-zåäö])paj|paj(?![a-zåäö])|'
    'risotto|paella|pilaf|jambalaya|curry(?!s)|chili con|chili sin|'
    'stroganoff|kalops|frikassé|omelett|frittata|quiche|pudding|låda|'
    'i form|plåt|allt i ett|one pot|onepot|röra|järpar|pannkak|våffl|gnocchi|'
    'dumpling|knyte|rulle|rullar|fylld|enchilad|pizza|calzone|pastasås|'
    'stuvad|stuvning|pytt|hash|stew|soup|casserole|kaka|bröd|muffin|bak',
  );

  /// Foods that are shaped or fried together with others from the start.
  static final RegExp _worked = RegExp(
    'färs|smör|margarin|grädde|mjölk|ägg(?!nud)',
  );

  /// What puts foods together, or cooks one in the liquid of another.
  static final RegExp _together = RegExp(
    r'(?<![a-zåäö])(bland|rör|vänd (i|ner|ned|samman|runt|ihop)|häll|slå (i|på|över)|'
    'tillsätt|addera|lägg (i|ner|ned|tillbaka)|ha i|varva|fyll|'
    'sjud|puttra|småkok|låt koka|koka (in|ihop|upp)|reda|red |mixa|'
    'gratin|ugn|marin|panera|doppa|bred|smula|tillsammans|allt|resten|'
    'övrig|ingrediens|samma panna|i pannan igen|servera .* i såsen|wok)',
  );

  static final RegExp _boils = RegExp('(?<![a-zåäö])kok');

  /// Sides boiled in a pot of their own.
  static final RegExp _sideBoiled = RegExp(
    r'(?<![a-zåäö])kok(a|as)? (upp )?(den |det |de )?'
    '(ris|potatis|pasta|spaghetti|penne|makaron|nudl|bulgur|couscous|quinoa|'
    'linguin|tagliatell|ägg|broccoli|bönor|haricot|morötter)',
  );

  /// "Rör ihop gräddfil, majonnäs och salt i en skål": a cold sauce of foods the
  /// sentence lists, made in a bowl of its own.
  static final RegExp _ownBowl = RegExp(
    '^(rör|blanda|vispa) (?!ner|ned|i |den|det|dem|samman med).*'
    '( i en (liten |separat )?(skål|bunke)| till en sås| till en dressing)',
  );
  static final RegExp _everything = RegExp(
    '(?<![a-zåäö])(allt|alltsammans|allting|resten|övrig|ingrediens|tillsammans|'
    'pannan|stekskyn|köttet|bitarna|grönsakerna|fyllning|röran)',
  );
  static final RegExp _serve = RegExp(
    '^servera (?!.*( i såsen|blanda|rör|häll|vänd))',
  );
  static final RegExp _drain = RegExp(
    r'^häll av( vattnet| potatisen| pastan| riset)?( från .{0,30})?$',
  );

  /// Whether [sentence] leaves [food] alone though it uses a word that puts
  /// foods together.
  static bool _besideIt(String sentence, String food) =>
      _serve.hasMatch(sentence) ||
      _drain.hasMatch(sentence) ||
      (_ownBowl.hasMatch(sentence) &&
          !_everything.hasMatch(sentence) &&
          !ShownSwaps.names(sentence, food));

  static final RegExp _sentence = RegExp(r'[.!?;\n]+');

  /// Whether the food on [index] of [recipe] is cooked by itself in every step
  /// from the one that first names it, and never put in what the others eat.
  static bool canServeApart(Recipe recipe, int index) {
    final title = recipe.title.toLowerCase();
    if (_oneDish.hasMatch(title)) return false;
    final rows = recipe.core.ingredients;
    if (index < 0 || index >= rows.length) return false;
    final food = foodNameOfLine(rows[index]);
    if (food == null) return false;
    if (_worked.hasMatch(food.toLowerCase())) return false;
    final sentences = [
      for (final step in recipe.instructions)
        for (final s in step.toLowerCase().split(_sentence))
          if (s.trim().isNotEmpty) s.trim(),
    ];
    final first = sentences.indexWhere((s) => ShownSwaps.names(s, food));
    if (first < 0) return false;
    if (sentences.take(first).any((s) => s.contains('marin'))) return false;
    for (final s in sentences.skip(first)) {
      if (_besideIt(s, food)) continue;
      if (_together.hasMatch(s)) return false;
      if (_boils.hasMatch(s) && !_sideBoiled.hasMatch(s)) return false;
    }
    return true;
  }
}
