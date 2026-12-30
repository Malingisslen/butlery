import 'package:flutter/foundation.dart' show setEquals;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping.dart';
import 'package:butlery/services/pantry/keeps_days.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/week_buckets.dart';

/// The list's lines after [FreshRowSplit.split].
typedef FreshRowSplitResult = ({
  List<MenuShoppingMergeLine> lines,

  /// The covered rows that are bought after all, because what is at home is
  /// the purchase of another part.
  Set<String> boughtAfterAll,

  /// Lines the split wrote beyond one for each row.
  int extraLines,

  /// The parts the week asks for of each food that does not keep, by name
  /// key. A food that keeps is not in it.
  Map<String, Set<int>> neededParts,
});

/// Fresh food that does not keep for every dish of the week becomes one row
/// for each purchase (BUT-2545). Of weeks sent together, food that keeps is
/// one row for them all ([WeekBuckets], BUT-2548). Pure.
///
/// Runs on what the pantry left, so food at home is counted once however many
/// rows the food becomes.
class FreshRowSplit {
  FreshRowSplit._(this._source, this._options);

  final MenuShoppingSource _source;
  final MenuShoppingMergeOptions _options;

  /// The week added up again for one part, shared by every food with the same
  /// placements in that part: the sheet computes this on each rebuild.
  final List<({Set<int> placements, Map<String, AggregatedShoppingItem> rows})>
  _parts = [];

  /// The dishes on a row of another list that no line was answered by yet.
  final Map<SettledRow, List<ShoppingItemOrigin>> _unanswered = {};

  /// The dishes the menu asks each food for, by name key.
  final Map<String, List<ShoppingItemOrigin>> _asked = {};

  /// Which purchase a dish on [day] belongs to, for food that keeps [days].
  /// The windows are fixed, so a dish moved within its window never changes
  /// what another row's number means.
  static int partOf(DayOfWeek? day, int days) {
    if (day == null) return 1;
    final n = day.index + 1;
    return n <= days ? 1 : 2 + (n - days - 1) ~/ (days + 1);
  }

  /// [rows] with the purchases of one food in the order they are bought, by
  /// week and then part. The household's list comes in the order of its hashed
  /// row ids, so the later purchase could stand first. Every other row keeps
  /// its place. [listWeek] is the week of a row that names none.
  static List<UnifiedShoppingItem> earliestFirst(
    List<UnifiedShoppingItem> rows, {
    String? listWeek,
  }) {
    String? weekOf(UnifiedShoppingItem row) => row.origins?.week ?? listWeek;
    // A row whose week nobody knows cannot be placed among those of a week.
    final places = <(String, bool), List<int>>{};
    for (final (i, row) in rows.indexed) {
      final key = (IngredientIdentity.nameKey(row.name), weekOf(row) != null);
      (places[key] ??= []).add(i);
    }
    final ordered = [...rows];
    for (final at in places.values.where((at) => at.length > 1)) {
      final bought = [for (final i in at) (place: i, row: rows[i])]
        ..sort((a, b) {
          final byWeek = weekOf(
            a.row,
          ).orEmpty().compareTo(weekOf(b.row).orEmpty());
          if (byWeek != 0) return byWeek;
          final byPart = (a.row.origins?.part ?? 1).compareTo(
            b.row.origins?.part ?? 1,
          );
          return byPart != 0 ? byPart : a.place.compareTo(b.place);
        });
      for (final (n, i) in at.indexed) {
        ordered[i] = bought[n].row;
      }
    }
    return ordered;
  }

  static FreshRowSplitResult split(
    MenuShoppingSource source,
    MenuShoppingMergeOptions options,
    MenuShoppingPantryPass pass,
  ) => FreshRowSplit._(source, options)._split(pass);

