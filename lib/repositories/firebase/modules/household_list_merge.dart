// lib/repositories/firebase/modules/household_list_merge.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/firebase/modules/household_list_row_payload.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';

/// The week menu's merge into the household's list, and its Ångra (del 4).
///
/// A sync is handed the rows whose `origins` name a week it is for.
abstract final class HouseholdListMerge {
  /// The rows of [list] written for any of [weeks].
  static List<UnifiedShoppingItem> weekRows(
    UnifiedShoppingList list,
    List<String> weeks,
  ) => [
    for (final item in list.items)
      if (ShoppingItemOrigins.weeksOf(item.origins) case final its?
          when weeks.any(its.contains))
        item,
  ];

  static Future<PersonalMergeResult> apply(
    FirebaseHouseholdShoppingRepository repository,
    UnifiedShoppingList base,
    PersonalMergeRequest request,
  ) async {
    _sameHousehold(repository, base);
    final week = request.generatedForWeek;
    final write = request.sync(
      week == null ? const [] : weekRows(base, request.weeks ?? [week]),
    );
    final add = week == null ? write.add : _newRows(write.add, week, base);
    final update = week == null
        ? write.update
        : [for (final row in write.update) _inWeek(row, week)];
    final remove = [
      for (final row in write.remove)
        if (!row.bought) row,
    ];
    if (week == null) {
      await repository.addBatch(add);
    } else {
      await repository.writeSync(add: add, update: update, remove: remove);
    }
    final byId = {for (final item in base.items) item.id: item};
    final changedFrom = [
      for (final row in update) ?byId[row.id],
    ];
    for (final row in remove) {
      byId.remove(row.id);
    }
    for (final row in [...update, ...add]) {
      byId[row.id] = row;
    }
    return PersonalMergeResult(
      list: base.copyWith(items: List.unmodifiable(byId.values)),
      added: List.unmodifiable(add),
      removed: week == null ? const [] : List.unmodifiable(remove),
      updated: List.unmodifiable(update),
      changedFrom: List.unmodifiable(changedFrom),
      concurrentChange: false,
    );
  }

  static Future<UnifiedShoppingList> undo(
    FirebaseHouseholdShoppingRepository repository,
    UnifiedShoppingList base, {
    required List<String> addedIds,
    required List<UnifiedShoppingItem> restore,
  }) async {
    _sameHousehold(repository, base);
    final byId = {for (final item in base.items) item.id: item};
    // A row someone ticked since stays, added or restored alike.
    final takeOff = [
      for (final id in addedIds)
        if (byId[id] case final row? when !row.bought) id,
    ];
    final putBack = [
      for (final row in restore)
        if (byId[row.id]?.bought != true) row,
    ];
    await repository.removeBatch(takeOff);
    await repository.updateBatch(putBack);
    for (final id in takeOff) {
      byId.remove(id);
    }
    for (final row in putBack) {
      byId[row.id] = row;
    }
    return base.copyWith(items: List.unmodifiable(byId.values));
  }

  /// New rows with a week on them, [week] unless they name one, and an id
  /// derived from it, source, ingredient and which purchase of it the row is.
  static List<UnifiedShoppingItem> _newRows(
    List<UnifiedShoppingItem> rows,
    String week,
    UnifiedShoppingList base,
  ) {
    // Ids already on the list are taken, so a new row gets a suffix.
    final taken = {for (final item in base.items) item.id};
    return [
      for (final row in rows)
        HouseholdListRowPayload.withFields(_inWeek(row, week), {
          'id': _idFor(row, row.origins?.week ?? week, taken),
        }),
    ];
  }

  static String _idFor(
    UnifiedShoppingItem row,
    String week,
    Set<String> taken,
  ) {
    final key = (row.generatedAs ?? row.name).split('|').take(2).join('|');
    final part = row.origins?.part ?? 1;
    // The first purchase keeps the id it had before rows carried a part.
    final base = HouseholdListRowPayload.generatedId(
      week,
      row.generatedFrom.orEmpty(),
      part > 1 ? '$key|$part' : key,
    );
    var id = base;
    for (var n = 2; !taken.add(id); n++) {
      id = '$base-$n';
    }
    return id;
  }

  /// Rows read from one household are not written to another.
  static void _sameHousehold(
    FirebaseHouseholdShoppingRepository repository,
    UnifiedShoppingList base,
  ) {
    if (base.ownerId != repository.householdId) {
      throw StateError('Household list changed household during the merge');
    }
  }

  static UnifiedShoppingItem _inWeek(UnifiedShoppingItem row, String week) =>
      row.origins?.week != null
      ? row
      : row.copyWith(
          origins: (row.origins ?? ShoppingItemOrigins.of(const [])).withWeek(
            week,
          ),
        );
}
