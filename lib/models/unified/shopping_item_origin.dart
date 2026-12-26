// lib/models/unified/shopping_item_origin.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;

/// Which meal of the week a dish was planned for. [lunchbox] is a box cooked
/// as its own dish (BUT-2486), not leftovers from a middag.
enum ShoppingOriginMeal { lunch, middag, ovrigt, lunchbox }

/// How the pantry marked a row the week menu wrote (BUT-2485). Kept as its
/// own field rather than in the note, which is the user's.
enum ShoppingRowPantryMark {
  /// "Kanske hemma".
  maybeAtHome,

  /// "Kolla datum".
  checkDate,
}

/// One dish a shopping row is for: which recipe, on which day and meal, and
/// how much of the row that dish asks for, in the unit its recipe wrote.
///
/// Holds no user id and no display name. On a shared list the row sits in a
/// document every member reads, and the GDPR export and the erasure cascade
/// only scrub the named attribution fields of each row.
@immutable
class ShoppingItemOrigin {
  const ShoppingItemOrigin({
    required this.recipeId,
    required this.recipeName,
    this.day,
    this.meal,
    this.amount,
    this.unit = '',
    this.insteadOf,
  });

  final String recipeId;
  final String recipeName;

  /// Null for a dish not placed on a day: the generated menu in list mode,
  /// or a recipe added from its own page.
  final DayOfWeek? day;
  final ShoppingOriginMeal? meal;

  /// Null when the recipe line states no amount ("salt").
  final double? amount;
  final String unit;

  /// What the recipe names first where the dish has another alternative
  /// chosen ("smör" on a margarine row), null when this row is what the recipe
  /// asks for. States the swap only: never why, or for whom.
  final String? insteadOf;

  ShoppingItemOrigin withoutSwap() => insteadOf == null
      ? this
      : ShoppingItemOrigin(
          recipeId: recipeId,
          recipeName: recipeName,
          day: day,
          meal: meal,
          amount: amount,
          unit: unit,
        );

  Map<String, dynamic> toMap() => {
    'recipeId': recipeId,
    'recipeName': recipeName,
    'day': day?.name,
    'meal': meal?.name,
    'amount': amount,
    'unit': unit,
    'insteadOf': ?insteadOf,
  };

  @override
  bool operator ==(Object other) =>
      other is ShoppingItemOrigin &&
      other.recipeId == recipeId &&
      other.recipeName == recipeName &&
      other.day == day &&
      other.meal == meal &&
      other.amount == amount &&
      other.unit == unit &&
      other.insteadOf == insteadOf;

  @override
  int get hashCode =>
      Object.hash(recipeId, recipeName, day, meal, amount, unit, insteadOf);
}

/// The dishes a shopping row is for, bounded so a row stays small: shared
/// lists keep every row inside the one list document (BUT-2485).
///
/// Built only through [ShoppingItemOrigins.of] and
/// [ShoppingItemOrigins.fromMap], which apply the same bounds, so what is
/// stored is bounded whichever way it came in. An entry that breaks a bound
/// is dropped, never thrown on.
@immutable
class ShoppingItemOrigins {
  const ShoppingItemOrigins._({
    required this.entries,
    required this.more,
    required this.dishCount,
    required this.extraAmounts,
    this.week,
    this.part = 1,
  });

  static const int maxEntries = 8;
  static const int maxNameLength = 80;
  static const int maxIdLength = 128;
  static const int maxUnitLength = 24;

  /// As long as a recipe's stored alternative may be.
  static const int maxInsteadOfLength = 60;
  static const double maxAmount = 100000;
  static const int maxCount = 999;
  static const int maxExtraAmounts = 4;

  /// At most [maxEntries], in the order the dishes first appear.
  final List<ShoppingItemOrigin> entries;

  /// Entries left out by the [maxEntries] cap.
  final int more;

