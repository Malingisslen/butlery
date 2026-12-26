/// BUT-2707: fills the device with the recipes the live listener does not
/// cover.
///
/// A device without a [RecipeWindowMark] reads the whole library once. After
/// that a start costs no read beyond the listener's own, unless more recipes
/// than the listener covers have changed; then the changed ones are read. The
/// mark moves only when everything before it is saved, so what was
/// interrupted is done again.
library;

import 'dart:async';

import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_window.dart';

/// One listener's run, for one user. It ends with [cancel].
class RecipeLibraryCompletion {
  RecipeLibraryCompletion({
    required String userId,
    required String? Function() getCurrentUserId,
    required JsonCacheHelper cache,
    required Future<bool> Function(String recipeId)? hasUnsentWrite,
    required void Function(List<Recipe> recipes) onLoaded,
  }) : _userId = userId,
       _getCurrentUserId = getCurrentUserId,
       _cache = cache,
       _hasUnsentWrite = hasUnsentWrite,
       _onLoaded = onLoaded;

  /// Every failed read may have been paid for in part.
  static const int maxFailedReads = 3;

  final String _userId;
  final String? Function() _getCurrentUserId;
  final JsonCacheHelper _cache;
  final Future<bool> Function(String recipeId)? _hasUnsentWrite;
  final void Function(List<Recipe> recipes) _onLoaded;

  bool _stopped = false;
  int _failedReads = 0;

  /// The windows are handled one at a time and in order: each is judged
  /// against the one before it.
  Future<void> _queue = Future.value();

  final List<Future<bool>> _saving = [];
  final Set<String> _touched = {};

  bool get _isCurrent => !_stopped && _getCurrentUserId() == _userId;

  void cancel() => _stopped = true;

  /// The device got [recipeId] from elsewhere, or lost it. A copy on its way
  /// here is no newer.
  void touch(String recipeId) => _touched.add(recipeId);

  /// The mark waits for [saved], and stays where it is if that is false.
  void waitFor(Future<bool> saved) {
    if (!_stopped) _saving.add(saved);
  }

  /// [window] is confirmed by the server. What came with it has already been
  /// given to [waitFor].
  void onWindow(RecipeWindow window) {
    if (_stopped) return;
    final saved = Future.wait(_saving.toList());
    _saving.clear();
    _queue = _queue.then((_) async {
      try {
        await _take(window, saved);
      } catch (e) {
        AppLogger.warning('Older recipes not completed: $e');
        _stopped = true;
      }
    });
  }

  Future<void> _take(RecipeWindow window, Future<List<bool>> saved) async {
    if ((await saved).contains(false)) {
      throw StateError('a recipe was not saved on the device');
    }
    if (!_isCurrent) return;
    // Read each time: the cache cleanup takes the mark away when it has
    // removed a damaged recipe.
    final mark = RecipeWindowMark.fromJson(await _cache.loadNote());
    if (!_isCurrent) return;
    if (window.isFull && !(mark?.reaches(window) ?? false)) {
      if (_failedReads >= maxFailedReads) return;
      // A device that cannot keep the mark would read the library again at
      // every start.
      if (!await _cache.saveNote(mark?.toJson() ?? const {})) {
        throw StateError('nothing can be saved on the device');
      }
      if (!await _load(window.older(downTo: mark?.floor))) return;
      if (!_isCurrent) return;
    }
    final next = RecipeWindowMark.of(window);
    if (mark != null && mark.sameAs(next)) return;
    if (!await _cache.saveNote(next.toJson())) {
      throw StateError('the mark was not saved');
    }
  }

  /// False when the server did not give everything; the next window tries
  /// again.
  Future<bool> _load(Stream<List<Recipe>> older) async {
    _touched.clear();
    final pages = StreamIterator(older);
    try {
      while (true) {
        try {
          if (!await pages.moveNext()) return true;
        } catch (e) {
          _failedReads++;
          AppLogger.warning('Older recipes could not be read: $e');
          return false;
        }
        if (!await _keep(pages.current)) return false;
      }
    } finally {
      await pages.cancel();
    }
  }

  /// False when the run has ended.
  Future<bool> _keep(List<Recipe> page) async {
    final unsent = await Future.wait([
      for (final recipe in page)
        _hasUnsentWrite?.call(recipe.id) ?? Future.value(false),
    ]);
    if (!_isCurrent) return false;
    final kept = [
      for (final (i, recipe) in page.indexed)
        if (!unsent[i] && !_touched.contains(recipe.id)) recipe,
    ];
    final saved = await _cache.saveJsonBatch({
      for (final recipe in kept)
        recipe.id: RecipeSerialization.toCacheJson(recipe),
    });
    if (saved != kept.length) {
      throw StateError('only $saved of ${kept.length} recipes were saved');
    }
    if (!_isCurrent) return false;
    final loaded = [
      for (final recipe in kept)
        if (!_touched.contains(recipe.id)) recipe,
    ];
    if (loaded.isNotEmpty) _onLoaded(loaded);
    return true;
  }
}

/// Puts [from] into [list], in place of the copies it has of them.
void takeRecipes(List<Recipe> list, List<Recipe> from) {
  final byId = {for (final recipe in list) recipe.id: recipe};
  for (final recipe in from) {
    byId[recipe.id] = recipe;
  }
  list
    ..clear()
    ..addAll(byId.values);
}
