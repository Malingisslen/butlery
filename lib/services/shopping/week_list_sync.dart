import 'package:collection/collection.dart';

import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart'
    show PersonalMergeWrite;
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';

/// What one merge writes to the rows a list holds. Pure.
///
/// The merge was computed when the sheet opened or a follow read the menu. A
/// row ticked since then changes what is left to buy, so the rows to write are
/// computed from the rows [writeFor] is handed (BUT-2548).
class WeekListSync {
  WeekListSync(
    this._merge, {
    required this.listWeek,
    this.rowWeek,
    this.otherRows = const [],
    this.prepare,
  });

  final MenuShoppingMergePreview _merge;

  /// The week of the list, for a row that names none.
  final String? listWeek;

  /// The week written on every row of a week on its own, on a list that holds
  /// more than one week.
  final String? rowWeek;

  /// The menu's rows on the person's other lists for the same weeks.
  final List<UnifiedShoppingItem> otherRows;

  /// Applied to each new row, as the user's own aisle for the food is.
  final UnifiedShoppingItem Function(UnifiedShoppingItem row)? prepare;

  /// The sync may be computed more than once, and must name its new rows
  /// alike each time.
  final Map<String, String> _ids = {};

  /// [onList] are the menu's rows on the list, as they are now.
  PersonalMergeWrite writeFor(List<UnifiedShoppingItem> onList) {
    // A week on its own answers for its own rows only.
    final listRows = _merge.source.sent != null || rowWeek == null
        ? onList
        : [
            for (final row in onList)
              if (ShoppingItemOrigins.weeksOf(
                    row.origins,
                    listWeek: listWeek,
                  )?.contains(rowWeek) ??
                  false)
                row,
          ];
    final merge = _computedFrom(listRows);
    final origin = merge.source.origin;
    final fresh = WeekListReconciler.stamp(_rows(merge), origin);
    final sent = merge.source.sent;
    return sent == null
        ? WeekListReconciler.reconcile(
            listRows: listRows,
            fresh: fresh,
            origin: origin,
            neededParts: merge.neededParts,
            asked: merge.asked,
            rowPerDish: !merge.options.mergeDuplicates,
            inPantry: merge.isInPantry,
          )
        : WeekListReconciler.reconcileWeeks(
            listRows: listRows,
            fresh: fresh,
            origin: origin,
            sent: sent,
            listWeek: listWeek,
            neededParts: merge.neededParts,
            asked: merge.asked,
            rowPerDish: !merge.options.mergeDuplicates,
            inPantry: merge.isInPantry,
          );
  }

  MenuShoppingMergePreview _computedFrom(List<UnifiedShoppingItem> listRows) {
    final before = _merge.source;
    final now = before.withRowsOnList(
      listRows,
      listWeek: listWeek,
      otherRows: otherRows,
    );
    const equality = DeepCollectionEquality();
    if (equality.equals(before.boughtParts, now.boughtParts) &&
        equality.equals(before.openParts, now.openParts) &&
        equality.equals(before.settled, now.settled) &&
        equality.equals(before.ticked, now.ticked)) {
      return _merge;
    }
    return MenuShoppingMergePlanner.preview(
      now,
      _merge.pantry,
      _merge.options,
      ranOut: _merge.ranOut,
      splitFresh: _merge.splitFresh,
    );
  }

  List<UnifiedShoppingItem> _rows(MenuShoppingMergePreview merge) {
    final sent = merge.source.sent?.range;
    final seen = <String, int>{};
    final rows = <UnifiedShoppingItem>[];
    for (final line in merge.lines) {
      final weeks = line.weeks ?? sent;
      final what = '$weeks|${line.part}|${line.name}|${line.unit}';
      final nth = seen.update(what, (n) => n + 1, ifAbsent: () => 1);
      final id = '$what|$nth';
      final item = line.toWeekItem(id: _ids[id]);
      _ids[id] = item.id;
      final origins = item.origins ?? ShoppingItemOrigins.of(const []);
      final inWeek = item.copyWith(
        origins: weeks == null
            ? (rowWeek == null ? origins : origins.withWeek(rowWeek))
            : origins.withWeeks(
                week: weeks.from,
                lastWeek: weeks.to,
                sent: sent,
              ),
      );
      rows.add(prepare?.call(inWeek) ?? inWeek);
    }
    return rows;
  }
}