  FreshRowSplitResult _split(MenuShoppingPantryPass pass) {
    final lines = <MenuShoppingMergeLine>[];
    final boughtAfterAll = <String>{};
    final neededParts = <String, Set<int>>{};
    final usedUpIds = {for (final item in pass.usedUp) item.id};
    var extraLines = 0;
    for (final (:row, line: _, taken: _, staple: _, atHome: _) in pass.rows) {
      (_asked[IngredientIdentity.nameKey(row.name)] ??= []).addAll(row.origins);
    }
    for (final passed in pass.rows) {
      final row = passed.row;
      final line = passed.line;
      final days = KeepsDays.of(
        row.name,
        ingredientId: row.ingredientId,
        unit: row.unit,
        category: row.category,
      )?.days;
      final key = IngredientIdentity.nameKey(row.name);
      if (days == null) {
        if (line == null) continue;
        final written = _source.sent == null
            ? [line]
            : _overWeeks(passed, line, key, usedUpIds);
        if (written.length > 1) extraLines += written.length - 1;
        lines.addAll(written);
        continue;
      }
      final purchases = {
        for (final dish in row.origins)
          _purchaseOf(dish.week, partOf(dish.day, days)): (
            week: dish.week,
            part: partOf(dish.day, days),
          ),
      };
      if (purchases.isEmpty) {
        final week = _source.sent?.weeks.first;
        purchases[_purchaseOf(week, 1)] = (week: week, part: 1);
      }
      final parts = purchases.keys.toList()..sort();
      (neededParts[key] ??= {}).addAll(parts);
      MenuShoppingMergeLine named(int part, MenuShoppingMergeLine line) {
        final (:week, part: number) = purchases[part]!;
        return line.withPart(number, weeks: ShoppingWeeks.of(week, week));
      }

      bool isElsewhere(int part) {
        final (:week, part: number) = purchases[part]!;
        return _answeredElsewhere(
          key,
          row.origins,
          (other) => other.part == number && other.weeks.contains(week),
        );
      }

      final rows = parts.length == 1 ? null : _rowsOf(key, days, parts);
      if (rows == null) {
        if (line != null && !isElsewhere(parts.first)) {
          lines.add(named(parts.first, line));
        }
        continue;
      }
      final written = [
        for (final MapEntry(key: part, value: line) in _linesOf(
          passed,
          rows,
          _source.boughtParts[key],
          _source.openParts[key] ?? const {},
          usedUpIds: usedUpIds,
        ).entries)
          if (!isElsewhere(part)) named(part, line),
      ];
      if (line == null && written.isNotEmpty) boughtAfterAll.add(row.name);
      if (written.length > 1) extraLines += written.length - 1;
      lines.addAll(written);
    }
    return (
      lines: List.unmodifiable(lines),
      boughtAfterAll: boughtAfterAll,
      extraLines: extraLines,
      neededParts: neededParts,
    );
  }

  /// The food's row in each of [parts], or null when one lacks it: the row is
  /// then left whole rather than a dish losing its food.
  Map<int, AggregatedShoppingItem>? _rowsOf(
    String key,
    int days,
    List<int> parts,
  ) {
    final weeks = _source.weeks;
    final rows = <int, AggregatedShoppingItem>{};
    for (final part in parts) {
      final row = _aggregate({
        for (final (i, slot) in _source.slots!.indexed)
          if (_purchaseOf(weeks?[i], partOf(slot.day, days)) == part) i,
      })[key];
      if (row == null) return null;
      rows[part] = row;
    }
    return rows;
  }

  /// One week's purchases are its parts; of weeks sent together each week has
  /// its own.
  int _purchaseOf(String? week, int part) => _source.sent == null
      ? part
      : WeekBuckets.purchaseOf(week ?? _source.sent!.weeks.first, part);

