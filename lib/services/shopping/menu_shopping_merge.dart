// lib/services/shopping/menu_shopping_merge.dart
//
// P6-U02: the week menu to shopping list merge (#inkopmerge), as values and
// one pure computation. MenuShoppingListGenerator writes what this computes.

import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/shopping/fresh_row_split.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_pantry_deduction.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/services/shopping/week_buckets.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/shopping/week_list_sync.dart';

export 'package:butlery/services/shopping/menu_shopping_pantry_deduction.dart';

/// The sheet's three rules, all drawn on.
@immutable
class MenuShoppingMergeOptions {
  const MenuShoppingMergeOptions({
    this.mergeDuplicates = true,
    this.convertUnits = true,
    this.subtractPantry = true,
  });

  final bool mergeDuplicates;
  final bool convertUnits;
  final bool subtractPantry;

  MenuShoppingMergeOptions copyWith({
    bool? mergeDuplicates,
    bool? convertUnits,
    bool? subtractPantry,
  }) => MenuShoppingMergeOptions(
    mergeDuplicates: mergeDuplicates ?? this.mergeDuplicates,
    convertUnits: convertUnits ?? this.convertUnits,
    subtractPantry: subtractPantry ?? this.subtractPantry,
  );

  @override
  bool operator ==(Object other) =>
      other is MenuShoppingMergeOptions &&
      other.mergeDuplicates == mergeDuplicates &&
      other.convertUnits == convertUnits &&
      other.subtractPantry == subtractPantry;

  @override
  int get hashCode =>
      Object.hash(mergeDuplicates, convertUnits, subtractPantry);
}

/// P6-U02: what a week gives the merge, one scaled placement per planned
/// meal (BUT-1613), and the week whose list receives the rows.
@immutable
class MenuShoppingSource {
  const MenuShoppingSource({
    required this.week,
    required this.placements,
    required this.recipeCount,
    this.origin = ShoppingRowOrigin.plan,
    this.unresolvedRecipes = 0,
    this.scaledMeals = 0,
    this.lunchboxPortions = 0,
    this.slots,
    this.choices,
    this.ownWeek = false,
    this.weeks,
    this.sent,
    this.boughtParts = const {},
    this.openParts = const {},
    this.settled = const {},
    this.ticked = const {},
  });

  /// A day in the week whose generated list receives the rows.
  final DateTime week;

  /// Read from the person's own week on "Min resa" (hushållet del 5b): its
  /// rows go to their own week list, never the household's.
  final bool ownWeek;

  /// Which of the week's two sources this is. Each keeps only its own rows
  /// on the list in step.
  final ShoppingRowOrigin origin;
  final List<ScaledRecipe> placements;

  /// BUT-2485: each placement's day and meal, by index; null when not on days.
  final List<ShoppingPlacementSlot>? slots;

  /// BUT-2483: each placement's chosen alternatives, by index; null when the
  /// placements are not dishes on a week.
  final List<List<EntryVariant>>? choices;

  /// Distinct recipes ("5 rätter ger 24 rader").
  final int recipeCount;
  final int unresolvedRecipes;
  final int scaledMeals;

  /// BUT-2486: lunchbox portions the list buys for ("2 extra portioner").
  final int lunchboxPortions;

  /// The parts of a fresh food already ticked on the week's list, by name key
  /// (BUT-2545), and when: null when the row does not say.
  final Map<String, Map<int, DateTime?>> boughtParts;

  /// The parts of a food still to buy on the week's list, by name key.
  final Map<String, Set<int>> openParts;

  /// The ISO week of each placement, by index, and the weeks this holds, when
  /// they were sent together (BUT-2548). Null for a week on its own, whose
  /// rows are computed as they were before weeks could be. The parts above
  /// are then numbered by [WeekBuckets.purchaseOf].
  final List<String>? weeks;
  final SentWeeks? sent;

  /// The rows of each food that are ticked or changed by hand, by name key.
  /// Read only when [sent] is set.
  final Map<String, List<SettledRow>> settled;

