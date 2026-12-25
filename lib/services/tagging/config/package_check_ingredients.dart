/// How a choice treats a registry food whose recipe varies by brand.
enum PackageCheckPolicy {
  /// As the registry says, with no warning.
  free,

  /// As the registry says, and a choice that picks it says "läs
  /// förpackningen".
  freeCheckPackage,

  /// As if it may carry [kPackageCheckIngredients]' properties, so it is
  /// never picked for a household that avoids them.
  unknown,
}

/// The one switch for every row in [kPackageCheckIngredients]. Malin
/// 2026-12-08, "Ja, men med varning": margarine counts as milk-free in a
/// choice, and the choice always tells the cook to read the package. It is
/// read when a recipe is tagged, so changing it means raising
/// `kTagGeneratorVersion` too.
const PackageCheckPolicy kPackageCheckPolicy =
    PackageCheckPolicy.freeCheckPackage;

/// Laid on such a row where a choice weighs it as an alternative. A row of its
/// own is never free of what margarine makers add (`UnknownMake`, Malin
/// 2026-12-24); an alternative stays pickable for the properties listed below,
/// with the warning, and for no others.
const String kPackageCheckedProperty = 'package-checked';

/// Registry rows (by id) that the registry calls free of something, with the
/// properties they may add.
const Map<String, Set<String>> kPackageCheckIngredients = {
  // Some margarines contain buttermilk or milk protein.
  'margarine': {'dairy', 'contains-lactose', 'animal-product'},
  'light-margarine': {'dairy', 'contains-lactose', 'animal-product'},
  'shortening': {'dairy', 'contains-lactose', 'animal-product'},
  // "Frukt" can be dried without saying so, and dried fruit may be sulphured.
  // A row that says dried is never free of sulfites (`DriedFruit`).
  'frukt': {'sulfites'},
};
