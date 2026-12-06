import 'package:butlery/models/recipe_unified.dart';

/// `settings.arguments` for `Routes.photoImport` when it reads one missing
/// part of a dish: [name] is the part ("Vaniljkräm"), [dish] the recipe that
/// needs it.
class PhotoPartRouteArgs {
  const PhotoPartRouteArgs({required this.name, required this.dish});

  final String name;
  final String dish;
}

/// What the photo screen hands back when it was opened for a part. No answer
/// (back, a cancelled camera) means the part stays missing.
sealed class PhotoPartOutcome {
  const PhotoPartOutcome();
}

/// The recipe the photographed page gave for the part.
class PhotoPartRead extends PhotoPartOutcome {
  const PhotoPartRead(this.recipe);

  final Recipe recipe;
}

/// The page could not be read, so the user writes the part in by hand.
class PhotoPartWriteIn extends PhotoPartOutcome {
  const PhotoPartWriteIn();
}
