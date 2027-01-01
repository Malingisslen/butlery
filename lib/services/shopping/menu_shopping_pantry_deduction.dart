import 'package:flutter/foundation.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';
import 'package:butlery/services/shopping/whole_piece_amount.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

part 'menu_shopping_pantry_stock.dart';

/// How the pantry marked a row.
enum MenuShoppingPantryMark {
  none,

  /// "Kolla datum": at home, but past its date.
  checkDate,
}

/// P6-U02: one row the merge will put on the list.
@immutable
class MenuShoppingMergeLine {
  const MenuShoppingMergeLine({
    required this.name,
    required this.amount,
    required this.unit,
    required this.category,
    required this.sourceCount,
    this.mark = MenuShoppingPantryMark.none,
    this.uncertain = false,
    this.extraAmounts = const [],
    this.ingredientId,
    this.origins = const [],
    this.part = 1,
    this.weeks,
  });

  final String name;

  /// Null for a row without a usable amount.
  final double? amount;
  final String unit;
  final String category;

  /// How many recipe lines went into the row.
  final int sourceCount;

  final MenuShoppingPantryMark mark;

  /// The item may be at home, but nothing shows that it is enough: the row is
  /// bought in full and carries no mark (Malin 2026-12-24).
  final bool uncertain;

  /// BUT-2304: amounts in units that could not join [unit].
  final List<({double amount, String unit})> extraAmounts;

  /// [AggregatedShoppingItem.ingredientId].
  final String? ingredientId;

  final List<ShoppingItemOrigin> origins;

  /// [ShoppingItemOrigins.part].
  final int part;

  /// The weeks the row buys for, when several were sent together (BUT-2548).
  final ShoppingWeeks? weeks;

  MenuShoppingMergeLine withPart(int part, {ShoppingWeeks? weeks}) =>
      _with(part: part, weeks: weeks ?? this.weeks);

  MenuShoppingMergeLine withWeeks(ShoppingWeeks? weeks) =>
      _with(part: part, weeks: weeks);

  MenuShoppingMergeLine _with({
    required int part,
    required ShoppingWeeks? weeks,
  }) => MenuShoppingMergeLine(
    name: name,
    amount: amount,
    unit: unit,
    category: category,
    sourceCount: sourceCount,
    mark: mark,
    uncertain: uncertain,
    extraAmounts: extraAmounts,
    ingredientId: ingredientId,
    origins: origins,
    part: part,
    weeks: weeks,
  );

  /// BUT-2485: the list row the week writes. The dishes, the amounts that
  /// could not join [unit] and the pantry's mark have fields of their own;
  /// the note is left to the user.
  UnifiedShoppingItem toWeekItem({String? id}) => UnifiedShoppingItem(
    id: id,
    name: name,
    // The line states no amount, and 0 shows the name alone
    // ([UnifiedShoppingItem.quantityText]).
    amount: amount ?? 0,
    unit: unit,
    category: category,
    ingredientId: ingredientId,
    origins: ShoppingItemOrigins.of(
      origins,
      extraAmounts: extraAmounts,
    ).withPart(part),
    pantryMark: mark == MenuShoppingPantryMark.none
        ? null
        : ShoppingRowPantryMark.values.byName(mark.name),
  );

  /// The list row the recipe button writes for this line: the row the week
  /// writes.
  UnifiedShoppingItem toItem() => toWeekItem();
}

/// A row left off the list because it is at home. A [staple] is always at
/// home, so the sheet cannot say that it has run out.
typedef MenuShoppingCoveredRow = ({String name, bool staple});

/// One row as the pantry left it. [line] is null when the row is covered, and
/// [taken] is how much at home could be counted against it, in the row's unit:
/// 0 when the row is bought in full, or covered by food whose amount nobody
/// can count. [atHome] are the pantry's rows of the food.
typedef MenuShoppingPantryRow = ({
  AggregatedShoppingItem row,
  MenuShoppingMergeLine? line,
  double taken,
  bool staple,
  List<PantryItem> atHome,
});

