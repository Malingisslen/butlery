// What the "Vad vill du ändra?" field shows before anything is changed
// (V-53). Built by `WeekEditPreviewer`; never persisted or logged.

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';

sealed class WeekEditPreview {
  const WeekEditPreview();
}

/// One dish that could take [entry]'s place.
class SwapCandidate {
  const SwapCandidate({
    required this.recipe,
    required this.judged,
    this.containsAllergens = const [],
    this.brokenDiets = const [],
    this.uncheckedDiets = const [],
    this.uncheckedAllergens = const [],
  });

  final Recipe recipe;

  /// Whether the allergens of the people eating that meal were in memory, so
  /// [containsAllergens] is a verdict. Unjudged, a tap must go through the
  /// manual-add check before the swap (`confirmManualAdd`).
  final bool judged;

  /// Allergen keys someone eating the meal avoids and the dish contains, by
  /// `ManualAddCheck.findingAt`: the "Innehåller …, som någon hemma
  /// undviker" line and "Byt ändå". Never names a person.
  final List<String> containsAllergens;

  /// Diets a party's guests keep to that the dish breaks (BUT-2546).
  final List<String> brokenDiets;

  /// Diets of theirs nobody has settled for the dish.
  final List<String> uncheckedDiets;

  /// Allergens nobody has settled for the dish, the household's and the
  /// guests', at a party with needs. Empty at any other meal.
  final List<String> uncheckedAllergens;

  bool get warns => containsAllergens.isNotEmpty || brokenDiets.isNotEmpty;
}

/// "Byter Tisdag: Lasagne → Laxpasta". [candidates] holds one to three
/// dishes, safest first. [suggested]: no dish was named ("byt tisdag", a
/// "utan nötter" swap), so the candidates follow the strict suggestion rule
/// and every one is judged safe at that meal with nothing unchecked.
class SwapPreview extends WeekEditPreview {
  const SwapPreview({
    required this.entry,
    required this.currentTitle,
    required this.candidates,
    required this.suggested,
  });

  final WeeklyMenuPlanEntry entry;
  final String currentTitle;
  final List<SwapCandidate> candidates;
  final bool suggested;
}

/// No own recipe meets the named dish: say so and offer [suggestions], up to
/// three, by the strict rule; nothing changes (Malin 2026-12-19). [dishText]
/// is the dish as typed; null when none was named and no strict suggestion
/// exists (nothing safe, or the allergens are not in memory yet).
class NoMatchPreview extends WeekEditPreview {
  const NoMatchPreview({
    required this.entry,
    required this.currentTitle,
    required this.dishText,
    required this.suggestions,
  });

  final WeeklyMenuPlanEntry entry;
  final String currentTitle;
  final String? dishText;
  final List<SwapCandidate> suggestions;
}

/// "Tar bort Fredag: Tacos".
class RemovePreview extends WeekEditPreview {
  const RemovePreview({required this.entry, required this.title});

  final WeeklyMenuPlanEntry entry;
  final String title;
}

/// "Lördag middag: 6 äter". [before] is the stored count, null when the
/// meal follows the ticked members.
class CountPreview extends WeekEditPreview {
  const CountPreview({
    required this.day,
    required this.slot,
    required this.before,
    required this.after,
  });

  final DayOfWeek day;
  final MealSlot slot;
  final int? before;
  final int after;

  bool get unchanged => before == after;
}

/// "Utan nötter": the dishes that contain what [request] keeps out, and,
/// listed apart, those not read as free of it (Malin 2026-12-19, "Lista
/// dem separat"). A dish whose recipe is not loaded is unchecked, never
/// contains. "Inga rätter i veckan innehåller …" only when [allFree].
class AvoidPreview extends WeekEditPreview {
  const AvoidPreview({
    required this.request,
    required this.containing,
    required this.unchecked,
  });

  final AvoidRequest request;
  final List<WeeklyMenuPlanEntry> containing;
  final List<WeeklyMenuPlanEntry> unchecked;

  bool get allFree => containing.isEmpty && unchecked.isEmpty;
}

/// "Menade du utan nötter?" with "Jag känner inte igen …".
class QuestionPreview extends WeekEditPreview {
  const QuestionPreview(this.doubt);

  final AllergyDoubt doubt;
}

/// "Fredag har ingen middag." The field never adds a dish.
class EmptyDayPreview extends WeekEditPreview {
  const EmptyDayPreview({required this.day, required this.slot});

  final DayOfWeek day;
  final MealSlot slot;
}

/// "Skriv en ändring i taget."
class OneAtATimePreview extends WeekEditPreview {
  const OneAtATimePreview();
}

/// "Jag förstod inte."
class NotUnderstoodPreview extends WeekEditPreview {
  const NotUnderstoodPreview();
}
