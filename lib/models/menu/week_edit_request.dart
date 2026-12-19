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

/// "Utan nötter": the week's dishes that contain [allergens], and those not
/// checked for them, are listed so the user can swap them one at a time.
final class AvoidRequest extends WeekEditRequest {
  const AvoidRequest(this.allergens);

  final Set<String> allergens;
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
