import 'dart:async';
import 'dart:convert';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

/// The recipes other people have invited the signed-in user to (BUT-2660), in
/// memory beside the user's own and never among them: nothing here reaches the
/// device cache, the offline queue, a backup or an export.
///
/// With the gate off nothing listens and nothing is answered.
class InvitedRecipeModule {
  InvitedRecipeModule({
    required RecipeInvitationsGate gate,
    required InvitedRecipeRepository? Function() repository,
    required TaggingService? Function() tagging,
    required void Function() onChanged,
  }) : _gate = gate,
       _repository = repository,
       _tagging = tagging,
       _onChanged = onChanged;

  final RecipeInvitationsGate _gate;
  final InvitedRecipeRepository? Function() _repository;
  final TaggingService? Function() _tagging;
  final void Function() _onChanged;

  StreamSubscription<List<Recipe>>? _subscription;
  String? _userId;

  /// Bumped by every snapshot and by [stop]; a recount started under an older
  /// value is not laid over newer recipes.
  int _generation = 0;

  /// Whether a snapshot has arrived since the watch began.
  bool _heard = false;
  final Map<String, List<Completer<Recipe?>>> _waiting = {};

  List<Recipe> _recipes = const [];
  Map<String, Recipe> _byId = const {};

  /// Recounted tags by what the tagger read, so a favourite or a cook mark
  /// does not count the recipe again.
  final Map<String, TagResult> _recounted = {};

  List<Recipe>? _libraryOwn;
  List<Recipe>? _library;

  /// Starts watching [userId]'s copies. Does nothing while the gate is off or
  /// when they are already watched, so it may be called on every refresh.
  void watch(String userId) {
    if (_userId != null && _userId != userId) stop();
    if (!_gate.isOn || _subscription != null) return;
    final repository = _repository();
    if (repository == null) return;
    _userId = userId;
    try {
      _subscription = repository.watchActive().listen(
        _take,
        onError: _onError,
      );
    } catch (e) {
      _onError(e);
    }
  }

  /// What has been read stays, as the user's own recipes do when their sync
  /// fails. The stream is over, so the next [watch] starts a new one.
  void _onError(Object e) {
    AppLogger.warning('Invited recipes not read: ${e.runtimeType}');
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  void stop() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    _userId = null;
    _heard = false;
    _answerWaiting(all: true);
    _generation++;
    _recounted.clear();
    _set(const []);
  }

  /// [own] and then the invited recipes [own] has no recipe for. [own] itself
  /// when there are none.
  List<Recipe> libraryOver(List<Recipe> own) {
    if (_recipes.isEmpty || !_gate.isOn) return own;
    final known = _library;
    if (known != null && identical(own, _libraryOwn)) return known;
    final ownIds = {for (final r in own) r.id};
    _libraryOwn = own;
    return _library = List.unmodifiable([
      ...own,
      for (final r in _recipes)
        if (!ownIds.contains(r.id)) r,
    ]);
  }

  /// The invited recipe under the id it has at its owner's.
  Recipe? byId(String id) => _gate.isOn ? _byId[id] : null;

  /// The copy of [id], waited for when it has not arrived: just after a yes,
  /// or when a notice is tapped before the first snapshot. With
  /// [firstReadOnly] a library that has been read answers at once. Null while
  /// the gate is off, and after [timeout].
  Future<Recipe?> whenHere(
    String id, {
    bool firstReadOnly = false,
    Duration timeout = const Duration(seconds: 10),
  }) {
    if (!_gate.isOn) return Future.value();
    final here = _byId[id];
    if (here != null || (firstReadOnly && _heard)) return Future.value(here);
    final waiter = Completer<Recipe?>();
    final waiters = _waiting.putIfAbsent(id, () => []);
    waiters.add(waiter);
    return waiter.future
        .timeout(timeout, onTimeout: () => null)
        .whenComplete(() => waiters.remove(waiter));
  }

  void _answerWaiting({bool all = false}) {
    for (final MapEntry(key: id, value: waiters) in _waiting.entries.toList()) {
      final here = _byId[id];
      if (here == null && !all) continue;
      _waiting.remove(id);
      for (final waiter in waiters.toList()) {
        if (!waiter.isCompleted) waiter.complete(all ? null : here);
      }
    }
  }