  /// The dishes of the ticked rows, by name key, and when each was ticked.
  final Map<String, List<TickedDish>> ticked;

  /// This knowing [rows], the menu's own rows on the list it goes to, and
  /// [otherRows], those on the person's other week lists for these weeks.
  /// [listWeek] is the list's own week, for a row that names none.
  MenuShoppingSource withRowsOnList(
    Iterable<UnifiedShoppingItem> rows, {
    required String? listWeek,
    Iterable<UnifiedShoppingItem> otherRows = const [],
  }) {
    final own = WeekListReconciler.rowsOf(rows, origin);
    final others = WeekListReconciler.rowsOf(otherRows, origin);
    final together = sent != null;
    int purchaseOf(UnifiedShoppingItem row) =>
        WeekListReconciler.purchaseOf(row, listWeek, together: together);
    return MenuShoppingSource(
      week: week,
      placements: placements,
      recipeCount: recipeCount,
      origin: origin,
      unresolvedRecipes: unresolvedRecipes,
      scaledMeals: scaledMeals,
      lunchboxPortions: lunchboxPortions,
      slots: slots,
      choices: choices,
      ownWeek: ownWeek,
      weeks: weeks,
      sent: sent,
      boughtParts: WeekListReconciler.boughtOf(
        [...own, if (together) ...others],
        purchaseOf,
      ),
      openParts: WeekListReconciler.openOf(own, purchaseOf),
      settled: together
          ? WeekListReconciler.settledOf(own, others, listWeek)
          : const {},
      ticked: tickedOf([...own, if (together) ...others]),
    );
  }

  bool get isEmpty => placements.isEmpty;
}

/// P6-U02: the pantry as read for one merge. [unavailable] means the read
/// failed: the list is then made without pantry deduction, and the sheet
/// says so.
@immutable
class MenuShoppingPantry {
  const MenuShoppingPantry.read(this.items) : unavailable = false;
  const MenuShoppingPantry.unavailable() : items = const [], unavailable = true;

  final List<PantryItem> items;
  final bool unavailable;
}

/// P6-U02: what "Lägg till N varor" will do, computed before anything is
/// written, so the sheet's summary and its button always agree.
@immutable
class MenuShoppingMergePreview {
  const MenuShoppingMergePreview({
    required this.source,
    required this.options,
    required this.lines,
    required this.rawRowCount,
    required this.mergedCount,
    required this.convertedCount,
    required this.atHomeCount,
    required this.covered,
    required this.pantryUnavailable,
    required this.pantry,
    required this.ranOut,
    required this.splitFresh,
    this.usedUp = const [],
    this.coveredBy = const {},
    this.neededParts = const {},
    this.asked = const {},
  });

  final MenuShoppingSource source;
  final MenuShoppingMergeOptions options;
  final List<MenuShoppingMergeLine> lines;

  /// What this was computed with, so the write can compute it again when a
  /// row was ticked in between ([WeekListSync]).
  final MenuShoppingPantry pantry;
  final Set<String> ranOut;
  final bool splitFresh;

  /// Ingredient lines before merging ("24 rader").
  final int rawRowCount;

  /// "6 slås samman".
  final int mergedCount;

  /// "3 konverteras".
  final int convertedCount;

  /// "6 finns hemma": the rows the pantry touched in any way.
  final int atHomeCount;

  /// Rows left off because enough is at home, so the deduction can be seen
  /// and taken back row by row.
  final List<MenuShoppingCoveredRow> covered;

  /// [covered] by name.
  List<String> get coveredAtHome => [for (final row in covered) row.name];

  /// The pantry rows behind each name in [covered].
  final Map<String, List<PantryItem>> coveredBy;

  /// The pantry rows the user said have run out ("Slut"). They leave the
  /// pantry when the list is written, not before.
  final List<PantryItem> usedUp;

  /// [FreshRowSplitResult.neededParts], for the sync into the week's list.
  final Map<String, Set<int>> neededParts;

  /// The dishes the week asks each food for, by name key, those covered by
  /// the pantry included.
  final Map<String, List<ShoppingItemOrigin>> asked;

