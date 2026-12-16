import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

/// Merging a person's own pantry into their household's (BUT-2561 del 4,
/// vägval 6). Not a `BaseService`: its callers need the failure TYPE
/// ([HouseholdPantryTooLargeException] gets its own message and no retry),
/// as `password_reset_service.dart` does.
///
/// Rows the server skips (no name) stay in the own pantry. Their count is
/// kept on the device per account, so a check that finds only those rows
/// does not call the server again at every start.
class HouseholdPantryMergeService {
  HouseholdPantryMergeService({
    required HouseholdPantryScope scope,
    required Future<int> Function(String userId) countOwnRows,
    required Future<HouseholdPantryMergeResult> Function() merge,
    Future<SharedPreferences> Function()? preferences,
  }) : _scope = scope,
       _countOwnRows = countOwnRows,
       _merge = merge,
       _preferences = preferences ?? SharedPreferences.getInstance;

  final HouseholdPantryScope _scope;
  final Future<int> Function(String userId) _countOwnRows;
  final Future<HouseholdPantryMergeResult> Function() _merge;
  final Future<SharedPreferences> Function() _preferences;

  static String _skippedKey(String userId) =>
      'household_pantry_skipped_v1_$userId';

  /// How many own rows wait for the person's "Lägg ihop" in the Skafferi tab,
  /// or 0 when there is nothing to offer. A shared household with an empty own
  /// pantry is merged silently here, which records the person as merged.
  Future<int> pendingOwnRows(String userId) async {
    final standing = await _standingOrNull(userId);
    if (standing == null || standing.pantryMerged) return 0;
    if (!_scope.listEnabled || !standing.shared) return 0;
    final count = await _countOwnRows(userId);
    if (count == 0) {
      await _quietly(userId);
      return 0;
    }
    final skipped = await _skipped(userId);
    return count > skipped ? count : 0;
  }

  /// The person's choice ("Lägg ihop", or going with the join dialog's
  /// sentence). Throws [HouseholdPantryTooLargeException] as the server does.
  Future<HouseholdPantryMergeResult> merge(String userId) async {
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

  /// At start: a person already merged whose own pantry has rows again (an
  /// older app, or an offline start) has them merged, unless the rows left
  /// are the ones the server skipped last time.
  Future<void> sweepLeftovers(String userId) async {
    final standing = await _standingOrNull(userId);
    if (standing == null || !standing.pantryMerged) return;
    final count = await _countOwnRows(userId);
    if (count == 0 || count <= await _skipped(userId)) return;
    await _quietly(userId);
  }

  Future<void> _quietly(String userId) async {
    try {
      await merge(userId);
    } catch (e) {
      // The next start tries again; a full household pantry is shown when
      // the person presses "Lägg ihop" themselves.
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
}
