import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';

/// A run of ISO weeks, both ends included (BUT-2548). Always at least one
/// real week and at most [maxWeeks].
@immutable
class ShoppingWeeks {
  const ShoppingWeeks._(this.keys);

  /// Any household member can write a row, and each week in a range is a week
  /// the next sync reads.
  static const int maxWeeks = 8;

  /// The week keys (`2026-W53`) in order.
  final List<String> keys;

  String get from => keys.first;
  String get to => keys.last;

  /// Null when an end is not a week that exists, the ends are the wrong way
  /// round, or the run is longer than [maxWeeks].
  static ShoppingWeeks? of(String? from, String? to) {
    if (from == null || to == null) return null;
    final first = IsoWeekUtils.weekStartOfKey(from);
    if (first == null || IsoWeekUtils.weekStartOfKey(to) == null) return null;
    final keys = <String>[];
    for (var n = 0; n < maxWeeks; n++) {
      final key = IsoWeekUtils.weekKeyOf(
        DateTime(first.year, first.month, first.day + 7 * n),
      );
      keys.add(key);
      if (key == to) return ShoppingWeeks._(List.unmodifiable(keys));
    }
    return null;
  }

  static ShoppingWeeks? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final from = raw['from'];
    final to = raw['to'];
    return from is String && to is String ? of(from, to) : null;
  }

  Map<String, dynamic> toMap() => {'from': from, 'to': to};

  bool contains(String? week) => keys.contains(week);

  bool overlaps(ShoppingWeeks other) => keys.any(other.contains);

  /// From the earliest week of either to the latest; null when that is too
  /// long.
  ShoppingWeeks? join(ShoppingWeeks other) => of(
    from.compareTo(other.from) <= 0 ? from : other.from,
    to.compareTo(other.to) >= 0 ? to : other.to,
  );

  /// Weeks since 1970, so that a purchase in one week and one in another can
  /// be told apart by number.
  static int ordinalOf(String week) {
    final monday = IsoWeekUtils.weekStartOfKey(week);
    if (monday == null) return 0;
    return DateTime.utc(
          monday.year,
          monday.month,
          monday.day,
        ).difference(DateTime.utc(1970)).inDays ~/
        7;
  }

  @override
  bool operator ==(Object other) =>
      other is ShoppingWeeks && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => '$from..$to';
}
