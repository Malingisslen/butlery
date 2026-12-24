import 'package:butlery/models/tagging/ingredient_allergen_impact.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/match_certainty.dart';

/// Whether what a row says is the name of another registry food than the one
/// it was matched to: "quorn pieces" cut down to "quorn", or "pannkaka", a
/// search term of the pancake mix and an alias of pancakes. When the other food
/// holds an allergen the match lacks, the match proves nothing free (BUT-2608).
abstract final class RivalName {
  /// What tells one meat from another: "köttfärs" is also a name of the beef
  /// and pork blend, and is read as beef mince all the same.
  static const _meatKinds = {'beef', 'pork'};

  /// "Torkad frukt" is read as fruit, and `kPackageCheckIngredients` carries
  /// its sulfites as a warning to read the package.
  static const _leftToPackage = 'sulfites';

  static final _edge = RegExp(r'^[^a-zåäöéèêüñ0-9]+|[^a-zåäöéèêüñ0-9%]+$');

  /// What to ask the registry about: [written], every run of two to four words
  /// of [line] with the last word of [name] in it, longest first, and [name].
  /// The line is read too, since the parser takes "pieces" for a unit.
  static List<String> phrases(String line, String written, String name) {
    final words = _words(line);
    final food = _words(name).lastOrNull;
    return {
      _words(written).join(' '),
      if (food != null)
        for (var length = 4; length > 1; length--)
          for (var at = 0; at + length <= words.length; at++)
            if (words.sublist(at, at + length).any((w) => w.startsWith(food)))
              words.sublist(at, at + length).join(' '),
      name.toLowerCase(),
    }.where((p) => p.isNotEmpty).toList();
  }

  static List<String> _words(String text) => [
    for (final word in text.toLowerCase().split(RegExp(r'\s+')))
      word.replaceAll(_edge, ''),
  ].where((w) => w.isNotEmpty).toList();

  /// [owners] holds the registry foods each phrase is a name of.
  static bool isNamed({
    required String line,
    required String written,
    required String name,
    required IngredientData hit,
    required Map<String, List<IngredientData>> owners,
  }) {
    final asked = phrases(line, written, name);
    final own = asked.where((p) => MatchCertainty.isOwnName(p, hit)).toList();
    for (final phrase in asked) {
      // "rice wine" says nothing when the match is "rice wine vinegar".
      if (own.any((o) => o.contains(phrase))) continue;
      for (final other in owners[phrase] ?? const <IngredientData>[]) {
        if (holdsMore(other.properties, hit.properties)) return true;
      }
    }
    return false;
  }

  /// Whether a food of [other] can hold an allergen or animal that [hit] says
  /// nothing of. [sulfites] counts them too.
  static bool holdsMore(
    Set<String> other,
    Set<String> hit, {
    bool sulfites = false,
  }) => other
      .difference(hit)
      .any(
        (p) =>
            p == 'animal-product' ||
            kAllergenRelevantProperties.contains(p) &&
                (sulfites || p != _leftToPackage) &&
                !(_meatKinds.contains(p) && hit.contains('meat')),
      );
}
