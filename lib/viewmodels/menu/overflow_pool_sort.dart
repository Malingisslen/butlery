// lib/viewmodels/menu/overflow_pool_sort.dart

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';

/// The overflow tray's kept ids sorted against the household pool: dishes
/// that pass it, dishes that no longer do, and ids still waiting for the
/// recipe list.
class OverflowPoolSort {
  const OverflowPoolSort({
    this.safe = const [],
    this.unsafe = const [],
    this.pending = const [],
  });

  final List<Recipe> safe;
  final List<String> unsafe;
  final List<String> pending;

  /// A pool that cannot be read (or reads empty) leaves every id waiting, so
  /// nothing unchecked is shown and nothing is dropped on a failed read.
  /// Without a [readPool] every loaded recipe counts as passing.
  static Future<OverflowPoolSort> of(
    List<String> ids, {
    required Future<List<Recipe>> Function()? readPool,
    required Recipe? Function(String recipeId) recipeFor,
  }) async {
    Set<String>? safeIds;
    if (readPool != null) {
      try {
        final pool = await readPool();
        if (pool.isEmpty) return OverflowPoolSort(pending: ids);
        safeIds = {for (final recipe in pool) recipe.id};
      } catch (e) {
        AppLogger.warning(
          'WeeklyMenuPlanViewModel: tray pool read failed ($e)',
        );
        return OverflowPoolSort(pending: ids);
      }
    }
    final safe = <Recipe>[];
    final unsafe = <String>[];
    final pending = <String>[];
    for (final id in ids) {
      final recipe = recipeFor(id);
      if (recipe == null) {
        pending.add(id);
      } else if (safeIds == null || safeIds.contains(id)) {
        safe.add(recipe);
      } else {
        unsafe.add(id);
      }
    }
    return OverflowPoolSort(safe: safe, unsafe: unsafe, pending: pending);
  }
}