  /// Whether a settled row on another list, among those that [fits], is the
  /// purchase of the row for [dishes].
  ///
  /// With "Slå samman dubbletter" off a row is one dish, and the untouched
  /// rows are taken off the other list, so a row there answers only for its
  /// own dishes and once for each. One that is no longer on the menu, moved or
  /// changed, answers for the same recipe when it was bought for at least as
  /// much: buying too much is the lesser error.
  bool _answeredElsewhere(
    String key,
    List<ShoppingItemOrigin> dishes,
    bool Function(SettledRow row) fits,
  ) {
    final rows = (_source.settled[key] ?? const <SettledRow>[]).where(
      (row) => row.elsewhere && fits(row),
    );
    if (_options.mergeDuplicates) return rows.isNotEmpty;
    if (dishes.isEmpty) return false;
    final asked = _asked[key] ?? const <ShoppingItemOrigin>[];
    for (final answers in [
      _isSameDish,
      (ShoppingItemOrigin bought, ShoppingItemOrigin dish) =>
          _isEnoughFor(bought, dish) &&
          !asked.any((other) => _isSameDish(bought, other)),
    ]) {
      for (final row in rows) {
        final left = [...(_unanswered[row] ?? row.dishes)];
        final isAnswered = dishes.every((dish) {
          final at = left.indexWhere((bought) => answers(bought, dish));
          if (at >= 0) left.removeAt(at);
          return at >= 0;
        });
        if (isAnswered) {
          _unanswered[row] = left;
          return true;
        }
      }
    }
    return false;
  }

  static bool _isSameDish(ShoppingItemOrigin a, ShoppingItemOrigin b) =>
      a.week == b.week &&
      a.day == b.day &&
      a.meal == b.meal &&
      _isEnoughFor(a, b) &&
      _isEnoughFor(b, a);

  /// Whether food [bought] for one dish is enough for [dish] of the same
  /// recipe.
  static bool _isEnoughFor(
    ShoppingItemOrigin bought,
    ShoppingItemOrigin dish,
  ) {
    if (bought.dishKey != dish.dishKey || bought.unit != dish.unit) {
      return false;
    }
    final need = dish.amount;
    if (need == null) return bought.amount == null;
    return (bought.amount ?? 0) >= need - _nothing;
  }

  /// Pass local purchases to the reconciler so it can retain any increase.
  /// A purchase on another list still answers for its weeks there.
  List<MenuShoppingMergeLine> _overWeeks(
    MenuShoppingPantryRow passed,
    MenuShoppingMergeLine line,
    String key,
    Set<String> usedUpIds,
  ) {
    final sent = _source.sent!;
    final dishes = passed.row.origins;
    final needed = {for (final dish in dishes) ?dish.week};
    if (needed.isEmpty) return [line.withWeeks(sent.range)];
    final settled = _source.settled[key] ?? const <SettledRow>[];
    // With "Slå samman dubbletter" off the row is one dish, in one week.
    if (!_options.mergeDuplicates) {
      final answered = _answeredElsewhere(
        key,
        dishes,
        (row) => needed.every(row.weeks.contains),
      );
      return [if (!answered) line.withWeeks(_span(needed))];
    }
    final buckets = WeekBuckets.of(
      needed: needed,
      computed: sent.weeks,
      settled: settled,
    );
    if (buckets.every((bucket) => bucket.settled?.elsewhere == true)) {
      return const [];
    }
    if (buckets.length == 1) return [line.withWeeks(_span(needed))];

    final rows = <int, AggregatedShoppingItem>{};
    for (final (index, bucket) in buckets.indexed) {
      final row = _aggregate({
        for (final (i, week) in _source.weeks!.indexed)
          if (bucket.weeks.contains(week)) i,
      })[key];
      // Left whole rather than a week losing its food.
      if (row == null) return [line.withWeeks(_span(needed))];
      rows[index] = row;
    }
    final left = _linesOf(
      passed,
      rows,
      {
        for (final (index, bucket) in buckets.indexed)
          if (bucket.settled case final row? when row.ticked) index: row.at,
      },
      const {},
      usedUpIds: usedUpIds,
    );
    return [
      for (final (index, bucket) in buckets.indexed)
        if (bucket.settled?.elsewhere != true)
          ?left[index]?.withWeeks(_span(bucket.weeks)),
    ];
  }

  static ShoppingWeeks? _span(Set<String> weeks) {
    final sorted = weeks.toList()..sort();
    return ShoppingWeeks.of(sorted.first, sorted.last);
  }

