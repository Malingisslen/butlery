/// Structured output of [MenuConstraintParser]. Carries the user's intent
/// from a free-form Swedish prompt into [MenuService] selection logic.
library;

import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/thrift_wish.dart';

/// Parsed menu request: slot intentions + global filters + day pins + trace.
class ParsedMenuRequest {
  final List<SlotRequest> slotRequests;
  final Set<String> globalAllergenAvoid;
  final Set<String> globalDietaryRequire;
  final Set<String> globalExcludedTags;
  final List<DayPin> dayPins;

  /// "Vi blir 8 på lördag": how many eat on a given day, without names.
  final List<EaterCountPin> eaterCounts;

  /// "Ingen middag på fredag": ISO weekdays this week's wish takes out of
  /// the usual week's middag days (meny-inkop 3d).
  final Set<int> dinnerDaysOff;

  /// "Matlåda bara måndag", "ingen matlåda på torsdag": how this week's wish
  /// changes the usual week's lunchbox days; null leaves them as saved.
  final LunchboxDayChange? lunchboxDayChange;

  /// The ISO weekdays this week's suggestion puts a middag on: the usual
  /// week minus [dinnerDaysOff]. Null means every day, which is what a
  /// request read without the usual week gets.
  final Set<int>? dinnerDays;

  /// "max 20 min" in a part of the wish with no count or meal. The parser
  /// has already put it on every slot
  /// request; a wish with no dishes carries it here for the dishes the
  /// usual week adds.
  final int? weekMaxTimeMinutes;

  /// The wish is about the whole week and also names a dish or two without a
  /// number ("vegetariskt, pasta"): the week's other middagar come along.
  final bool fillsWeek;

  /// What the wish says about cooked and uncooked dishes.
  final NoveltyWish novelty;

  /// "Storsparvecka", "billigt": every dish is to be cheap while there are
  /// cheap ones. A cheap wish about some dishes is on their
  /// [RecipeConstraint.cheap].
  final bool cheapWeek;

  /// Evenings with leftovers from an earlier middag (BUT-2540).
  final LeftoverWish leftovers;

  /// How many weeks the wish asks to fill, 1 or 2 (BUT-2548), and the number
  /// it named when that was more.
  final int weeks;
  final int? weeksAsked;
  final ExtractionTrace trace;
  final String rawPrompt;

  const ParsedMenuRequest({
    required this.slotRequests,
    required this.globalAllergenAvoid,
    required this.globalDietaryRequire,
    this.globalExcludedTags = const {},
    required this.dayPins,
    this.eaterCounts = const [],
    this.dinnerDaysOff = const {},
    this.lunchboxDayChange,
    this.dinnerDays,
    this.weekMaxTimeMinutes,
    this.fillsWeek = false,
    this.novelty = NoveltyWish.none,
    this.cheapWeek = false,
    this.leftovers = LeftoverWish.none,
    this.weeks = 1,
    this.weeksAsked,
    required this.trace,
    required this.rawPrompt,
  });

  ParsedMenuRequest copyWith({
    List<SlotRequest>? slotRequests,
    Set<String>? globalAllergenAvoid,
    Set<String>? globalDietaryRequire,
    Set<String>? globalExcludedTags,
    List<DayPin>? dayPins,
    List<EaterCountPin>? eaterCounts,
    Set<int>? dinnerDays,
    bool? fillsWeek,
    int? weeks,
    int? weeksAsked,
    ExtractionTrace? trace,
    String? rawPrompt,
  }) => ParsedMenuRequest(
    slotRequests: slotRequests ?? this.slotRequests,
    globalAllergenAvoid: globalAllergenAvoid ?? this.globalAllergenAvoid,
    globalDietaryRequire: globalDietaryRequire ?? this.globalDietaryRequire,
    globalExcludedTags: globalExcludedTags ?? this.globalExcludedTags,
    dayPins: dayPins ?? this.dayPins,
    eaterCounts: eaterCounts ?? this.eaterCounts,
    dinnerDaysOff: dinnerDaysOff,
    lunchboxDayChange: lunchboxDayChange,
    dinnerDays: dinnerDays ?? this.dinnerDays,
    weekMaxTimeMinutes: weekMaxTimeMinutes,
    fillsWeek: fillsWeek ?? this.fillsWeek,
    novelty: novelty,
    cheapWeek: cheapWeek,
    leftovers: leftovers,
    weeks: weeks ?? this.weeks,
    weeksAsked: weeksAsked ?? this.weeksAsked,
    trace: trace ?? this.trace,
    rawPrompt: rawPrompt ?? this.rawPrompt,
  );

