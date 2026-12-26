import 'package:flutter/foundation.dart' show setEquals;

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/keeps_days.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';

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
/// for each purchase (BUT-2545). Pure.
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

  /// Which purchase a dish on [day] belongs to, for food that keeps [days].
  /// The windows are fixed, so a dish moved within its window never changes
  /// what another row's number means.
  static int partOf(DayOfWeek? day, int days) {
    if (day == null) return 1;
    final n = day.index + 1;
    return n <= days ? 1 : 2 + (n - days - 1) ~/ (days + 1);
  }

  /// [rows] with the purchases of one food in the order they are bought. The
  /// household's list comes in the order of its hashed row ids, so the later
  /// purchase could stand first. Every other row keeps its place.
  static List<UnifiedShoppingItem> earliestFirst(
    List<UnifiedShoppingItem> rows,
  ) {
    final places = <(String, String?), List<int>>{};
    for (final (i, row) in rows.indexed) {
      final key = (IngredientIdentity.nameKey(row.name), row.origins?.week);
      (places[key] ??= []).add(i);
    }
    final ordered = [...rows];
    for (final at in places.values.where((at) => at.length > 1)) {
      final bought = [for (final i in at) (place: i, row: rows[i])]
        ..sort((a, b) {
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
    var extraLines = 0;
    for (final passed in pass.rows) {
      final row = passed.row;
      final line = passed.line;
      final days = KeepsDays.of(
        row.name,
        ingredientId: row.ingredientId,
        unit: row.unit,
        category: row.category,
      )?.days;
      if (days == null) {
        if (line != null) lines.add(line);
        continue;
      }
      final key = IngredientIdentity.nameKey(row.name);
      final parts = {
        for (final dish in row.origins) partOf(dish.day, days),
      }.toList()..sort();
      if (parts.isEmpty) parts.add(1);
      (neededParts[key] ??= {}).addAll(parts);

      final rows = parts.length == 1 ? null : _rowsOf(key, days, parts);
      if (rows == null) {
        if (line != null) lines.add(line.withPart(parts.first));
        continue;
      }
      final written = _linesOf(
        passed,
        rows,
        _source.boughtParts[key],
        _source.openParts[key] ?? const {},
      );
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
    final rows = <int, AggregatedShoppingItem>{};
    for (final part in parts) {
      final row = _aggregate(days, part)[key];
      if (row == null) return null;
      rows[part] = row;
    }
    return rows;
  }

  Map<String, AggregatedShoppingItem> _aggregate(int days, int part) {
    final slots = _source.slots!;
    final placements = {
      for (final (i, slot) in slots.indexed)
        if (partOf(slot.day, days) == part) i,
    };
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
  static List<MenuShoppingMergeLine> _linesOf(
    MenuShoppingPantryRow passed,
    Map<int, AggregatedShoppingItem> parts,
    Map<int, DateTime?>? bought,
    Set<int> open,
  ) {
    final (:row, :line, :taken, :staple, :atHome) = passed;
    final ticks = bought ?? const <int, DateTime?>{};
    final ticked = parts.keys.where(ticks.containsKey);
    final reached = {
      for (final part in ticked)
        if (_reachedPantry(ticks[part], parts[part]!, atHome)) part,
    };
    if (staple) return const [];
    // With a part that reached it, food at home nobody can count is that
    // purchase.
    if (line == null && reached.isEmpty) {
      if (_isCounted(passed, parts.values)) return const [];
      return [
        for (final part in _stillToBuy(parts.keys, open, ticks.keys))
          MenuShoppingPantryDeduction.lineOf(
            _named(row, parts[part]!),
            parts[part]!.amount,
          ).withPart(part),
      ];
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
    return [
      for (final MapEntry(key: part, value: of) in parts.entries)
        if (toBuy.containsKey(part))
          MenuShoppingPantryDeduction.lineOf(
            _named(row, of),
            toBuy[part],
            mark: line?.mark ?? MenuShoppingPantryMark.none,
            uncertain: line?.uncertain ?? false,
          ).withPart(part),
    ];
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
