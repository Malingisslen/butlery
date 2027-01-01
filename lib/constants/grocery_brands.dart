import 'package:butlery/utils/text/swedish_character_normalizer.dart';

/// Swedish grocery brand names that recipes and pantry rows put in front of
/// (or after) a generic product: "Arla mellanmjölk", "krossade tomater
/// Mutti". The registry holds the product, not the brand, so the lookup
/// tries the name again without the brand when the whole name has no entry.
///
/// A brand that IS the product name in Swedish kitchens ("Bregott", "Keso",
/// "Philadelphia", "Oatly") is a registry alias instead and does not belong
/// here. Neither does a brand that is also an ordinary word ("Druvan").
class GroceryBrands {
  GroceryBrands._();

  static const List<String> _brands = [
    'abba',
    'alpro',
    'arla',
    'barilla',
    'blå band',
    'bonne',
    'carlshamn',
    'coop',
    'dan sukker',
    'eldorado',
    'felix',
    'findus',
    'garant',
    'gevalia',
    'heinz',
    'ica basic',
    'ica',
    'idun',
    'ingelsta',
    'kavli',
    'knorr',
    'kockens',
    'kronfågel',
    'kungsörnen',
    'lantmännen',
    'lindahls',
    'marabou',
    'mutti',
    'norrmejerier',
    'pågen',
    'risenta',
    'saltå kvarn',
    'santa maria',
    'scan',
    'skånemejerier',
    'uncle bens',
    'valio',
    'zeta',
    'zoégas',
    'änglamark',
  ];

  // Longest first, so "ica basic" is taken whole before "ica".
  static final List<String> _normalized =
      _brands.map(SwedishCharacterNormalizer.normalize).toList()
        ..sort((a, b) => b.length.compareTo(a.length));

  /// Plant-based brands whose generic dairy words ("alpro mjölk",
  /// "alpro yoghurt", "alpro grädde") do not say which plant base (soy, oat,
  /// almond, etc.) is used and must never be stripped to cow's dairy.
  static const Set<String> _plantBrands = {'alpro'};

  static const _plantBases =
      'soja|soya|soy|havre|oat|mandel|almond|kokos|coconut|ris|rice|'
      'cashew|hasselnot|hazelnut|art|pea|hampa|hemp';
  static const _plantForms =
      'mjolk|milk|dryck|drink|beverage|yoghurt|yogurt|gurt|'
      'gradde?|creme|cream|fraiche|kvarg|quark|ost|cheese|glass|ice cream|smor|butter';
  static final _explicitPlantProduct = RegExp(
    '(?:^| )(?:$_plantBases)(?:[a-z]*| [a-z]*)(?:$_plantForms)(?=\$| )',
  );

  /// Whether [word] alone is a brand.
  static bool isBrand(String word) =>
      _normalized.contains(SwedishCharacterNormalizer.normalize(word));

  /// Whether [word] is a plant-based brand in [GroceryBrands] that turns a
  /// generic dairy word into an unspecified plant product ("alpro mjölk").
  static bool isPlantBrand(String word) =>
      _plantBrands.contains(SwedishCharacterNormalizer.normalize(word));

  /// [name] (lowercase, å/ä/ö already folded as the lookup does) without a
  /// leading or trailing brand, or null when it carries none or is nothing
  /// but the brand.
  ///
  /// A plant-based brand ([isPlantBrand]) is stripped only when the rest
  /// explicitly names the plant base ("alpro sojamjölk", "alpro havredryck"),
  /// never turning "alpro mjölk" into cow's milk or "alpro dryck" into rum.
  static String? strip(String name) {
    for (final brand in _normalized) {
      final String rest;
      if (name.startsWith('$brand ')) {
        rest = name.substring(brand.length + 1).trim();
      } else if (name.endsWith(' $brand')) {
        rest = name.substring(0, name.length - brand.length - 1).trim();
      } else {
        continue;
      }
      if (rest.isEmpty) return null;
      if (_plantBrands.contains(brand) &&
          !_explicitPlantProduct.hasMatch(rest)) {
        return null;
      }
      return rest;
    }
    return null;
  }
}