  Map<String, AggregatedShoppingItem> _aggregate(Set<int> placements) {
    final slots = _source.slots!;
    final weeks = _source.weeks;
    for (final done in _parts) {
      if (setEquals(done.placements, placements)) return done.rows;
    }
    final choices = _source.choices;
    final aligned =
        choices != null && choices.length == _source.placements.length;
    final items = MenuShoppingAggregator.aggregateForMerge(
      [for (final i in placements) _source.placements[i]],
      convertUnits: _options.convertUnits,
      slots: [for (final i in placements) slots[i]],
      choices: aligned ? [for (final i in placements) choices[i]] : null,
      weeks: weeks == null ? null : [for (final i in placements) weeks[i]],
    ).items;
    final rows = {
      for (final item in items) IngredientIdentity.nameKey(item.name): item,
    };
    _parts.add((placements: placements, rows: rows));
    return rows;
  }

  /// What is left to buy of each part. What is at home goes first to the parts
  /// [bought] whose purchase reached the pantry, and then to the earliest part
  /// still to buy. A purchase that never reached it ("Lägg köpta varor i skafferiet" off)
  /// takes nothing from the others.
  static Map<int, MenuShoppingMergeLine> _linesOf(
    MenuShoppingPantryRow passed,
    Map<int, AggregatedShoppingItem> parts,
    Map<int, DateTime?>? bought,
    Set<int> open, {
    Set<String> usedUpIds = const {},
  }) {
    final (:row, :line, :taken, :staple, :atHome) = passed;
    final ticks = bought ?? const <int, DateTime?>{};
    final ticked = parts.keys.where(ticks.containsKey);
    final reached = {
      for (final part in ticked)
        if (_reachedPantry(ticks[part], parts[part]!, atHome)) part,
    };
    if (staple) return const {};
    // With a part that reached it, food at home nobody can count is that
    // purchase.
    if (line == null && reached.isEmpty) {
      if (_isCounted(passed, parts.values)) return const {};
      return {
        for (final part in _stillToBuy(parts.keys, open, ticks.keys))
          part: MenuShoppingPantryDeduction.lineOf(
            _named(row, parts[part]!),
            parts[part]!.amount,
          ),
      };
    }

    // BUT-2786: when parts use incompatible units, the whole-week row carries
    // extraAmounts and cannot fold pantry stock into a single scalar in
    // row.unit. Deduct each single-unit part against remaining compatible stock
    // instead so answering "Har hemma" on one part still covers that part.
    if (row.extraAmounts.isNotEmpty) {
      return _linesOfMixedUnits(
        passed,
        parts,
        reached,
        ticks,
        ticked,
        usedUpIds,
      );
    }

    var left = taken;
    final toBuy = <int, double?>{};
    for (final part in [
      ...reached,
      ...parts.keys.where((part) => !ticks.containsKey(part)),
      ...ticked.where((part) => !reached.contains(part)),
    ]) {
      final need = parts[part]!.amount;
      if (need == null || need <= 0) {
        if (left <= _nothing) toBuy[part] = need;
        continue;
      }
      final per = left <= _nothing
          ? null
          : PantryUnitFactor.unitsOfToPerFrom(row.unit, parts[part]!.unit);
      final used = per == null ? 0.0 : (left * per < need ? left * per : need);
      if (per != null) left -= used / per;
      if (need - used > _nothing) toBuy[part] = need - used;
    }
    return {
      for (final MapEntry(key: part, value: of) in parts.entries)
        if (toBuy.containsKey(part))
          part: MenuShoppingPantryDeduction.lineOf(
            _named(row, of),
            toBuy[part],
            mark: line?.mark ?? MenuShoppingPantryMark.none,
            uncertain: line?.uncertain ?? false,
          ),
    };
  }

