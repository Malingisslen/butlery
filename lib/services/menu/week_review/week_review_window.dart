/// When "Hur gick veckan" asks, and which week it settles (hushållet del 8).
library;

import 'package:butlery/core/utils/iso_week_utils.dart';

enum WeekReviewMode {
  /// Nothing to settle now.
  none,

  /// Show the card for [WeekReviewWindow.weekStart].
  card,

  /// Nobody answered in time: settle [WeekReviewWindow.weekStart] silently.
  auto,
}

/// The week a review is about (its Monday, local midnight) and what to do.
class WeekReviewWindow {
  final DateTime weekStart;
  final WeekReviewMode mode;

  const WeekReviewWindow(this.weekStart, this.mode);
}

/// The hour on Sunday from which the card shows even when Sunday's dinner was
/// not marked cooked.
const int kWeekReviewSundayHour = 21;

/// Malin's window (S-07, S-75 "Söndag kväll till onsdag"): from Sunday evening
/// (Sunday's dinner marked cooked, or 21:00) through Wednesday the card asks
/// about the week ending that Sunday. From Thursday that week is settled
/// silently, and on Sunday before the evening the silent settling still
/// covers the week before. Only the nearest week is ever settled (S-10).
///
/// [now] is the phone's local time; [sundayDinnerCooked] says whether this
/// Sunday's dinner is marked cooked, read only on a Sunday.
WeekReviewWindow weekReviewWindow(
  DateTime now, {
  required bool sundayDinnerCooked,
}) {
  final thisWeek = IsoWeekUtils.weekStartOf(now);
  final lastWeek = IsoWeekUtils.weekStartOf(
    thisWeek.subtract(const Duration(days: 3)),
  );
  switch (now.weekday) {
    case DateTime.sunday:
      final evening = sundayDinnerCooked || now.hour >= kWeekReviewSundayHour;
      return evening
          ? WeekReviewWindow(thisWeek, WeekReviewMode.card)
          : WeekReviewWindow(lastWeek, WeekReviewMode.auto);
    case DateTime.monday:
    case DateTime.tuesday:
    case DateTime.wednesday:
      return WeekReviewWindow(lastWeek, WeekReviewMode.card);
    default:
      return WeekReviewWindow(lastWeek, WeekReviewMode.auto);
  }
}
