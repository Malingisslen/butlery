import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_weeks.dart';

/// Why the usual weeks were not stored.
enum UsualWeeksFailure {
  /// Not a member, not an adult, or the copy they were made from is older than
  /// the server's: someone has left since.
  refused,
  unknown,
}

class UsualWeeksException implements Exception {
  const UsualWeeksException(this.reason);

  final UsualWeeksFailure reason;

  @override
  String toString() => 'UsualWeeksException(${reason.name})';
}

/// Writes the usual weeks (BUT-2539) to the household that shares them or to
/// the person's own settings. It reads nothing: both documents are already
/// followed or loaded for other reasons.
///
/// Every write goes through Firestore's queue, so offline it returns with the
/// write waiting. A refusal the caller is still there for throws
/// [UsualWeeksException]; a later one calls `onLateRefusal`.
///
/// `epoch` is the document's `usualWeeksEpoch` as it was when the copy being
/// changed was read.
abstract class UsualWeeksRepository {
  Future<void> saveForHousehold(
    Household household,
    UsualWeeks usual, {
    required int epoch,
  });

  Future<void> saveForAccount(
    String userId,
    UsualWeeks usual, {
    required int epoch,
    void Function()? onLateRefusal,
  });

  /// Takes the household's usual weeks away. [kept] goes to [userId]'s own
  /// settings in the same batch, with [epoch] theirs; null leaves those alone.
  Future<void> endSharing(
    Household household, {
    required String userId,
    required UsualWeeks? kept,
    required int epoch,
    void Function()? onLateRefusal,
  });

  /// Stores the picks that differ between [before] and [after], each on its
  /// own, so two members changing different weeks keep both changes.
  Future<void> savePicksForHousehold(
    Household household, {
    required UsualWeeks before,
    required UsualWeeks after,
  });

  Future<void> savePicksForAccount(
    String userId, {
    required UsualWeeks before,
    required UsualWeeks after,
    void Function()? onLateRefusal,
  });
}