  /// The pantry could not be read, so nothing was subtracted.
  final bool pantryUnavailable;

  /// Whether the purchase ticked on [row] is food the pantry subtraction
  /// counted: it is on, and the tick reached the pantry.
  bool isInPantry(UnifiedShoppingItem row) =>
      row.bought &&
      options.subtractPantry &&
      !pantry.unavailable &&
      FreshRowSplit.reachedPantry(
        row.purchasedAt,
        AggregatedShoppingItem(
          name: row.name,
          amount: row.amount,
          unit: row.unit,
          category: row.category,
          sourceCount: 1,
          recipeCount: 1,
        ),
        MenuShoppingPantryDeduction.matching(
          row.name,
          row.ingredientId,
          pantry.items,
        ),
      );

  int get recipeCount => source.recipeCount;

  int get unresolvedRecipes => source.unresolvedRecipes;

  /// "Efter sammanslagning blir det 18 varor" and "Lägg till 18 varor".
  int get itemCount => lines.length;
}

@immutable
class MenuShoppingMergeReceipt {
  const MenuShoppingMergeReceipt({
    required this.listId,
    required this.listName,
    required this.addedItemIds,
    required this.removedItems,
    required this.previousMenuItemIds,
    required this.createdList,
    this.changedItems = const [],
    this.concurrentChange = false,
    this.usedUp,
    this.others = const [],
    this.onChosenList = false,
  });

  final String listId;
  final String listName;
  final List<String> addedItemIds;

  /// The rows the sync took off, put back by Ångra.
  final List<UnifiedShoppingItem> removedItems;

  /// The rows the sync overwrote, as they were before, put back by Ångra.
  final List<UnifiedShoppingItem> changedItems;
  final List<String>? previousMenuItemIds;
  final bool createdList;

  /// BUT-2140: the list had been changed on another device before the write.
  /// Nothing the user did there was overwritten, and the receipt says so.
  final bool concurrentChange;

  /// What "Slut" took out of the pantry, put back by Ångra.
  final PantryCheckoffReceipt? usedUp;

  /// What the same sync took off the person's other week lists, whose food is
  /// now on this one (BUT-2548), put back by Ångra too.
  final List<MenuShoppingMergeReceipt> others;

  /// Whether the rows went to another list than the week's. Nothing there
  /// names a week, so the weeks are not tied together by it.
  final bool onChosenList;

  MenuShoppingMergeReceipt withUsedUp(PantryCheckoffReceipt? usedUp) =>
      MenuShoppingMergeReceipt(
        listId: listId,
        listName: listName,
        addedItemIds: addedItemIds,
        removedItems: removedItems,
        previousMenuItemIds: previousMenuItemIds,
        createdList: createdList,
        changedItems: changedItems,
        concurrentChange: concurrentChange,
        usedUp: usedUp,
        others: others,
        onChosenList: onChosenList,
      );

  /// Whether the sync changed or took off rows that were already on the
  /// list, rather than only adding.
  bool get updatedList => removedItems.isNotEmpty || changedItems.isNotEmpty;

  int get itemCount => addedItemIds.length;
}

/// P6-U02: computes a merge. Pure: nothing is read or written.
class MenuShoppingMergePlanner {
  const MenuShoppingMergePlanner._();

