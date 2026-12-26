import 'package:clock/clock.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';

/// The weeks one sync of the shopping list computes, when it is more than the
/// one week every sync was about before BUT-2548. Pure.
///
/// Weeks sent together stay together until they have passed. That rule is
/// here and nowhere else, so another choice changes this file alone.
class SentWeeks {
  const SentWeeks._(this.range);

  /// First and last week computed, written on every row the sync writes.
  final ShoppingWeeks range;

  List<String> get weeks => range.keys;

  List<DateTime> get mondays => [
    for (final week in weeks) IsoWeekUtils.weekStartOfKey(week)!,
  ];

  /// The weeks [asked] for, and every week the list's [rows] say was sent
  /// together with one of them. A week that has ended is left out, unless all
  /// of them have. Null when that is one week never sent with another.
  static SentWeeks? of(
    List<DateTime> asked,
    Iterable<UnifiedShoppingItem> rows, {
    DateTime? now,
  }) {
    var range = _span([for (final date in asked) IsoWeekUtils.weekKeyOf(date)]);
    if (range == null) return null;
    final askedFor = range;

    final sent = {for (final row in rows) ?row.origins?.sent};
    var together = range.keys.length > 1;
    for (var grew = true; grew;) {
      grew = false;
      for (final other in sent) {
        if (!other.overlaps(range!)) continue;
        together = true;
        final joined = range.join(other);
        if (joined == null || joined == range) continue;
        range = joined;
        grew = true;
      }
    }
    if (!together) return null;
    return SentWeeks._(_running(range!, now ?? clock.now()) ?? askedFor);
  }

  static ShoppingWeeks? _span(List<String> weeks) {
    if (weeks.isEmpty) return null;
    final sorted = [...weeks]..sort();
    return ShoppingWeeks.of(sorted.first, sorted.last);
  }

  /// [range] without the weeks whose Sunday has passed; null when none is
  /// left.
  static ShoppingWeeks? _running(ShoppingWeeks range, DateTime now) {
    final current = IsoWeekUtils.weekKeyOf(now);
    if (range.to.compareTo(current) < 0) return null;
    return ShoppingWeeks.of(
      range.from.compareTo(current) < 0 ? current : range.from,
      range.to,
    );
  }
}