/// What the pantry leaves of a set of rows ([MenuShoppingPantryDeduction.run]).
class MenuShoppingPantryPass {
  const MenuShoppingPantryPass({
    required this.rows,
    required this.lines,
    required this.covered,
    required this.lessened,
    required this.atHomeCount,
    this.usedUp = const [],
    this.coveredBy = const {},
  });

  /// Every row asked about, in the order they came in.
  final List<MenuShoppingPantryRow> rows;

  /// The rows still to buy, in the order they came in.
  final List<MenuShoppingMergeLine> lines;

  /// Rows left off because enough is at home.
  final List<MenuShoppingCoveredRow> covered;

  /// The pantry rows behind each name in [covered], so the sheet can say why.
  final Map<String, List<PantryItem>> coveredBy;

  /// [covered] by name.
  List<String> get coveredAtHome => [for (final row in covered) row.name];

  /// The pantry rows behind the names said to have run out.
  final List<PantryItem> usedUp;

  /// Rows kept with less than asked for, because some is at home, by name.
  final List<String> lessened;

  /// The rows the pantry touched in any way.
  final int atHomeCount;
}

/// What the pantry takes off a list (BUT-2491). Pure: nothing is written.
class MenuShoppingPantryDeduction {
  const MenuShoppingPantryDeduction._();

  /// [rows] against [pantry], matched by [IngredientIdentity.sameItem].
  /// Enough at home leaves a row off, some at home leaves the difference, and
  /// what the app is unsure of is bought in full. The week and the recipe
  /// button both count this way. A row named in [ranOut] is bought in full,
  /// and its pantry rows are given in [MenuShoppingPantryPass.usedUp].
  ///
  /// What one row takes is gone for the next one (BUT-2735): with "Slå samman
  /// dubbletter" off two dishes have a row each of the same food. The rows at
  /// the indices in [first] are served before the others.
  static MenuShoppingPantryPass run(
    List<AggregatedShoppingItem> rows,
    List<PantryItem> pantry, {
    Set<String> ranOut = const {},
    Set<int> first = const {},
  }) {
    final keyed = _keyed(pantry);

    final passed = <MenuShoppingPantryRow>[];
    final covered = <MenuShoppingCoveredRow>[];
    final usedUp = <String, PantryItem>{};
    final lessened = <String>[];
    final coveredBy = <String, List<PantryItem>>{};
    var atHome = 0;
    void pass(
      AggregatedShoppingItem row,
      MenuShoppingMergeLine? line,
      List<PantryItem> atHome, {
      double taken = 0,
      bool staple = false,
    }) => passed.add((
      row: row,
      line: line,
      taken: taken,
      staple: staple,
      atHome: atHome,
    ));
    final left = <String, double>{};
    final order = [
      ...first,
      for (var i = 0; i < rows.length; i++)
        if (!first.contains(i)) i,
    ];
    for (final row in [for (final i in order) rows[i]]) {
      final matches = _matching(row.name, row.ingredientId, keyed);
      if (matches.isEmpty) {
        pass(row, lineOf(row, row.amount), matches);
        continue;
      }
      // A staple is always at home: no amount or date to count against.
      if (matches.any((item) => item.isStaple)) {
        atHome++;
        pass(row, null, matches, staple: true);
        covered.add((name: row.name, staple: true));
        coveredBy[row.name] = matches;
        continue;
      }
      if (ranOut.contains(row.name)) {
        for (final item in matches) {
          usedUp[item.id] = item;
        }
        pass(row, lineOf(row, row.amount), matches);
        continue;
      }
      final stock = _stillThere(matches, left);
      if (stock.isEmpty) {
        pass(row, lineOf(row, row.amount), matches);
        continue;
      }
      atHome++;
      final deduction = _deduct(row, stock);
      _take(row, stock, deduction, left);
      switch (deduction) {
        case _Covered(:final taken):
          pass(row, null, matches, taken: taken);
          covered.add((name: row.name, staple: false));
          coveredBy[row.name] = matches;
        case _Remaining(:final amount, :final taken, :final mark):
          lessened.add(row.name);
          pass(row, lineOf(row, amount, mark: mark), matches, taken: taken);
        case _Whole(:final mark, :final uncertain):
          pass(
            row,
            lineOf(row, row.amount, mark: mark, uncertain: uncertain),
            matches,
          );
      }
    }
    // Back in the order the rows came in.
    final inOrder = List.of(passed);
    for (final (n, i) in order.indexed) {
      inOrder[i] = passed[n];
    }
    return MenuShoppingPantryPass(
      rows: List.unmodifiable(inOrder),
      coveredBy: coveredBy,
      lines: List.unmodifiable([for (final row in inOrder) ?row.line]),
      covered: List.unmodifiable(covered),
      usedUp: List.unmodifiable(usedUp.values),
      lessened: List.unmodifiable(lessened),
      atHomeCount: atHome,
    );
  }

