/// BUT-2707: what the live listener on a user's recipes covers, and how a
/// device tells whether it holds everything outside it.
library;

import 'package:flutter/foundation.dart' show mapEquals;

import 'package:butlery/models/recipe_unified.dart';

/// The most recently changed recipes, as the server has them.
class RecipeWindow {
  const RecipeWindow({
    required this.updatedAt,
    required this.isFull,
    required this.older,
  });

  /// Each recipe's stored `core.updatedAt` in microseconds, by id, newest
  /// first. Null when what is stored is not a time.
  final Map<String, int?> updatedAt;

  /// Whether there may be recipes outside. A window with room left holds the
  /// whole library.
  final bool isFull;

  /// Reads the recipes older than the window from the server, a page at a
  /// time, down to and including the time [downTo], or all of them. The next
  /// page is asked for once the listener is done with the last one.
  final Stream<List<Recipe>> Function({int? downTo}) older;
}

/// The window a device last saw while it held every recipe there is.
class RecipeWindowMark {
  const RecipeWindowMark({required this.updatedAt, required this.isFull});

  RecipeWindowMark.of(RecipeWindow window)
    : updatedAt = window.updatedAt,
      isFull = window.isFull;

  /// Null for anything that is not a mark.
  static RecipeWindowMark? fromJson(Map<String, dynamic>? json) {
    final updatedAt = json?['updatedAt'];
    final isFull = json?['isFull'];
    if (updatedAt is! Map || isFull is! bool) return null;
    return RecipeWindowMark(
      updatedAt: {
        for (final MapEntry(:key, :value) in updatedAt.entries)
          '$key': value is int ? value : null,
      },
      isFull: isFull,
    );
  }

  Map<String, dynamic> toJson() => {'updatedAt': updatedAt, 'isFull': isFull};

  /// As in [RecipeWindow].
  final Map<String, int?> updatedAt;
  final bool isFull;

  /// The time at and below which nothing has to be read again. Null when the
  /// mark held the whole library, so that every recipe outside it is new.
  int? get floor => isFull ? updatedAt.values.lastOrNull : null;

  /// Whether nothing older than [window] has changed since the mark: the
  /// oldest recipe in it is one the device already has.
  ///
  /// Comparing with the newest time seen would be simpler but wrong. The time
  /// is set by the phone that made the change, so one with a slow clock, or
  /// one that sends its changes late, writes times older than that.
  bool reaches(RecipeWindow window) {
    if (!window.isFull) return true;
    final MapEntry(key: id, value: time) = window.updatedAt.entries.last;
    if (updatedAt.containsKey(id) && updatedAt[id] == time) return true;
    final floor = this.floor;
    return floor != null && time != null && time <= floor;
  }

  bool sameAs(RecipeWindowMark other) =>
      isFull == other.isFull && mapEquals(updatedAt, other.updatedAt);
}
