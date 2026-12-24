/// One change to the week on screen, read from the "Vad vill du ändra?" field
/// (V-53) by `WeekEditReader`. Nothing here is persisted or logged.
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

sealed class WeekEditRequest {
  const WeekEditRequest();
}

/// "Byt tisdag till pasta": the dish at [day]/[slot] becomes one that meets
/// [want]. [unreadWords] are the dish words the shared parser could not read
/// ("kycklinggryta", "sushi"); they are looked up in the user's own recipe
/// titles. [dishText] is the dish as typed, for "Jag hittar ingen rätt som
/// matchar …"; null when no dish was named ("byt tisdag").
final class SwapRequest extends WeekEditRequest {
  const SwapRequest({
    required this.day,
    required this.slot,
    this.want = const RecipeConstraint(count: 1),
    this.unreadWords = const [],
    this.dishText,
    this.entryId,
    this.week,
  });

  final DayOfWeek day;
  final MealSlot slot;
  final RecipeConstraint want;
  final List<String> unreadWords;
  final String? dishText;

  /// The exact dish to swap, for a swap the app starts itself (the "utan
  /// nötter" queue); null for a typed one, which swaps what [day]/[slot]
  /// holds.
  final String? entryId;

  /// What the same sentence says the whole week is to be without: "byt tisdag
  /// till pasta, vi tål inte nötter". Already part of [want]. Null when it
  /// says nothing of the week.
  final AvoidRequest? week;
}

/// "Ta bort fredag": the dish at [day]/[slot] is taken off the week.
final class RemoveRequest extends WeekEditRequest {
  const RemoveRequest({required this.day, required this.slot});

  final DayOfWeek day;
  final MealSlot slot;
}

/// "Vi blir 6 på lördag": [count] people eat [day]'s [slot]. Changes the
/// count only, never who is ticked or whose allergies are checked.
final class CountRequest extends WeekEditRequest {
  const CountRequest({
    required this.day,
    required this.slot,
    required this.count,
  });

  final DayOfWeek day;
  final MealSlot slot;
  final int count;
}

/// A dish as typed: [unreadWords] are looked up in the user's own recipe
/// titles, as in [SwapRequest]. Empty when any dish will do.
final class WantedDish {
  const WantedDish({
    this.want = const RecipeConstraint(count: 1),
    this.unreadWords = const [],
    this.text,
  });

  final RecipeConstraint want;
  final List<String> unreadWords;
  final String? text;
}

/// "Utan nötter", "ta bort löken på fredag": the dishes that contain
/// [allergens], [words] or carry [tags], and those not checked for them, are
/// listed so the user can swap them one at a time.
final class AvoidRequest extends WeekEditRequest {
  const AvoidRequest(
    this.allergens, {
    this.words = const {},
    this.tags = const {},
    this.day,
    this.meal,
    this.instead = const WantedDish(),
    this.remembered = const {},
  });

  final Set<String> allergens;

  /// Foods that are no allergen, as typed: "löken".
  final Set<String> words;

  /// The dish tags of [words] that name one: "tacos" is `taco`.
  final Set<String> tags;

  /// The day it is about; null for the whole week, as when an allergen goes.
  final DayOfWeek? day;

  /// The meal of [day]; null for all of them.
  final MealSlot? meal;

  /// What takes the place of a dish that goes: "mot kyckling".
  final WantedDish instead;

  /// Those of [words], with their [tags], that the rest of the week's changes
  /// stay without, since they may be an allergy.
  final Set<String> remembered;

  /// What a dish must be to take the place of one that goes.
  RecipeConstraint get wantInstead {
    final want = instead.want;
    return RecipeConstraint(
      count: 1,
      allergenFree: {...want.allergenFree, ...allergens},
      excludedTags: {...want.excludedTags, ...words, ...tags},
      requiredTags: want.requiredTags,
      requiredCuisines: want.requiredCuisines,
      dietaryFree: want.dietaryFree,
      maxTimeMinutes: want.maxTimeMinutes,
      proteinCategory: want.proteinCategory,
    );
  }
}

/// The sentence holds an allergy word the app cannot read. The question is
/// the whole answer; nothing else in the sentence is acted on (Malin
/// 2026-12-04).
final class AllergyQuestion extends WeekEditRequest {
  const AllergyQuestion(this.doubt);

  final AllergyDoubt doubt;
}

/// More than one change in one sentence: "Skriv en ändring i taget."
final class OneAtATime extends WeekEditRequest {
  const OneAtATime();
}

final class NotUnderstood extends WeekEditRequest {
  const NotUnderstood();
}