  /// The same wish with only the dishes it asks for at [mealType].
  ParsedMenuRequest onlyMeal(String mealType) {
    final wanted = mealType.toLowerCase();
    return copyWith(
      slotRequests: [
        for (final s in slotRequests)
          if (s.mealType.toLowerCase() == wanted) s,
      ],
      dayPins: [
        for (final p in dayPins)
          if (p.mealType.toLowerCase() == wanted) p,
      ],
    );
  }

  /// Whether a middag may go on ISO weekday [weekday] this week.
  bool allowsDinnerOn(int weekday) => dinnerDays?.contains(weekday) ?? true;

  factory ParsedMenuRequest.empty(String rawPrompt) => ParsedMenuRequest(
    slotRequests: const [],
    globalAllergenAvoid: const {},
    globalDietaryRequire: const {},
    dayPins: const [],
    trace: const ExtractionTrace(),
    rawPrompt: rawPrompt,
  );

  /// What the wish says about cheap dishes, the saved weekly rules left out:
  /// they are about their own day.
  ThriftWish get thrift => ThriftWish(
    wholeWeek: cheapWeek,
    dishes: [
      for (final slot in slotRequests)
        for (final sub in slot.subRequests)
          if (sub.cheap) sub.count,
      for (final pin in dayPins)
        if (pin.constraint.cheap && !pin.fromRule) 1,
    ].fold(0, (a, b) => a + b),
  );

  bool get isEmpty => slotRequests.isEmpty && dayPins.isEmpty;

  /// Whether the wish asks for something without saying how many dishes:
  /// "utan nötter", "vi blir 8 på lördag", "ingen middag på fredag", "max 20
  /// min", "säkra kort", "två veckor". Such a wish gets the usual week with that
  /// change, not "Inga recept matchar".
  bool get onlyChangesTheWeek =>
      isEmpty &&
      (weeks > 1 ||
          globalAllergenAvoid.isNotEmpty ||
          globalDietaryRequire.isNotEmpty ||
          globalExcludedTags.isNotEmpty ||
          eaterCounts.isNotEmpty ||
          dinnerDaysOff.isNotEmpty ||
          weekMaxTimeMinutes != null ||
          !novelty.isNone ||
          !leftovers.isNone ||
          cheapWeek);
}

/// How one week's wish changes the usual lunchbox days: [only] replaces
/// them with [days], [remove] takes [days] out, and [remove] with no days
/// takes them all out.
class LunchboxDayChange {
  const LunchboxDayChange.only(this.days) : only = true;
  const LunchboxDayChange.remove(this.days) : only = false;

  final bool only;

  /// ISO weekdays.
  final Set<int> days;

  /// The ISO weekdays that get a lunchbox this week, from [saved].
  Set<int> applyTo(Set<int> saved) {
    if (only) return {...days};
    if (days.isEmpty) return const {};
    return saved.difference(days);
  }
}

/// One meal-type slot request. May contain multiple sub-requests when the
/// user wrote a subdivision ("3 middagar varav 1 vegansk").
class SlotRequest {
  final String mealType;
  final List<RecipeConstraint> subRequests;

  const SlotRequest({required this.mealType, required this.subRequests});

  int get totalCount => subRequests.fold(0, (a, b) => a + b.count);
}

/// A constrained sub-request inside a slot. Empty constraints (all sets empty,
/// no time bound) match any recipe in the slot — that's how legacy "3 middagar"
/// flows through unchanged.
class RecipeConstraint {
  final int count;
  final Set<String> dietaryFree;
  final Set<String> allergenFree;
  final Set<String> requiredTags;
  final Set<String> excludedTags;
  final Set<String> requiredCuisines;
  final int? maxTimeMinutes;

  /// A `ProteinCategory` value ("fish", "poultry"); a saved weekly rule's
  /// Fisk and Kyckling (BUT-2490). The prompt parser never sets it.
  final String? proteinCategory;

  /// A wish ("gärna", "helst") rather than a demand: when no dish meets it, one
  /// that meets [demanded] takes its place.
  final bool isSoft;

  /// The part of a soft constraint that was demanded, null when nothing was:
  /// "3 vegetariska middagar, gärna italienska" is firm about vegetarian.
  final RecipeConstraint? firm;

