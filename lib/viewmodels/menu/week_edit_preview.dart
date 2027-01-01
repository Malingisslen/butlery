// What a change typed in "Vad vill du ändra?" would do to the week on screen
// (V-53), worked out from memory only: the week, the user's recipes and the
// allergen scope the calendar already holds. No read, no write, no AI.
//
// Every allergen verdict comes from the functions the rest of the menu uses
// (`ManualAddCheck.findingAt`, `MealAllergenScope.safeAt`,
// `MenuService.matchesConstraint`); nothing here judges a dish on its own.

import 'dart:math';

import 'package:collection/collection.dart' show mergeSort;

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/day_suggestion_picker.dart';
import 'package:butlery/services/menu/ingredient_exclusion.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/menu/week_edit_preview_types.dart';

export 'package:butlery/viewmodels/menu/week_edit_preview_types.dart';

// A title word shorter than this matches too many titles by its start.
const _minTitleWordLength = 3;

abstract final class WeekEditPreviewer {
  static const int maxCandidates = 3;

  /// The preview of [request] on [plan]. [scope] is null while the allergen
  /// state is not in memory: candidates then carry no verdict and there are
  /// no suggestions, since a suggestion without a verdict would be a guess.
  /// [wish] binds the suggestions; a dish the user names follows only what
  /// the wish was to be without.
  static WeekEditPreview build({
    required WeekEditRequest request,
    required WeeklyMenuPlan plan,
    required List<Recipe> recipes,
    required Recipe? Function(String recipeId) recipeFor,
    required MealAllergenScope? scope,
    required DateTime now,
    WeekWish wish = WeekWish.none,
    Random? random,
  }) {
    return switch (request) {
      SwapRequest() => _swap(
        request,
        plan: plan,
        recipes: _withoutWords(recipes, request.want.excludedTags),
        recipeFor: recipeFor,
        scope: scope,
        now: now,
        wish: wish,
        random: random,
      ),
      RemoveRequest(:final day, :final slot) => _remove(
        plan,
        day,
        slot,
        recipeFor,
      ),
      CountRequest(:final day, :final slot, :final count) => CountPreview(
        day: day,
        slot: slot,
        before: plan.eaterCountFor(day, slot),
        after: count,
      ),
      AvoidRequest() => avoid(plan, request, recipeFor),
      AllergyQuestion(:final doubt) => QuestionPreview(doubt),
      OneAtATime() => const OneAtATimePreview(),
      NotUnderstood() => const NotUnderstoodPreview(),
    };
  }

  // A tag is all [MenuService.matchesConstraint] looks for: "pasta utan lök"
  // offered pasta with onion in it.
  static List<Recipe> _withoutWords(List<Recipe> recipes, Set<String> words) =>
      words.isEmpty
      ? recipes
      : [
          for (final r in recipes)
            if (!words.any((w) => IngredientExclusion.holds(r, w))) r,
        ];

  /// The dishes [request] is about that contain what it keeps out, and apart
  /// from them the dishes not read as trusted FREE of every allergen in it or
  /// without a recipe to look in, in week order. Unknown is never called
  /// contains (BUT-2550). A day without a dish says so.
  static WeekEditPreview avoid(
    WeeklyMenuPlan plan,
    AvoidRequest request,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final AvoidRequest(:allergens, :words, :tags, :day, :meal) = request;
    final entries = [
      for (final e in _inWeekOrder(plan.dishesWithEvenings))
        if ((day == null || e.day == day) && (meal == null || e.meal == meal))
          e,
    ];
    if (day != null && entries.isEmpty) {
      return EmptyDayPreview(day: day, slot: meal ?? MealSlot.middag);
    }
    final containing = <WeeklyMenuPlanEntry>[];
    final unchecked = <WeeklyMenuPlanEntry>[];
    final free = RecipeConstraint(count: 1, allergenFree: allergens);
    for (final entry in entries) {
      final written = recipeFor(entry.recipeId);
      if (written == null) {
        unchecked.add(entry);
        continue;
      }
      final CookedDish(:recipe, :settled) = SwappedDish.asCooked(
        written,
        entry.variants,
      );
      if (allergens.any(
            (a) =>
                AllergenVerdict.forAllergen(recipe, a).effective ==
                TriState.contains,
          ) ||
          words
              .followedBy(tags)
              .any((w) => IngredientExclusion.holds(recipe, w))) {
        containing.add(entry);
      } else if (!settled ||
          !MenuService.matchesConstraint(recipe, free) ||
          words.isNotEmpty && recipe.ingredients.isEmpty) {
        unchecked.add(entry);
      }
    }
    return AvoidPreview(
      request: request,
      containing: List.unmodifiable(containing),
      unchecked: List.unmodifiable(unchecked),
    );
  }

