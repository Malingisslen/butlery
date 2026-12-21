/// "Hur gick veckan" (hushållet del 8): the marks a settled week carries.
library;

import 'package:butlery/core/types/app_timestamp.dart';

/// That a week's dinners were settled: the pantry taken and, when the card
/// was answered, cook events written. Carries no person (Malin's card P1).
///
/// `firestore.rules` (`weekReviewLocked`) lets the value be set once and then
/// only gain `undone`, and refuses a save that drops or changes it. A server
/// timestamp has microseconds and a web `DateTime` only milliseconds, so the
/// stored map is kept as read ([stored]) and written back unchanged.
class WeekReview {
  final DateTime at;

  /// True when nobody answered and the week was settled silently.
  final bool auto;

  /// True once Ångra put the pantry back. The week is still settled: the
  /// card does not come back.
  final bool undone;

  /// The Firestore map exactly as read.
  final Map<String, dynamic> stored;

  const WeekReview({
    required this.at,
    required this.auto,
    required this.undone,
    required this.stored,
  });

  static WeekReview? fromFirestore(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final at = map['at'];
    if (at == null) return null;
    final DateTime when;
    try {
      when = AppTimestamp.fromFirestore(at).dateTime;
    } on Object {
      return null;
    }
    return WeekReview(
      at: when,
      auto: map['auto'] == true,
      undone: map['undone'] == true,
      stored: map,
    );
  }
}

/// On a household week: which dishes a member marked cooked with "Lagat
/// idag" (Malin's card P4), by entry id. Carries no person. Kept as read for
/// the same reason as [WeekReview.stored]; `firestore.rules` refuses a save
/// that changes a stored mark.
class WeekCookedMarks {
  final Map<String, dynamic> stored;

  const WeekCookedMarks(this.stored);

  static const empty = WeekCookedMarks({});

  static WeekCookedMarks fromFirestore(Object? raw) =>
      raw is Map ? WeekCookedMarks(Map<String, dynamic>.from(raw)) : empty;

  bool get isEmpty => stored.isEmpty;

  bool isCooked(String entryId) => stored.containsKey(entryId);

  Set<String> get entryIds => stored.keys.toSet();
}
