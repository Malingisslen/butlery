import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/public_recipe_repository.dart';

/// Opening a recipe someone shows on their profile, and "sparat av" on the
/// user's own (BUT-2525).
class PublicRecipeService extends BaseService {
  PublicRecipeService({
    required PublicRecipeRepository repository,
    required String? Function() currentUserId,
  }) : _repository = repository,
       _currentUserId = currentUserId;

  final PublicRecipeRepository _repository;
  final String? Function() _currentUserId;

  /// The server counts no further than this, so it means "this many or more".
  static const int _countCeiling = 100;

  // Held with the uid it was read for, so an account switch never shows one
  // person's numbers to another.
  ({String uid, Future<Map<String, int>> counts})? _saves;

  @override
  String get serviceName => 'PublicRecipeService';

  /// The copy on [ownerId]'s profile, to open with `publicCopy: true`. Null
  /// when the recipe is no longer shown to this user. Throws when it could not
  /// be read, which is what a missing connection gives.
  Future<Recipe?> fetchPublicRecipe({
    required String ownerId,
    required String recipeId,
  }) => _repository.fetchPublicRecipe(ownerId: ownerId, recipeId: recipeId);

  /// How many have saved [recipe] from the user's profile, as it is written out
  /// ("3", "99+"). Null when nobody has, when it is not a recipe the user shows
  /// on their profile, and when the numbers could not be read.
  ///
  /// The numbers are read once per app start and account, the first time this is
  /// asked about a recipe the user shows. A failed read is tried again.
  Future<String?> savedByLabel(Recipe recipe) async {
    final uid = _currentUserId();
    if (uid == null || !recipe.showOnProfile) return null;
    if ((recipe.ownerUid ?? uid) != uid) return null;
    try {
      final count = (await _countsFor(uid))[recipe.id] ?? 0;
      if (count <= 0 || _currentUserId() != uid) return null;
      return count >= _countCeiling ? '${_countCeiling - 1}+' : '$count';
    } catch (e) {
      AppLogger.warning('Save counts not read: ${e.runtimeType}');
      return null;
    }
  }

  Future<Map<String, int>> _countsFor(String uid) async {
    final held = _saves;
    if (held != null && held.uid == uid) return held.counts;
    final read = (uid: uid, counts: _repository.fetchSaveCounts(uid));
    _saves = read;
    try {
      return await read.counts;
    } catch (_) {
      if (identical(_saves?.counts, read.counts)) _saves = null;
      rethrow;
    }
  }
}