  static List<WeeklyMenuPlanEntry> _inWeekOrder(
    List<WeeklyMenuPlanEntry> entries,
  ) {
    final sorted = [...entries];
    // A stable sort keeps övrigt's dishes in the order the week holds them.
    mergeSort(
      sorted,
      compare: (a, b) {
        final byDay = a.day.index.compareTo(b.day.index);
        return byDay != 0 ? byDay : a.slot.index.compareTo(b.slot.index);
      },
    );
    return sorted;
  }

  static WeekEditPreview _remove(
    WeeklyMenuPlan plan,
    DayOfWeek day,
    MealSlot slot,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final entry = dishAt(plan, day, slot);
    if (entry == null) return EmptyDayPreview(day: day, slot: slot);
    return RemovePreview(
      entry: entry,
      title: entry.titleFor(recipeFor(entry.recipeId)),
    );
  }

  static WeekEditPreview _swap(
    SwapRequest request, {
    required WeeklyMenuPlan plan,
    required List<Recipe> recipes,
    required Recipe? Function(String recipeId) recipeFor,
    required MealAllergenScope? scope,
    required DateTime now,
    required WeekWish wish,
    Random? random,
  }) {
    final entry = _entryFor(plan, request);
    if (entry == null) {
      return EmptyDayPreview(day: request.day, slot: request.slot);
    }
    final day = entry.day;
    // A party's starter is stored as övrigt and eaten at the middag: the
    // place says what kind of dish it is, the meal whom it must suit.
    final (slot, meal) = (entry.slot, entry.meal);
    final currentTitle = entry.titleFor(recipeFor(entry.recipeId));
    final want = request.want;
    final words = _titleWords(request.unreadWords);

    // What the user asked of the dish itself also binds a suggestion: "byt
    // tisdag till nötfri sushi" never suggests a dish with nuts.
    final demand = RecipeConstraint(
      count: 1,
      allergenFree: want.allergenFree,
      dietaryFree: want.dietaryFree,
    );
    List<SwapCandidate> suggestions() => _strictSuggestions(
      plan: plan,
      recipes: [
        for (final r in recipes)
          if (MenuService.matchesConstraint(r, demand) && wish.fits(r, meal)) r,
      ],
      scope: scope,
      day: day,
      slot: slot,
      meal: meal,
      now: now,
      random: random,
      preference: DayPreference.beside([
        for (final e in plan.entries)
          if (e.id != entry.id)
            if (recipeFor(e.recipeId) case final r?)
              SwappedDish.asCooked(r, e.variants).recipe,
      ], thrift: wish.thrift),
    );

    if (!_namesADish(want, words)) {
      final picked = suggestions();
      if (picked.isEmpty) {
        return NoMatchPreview(
          entry: entry,
          currentTitle: currentTitle,
          dishText: null,
          suggestions: const [],
        );
      }
      return SwapPreview(
        entry: entry,
        currentTitle: currentTitle,
        candidates: picked,
        suggested: true,
      );
    }

    final taken = {for (final e in plan.entries) e.recipeId};
    final matches = [
      for (final r in recipes)
        if (!taken.contains(r.id) &&
            MenuService.matchesConstraint(r, want) &&
            wish.keepsOut(r) &&
            (words.isEmpty || _titleHasAll(r.title, words)))
          _judge(plan, r, scope, day, meal),
    ];
    if (matches.isEmpty) {
      return NoMatchPreview(
        entry: entry,
        currentTitle: currentTitle,
        dishText: request.dishText,
        suggestions: suggestions(),
      );
    }
    // Safe first, then the dishes that fit the meal; otherwise the order of
    // the user's recipe list.
    int rank(SwapCandidate c) =>
        (c.warns ? 2 : 0) +
        (fitsMealSlotForRecipe(c.recipe, slot.name) ? 0 : 1);
    final ranked = [...matches];
    mergeSort(ranked, compare: (a, b) => rank(a).compareTo(rank(b)));
    return SwapPreview(
      entry: entry,
      currentTitle: currentTitle,
      candidates: List.unmodifiable(ranked.take(maxCandidates)),
      suggested: false,
    );
  }

  /// The dish of [slot] on [day]: the planned one, else at middag the one an
  /// evening of leftovers holds (BUT-2540).
  static WeeklyMenuPlanEntry? dishAt(
    WeeklyMenuPlan plan,
    DayOfWeek day,
    MealSlot slot,
  ) =>
      plan.entryAt(day, slot) ??
      (slot == MealSlot.middag ? plan.leftoverDishAt(day) : null);

