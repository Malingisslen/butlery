// lib/models/unified/shopping_item_origin.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_dish_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';

export 'package:butlery/models/unified/shopping_dish_origin.dart';

/// How the pantry marked a row the week menu wrote (BUT-2485). Kept as its
/// own field rather than in the note, which is the user's.
enum ShoppingRowPantryMark {
  /// "Kanske hemma".
  maybeAtHome,

  /// "Kolla datum".
  checkDate,
}

typedef _RowWeeks = ({String? week, String? lastWeek, ShoppingWeeks? sent});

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
    this.lastWeek,
    this.sent,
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

  /// The ISO week (`2026-W51`) the row was written for, the first of them
  /// when it is for more than one. On the household's list, which holds every
  /// week, and on rows for weeks sent together (BUT-2548). Null on other rows
  /// of a person's own list, where the list itself carries the week.
  final String? week;

  /// The last week the row is for, when that is after [week].
  final String? lastWeek;

  /// The weeks sent to the list together. They are kept in step together
  /// until they have passed. Null when [week] was sent on its own.
  final ShoppingWeeks? sent;

  /// Which purchase of a fresh food the row is, when the food does not keep
  /// for every dish of the week (BUT-2545). A row stored without one is 1.
  final int part;

  static const int maxPart = 14;

  static final _weekKey = RegExp(r'^\d{4}-W\d{2}$');

  /// The weeks a row with [origins] buys for; [listWeek] is the week of the
  /// list it is on, for a row that does not say itself.
  static ShoppingWeeks? weeksOf(
    ShoppingItemOrigins? origins, {
    String? listWeek,
  }) {
    final week = origins?.week ?? listWeek;
    return ShoppingWeeks.of(week, origins?.lastWeek ?? week);
  }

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
  ShoppingItemOrigins withoutSwaps() =>
      _with(entries: [for (final e in entries) e.withoutSwap()]);

  /// This with [week] as the row's only week; a value that is not a week key
  /// is dropped.
  ShoppingItemOrigins withWeek(String? week) => withWeeks(week: week);

  /// This for [week] to [lastWeek], [sent] with others. The dishes keep the
  /// weeks they had, stored only where they differ from the row's.
  ShoppingItemOrigins withWeeks({
    required String? week,
    String? lastWeek,
    ShoppingWeeks? sent,
  }) {
    final weeks = _weeksOf(week, lastWeek, sent);
    return _with(
      weeks: weeks,
      entries: _inWeek(_entriesWithWeeks, weeks.week),
    );
  }

  /// This naming no week, for a list that follows none.
  ShoppingItemOrigins withoutWeeks() => _with(
    weeks: _noWeeks,
    entries: [for (final e in entries) e.withWeek(null)],
  );

  /// This as purchase number [part]; a number out of bounds reads as 1.
  ShoppingItemOrigins withPart(int part) => _with(part: _boundedPart(part));

  static const _RowWeeks _noWeeks = (week: null, lastWeek: null, sent: null);

  _RowWeeks get _weeks => (week: week, lastWeek: lastWeek, sent: sent);

  static _RowWeeks _weeksOf(
    Object? week,
    Object? lastWeek,
    ShoppingWeeks? sent,
  ) {
    if (week is! String || !_weekKey.hasMatch(week)) return _noWeeks;
    final weeks = lastWeek is String ? ShoppingWeeks.of(week, lastWeek) : null;
    return (
      week: week,
      lastWeek: weeks == null || weeks.to == week ? null : weeks.to,
      sent: sent,
    );
  }

  List<ShoppingItemOrigin> get _entriesWithWeeks => [
    for (final e in entries) e.withWeek(e.week ?? week),
  ];

  static List<ShoppingItemOrigin> _inWeek(
    List<ShoppingItemOrigin> entries,
    String? week,
  ) => [for (final e in entries) e.week == week ? e.withWeek(null) : e];

  ShoppingItemOrigins _with({
    List<ShoppingItemOrigin>? entries,
    _RowWeeks? weeks,
    int? part,
  }) {
    final (:week, :lastWeek, :sent) = weeks ?? _weeks;
    return ShoppingItemOrigins._(
      entries: entries == null ? this.entries : List.unmodifiable(entries),
      more: more,
      dishCount: dishCount,
      extraAmounts: extraAmounts,
      week: week,
      lastWeek: lastWeek,
      sent: sent,
      part: part ?? this.part,
    );
  }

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
      dishOrder.putIfAbsent(origin.dishKey, () => dishOrder.length);
    }
    final firsts = <int>[];
    final repeats = <int>[];
    final seen = <String>{};
    for (final (index, origin) in valid.indexed) {
      (seen.add(origin.dishKey) ? firsts : repeats).add(index);
    }
    final keptIndexes = [...firsts, ...repeats].take(maxEntries).toList()
      ..sort((a, b) {
        final byDish = dishOrder[valid[a].dishKey]!.compareTo(
          dishOrder[valid[b].dishKey]!,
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
    final weeks = _weeksOf(
      raw['week'],
      raw['lastWeek'],
      ShoppingWeeks.fromMap(raw['sent']),
    );
    return ShoppingItemOrigins._(
      entries: bounded.entries,
      more: _count(bounded.more + more),
      dishCount: _count(
        dishes < bounded.dishCount ? bounded.dishCount : dishes,
      ),
      extraAmounts: bounded.extraAmounts,
      week: weeks.week,
      lastWeek: weeks.lastWeek,
      sent: weeks.sent,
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
    final weeks = a.week != null ? a._weeks : b._weeks;
    final joined = ShoppingItemOrigins.of(
      _inWeek([...a._entriesWithWeeks, ...b._entriesWithWeeks], weeks.week),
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
      week: weeks.week,
      lastWeek: weeks.lastWeek,
      sent: weeks.sent,
      part: a.part == b.part ? a.part : 1,
    );
  }

  int get _leftOutDishes {
    final n = dishCount - {for (final e in entries) e.dishKey}.length;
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
    'lastWeek': ?lastWeek,
    'sent': ?sent?.toMap(),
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
      week: switch (raw['week']) {
        final String week when _weekKey.hasMatch(week) => week,
        _ => null,
      },
    );
  }

  /// [origin] within the bounds, or null when it cannot be kept: a recipe id
  /// too long, an empty name, an amount that is not a finite quantity, or a
  /// unit longer than any real one. A long name is cut, not dropped, and an
  /// [ShoppingItemOrigin.insteadOf] out of bounds is dropped alone.
  static ShoppingItemOrigin? _bounded(ShoppingItemOrigin origin) {
    final id = origin.recipeId;
    if (id.length > maxIdLength) return null;
    final name = boundedName(origin.recipeName);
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
            week: origin.week,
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

  /// A dish name as a stored row carries it.
  static String boundedName(String name) =>
      _cut(name.trim(), maxNameLength).trim();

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
      other._weeks == _weeks &&
      other.part == part &&
      listEquals(other.entries, entries) &&
      listEquals(other.extraAmounts, extraAmounts);

  @override
  int get hashCode => Object.hash(
    more,
    dishCount,
    _weeks,
    part,
    Object.hashAll(entries),
    Object.hashAll(extraAmounts),
  );
}
