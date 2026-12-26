/// One placement of a recipe into a day and slot of a weekly plan.
library;

import 'package:uuid/uuid.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';

/// A single placement of a recipe into a day + slot of the weekly plan.
///
/// Cached `recipeTitle` and `recipeImageUrl` keep the calendar renderable
/// offline and gracefully handle deleted recipes (entry stays as a tombstone
/// instead of crashing the view).
class WeeklyMenuPlanEntry {
  final String id;
  final DayOfWeek day;
  final MealSlot slot;
  final String recipeId;
  final String recipeTitle;
  final String? recipeImageUrl;

  /// Who put this dish on the ballot, for a dish a group poll voted in.
  ///
  /// Written ONLY by the poll-close paths, into a group's week (BUT-1971) or a
  /// household's week (BUT-2561). A personal plan never fills it — but nothing
  /// in the type stops one, so that is a fact about today's callers rather
  /// than a guarantee.
  final String? proposedBy;

  /// Owner of the dish's recipe; written by the app for household weeks. A
  /// server grant decides access to that recipe, this field never does.
  final String? recipeOwnerId;

  /// Who voted for this dish in the poll that put it here. Same provenance as
  /// [proposedBy]: poll-close only, empty everywhere else.
  final List<String> votedInBy;

  /// The recipe this entry held before its last "Byt rätt", for "Bytt från"
  /// and "Byt tillbaka", which needs the recipe for its allergen check.
  final String? previousRecipeId;
  final String? previousRecipeTitle;

  /// On a household week only: who last put, swapped or moved this dish, set
  /// by the household week's save and nowhere else (BUT-2561).
  final ChangeStamp? changed;

  /// On a person's own week only: the alternatives chosen on this dish's
  /// recipe lines (BUT-2483). Never read for safety; the verdict is always
  /// worked out from the recipe.
  final List<EntryVariant> variants;

  /// On a household week only: who cooks this dish, a member's uid or a
  /// child's diner profile id (hushållet del 7). The name is looked up on the
  /// phone; null means nobody yet.
  final String? cookId;

  /// Which part of a party this dish is (BUT-2546), only on an övrigt row of a
  /// day that has one. Null for the main dish and every other dish.
  final PartyCourse? course;

  const WeeklyMenuPlanEntry({
    required this.id,
    required this.day,
    required this.slot,
    required this.recipeId,
    required this.recipeTitle,
    this.recipeImageUrl,
    this.proposedBy,
    this.recipeOwnerId,
    this.votedInBy = const [],
    this.previousRecipeId,
    this.previousRecipeTitle,
    this.changed,
    this.variants = const [],
    this.cookId,
    this.course,
  });

  /// The meal the dish is eaten at, and so whose count, presence and allergies
  /// it follows. Differs from [slot], where it is stored, for a party's dishes.
  MealSlot get meal => course == null ? slot : MealSlot.middag;

  /// The name to show: the recipe's own title when [current] is loaded, so a
  /// renamed recipe reads the same in the calendar as in the library, else
  /// [recipeTitle].
  String titleFor(Recipe? current) {
    final title = current?.title;
    return title == null || title.trim().isEmpty ? recipeTitle : title;
  }

  factory WeeklyMenuPlanEntry.create({
    required DayOfWeek day,
    required MealSlot slot,
    required String recipeId,
    required String recipeTitle,
    String? recipeImageUrl,
    String? proposedBy,
    String? recipeOwnerId,
    List<String> votedInBy = const [],
  }) {
    return WeeklyMenuPlanEntry(
      id: const Uuid().v4(),
      day: day,
      slot: slot,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      recipeImageUrl: recipeImageUrl,
      proposedBy: proposedBy,
      recipeOwnerId: recipeOwnerId,
      votedInBy: votedInBy,
    );
  }

  /// Without [changed]: a group's week shares this shape and never stores it.
  Map<String, dynamic> toMap() => weeklyMenuPlanEntryToMap(this);

  factory WeeklyMenuPlanEntry.fromMap(Map<String, dynamic> data) =>
      weeklyMenuPlanEntryFromMap(data);

  /// Every field is listed explicitly rather than spread from `this`, so a
  /// field added without a line here is dropped SILENTLY on every move. That is
  /// the one data-loss path on the provenance fields: `moveEntry` in both menu
  /// services rebuilds the entry through this method.
  WeeklyMenuPlanEntry copyWith({
    DayOfWeek? day,
    MealSlot? slot,
    String? proposedBy,
    String? recipeOwnerId,
    List<String>? votedInBy,
    List<EntryVariant>? variants,
  }) {
    return WeeklyMenuPlanEntry(
      id: id,
      day: day ?? this.day,
      slot: slot ?? this.slot,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      recipeImageUrl: recipeImageUrl,
      proposedBy: proposedBy ?? this.proposedBy,
      recipeOwnerId: recipeOwnerId ?? this.recipeOwnerId,
      votedInBy: votedInBy ?? this.votedInBy,
      previousRecipeId: previousRecipeId,
      previousRecipeTitle: previousRecipeTitle,
      changed: changed,
      variants: variants ?? this.variants,
      cookId: cookId,
      course: course,
    );
  }

  /// This entry without "Bytt från", every other field kept.
  WeeklyMenuPlanEntry withoutSwapMark() => WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: recipeId,
    recipeTitle: recipeTitle,
    recipeImageUrl: recipeImageUrl,
    proposedBy: proposedBy,
    recipeOwnerId: recipeOwnerId,
    votedInBy: votedInBy,
    changed: changed,
    variants: variants,
    cookId: cookId,
    course: course,
  );

  /// This entry with [stamp] as its [changed], null clearing it.
  WeeklyMenuPlanEntry withChanged(ChangeStamp? stamp) => WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: recipeId,
    recipeTitle: recipeTitle,
    recipeImageUrl: recipeImageUrl,
    proposedBy: proposedBy,
    recipeOwnerId: recipeOwnerId,
    votedInBy: votedInBy,
    previousRecipeId: previousRecipeId,
    previousRecipeTitle: previousRecipeTitle,
    changed: stamp,
    variants: variants,
    cookId: cookId,
    course: course,
  );

  /// This entry with [cook] as its [cookId], null meaning nobody yet.
  WeeklyMenuPlanEntry withCook(String? cook) => WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: recipeId,
    recipeTitle: recipeTitle,
    recipeImageUrl: recipeImageUrl,
    proposedBy: proposedBy,
    recipeOwnerId: recipeOwnerId,
    votedInBy: votedInBy,
    previousRecipeId: previousRecipeId,
    previousRecipeTitle: previousRecipeTitle,
    changed: changed,
    variants: variants,
    cookId: cook,
    course: course,
  );

  /// This entry as [part] of a party, null making it an ordinary dish.
  WeeklyMenuPlanEntry withCourse(PartyCourse? part) => WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: recipeId,
    recipeTitle: recipeTitle,
    recipeImageUrl: recipeImageUrl,
    proposedBy: proposedBy,
    recipeOwnerId: recipeOwnerId,
    votedInBy: votedInBy,
    previousRecipeId: previousRecipeId,
    previousRecipeTitle: previousRecipeTitle,
    changed: changed,
    variants: variants,
    cookId: cookId,
    course: part,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is WeeklyMenuPlanEntry && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