  /// Distinct dishes the row is for, the ones left out included: one dish on
  /// two days counts once.
  final int dishCount;

  /// Amounts in units that could not join the row's own unit ("+ 2 dl"),
  /// after scaling and the pantry.
  final List<({double amount, String unit})> extraAmounts;

  /// The ISO week (`2026-W51`) a row on the household's list was written
  /// for. The household has one list for every week, so a week's follow
  /// tells its own rows from another week's by this; null on a person's own
  /// list, where the list itself carries the week.
  final String? week;

  /// Which purchase of a fresh food the row is, when the food does not keep
  /// for every dish of the week (BUT-2545). A row stored without one is 1.
  final int part;

  static const int maxPart = 14;

  static final _weekKey = RegExp(r'^\d{4}-W\d{2}$');

  /// What the whole row is bought instead of: set only when every dish on it
  /// swapped away from the same thing. A row that is also bought as itself,
  /// or for two different things, has no one answer and gives null.
  String? get insteadOf => _sharedSwap(entries);

  static String? _sharedSwap(List<ShoppingItemOrigin> entries) {
    final first = entries.firstOrNull?.insteadOf;
    if (first == null) return null;
    return entries.every((e) => e.insteadOf == first) ? first : null;
  }

  /// This with no dish marked as a swap, for a row that now also holds
  /// something the dishes did not ask for.
  ShoppingItemOrigins withoutSwaps() => ShoppingItemOrigins._(
    entries: List.unmodifiable([for (final e in entries) e.withoutSwap()]),
    more: more,
    dishCount: dishCount,
    extraAmounts: extraAmounts,
    week: week,
    part: part,
  );

  /// This with [week] set; a value that is not a week key is dropped.
  ShoppingItemOrigins withWeek(String? week) => ShoppingItemOrigins._(
    entries: entries,
    more: more,
    dishCount: dishCount,
    extraAmounts: extraAmounts,
    week: week != null && _weekKey.hasMatch(week) ? week : null,
    part: part,
  );

  /// This as purchase number [part]; a number out of bounds reads as 1.
  ShoppingItemOrigins withPart(int part) => ShoppingItemOrigins._(
    entries: entries,
    more: more,
    dishCount: dishCount,
    extraAmounts: extraAmounts,
    week: week,
    part: _boundedPart(part),
  );

  /// [all] bounded. When there are more than [maxEntries], every dish gets
  /// one entry before any dish gets a second, so the names a row can show are
  /// as many as fit.
  factory ShoppingItemOrigins.of(
    Iterable<ShoppingItemOrigin> all, {
    List<({double amount, String unit})> extraAmounts = const [],
  }) {
    final valid = [
      for (final origin in all) ?_bounded(origin),
    ];
    final dishOrder = <String, int>{};
    for (final origin in valid) {
      dishOrder.putIfAbsent(origin.recipeId, () => dishOrder.length);
    }
    final firsts = <int>[];
    final repeats = <int>[];
    final seen = <String>{};
    for (final (index, origin) in valid.indexed) {
      (seen.add(origin.recipeId) ? firsts : repeats).add(index);
    }
    final keptIndexes = [...firsts, ...repeats].take(maxEntries).toList()
      ..sort((a, b) {
        final byDish = dishOrder[valid[a].recipeId]!.compareTo(
          dishOrder[valid[b].recipeId]!,
        );
        return byDish != 0 ? byDish : a.compareTo(b);
      });
    // An entry the cap leaves out can be the one that is not a swap, and then
    // the kept ones must not read as if the whole row were.
    final mixed =
        keptIndexes.length < valid.length && _sharedSwap(valid) == null;
    return ShoppingItemOrigins._(
      entries: List.unmodifiable([
        for (final i in keptIndexes) mixed ? valid[i].withoutSwap() : valid[i],
      ]),
      more: _count(valid.length - keptIndexes.length),
      dishCount: _count(dishOrder.length),
      extraAmounts: _boundedExtras(extraAmounts),
    );
  }

