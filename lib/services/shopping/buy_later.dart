import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/pantry/keeps_days.dart';

/// A fresh food that would not last from today to the dishes it is for
/// (BUT-2545). Worked out when the row is drawn, never stored.
class BuyLater {
  const BuyLater({
    required this.first,
    required this.buyFrom,
    required this.days,
    required this.freezes,
  });

  /// The day of the row's first dish, the day the badge names.
  final DateTime first;

  /// The row's last day less [days]: bought then or later, the food lasts to
  /// every dish of the row.
  final DateTime buyFrom;

  /// How long the food keeps in the fridge.
  final int days;
  final bool freezes;

  /// The week [item] is for on [list]; null where no badge is shown: a list
  /// shared with friends, and a row the week's menu did not write.
  static String? weekOfRow(
    UnifiedShoppingList? list,
    UnifiedShoppingItem item,
  ) {
    if (list == null || list.isCollaborative) return null;
    final stamped = item.origins?.week;
    if (stamped != null || list.isHousehold) return stamped;
    return list.menuItemIds?.contains(item.id) == true
        ? list.generatedForWeek
        : null;
  }

  /// Null when [item] can be bought on [today], and whenever the app does not
  /// know enough to say otherwise.
  static BuyLater? of(
    UnifiedShoppingItem item, {
    required String? week,
    required DateTime today,
  }) {
    final origins = item.origins;
    if (item.bought || week == null || origins == null) return null;
    // Fresh food has a row for each week; one row for two is food that keeps.
    if (origins.lastWeek != null) return null;
    // A dish left out of the row may be the earliest or the latest.
    if (origins.entries.isEmpty || origins.more > 0) return null;
    final monday = IsoWeekUtils.weekStartOfKey(week);
    if (monday == null) return null;
    int? firstDay;
    var lastDay = 0;
    for (final entry in origins.entries) {
      final day = entry.day?.index;
      if (day == null) return null;
      if (firstDay == null || day < firstDay) firstDay = day;
      if (day > lastDay) lastDay = day;
    }
    final keeps = KeepsDays.of(
      item.name,
      ingredientId: item.ingredientId,
      unit: item.unit,
      category: item.category,
    );
    if (keeps == null) return null;
    // A row the food cannot last across was not split; "buy later" would
    // then be wrong for its early dish.
    if (lastDay - firstDay! > keeps.days) return null;
    // UTC, so a clock change does not shorten a day.
    DateTime dayOf(int index) =>
        DateTime.utc(monday.year, monday.month, monday.day + index);
    final last = dayOf(lastDay);
    final now = DateTime.utc(today.year, today.month, today.day);
    if (last.difference(now).inDays <= keeps.days) return null;
    return BuyLater(
      first: dayOf(firstDay),
      buyFrom: dayOf(lastDay - keeps.days),
      days: keeps.days,
      freezes: keeps.freezes,
    );
  }
}
