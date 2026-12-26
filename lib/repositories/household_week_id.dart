import 'package:butlery/core/utils/iso_week_utils.dart';

/// The model id of a household week, `{hid}_{YYYY-Www}`, and the document id
/// it is stored under in `households/{hid}/weeks`, the bare week key.
abstract final class HouseholdWeekId {
  static String of(String householdId, DateTime weekStart) =>
      IsoWeekUtils.weekIdFor(householdId, weekStart);

  /// The week key of [id], or null when [id] is not a week of [householdId].
  static String? weekKeyOf(String householdId, String id) {
    final prefix = '${householdId}_';
    if (!id.startsWith(prefix)) return null;
    final key = id.substring(prefix.length);
    return _weekKey.hasMatch(key) ? key : null;
  }

  // The same pattern `firestore.rules` holds the document id to.
  static final RegExp _weekKey = RegExp(
    r'^20[2-9][0-9]-W(0[1-9]|[1-4][0-9]|5[0-3])$',
  );
}