  /// Deducts counted pantry stock across [parts] when the combined row holds
  /// incompatible units (e.g. `2 msk` on Monday and `1 kruka` on Sunday).
  static Map<int, MenuShoppingMergeLine> _linesOfMixedUnits(
    MenuShoppingPantryRow passed,
    Map<int, AggregatedShoppingItem> parts,
    Set<int> reached,
    Map<int, DateTime?> ticks,
    Iterable<int> ticked,
    Set<String> usedUpIds,
  ) {
    final (:row, :line, taken: _, staple: _, :atHome) = passed;
    final counted = [
      for (final item in atHome)
        if (!usedUpIds.contains(item.id) &&
            item.expiryStatus != PantryExpiryStatus.expired &&
            !FoodKeeping.isPastFresh(item))
          item,
    ];
    final stock = [
      for (final item in counted)
        if (item.quantity != null && item.quantity! > 0)
          (item: item, left: item.quantity!),
    ];
    final toBuy = <int, double?>{};
    for (final part in [
      ...reached,
      ...parts.keys.where((part) => !ticks.containsKey(part)),
      ...ticked.where((part) => !reached.contains(part)),
    ]) {
      final of = parts[part]!;
      final need = of.amount;
      if (of.extraAmounts.isNotEmpty) {
        toBuy[part] = need;
        continue;
      }
      if (need == null || need <= 0) {
        if (counted.isEmpty) toBuy[part] = need;
        continue;
      }
      var missing = need;
      for (var i = 0; i < stock.length && missing > _nothing; i++) {
        final entry = stock[i];
        if (entry.left <= _nothing) continue;
        final per = MenuShoppingPantryDeduction.perUnitOf(entry.item, of.unit);
        if (per == null) continue;
        final have = entry.left * per;
        final used = have < missing ? have : missing;
        missing -= used;
        stock[i] = (item: entry.item, left: entry.left - used / per);
      }
      if (missing > _nothing) toBuy[part] = missing;
    }
    return {
      for (final MapEntry(key: part, value: of) in parts.entries)
        if (toBuy.containsKey(part))
          part: MenuShoppingPantryDeduction.lineOf(
            _named(row, of),
            toBuy[part],
            mark: line?.mark ?? MenuShoppingPantryMark.none,
            uncertain: line?.uncertain ?? false,
          ),
    };
  }

  /// Whether what is at home was measured against every one of [parts], so
  /// that none of them is covered by food nobody can count.
  static bool _isCounted(
    MenuShoppingPantryRow passed,
    Iterable<AggregatedShoppingItem> parts,
  ) =>
      passed.row.extraAmounts.isEmpty &&
      parts.every((part) => (part.amount ?? 0) > 0) &&
      passed.taken >= passed.row.amount! - _nothing;

  /// The rows that food at home nobody can count leaves on the list. A part
  /// that is gone from it while another is [open] may be the one answered
  /// "Har hemma", which says nothing of the open one: buying one too many is
  /// the safe side. With every part open the food covers them all.
  static Iterable<int> _stillToBuy(
    Iterable<int> parts,
    Set<int> open,
    Iterable<int> ticked,
  ) {
    final waiting = parts.where(
      (part) => open.contains(part) && !ticked.contains(part),
    );
    return waiting.length == parts.length ? const [] : waiting;
  }

  /// Whether a tick at [at] put [part] in the pantry. The phone that ticks
  /// stamps the pantry row right after, so a purchase that arrived left a row
  /// at least as new, without an amount or in a unit [part] can be counted in.
  /// A tick without a time counts as arrived: buying one too many is the safe
  /// side.
  static bool _reachedPantry(
    DateTime? at,
    AggregatedShoppingItem part,
    List<PantryItem> atHome,
  ) =>
      at == null ||
      atHome.any(
        (item) =>
            item.addedAtKnown &&
            !item.addedAt.isBefore(at) &&
            ((part.amount ?? 0) <= 0 ||
                item.quantity == null ||
                MenuShoppingPantryDeduction.perUnitOf(item, part.unit) != null),
      );

  /// A remainder this small is rounding, not food to buy.
  static const _nothing = 1e-6;

  /// [part] under the name, aisle and registry id of the whole [row].
  static AggregatedShoppingItem _named(
    AggregatedShoppingItem row,
    AggregatedShoppingItem part,
  ) => AggregatedShoppingItem(
    name: row.name,
    amount: part.amount,
    unit: part.unit,
    category: row.category,
    sourceCount: part.sourceCount,
    recipeCount: part.recipeCount,
    extraAmounts: part.extraAmounts,
    ingredientId: row.ingredientId,
    origins: part.origins,
  );
}
