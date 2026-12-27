import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/social_request.dart';

/// The decoded `settings.arguments` for `Routes.recipeDetail`.
///
/// Extracted from `AppRouter.generateRoute` so the decision can be exercised
/// without it. `generateRoute` reaches `FirebaseAuth.instance` before the
/// recipe-detail branch and error-routes everything in a `flutter test` host,
/// which is why two suites had hand-copied this decode; a copy cannot redden
/// when the real one changes (BUT-1779, BUT-1804).
///
/// This file imports models and nothing else on purpose. Importing
/// `app_router.dart` from a widget test pulls in the view and DI graph the
/// suites deliberately do not build.
class RecipeDetailRouteArgs {
  const RecipeDetailRouteArgs({
    this.recipe,
    this.scrollToComments = false,
    this.readOnly = false,
    this.publicCopy = false,
    this.shareRequest,
    this.presentServings,
    this.cookedPortions,
    this.cookbookName,
    this.cookbookNote,
    this.householdRecipe = false,
    this.householdOwnerName,
    this.weekVariants,
    this.weekDish,
    this.guestNeeds,
    this.findGuestNeeds = false,
    this.receivedCopy,
  });

  final Recipe? recipe;
  final bool scrollToComments;
  final bool readOnly;

  /// A public profile copy; the caller also sets [readOnly].
  final bool publicCopy;
  final SocialRequest? shareRequest;

  /// Present count from the weekly-menu calendar, forwarded to cooking mode so
  /// it opens pre-scaled to who's home (BUT-1613).
  final int? presentServings;

  /// How many portions the week cooks of this dish when an evening of
  /// leftovers comes from it (BUT-2540): the page and cooking mode start there.
  final int? cookedPortions;

  /// BUT-1325: the cookbook the recipe was opened from, and its note.
  final String? cookbookName;
  final String? cookbookNote;

  /// Another household member's recipe opened from the household week: the
  /// view says only the owner can change it. [householdOwnerName] is null when
  /// the name is unknown.
  final bool householdRecipe;
  final String? householdOwnerName;

  /// The chosen alternatives of the week's dish the recipe was opened from
  /// (BUT-2483). Null when it was not opened from a week; a list, even an
  /// empty one, when it was, and the view then reads the recipe only with
  /// these choices.
  final List<EntryVariant>? weekVariants;

  /// The `WeekDishLink` to the dish opened, where the page may change it. Typed
  /// loosely: this file imports models only.
  final Object? weekDish;

  /// What the guests need when the dish was opened from a party (BUT-2546);
  /// null when it was not.
  final GuestNeeds? guestNeeds;

  /// Opened to be cooked, but not from the week: the page itself finds out
  /// whether the dish stands on a party.
  final bool findGuestNeeds;

  /// The share [recipe] was read from, when it is a copy somebody sent that
  /// is not saved yet (BUT-2660). The view is then read-only.
  final SharedRecipe? receivedCopy;
}

/// A bare id String decodes to a null [RecipeDetailRouteArgs.recipe], which is
/// the caller's signal to error-route. That case is the BUT-1779 regression:
/// four save paths pushed an id where the route wanted the object.
RecipeDetailRouteArgs decodeRecipeDetailRouteArgs(Object? arguments) {
  if (arguments is Recipe) {
    return RecipeDetailRouteArgs(recipe: arguments);
  }
  if (arguments is Map<String, dynamic>) {
    return RecipeDetailRouteArgs(
      recipe: arguments['recipe'] as Recipe?,
      scrollToComments: arguments['scrollToComments'] as bool? ?? false,
      readOnly: arguments['readOnly'] as bool? ?? false,
      publicCopy: arguments['publicCopy'] as bool? ?? false,
      shareRequest: arguments['shareRequest'] as SocialRequest?,
      presentServings: arguments['presentServings'] as int?,
      cookedPortions: arguments['cookedPortions'] as int?,
      cookbookName: arguments['cookbookName'] as String?,
      cookbookNote: arguments['cookbookNote'] as String?,
      householdRecipe: arguments['householdRecipe'] as bool? ?? false,
      householdOwnerName: arguments['householdOwnerName'] as String?,
      weekVariants: (arguments['weekVariants'] as List?)
          ?.whereType<EntryVariant>()
          .toList(growable: false),
      weekDish: arguments['weekDish'],
      guestNeeds: arguments['guestNeeds'] as GuestNeeds?,
      findGuestNeeds: arguments['findGuestNeeds'] as bool? ?? false,
      receivedCopy: arguments['receivedCopy'] as SharedRecipe?,
    );
  }
  return const RecipeDetailRouteArgs();
}