  /// The rows of [pantry] that count for a list row named [name], as [run]
  /// matches them.
  static List<PantryItem> matching(
    String name,
    String? ingredientId,
    List<PantryItem> pantry,
  ) => _matching(name, ingredientId, _keyed(pantry));

  static List<({PantryItem item, String key})> _keyed(
    List<PantryItem> pantry,
  ) => [
    for (final item in pantry)
      (
        item: item,
        key: IngredientIdentity.nameKey(
          ShoppingLineCleaner.clean(item.ingredientName).name,
        ),
      ),
  ];

  /// [IngredientIdentity.sameItem], with the pantry's keys computed once.
  static List<PantryItem> _matching(
    String name,
    String? ingredientId,
    List<({PantryItem item, String key})> pantry,
  ) {
    final key = IngredientIdentity.nameKey(name);
    return [
      for (final p in pantry)
        if (p.key == key ||
            IngredientIdentity.sameId(
              name,
              ingredientId,
              p.item.ingredientName,
              p.item.ingredientId,
            ))
          p.item,
    ];
  }

  /// [row] as the list writes it, with [amount] left to buy.
  static MenuShoppingMergeLine lineOf(
    AggregatedShoppingItem row,
    double? amount, {
    MenuShoppingPantryMark mark = MenuShoppingPantryMark.none,
    bool uncertain = false,
  }) => MenuShoppingMergeLine(
    name: row.name,
    amount: wholePieceAmount(amount, row.unit),
    unit: row.unit,
    category: row.category,
    sourceCount: row.sourceCount,
    mark: mark,
    uncertain: uncertain,
    extraAmounts: [
      for (final extra in row.extraAmounts)
        (
          amount: wholePieceAmount(extra.amount, extra.unit) ?? extra.amount,
          unit: extra.unit,
        ),
    ],
    ingredientId: row.ingredientId,
    origins: row.origins,
  );

  static _Deduction _deduct(AggregatedShoppingItem row, List<PantryItem> at) {
    // Stock past its date never counts as at home (Malin 2026-10-30, k07).
    final inDate = [
      for (final item in at)
        if (item.expiryStatus != PantryExpiryStatus.expired) item,
    ];
    final mark = inDate.length < at.length
        ? MenuShoppingPantryMark.checkDate
        : MenuShoppingPantryMark.none;
    if (inDate.isEmpty) return _Whole(mark);
    // Fresh food is counted for a few days after it was bought (BUT-2491).
    final counted = [
      for (final item in inDate)
        if (!FoodKeeping.isPastFresh(item)) item,
    ];
    final need = row.amount;
    final count = _countOf(row, counted);
    final have = count.have;
    if (_isEnough(row, count, counted)) return _Covered(have);
    // An amount in several units is one the pantry cannot be taken from.
    if (need != null && need > 0 && have > 0 && row.extraAmounts.isEmpty) {
      return _Remaining(need - have, taken: have, mark: mark);
    }
    return _Whole(mark, uncertain: _mayBeEnough(row, inDate));
  }

