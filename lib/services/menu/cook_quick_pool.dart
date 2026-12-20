/// The pool the app picks from for a dish a child cooks (hushållet del 7).
library;

import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/recipe_unified.dart';

/// The same limit as a fixed day's "snabbt".
const int kCookQuickMaxMinutes = 30;

/// [pool] narrowed to quick recipes when [cookId] names a child in [roster]
/// and at least one quick recipe is there; otherwise [pool] as it is, so a
/// child's day never ends up with no suggestion at all.
///
/// A child is a diner profile marked minor: the roster does not know an
/// account holder's age, so a teen with their own account is not narrowed.
List<Recipe> cookQuickPool({
  required List<Recipe> pool,
  required String? cookId,
  required List<HouseholdRosterMember> roster,
}) {
  if (cookId == null) return pool;
  final childCooks = roster.any((m) => m.memberId == cookId && m.isMinor);
  if (!childCooks) return pool;
  final quick = [
    for (final r in pool)
      if ((r.core.timeMinutes ?? kCookQuickMaxMinutes + 1) <=
          kCookQuickMaxMinutes)
        r,
  ];
  return quick.isEmpty ? pool : quick;
}