  /// Whether [listed], a dish of an earlier "utan X" list, is still to be
  /// swapped. An evening of leftovers follows its middag, so once that is
  /// swapped the evening holds another dish.
  static bool stillStands(WeeklyMenuPlan plan, WeeklyMenuPlanEntry listed) {
    if (plan.entries.any((e) => e.id == listed.id)) return true;
    final evening = plan.leftoverDishAt(listed.day);
    return evening?.id == listed.id && evening?.recipeId == listed.recipeId;
  }

  static WeeklyMenuPlanEntry? _entryFor(
    WeeklyMenuPlan plan,
    SwapRequest request,
  ) {
    final id = request.entryId;
    if (id == null) return dishAt(plan, request.day, request.slot);
    for (final e in plan.dishesWithEvenings) {
      if (e.id == id) return e;
    }
    return null;
  }

  // A demand on what is kept out alone ("något nötfritt", "något utan lök", the
  // "utan nötter" queue) names no dish: it narrows the strict suggestions
  // instead.
  static bool _namesADish(RecipeConstraint want, List<String> words) =>
      words.isNotEmpty ||
      want.requiredTags.isNotEmpty ||
      want.requiredCuisines.isNotEmpty ||
      want.dietaryFree.isNotEmpty ||
      want.maxTimeMinutes != null ||
      want.proteinCategory != null;

  static SwapCandidate _judge(
    WeeklyMenuPlan plan,
    Recipe recipe,
    MealAllergenScope? scope,
    DayOfWeek day,
    MealSlot slot,
  ) {
    if (scope == null) return SwapCandidate(recipe: recipe, judged: false);
    final finding = _finding(plan, recipe, scope, day, slot);
    return SwapCandidate(
      recipe: recipe,
      judged: true,
      containsAllergens: finding.containsAllergens,
      brokenDiets: finding.brokenDiets,
      uncheckedDiets: finding.uncheckedDiets,
      uncheckedAllergens:
          PartyNeedsVerdict.needsToPlace(plan, day, slot).isEmpty
          ? const []
          : finding.uncheckedAllergens,
    );
  }

  // Dislikes are left out: reading them costs a household read, and the
  // field adds none (V-122). The verdict is the one a hand swap gets.
  static ManualAddFinding _finding(
    WeeklyMenuPlan plan,
    Recipe recipe,
    MealAllergenScope scope,
    DayOfWeek day,
    MealSlot slot,
  ) => ManualAddCheck.findingAt(
    recipe,
    prefs: scope.prefsAt(day, slot),
    dislikes: MealDislikes.none,
    day: day,
    slot: slot,
    guestNeeds: PartyNeedsVerdict.needsToPlace(plan, day, slot),
  );

  // The StrictSafePool rule over memory: safe at the meal, no tracked
  // allergen unchecked, the household's diets kept, picked like an empty
  // day's suggestions. The household's shared recipes are not drawn, since
  // they cost a read.
  static List<SwapCandidate> _strictSuggestions({
    required WeeklyMenuPlan plan,
    required List<Recipe> recipes,
    required MealAllergenScope? scope,
    required DayOfWeek day,
    required MealSlot slot,
    required MealSlot meal,
    required DateTime now,
    required DayPreference preference,
    Random? random,
  }) {
    if (scope == null) return const [];
    final pool = [
      for (final r in recipes)
        if (scope.safeAt(r, day, meal) &&
            _finding(plan, r, scope, day, meal).isEmpty &&
            MenuGenerator.filterByPrefs(
              [r],
              scope.household,
              allergens: false,
            ).isNotEmpty)
          r,
    ];
    final picked = DaySuggestionPicker.pick(
      pool: pool,
      plan: plan,
      day: day,
      slot: slot,
      now: now,
      count: maxCandidates,
      random: random,
      preference: preference,
    );
    return List.unmodifiable([
      for (final r in picked) SwapCandidate(recipe: r, judged: true),
    ]);
  }

  static List<String> _titleWords(List<String> unread) => [
    for (final w in unread)
      if (w.length >= _minTitleWordLength) _fold(w),
  ];

  static String _fold(String s) => stripDiacritics(normalize(s));

  // Every unread word starts a word of the title: "kycklinggryta" finds
  // "Krämig kycklinggryta".
  static bool _titleHasAll(String title, List<String> words) {
    final titleWords = _fold(
      title,
    ).split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();
    return words.every((w) => titleWords.any((t) => t.startsWith(w)));
  }
}
