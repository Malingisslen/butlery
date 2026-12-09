import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';

/// What a household week save refused with `permission-denied` means, from
/// one server read of the stored week (BUT-2561, BUT-2215).
abstract final class HouseholdWeekRefusalTriage {
  /// The stored week when it is [plan] itself, so an earlier attempt of the
  /// same save landed and this refusal is its repeat. Throws
  /// [WeekPlanConflictException] when another revision is stored than the
  /// one [plan] was built on, or a recreated week; otherwise
  /// [PermissionDeniedException].
  ///
  /// [onStored] is given the week read in both of the first two cases: a
  /// merge of the conflict is saved on it, so its stamps are compared
  /// against it.
  static Future<WeeklyMenuPlan> resolve({
    required DocumentReference<Map<String, dynamic>> ref,
    required WeeklyMenuPlan plan,
    required WeeklyMenuPlan Function(DocumentSnapshot<Map<String, dynamic>>)
    parse,
    required FirebaseException error,
    required String resource,
    void Function(WeeklyMenuPlan stored)? onStored,
  }) async {
    final stored = await _storedAfterRefusal(ref, parse);
    if (stored != null && stored.revId != null && stored.revId == plan.revId) {
      onStored?.call(stored);
      return stored;
    }
    if (stored != null &&
        (stored.revId != plan.baseRevId ||
            !stored.createdAt.isAtSameMomentAs(plan.createdAt))) {
      onStored?.call(stored);
      throw WeekPlanConflictException(stored, originalError: error);
    }
    throw PermissionDeniedException(
      'Household week save refused',
      resource: resource,
      operation: 'save',
    );
  }

  static Future<WeeklyMenuPlan?> _storedAfterRefusal(
    DocumentReference<Map<String, dynamic>> ref,
    WeeklyMenuPlan Function(DocumentSnapshot<Map<String, dynamic>>) parse,
  ) async {
    try {
      final snapshot = await ref.get(const GetOptions(source: Source.server));
      return snapshot.exists ? parse(snapshot) : null;
    } catch (e) {
      AppLogger.warning(
        'Could not read the household week after a refusal: $e',
      );
      return null;
    }
  }
}