  /// Tolerant: a value that is not the stored shape gives null, a malformed
  /// entry is dropped, and the counts are clamped and never below what the
  /// kept entries show.
  static ShoppingItemOrigins? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final rawEntries = raw['entries'];
    final parsed = <ShoppingItemOrigin>[
      if (rawEntries is List)
        for (final entry in rawEntries) ?_parseEntry(entry),
    ];
    final extras = <({double amount, String unit})>[
      if (raw['extraAmounts'] case final List list)
        for (final entry in list)
          if (entry is Map && entry['amount'] is num && entry['unit'] is String)
            (
              amount: (entry['amount'] as num).toDouble(),
              unit: entry['unit'] as String,
            ),
    ];
    final bounded = ShoppingItemOrigins.of(parsed, extraAmounts: extras);
    final storedMore = raw['more'];
    final storedDishes = raw['dishes'];
    final more = storedMore is int ? storedMore : 0;
    final dishes = storedDishes is int ? storedDishes : 0;
    final week = raw['week'];
    return ShoppingItemOrigins._(
      entries: bounded.entries,
      more: _count(bounded.more + more),
      dishCount: _count(
        dishes < bounded.dishCount ? bounded.dishCount : dishes,
      ),
      extraAmounts: bounded.extraAmounts,
      week: week is String && _weekKey.hasMatch(week) ? week : null,
      part: _boundedPart(raw['part']),
    );
  }

  /// The dishes of two rows summed into one, as when a recipe's item joins a
  /// row already on the list. Bounded as [ShoppingItemOrigins.of] bounds;
  /// entries either side had left out stay in [more], and a dish one side had
  /// left out counts as a dish of its own, since its id is not kept.
  /// [extraAmounts] in one unit are summed. A side that does not know its
  /// dishes may be bought as itself, so the other side's swaps are dropped.
  /// [part] is kept when both sides have the same one.
  static ShoppingItemOrigins? join(
    ShoppingItemOrigins? a,
    ShoppingItemOrigins? b,
  ) {
    if (a == null) return b?.withoutSwaps().withPart(1);
    if (b == null) return a.withoutSwaps().withPart(1);
    final extras = <String, double>{};
    for (final extra in [...a.extraAmounts, ...b.extraAmounts]) {
      extras.update(
        extra.unit,
        (sum) => sum + extra.amount,
        ifAbsent: () => extra.amount,
      );
    }
    final joined = ShoppingItemOrigins.of(
      [...a.entries, ...b.entries],
      extraAmounts: [
        for (final MapEntry(key: unit, value: amount) in extras.entries)
          (amount: amount, unit: unit),
      ],
    );
    return ShoppingItemOrigins._(
      entries: joined.entries,
      more: _count(joined.more + a.more + b.more),
      dishCount: _count(joined.dishCount + a._leftOutDishes + b._leftOutDishes),
      extraAmounts: joined.extraAmounts,
      week: a.week ?? b.week,
      part: a.part == b.part ? a.part : 1,
    );
  }

  int get _leftOutDishes {
    final n = dishCount - {for (final e in entries) e.recipeId}.length;
    return n < 0 ? 0 : n;
  }

  Map<String, dynamic> toMap() => {
    'entries': [for (final origin in entries) origin.toMap()],
    'more': more,
    'dishes': dishCount,
    'extraAmounts': [
      for (final extra in extraAmounts)
        {'amount': extra.amount, 'unit': extra.unit},
    ],
    'week': ?week,
    if (part > 1) 'part': part,
  };

  static ShoppingItemOrigin? _parseEntry(Object? raw) {
    if (raw is! Map) return null;
    final recipeId = raw['recipeId'];
    final recipeName = raw['recipeName'];
    final day = raw['day'];
    final meal = raw['meal'];
    final amount = raw['amount'];
    final rawUnit = raw['unit'];
    if (recipeId is! String ||
        recipeName is! String ||
        (rawUnit != null && rawUnit is! String)) {
      return null;
    }
    final unit = (rawUnit as String?).orEmpty();
    if (amount != null && amount is! num) return null;
    final DayOfWeek? parsedDay;
    if (day == null) {
      parsedDay = null;
    } else {
      parsedDay = DayOfWeek.values.where((d) => d.name == day).firstOrNull;
      if (parsedDay == null) return null;
    }
    final ShoppingOriginMeal? parsedMeal;
    if (meal == null) {
      parsedMeal = null;
    } else {
      parsedMeal = ShoppingOriginMeal.values
          .where((m) => m.name == meal)
          .firstOrNull;
      if (parsedMeal == null) return null;
    }
    return ShoppingItemOrigin(
      recipeId: recipeId,
      recipeName: recipeName,
      day: parsedDay,
      meal: parsedMeal,
      amount: (amount as num?)?.toDouble(),
      unit: unit,
      insteadOf: switch (raw['insteadOf']) {
        final String name => name,
        _ => null,
      },
    );
  }

  /// [origin] within the bounds, or null when it cannot be kept: no usable
  /// recipe id, an empty name, an amount that is not a finite quantity, or a
  /// unit longer than any real one. A long name is cut, not dropped, and an
  /// [ShoppingItemOrigin.insteadOf] out of bounds is dropped alone.
  static ShoppingItemOrigin? _bounded(ShoppingItemOrigin origin) {
    final id = origin.recipeId;
    if (id.isEmpty || id.length > maxIdLength) return null;
    final name = _cut(origin.recipeName.trim(), maxNameLength);
    if (name.isEmpty) return null;
    if (!_isAmount(origin.amount)) return null;
    if (origin.unit.length > maxUnitLength) return null;
    final swap = origin.insteadOf?.trim();
    final insteadOf =
        swap == null || swap.isEmpty || swap.length > maxInsteadOfLength
        ? null
        : swap;
    return name == origin.recipeName && insteadOf == origin.insteadOf
        ? origin
        : ShoppingItemOrigin(
            recipeId: id,
            recipeName: name,
            day: origin.day,
            meal: origin.meal,
            amount: origin.amount,
            unit: origin.unit,
            insteadOf: insteadOf,
          );
  }

  static List<({double amount, String unit})> _boundedExtras(
    List<({double amount, String unit})> extras,
  ) => List.unmodifiable(
    extras
        .where(
          (e) =>
              e.amount > 0 &&
              _isAmount(e.amount) &&
              e.unit.length <= maxUnitLength,
        )
        .take(maxExtraAmounts),
  );

  static bool _isAmount(double? amount) =>
      amount == null || (amount.isFinite && amount >= 0 && amount <= maxAmount);

  static int _boundedPart(Object? part) =>
      part is int && part >= 1 && part <= maxPart ? part : 1;

  static int _count(int n) => n < 0 ? 0 : (n > maxCount ? maxCount : n);

  /// [text] cut to at most [max] UTF-16 code units without splitting a
  /// surrogate pair.
  static String _cut(String text, int max) {
    if (text.length <= max) return text;
    final out = StringBuffer();
    for (final rune in text.runes) {
      final width = rune > 0xFFFF ? 2 : 1;
      if (out.length + width > max) break;
      out.writeCharCode(rune);
    }
    return out.toString();
  }

  @override
  bool operator ==(Object other) =>
      other is ShoppingItemOrigins &&
      other.more == more &&
      other.dishCount == dishCount &&
      other.week == week &&
      other.part == part &&
      listEquals(other.entries, entries) &&
      listEquals(other.extraAmounts, extraAmounts);

  @override
  int get hashCode => Object.hash(
    more,
    dishCount,
    week,
    part,
    Object.hashAll(entries),
    Object.hashAll(extraAmounts),
  );
}
