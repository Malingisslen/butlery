import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

/// How many own things wait for the person's "Lägg ihop" in the Skafferi tab.
typedef OwnRowsToMerge = ({int items, int boxes});

/// Merging a person's own pantry and fridge and freezer boxes into their
/// household's (BUT-2561 del 4 and the boxes' PR, vägval 6 and ③). Not a
/// `BaseService`: its callers need the failure TYPE
/// ([HouseholdPantryTooLargeException], [HouseholdMealBoxesTooLargeException]
/// get their own messages and no retry), as `password_reset_service.dart`
/// does.
///
/// One tap moves both sorts, by two server calls that can each succeed on
/// their own; the person's household boxes only show once their own call has
/// run (`mealBoxesMerged`).
///
/// Rows and boxes the server skips stay in the own place. Their counts are
/// kept on the device per account, so a check that finds only those does not
/// call the server again at every open.
class HouseholdPantryMergeService {
  HouseholdPantryMergeService({
    required HouseholdPantryScope scope,
    required Future<int> Function(String userId) countOwnRows,
    required Future<HouseholdPantryMergeResult> Function() merge,
    Future<int> Function()? countOwnBoxes,
    Future<HouseholdMealBoxMergeResult> Function()? mergeBoxes,
    bool Function()? boxesEnabled,
    Future<SharedPreferences> Function()? preferences,
  }) : _scope = scope,
       _countOwnRows = countOwnRows,
       _merge = merge,
       _countOwnBoxes = countOwnBoxes,
       _mergeBoxes = mergeBoxes,
       _boxesEnabled = boxesEnabled ?? (() => false),
       _preferences = preferences ?? SharedPreferences.getInstance;

  /// The server moves at most this many calls' worth of boxes in one tap.
  static const int maxBoxCalls = 3;

  final HouseholdPantryScope _scope;
  final Future<int> Function(String userId) _countOwnRows;
  final Future<HouseholdPantryMergeResult> Function() _merge;
  final Future<int> Function()? _countOwnBoxes;
  final Future<HouseholdMealBoxMergeResult> Function()? _mergeBoxes;
  final bool Function() _boxesEnabled;
  final Future<SharedPreferences> Function() _preferences;

  static String _skippedKey(String userId) =>
      'household_pantry_skipped_v1_$userId';

  static String _skippedBoxesKey(String userId) =>
      'household_meal_boxes_skipped_v1_$userId';

  bool _boxesApply(HouseholdShareStanding standing) =>
      _boxesEnabled() &&
      _countOwnBoxes != null &&
      _mergeBoxes != null &&
      !standing.mealBoxesMerged;

  /// How many own rows and boxes wait for the person's "Lägg ihop" in the
  /// Skafferi tab, or zeros when there is nothing to offer. A shared household
  /// with nothing of its own left to move is merged silently here, which
  /// records the person as merged. Boxes are skipped entirely with the
  /// meal-box flag off.
  Future<OwnRowsToMerge> pendingOwnRows(String userId) async {
    const none = (items: 0, boxes: 0);
    final standing = await _standingOrNull(userId);
    if (standing == null) return none;
    if (!_scope.listEnabled || !standing.shared) return none;
    final itemsApply = !standing.pantryMerged;
    final boxesApply = _boxesApply(standing);
    if (!itemsApply && !boxesApply) return none;
    final items = itemsApply ? await _countOwnRows(userId) : 0;
    final boxes = boxesApply ? await _countOwnBoxes!() : 0;
    if (items == 0 && boxes == 0) {
      await _quietly(userId);
      return none;
    }
    final skippedItems = itemsApply ? await _skipped(userId) : 0;
    final skippedBoxes = boxesApply ? await _skippedBoxes(userId) : 0;
    return (
      items: items > skippedItems ? items : 0,
      boxes: boxes > skippedBoxes ? boxes : 0,
    );
  }