  /// "2 billiga": cheap dishes first, others when they run out. Only ever a
  /// wish, so no check of what a dish must meet reads it.
  final bool cheap;

  /// Free-text food/dish search terms (lowercase) for specific food words
  /// that have no dedicated tag in the tag registry (e.g. "köttfärs", "korv",
  /// "halloumi"). Matched deterministically in memory against recipe title and
  /// ingredient lines — zero extra Firestore reads (BUT-2794).
  final Set<String> searchTerms;

  const RecipeConstraint({
    required this.count,
    this.dietaryFree = const {},
    this.allergenFree = const {},
    this.requiredTags = const {},
    this.excludedTags = const {},
    this.requiredCuisines = const {},
    this.maxTimeMinutes,
    this.proteinCategory,
    this.isSoft = false,
    this.firm,
    this.cheap = false,
    this.searchTerms = const {},
  });

  /// What a dish must meet even when the wish cannot be: [firm], and always
  /// every allergen, so "gärna nötfritt" never lets nuts in.
  RecipeConstraint get demanded => isSoft
      ? RecipeConstraint(
          count: count,
          dietaryFree: firm?.dietaryFree ?? const {},
          allergenFree: {...allergenFree, ...?firm?.allergenFree},
          requiredTags: firm?.requiredTags ?? const {},
          excludedTags: {...excludedTags, ...?firm?.excludedTags},
          requiredCuisines: firm?.requiredCuisines ?? const {},
          maxTimeMinutes: firm?.maxTimeMinutes,
          proteinCategory: firm?.proteinCategory,
          cheap: cheap,
          searchTerms: firm?.searchTerms ?? const {},
        )
      : this;

  /// This constraint with the week's [diets] added and its time limit cut to
  /// [minutes] when that is shorter; a week-wide "max 20 min" never loosens a
  /// tighter one. What is said about the week is demanded of a soft wish too.
  RecipeConstraint withWeek(Set<String> diets, int? minutes) =>
      RecipeConstraint(
        count: count,
        dietaryFree: {...dietaryFree, ...diets},
        allergenFree: allergenFree,
        requiredTags: requiredTags,
        excludedTags: excludedTags,
        requiredCuisines: requiredCuisines,
        maxTimeMinutes:
            minutes != null &&
                (maxTimeMinutes == null || minutes < maxTimeMinutes!)
            ? minutes
            : maxTimeMinutes,
        proteinCategory: proteinCategory,
        isSoft: isSoft,
        firm: isSoft
            ? (firm ?? RecipeConstraint(count: count)).withWeek(diets, minutes)
            : null,
        cheap: cheap,
        searchTerms: searchTerms,
      );

  /// This constraint without a demand for any of [diets].
  RecipeConstraint withoutDiets(Set<String> diets) => RecipeConstraint(
    count: count,
    dietaryFree: dietaryFree.difference(diets),
    allergenFree: allergenFree,
    requiredTags: requiredTags,
    excludedTags: excludedTags,
    requiredCuisines: requiredCuisines,
    maxTimeMinutes: maxTimeMinutes,
    proteinCategory: proteinCategory,
    isSoft: isSoft,
    firm: firm?.withoutDiets(diets),
    cheap: cheap,
    searchTerms: searchTerms,
  );

  RecipeConstraint withCount(int count) => RecipeConstraint(
    count: count,
    dietaryFree: dietaryFree,
    allergenFree: allergenFree,
    requiredTags: requiredTags,
    excludedTags: excludedTags,
    requiredCuisines: requiredCuisines,
    maxTimeMinutes: maxTimeMinutes,
    proteinCategory: proteinCategory,
    isSoft: isSoft,
    firm: firm,
    cheap: cheap,
    searchTerms: searchTerms,
  );

  /// This constraint with its demand for [tag] turned into [cheap].
  RecipeConstraint cheapAsWish(String tag) => !requiredTags.contains(tag)
      ? this
      : RecipeConstraint(
          count: count,
          dietaryFree: dietaryFree,
          allergenFree: allergenFree,
          requiredTags: requiredTags.difference({tag}),
          excludedTags: excludedTags,
          requiredCuisines: requiredCuisines,
          maxTimeMinutes: maxTimeMinutes,
          proteinCategory: proteinCategory,
          isSoft: isSoft,
          firm: firm?.cheapAsWish(tag),
          cheap: true,
          searchTerms: searchTerms,
        );