  /// Leaves [recipe], one the user is invited to. The listener takes it away.
  Future<bool> leave(Recipe recipe) async {
    final copies = _repository();
    final ownerId = recipe.invitation?.ownerId;
    if (copies == null || ownerId == null) return false;
    try {
      await copies.leave(recipeId: recipe.id, ownerId: ownerId);
      return true;
    } catch (e) {
      AppLogger.warning('Invited recipe not left: ${e.runtimeType}');
      return false;
    }
  }

  /// Writes the user's own heart on [recipe], one they are invited to. The
  /// listener brings it back, also while the write waits for a connection.
  Future<bool> setFavorite(Recipe recipe, {required bool isFavorite}) => _write(
    recipe,
    (copies, copyId) => copies.setFavorite(copyId, isFavorite: isFavorite),
  );

  /// Writes the user's own tags as [recipe] has them; as [setFavorite].
  Future<bool> setPersonalTags(Recipe recipe) => _write(
    recipe,
    (copies, copyId) =>
        copies.setPersonalTags(copyId, recipe.core.personalTags ?? const []),
  );

  Future<bool> _write(
    Recipe recipe,
    Future<void> Function(InvitedRecipeRepository copies, String copyId) write,
  ) async {
    final copies = _repository();
    final copyId = recipe.invitation?.copyId;
    if (copies == null || copyId == null) return false;
    try {
      await write(copies, copyId);
      return true;
    } catch (e) {
      AppLogger.warning('Invited recipe not written: ${e.runtimeType}');
      return false;
    }
  }

  void _set(List<Recipe> recipes) {
    _recipes = recipes;
    _byId = {for (final r in recipes) r.id: r};
    _library = null;
    _libraryOwn = null;
  }

  void _take(List<Recipe> snapshot) {
    final generation = ++_generation;
    // Two owners never share a recipe id, but a list with the same id twice
    // would break every list keyed on it.
    final seen = <String>{};
    _set([
      for (final r in snapshot)
        if (seen.add(r.id)) _withKnownTags(r),
    ]);
    _heard = true;
    _answerWaiting();
    _onChanged();
    unawaited(_recount(generation));
  }

  /// The owner's phone writes the tags, so they may be from an older tagger
  /// than this phone's. They are counted again here and kept in memory only.
  /// Until then the stored ones stand, whose "free from" every verdict reads as
  /// unknown (`AllergenVerdict`).
  Future<void> _recount(int generation) async {
    final stale = [
      for (final r in _recipes)
        if (_isStale(r)) r,
    ];
    if (stale.isEmpty) return;
    final tagging = _tagging();
    if (tagging == null) return;
    final userId = _userId;
    var counted = false;
    for (final recipe in stale) {
      final TagResult? result;
      try {
        result = await tagging.generateTags(recipe);
      } catch (e) {
        AppLogger.warning('Invited recipe not counted: ${e.runtimeType}');
        continue;
      }
      if (userId != _userId) return;
      // A run that did not get through says less than the stored result, whose
      // "contains" still counts.
      if (result == null || (!result.hasAnswer && !result.isEmptyRecipe)) {
        continue;
      }
      _recounted[_taggedContent(recipe)] = result;
      if (generation != _generation) return;
      counted = true;
    }
    if (!counted) return;
    _set([for (final r in _recipes) _withKnownTags(r)]);
    _onChanged();
  }

  static bool _isStale(Recipe recipe) =>
      !(recipe.tagResult?.isAllUnknownToCurrentTagger ?? false) &&
      !(recipe.tagResult?.isFromNewerTagger ?? false) &&
      (recipe.tagResult?.needsRetagging ?? true);

  Recipe _withKnownTags(Recipe recipe) {
    if (_recounted.isEmpty || !_isStale(recipe)) return recipe;
    final known = _recounted[_taggedContent(recipe)];
    return known == null
        ? recipe
        : recipe.copyWith(tagResult: known, updatedAt: recipe.updatedAt);
  }

  /// Everything of the recipe but the tags themselves, what the user keeps for
  /// themselves and when it was last saved.
  static String _taggedContent(Recipe recipe) => jsonEncode(
    recipe.core.toJson()..removeWhere((key, _) => _notTagged.contains(key)),
  );

  static const _notTagged = {
    'tagResult',
    'updatedAt',
    'isFavorite',
    'personalTagIds',
    'personalTags',
    'cookCount',
    'lastCookedAt',
    'nextWeekAt',
  };
}