  /// The person's choice ("Lägg ihop", or going with the join dialog's
  /// sentence). The pantry first, then the boxes. Throws
  /// [HouseholdPantryTooLargeException] or
  /// [HouseholdMealBoxesTooLargeException] as the server does; a pantry that
  /// is too large leaves the boxes for the next tap.
  Future<HouseholdPantryMergeResult> merge(String userId) async {
    final standing = await _standingOrNull(userId);
    // A merged pantry is not called again for a tap that only moves boxes;
    // leftovers in it are swept at start.
    final result = standing != null && standing.pantryMerged
        ? const HouseholdPantryMergeResult(moved: 0, merged: 0, skipped: 0)
        : await _mergePantry(userId);
    if (result.disabled) return result;
    if (standing == null || _boxesApply(standing)) {
      final boxes = await _mergeBoxesOf(userId);
      if (boxes != null && boxes.disabled) {
        return const HouseholdPantryMergeResult.disabled();
      }
    }
    return result;
  }

  Future<HouseholdPantryMergeResult> _mergePantry(String userId) async {
    final HouseholdPantryMergeResult result;
    try {
      result = await _merge();
    } on HouseholdPantryTooLargeException catch (e) {
      // Rows that went in before the refusal are the household's now.
      if (e.movedBefore > 0) _scope.invalidate();
      rethrow;
    }
    if (!result.disabled) {
      final prefs = await _preferences();
      await prefs.setInt(_skippedKey(userId), result.skipped);
      _scope.invalidate();
    }
    return result;
  }

  /// Calls the server for the boxes until nothing remains, at most
  /// [maxBoxCalls] times. Null when the boxes are not part of this app.
  Future<HouseholdMealBoxMergeResult?> _mergeBoxesOf(String userId) async {
    final call = _mergeBoxes;
    if (call == null || !_boxesEnabled()) return null;
    var movedAny = false;
    HouseholdMealBoxMergeResult? last;
    try {
      for (var i = 0; i < maxBoxCalls; i++) {
        last = await call();
        if (last.disabled) return last;
        movedAny = movedAny || last.moved + last.merged > 0;
        if (last.complete) break;
      }
    } on HouseholdMealBoxesTooLargeException {
      // Boxes that went in on an earlier call of this tap are the
      // household's now.
      if (movedAny) _scope.invalidate();
      rethrow;
    }
    final prefs = await _preferences();
    await prefs.setInt(_skippedBoxesKey(userId), last?.skipped ?? 0);
    _scope.invalidate();
    return last;
  }

  /// At start: a person already merged whose own pantry has rows again (an
  /// older app, or an offline start) has them merged, unless the rows left
  /// are the ones the server skipped last time. Own boxes written after a
  /// merge are not swept.
  Future<void> sweepLeftovers(String userId) async {
    final standing = await _standingOrNull(userId);
    if (standing == null || !standing.pantryMerged) return;
    final count = await _countOwnRows(userId);
    if (count == 0 || count <= await _skipped(userId)) return;
    try {
      await _mergePantry(userId);
    } catch (e) {
      AppLogger.warning('Own pantry merge skipped: $e');
    }
  }

  Future<void> _quietly(String userId) async {
    try {
      await merge(userId);
    } catch (e) {
      // The next open tries again; a full household is shown when the person
      // presses "Lägg ihop" themselves.
      AppLogger.warning('Own pantry merge skipped: $e');
    }
  }

  Future<HouseholdShareStanding?> _standingOrNull(String userId) async {
    try {
      return await _scope.standingFor(userId);
    } on HouseholdShareStandingUnknownException {
      return null;
    }
  }

  Future<int> _skipped(String userId) async =>
      (await _preferences()).getInt(_skippedKey(userId)) ?? 0;

  Future<int> _skippedBoxes(String userId) async =>
      (await _preferences()).getInt(_skippedBoxesKey(userId)) ?? 0;
}
