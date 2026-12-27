import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/messaging/poll.dart';

/// Where a menu poll's winner goes in the week. [moved] means a party's needs
/// kept it from the place it would otherwise have had, which the one who
/// closes the poll is told ([PollWinnerMovedException]).
typedef PollMealSlot = ({DayOfWeek day, MealSlot slot, bool moved});

/// The first empty middag from [anchor]'s day to Sunday, or övrigt when they
/// are all taken, skipping every place [allows] refuses. Null when it refuses
/// them all.
PollMealSlot? pollMealSlot(
  DateTime anchor,
  bool Function(DayOfWeek day, MealSlot slot) isOccupied, {
  bool Function(DayOfWeek day, MealSlot slot)? allows,
}) {
  final days = DayOfWeek.values.sublist(DayOfWeek.fromDateTime(anchor).index);
  final places = [
    for (final day in days)
      if (!isOccupied(day, MealSlot.middag)) (day: day, slot: MealSlot.middag),
    // Övrigt holds several dishes, so it is never taken.
    for (final day in days) (day: day, slot: MealSlot.ovrigt),
  ];
  for (final (i, (:day, :slot)) in places.indexed) {
    if (allows == null || allows(day, slot)) {
      return (day: day, slot: slot, moved: i > 0);
    }
  }
  return null;
}

/// What closing the poll does when the winner has no place in the week.
Future<void> pollWinnerHasNoPlace() async =>
    throw const PollWinnerNoPlaceException();

/// [save], which put the winner at [place], and then what the one who closed
/// the poll is told if that is not where it would otherwise have been.
Future<void> Function() pollWinnerSave(
  PollMealSlot place,
  Future<void> Function() save,
) => () async {
  await save();
  if (place.moved) throw PollWinnerMovedException(place.day);
};
