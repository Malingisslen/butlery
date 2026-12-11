import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';

/// The cook record behind Klart and its Ångra, for [RecipeDetailViewModel].
///
/// Both directions update the shown recipe without waiting for the recipe
/// stream, and both skip that when the stream's echo of the write landed
/// while it was awaited: applying on top of the echo would count the cook
/// (or its undo) twice.
class CookRecordManager {
  CookRecordManager(this._cookingService);

  final RecipeCookingService _cookingService;

  CookUndoToken? _undoToken;

  /// The latest cook this screen recorded and has not taken back.
  CookUndoToken? get undoToken => _undoToken;

  /// Records a cook of the recipe [current] returns. Returns the recipe to
  /// show afterwards, or null when nothing was recorded.
  Future<Recipe?> markAsCooked(
    Recipe Function() current, {
    List<String> attendeeMemberIds = const [],
  }) async {
    final before = current();
    final token = await _cookingService.markAsCooked(
      before.id,
      attendeeMemberIds: attendeeMemberIds,
      previousLastCookedAt: before.lastCookedAt,
    );
    if (token == null) return null;
    _undoToken = token;

    final now = current();
    if (now.core.cookCount != before.core.cookCount) return now;
    // Legacy recipes (cookCount == null) show 1, as the rules' null -> 1.
    return now.copyWith(
      lastCookedAt: token.cookedAt,
      cookCount: (now.core.cookCount ?? 0) + 1,
    );
  }

  /// Takes back [undoToken] (Ångra). Returns the recipe to show afterwards,
  /// or null when there was nothing to take back or the write failed.
  Future<Recipe?> undo(Recipe Function() current) async {
    final token = _undoToken;
    if (token == null) return null;
    final countAtStart = current().core.cookCount;

    final outcome = await _cookingService.undoCooked(token);
    if (!outcome.isUndone) return null;
    _undoToken = null;

    final now = current();
    final count = now.core.cookCount;
    // Already gone means this call wrote nothing, so there is no change of
    // ours to show; the echo guard covers a decrement that already landed.
    if (outcome != CookUndoOutcome.undone ||
        count != countAtStart ||
        count == null ||
        count < 1) {
      return now;
    }
    final shown = now.lastCookedAt;
    final previous = token.previousLastCookedAt;
    final restore =
        shown != null &&
        shown.microsecondsSinceEpoch == token.cookedAt.microsecondsSinceEpoch &&
        (previous == null || !previous.isAfter(token.cookedAt));
    return now.copyWith(
      cookCount: count - 1,
      lastCookedAt: restore ? previous : shown,
    );
  }
}