  /// Merge order: duplicates are merged, units
  /// are converted within one kind, then the pantry is subtracted, and last
  /// fresh food that does not keep all week becomes a row for each purchase.
  /// Pure: nothing is written. [ranOut] names the covered rows the user said
  /// have run out. [splitFresh] is off when the rows go to another list than
  /// the week's, which cannot say when to buy them.
  static MenuShoppingMergePreview preview(
    MenuShoppingSource source,
    MenuShoppingPantry pantry,
    MenuShoppingMergeOptions options, {
    Set<String> ranOut = const {},
    bool splitFresh = true,
  }) {
    final aggregation = MenuShoppingAggregator.aggregateForMerge(
      source.placements,
      mergeDuplicates: options.mergeDuplicates,
      convertUnits: options.convertUnits,
      slots: source.slots,
      choices: source.choices,
      weeks: source.weeks,
    );
    final subtract = options.subtractPantry && !pantry.unavailable;
    // A staple stays off the list even with the pantry switch off (Malin
    // 2026-10-31, 10G).
    final pass = againstPantry(
      aggregation.items,
      subtract
          ? pantry.items
          : [
              for (final item in pantry.items)
                if (item.isStaple) item,
            ],
      ranOut: ranOut,
      first: _alreadyBought(source, aggregation.items, pantry.items),
    );

    final split = splitFresh
        ? FreshRowSplit.split(source, options, pass)
        : null;
    final afterAll = split?.boughtAfterAll ?? const <String>{};

    return MenuShoppingMergePreview(
      source: source,
      options: options,
      lines: split?.lines ?? pass.lines,
      rawRowCount: aggregation.rawRowCount,
      // Two rows for one food were not merged, and the figures must add up.
      mergedCount: aggregation.mergedCount - (split?.extraLines ?? 0),
      neededParts: split?.neededParts ?? const {},
      asked: _asked(aggregation.items),
      convertedCount: aggregation.convertedCount,
      atHomeCount: pass.atHomeCount,
      covered: [
        for (final row in pass.covered)
          if (!afterAll.contains(row.name)) row,
      ],
      // "Slut" was said about the pantry, so it stands also with the switch
      // turned off afterwards.
      usedUp: subtract
          ? pass.usedUp
          : againstPantry(
              aggregation.items,
              pantry.items,
              ranOut: ranOut,
            ).usedUp,
      coveredBy: {
        for (final MapEntry(key: name, value: items) in pass.coveredBy.entries)
          if (!afterAll.contains(name)) name: items,
      },
      pantryUnavailable: options.subtractPantry && pantry.unavailable,
      pantry: pantry,
      ranOut: ranOut,
      splitFresh: splitFresh,
    );
  }

  static Map<String, List<ShoppingItemOrigin>> _asked(
    List<AggregatedShoppingItem> rows,
  ) {
    final asked = <String, List<ShoppingItemOrigin>>{};
    for (final row in rows) {
      (asked[IngredientIdentity.nameKey(row.name)] ??= []).addAll(row.origins);
    }
    return asked;
  }

  /// The indices of the rows whose purchase is ticked and reached the pantry:
  /// what is at home is theirs first, so another dish's row is not covered by
  /// it and then counted against the tick once more (BUT-2735).
  static Set<int> _alreadyBought(
    MenuShoppingSource source,
    List<AggregatedShoppingItem> rows,
    List<PantryItem> pantry,
  ) {
    final first = <int>{};
    for (final MapEntry(key: food, value: ticks) in source.ticked.entries) {
      final its = [
        for (final (i, row) in rows.indexed)
          if (IngredientIdentity.nameKey(row.name) == food) i,
      ];
      for (final (:dish, :at) in ticks) {
        Iterable<int> where(bool Function(ShoppingItemOrigin asked) fits) =>
            its.where((i) => !first.contains(i) && rows[i].origins.any(fits));
        var found = where((asked) => isSameDishSlot(dish, asked));
        // A dish moved since the tick.
        if (found.isEmpty) {
          found = where((asked) => asked.dishKey == dish.dishKey);
        }
        if (found.isEmpty) continue;
        final i = found.first;
        final atHome = MenuShoppingPantryDeduction.matching(
          rows[i].name,
          rows[i].ingredientId,
          pantry,
        );
        if (FreshRowSplit.reachedPantry(at, rows[i], atHome)) first.add(i);
      }
    }
    return first;
  }

  /// See [MenuShoppingPantryDeduction.run].
  static MenuShoppingPantryPass againstPantry(
    List<AggregatedShoppingItem> rows,
    List<PantryItem> pantry, {
    Set<String> ranOut = const {},
    Set<int> first = const {},
  }) => MenuShoppingPantryDeduction.run(
    rows,
    pantry,
    ranOut: ranOut,
    first: first,
  );
}