  bool get isUnconstrained =>
      dietaryFree.isEmpty &&
      allergenFree.isEmpty &&
      requiredTags.isEmpty &&
      excludedTags.isEmpty &&
      requiredCuisines.isEmpty &&
      maxTimeMinutes == null &&
      proteinCategory == null &&
      searchTerms.isEmpty;
}

/// A recipe that should land on a specific weekday slot regardless of the
/// generic distribution. tacofredag → DayPin(weekdayIndex: 5, mealType: 'middag').
class DayPin {
  /// ISO weekday: Mon=1..Sun=7.
  final int weekdayIndex;
  final String mealType;
  final RecipeConstraint constraint;

  /// True for a pin made from a saved weekly rule (BUT-2490), false for one
  /// the user typed. A rule pin that cannot be placed is dropped, never
  /// moved to another day: the rule is about that day.
  final bool fromRule;

  /// The rule's id when [fromRule].
  final String? ruleId;

  /// A rule pin whose saved text reads as an allergy this version cannot
  /// check. Generation skips it and placement leaves the slot empty.
  final bool holdsSlot;

  const DayPin({
    required this.weekdayIndex,
    required this.mealType,
    required this.constraint,
    this.fromRule = false,
    this.ruleId,
    this.holdsSlot = false,
  });

  DayPin withConstraint(RecipeConstraint constraint) => DayPin(
    weekdayIndex: weekdayIndex,
    mealType: mealType,
    constraint: constraint,
    fromRule: fromRule,
    ruleId: ruleId,
    holdsSlot: holdsSlot,
  );

  /// See [RecipeConstraint.cheapAsWish].
  DayPin cheapAsWish(String tag) => withConstraint(constraint.cheapAsWish(tag));
}

/// A number of eaters for one weekday meal, read from the wish by fixed
/// rules. It changes the count only, never whose allergies are checked.
class EaterCountPin {
  /// ISO weekday: Mon=1..Sun=7, as [DayPin].
  final int weekdayIndex;

  /// 'lunch' or 'middag'.
  final String mealType;

  /// Null only for a [isParty] nobody said how many come to: the household's
  /// own number then.
  final int? count;

  /// The meal is a party (BUT-2546).
  final bool isParty;

  /// [count] are guests, who come to those who live there.
  final bool besideHousehold;

  const EaterCountPin({
    required this.weekdayIndex,
    required this.mealType,
    required this.count,
    this.isParty = false,
    this.besideHousehold = false,
  });
}

/// What the parser understood and didn't. Drives the chip strip UI.
class ExtractionTrace {
  final List<TraceEntry> understood;
  final List<String> notUnderstood;
  final List<String> warnings;

  /// Words the parser could not read next to "utan", "inte", "-fri" or
  /// "allergi". No menu is made from the wish until the user has answered
  /// for them (Malin 2026-12-04: stanna och fråga).
  final List<AllergyDoubt> allergyDoubts;

  /// Misspelled words the wish was read with put right, in the order they
  /// stand. Always shown to the user (Malin 2026-12-24).
  final List<WishSlip> slips;

  const ExtractionTrace({
    this.understood = const [],
    this.notUnderstood = const [],
    this.warnings = const [],
    this.allergyDoubts = const [],
    this.slips = const [],
  });

  bool get hasGaps => notUnderstood.isNotEmpty || warnings.isNotEmpty;
}

/// A word as it was [typed] and as it was [read]: "snabt", "snabbt".
class WishSlip {
  const WishSlip({required this.typed, required this.read});

  /// Lower-cased, as [read].
  final String typed;
  final String read;
}

/// A phrase in the wish that may name an allergy or a diet the parser did not
/// read.
class AllergyDoubt {
  /// The words as the user wrote them, lower-cased.
  final String phrase;

  /// The allergen it most likely means ("nötter"), when only one fits.
  final String? suggestedAllergen;

  /// The diet word it most likely is ("veganskt"), never with an allergen.
  final String? suggestedDiet;

  const AllergyDoubt({
    required this.phrase,
    this.suggestedAllergen,
    this.suggestedDiet,
  });
}

/// One understood fragment, ready to render as a chip.
class TraceEntry {
  final String label;
  final TraceCategory category;

  const TraceEntry({required this.label, required this.category});
}

/// Category drives the chip icon in the UI.
enum TraceCategory {
  count,
  mealType,
  dietary,
  allergen,
  cuisine,
  format,
  theme,
  time,
  day,
  novelty,
}