  /// What [items] hold in [row]'s unit, and the ones that cannot be counted
  /// in it: no amount, or a unit that does not convert.
  static ({double have, List<PantryItem> uncounted}) _countOf(
    AggregatedShoppingItem row,
    List<PantryItem> items,
  ) {
    var have = 0.0;
    final uncounted = <PantryItem>[];
    for (final item in items) {
      final quantity = item.quantity;
      final perRowUnit = quantity == null || row.extraAmounts.isNotEmpty
          ? null
          : perUnitOf(item, row.unit);
      if (perRowUnit == null) {
        uncounted.add(item);
      } else {
        have += quantity! * perRowUnit;
      }
    }
    return (have: have, uncounted: uncounted);
  }

  /// How many [unit] one of [item]'s own units holds, or null when they do
  /// not convert.
  static double? perUnitOf(PantryItem item, String unit) =>
      PantryUnitFactor.unitsOfToPerFrom(
        ShoppingLineCleaner.clean(
          item.ingredientName,
          unit: UnitDefinitions.canonical(item.unit),
        ).unit,
        unit,
      );

  static bool _isEnough(
    AggregatedShoppingItem row,
    ({double have, List<PantryItem> uncounted}) count,
    List<PantryItem> items,
  ) {
    if (items.isEmpty) return false;
    final need = row.amount;
    // A row without an amount ("salt") is covered by any stock that counts
    // (Malin 2026-10-31).
    if ((need == null || need <= 0) && row.extraAmounts.isEmpty) return true;
    // A float remainder of nothing must not become one whole piece to buy.
    if (row.extraAmounts.isEmpty && count.have >= need! - 1e-6) return true;
    final bySpoon =
        FoodKeeping.isSpoonUnit(row.unit) &&
        row.extraAmounts.every((e) => FoodKeeping.isSpoonUnit(e.unit));
    // BUT-2786: a pantry row with a concrete quantity whose unit does not
    // convert (or a multi-unit row that cannot be compared numerically) must
    // not silently strike a measured need just because it was bought recently.
    // Only a quantity-less "Har hemma" confirmation or a lasting spoon-unit
    // need can cover without a numeric comparison.
    return count.uncounted.any(
      (item) =>
          (item.quantity == null && FoodKeeping.isRecent(item)) ||
          (bySpoon && !FoodKeeping.isFreshItem(item)),
    );
  }

  /// Whether [items] could be enough if they are still there: an amount
  /// nobody can count, or fresh food past its days but not long gone.
  static bool _mayBeEnough(AggregatedShoppingItem row, List<PantryItem> items) {
    final possible = [
      for (final item in items)
        if (!FoodKeeping.isPastFresh(item) || FoodKeeping.mayStillBeHome(item))
          item,
    ];
    final count = _countOf(row, possible);
    return count.uncounted.isNotEmpty || _isEnough(row, count, possible);
  }
}

sealed class _Deduction {
  const _Deduction();
}

/// Enough is at home: the row stays off the list.
final class _Covered extends _Deduction {
  const _Covered(this.taken);
  final double taken;
}

/// Some is at home: the difference goes on the list.
final class _Remaining extends _Deduction {
  const _Remaining(
    this.amount, {
    required this.taken,
    this.mark = MenuShoppingPantryMark.none,
  });
  final double amount;
  final double taken;
  final MenuShoppingPantryMark mark;
}

/// Bought in full, whatever is at home.
final class _Whole extends _Deduction {
  const _Whole(this.mark, {this.uncertain = false});
  final MenuShoppingPantryMark mark;
  final bool uncertain;
}
