import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';

/// Which list a week's rows are on, read from the lists in memory: asking
/// costs no read.
///
/// A person's own week list is marked with one week (`generatedForWeek`).
/// Weeks sent together share a list that keeps the mark it had, so the other
/// weeks find it by the rows on it (BUT-2548).
class WeekLists {
  WeekLists(this._links);

  final MenuShoppingLinks _links;

  static String keyOf(DateTime week) => IsoWeekUtils.weekKeyOf(week);

  /// The weeks [source] is for.
  static List<String> weeksOf(MenuShoppingSource source) =>
      source.sent?.weeks ?? [keyOf(source.week)];

  /// Del 4: in a household the week's rows go to the household's one list.
  /// [ownWeek]: the person's own week on "Min resa", whose list is their own
  /// week list even in a household.
  UnifiedShoppingList? household({bool ownWeek = false}) => ownWeek
      ? null
      : _links.shopping().lists.where((l) => l.isHousehold).firstOrNull;

  /// The weeks to compute when [asked] are sent or saved ([SentWeeks.of]).
  SentWeeks? sentWeeks(List<DateTime> asked, {bool ownWeek = false}) =>
      SentWeeks.of(
        asked,
        household(ownWeek: ownWeek)?.items ??
            _ownWeekLists.expand(WeekListReconciler.menuRows),
      );

  /// The week sent to the list together with [week] that still has something
  /// to buy there; null when there is none, also once all of it is ticked. The
  /// nearest one after [week] comes first.
  DateTime? sentBeside(DateTime week) {
    final rows = household()?.items ?? rowsOn(_ownWeekLists.toList());
    final sent = SentWeeks.of([week], rows);
    final key = keyOf(week);
    if (sent == null || !sent.weeks.contains(key)) return null;
    // A week emptied after the send keeps its place in the range. Only rows
    // the week's follow would take off with it say it still has dishes: a
    // ticked or hand-changed row stays on the list for good.
    final toBuy = {
      for (final row in WeekListReconciler.rowsOf(rows, ShoppingRowOrigin.plan))
        if (!WeekListReconciler.isSettled(row))
          ...?ShoppingItemOrigins.weeksOf(row.origins)?.keys,
    };
    final others = [
      for (final other in sent.weeks)
        if (other != key && toBuy.contains(other)) other,
    ];
    final beside =
        others.where((other) => other.compareTo(key) > 0).firstOrNull ??
        others.lastOrNull;
    return beside == null ? null : IsoWeekUtils.weekStartOfKey(beside);
  }

  /// The list [weeks] are on; null when none of them has one.
  UnifiedShoppingList? listOf(List<String> weeks, {bool ownWeek = false}) {
    final shared = household(ownWeek: ownWeek);
    if (shared == null) return ownListOf(weeks);
    final view = householdView(shared, weeks);
    return view.menuItemIds!.isEmpty ? null : view;
  }

  /// The list [weeks] were sent to together, else the first week's own. A list
  /// made for a later week alone is not it: it is named after that week, and
  /// its food moves to the list for them all ([othersThan]). With
  /// [nothingToBuy] there is no food to move, so that list is the one: its
  /// rows are to come off, and no empty list is made beside it.
  UnifiedShoppingList? ownListOf(
    List<String> weeks, {
    bool nothingToBuy = false,
  }) {
    for (final list in _ownWeekLists) {
      for (final row in WeekListReconciler.menuRows(list)) {
        final sent = row.origins?.sent;
        if (sent != null && weeks.any(sent.contains)) return list;
      }
    }
    for (final week in nothingToBuy ? weeks : [weeks.first]) {
      for (final list in _ownWeekLists) {
        if (list.generatedForWeek == week) return list;
      }
    }
    return null;
  }

  Iterable<UnifiedShoppingList> get _ownWeekLists =>
      _links.shopping().personalLists.where((l) => l.generatedForWeek != null);

  /// [household] seen as the list of [weeks]: `menuItemIds` names the rows
  /// written for them, so the follow and the sheet treat those as a week
  /// list's rows and nothing else on the list.
  static UnifiedShoppingList householdView(
    UnifiedShoppingList household,
    List<String> weeks,
  ) => household.copyWith(
    generatedForWeek: weeks.first,
    menuItemIds: [
      for (final item in household.items)
        if (_isFor(item.origins, weeks)) item.id,
    ],
  );

  static bool _isFor(ShoppingItemOrigins? origins, List<String> weeks) {
    final its = ShoppingItemOrigins.weeksOf(origins);
    if (its == null) return false;
    return weeks.any(
      (week) => its.contains(week) || (origins?.sent?.contains(week) ?? false),
    );
  }

  /// The person's other week lists for the weeks of [source], besides
  /// [written], null while it is still to be made: each was made when its week
  /// was sent on its own.
  List<UnifiedShoppingList> othersThan(
    UnifiedShoppingList? written,
    MenuShoppingSource source,
  ) {
    final onHousehold =
        written?.isHousehold ?? household(ownWeek: source.ownWeek) != null;
    if (source.sent == null || onHousehold) return const [];
    final weeks = weeksOf(source);
    return [
      for (final list in _ownWeekLists)
        if (list.id != written?.id && weeks.contains(list.generatedForWeek))
          list,
    ];
  }

  /// The menu's rows on [lists], each naming its week.
  static List<UnifiedShoppingItem> rowsOn(List<UnifiedShoppingList> lists) => [
    for (final list in lists)
      for (final row in WeekListReconciler.menuRows(list))
        row.origins?.week != null
            ? row
            : row.copyWith(
                origins: (row.origins ?? ShoppingItemOrigins.of(const []))
                    .withWeek(list.generatedForWeek),
              ),
  ];

  /// [source] knowing what the list it goes to already holds.
  MenuShoppingSource withRowsOnList(MenuShoppingSource source) {
    final list = listOf(weeksOf(source), ownWeek: source.ownWeek);
    final others = othersThan(list, source);
    return list == null && others.isEmpty
        ? source
        : source.withRowsOnList(
            list == null ? const [] : WeekListReconciler.menuRows(list),
            listWeek: list?.generatedForWeek,
            otherRows: rowsOn(others),
          );
  }
}
