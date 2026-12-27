import 'package:butlery/models/household.dart';

/// Why an answer to "what is this ingredient" was not stored.
enum HouseholdMeaningFailure {
  /// No connection, or the server did not answer in time.
  offline,

  /// The server or the app refused: not a member, a teen, a guest, or an
  /// ingredient that is gone from the registry.
  refused,

  /// The household has as many answers as it can hold.
  full,

  /// The line may not have an answer (`HouseholdMeaningService.lineState`).
  notAnswerable,

  /// Anything else.
  unknown,
}

class HouseholdMeaningException implements Exception {
  const HouseholdMeaningException(this.reason);

  final HouseholdMeaningFailure reason;

  @override
  String toString() => 'HouseholdMeaningException(${reason.name})';
}

/// [fromCache] while the server has not confirmed the answer: an empty one is
/// then no proof that there are no households.
typedef HouseholdsSnapshot = ({List<Household> households, bool fromCache});

/// The household's answers about unknown ingredients, on the household
/// document itself (`Household.ingredientMeanings`, BUT-2483).
abstract class HouseholdMeaningRepository {
  /// Every household [userId] is in, now, at each change and when the server
  /// has confirmed what the device had stored. The caller may only follow
  /// their own.
  Stream<HouseholdsSnapshot> watchForUser(String userId);

  /// The households [userId] is in, from the server only. Throws
  /// [HouseholdMeaningException] when it cannot be reached.
  Future<List<Household>> readForUserFromServer(String userId);

  /// Stores [ingredientId] for [key], or takes the answer away when it is
  /// null. Completes only when the server has it; throws
  /// [HouseholdMeaningException] otherwise.
  Future<void> setMeaning({
    required String householdId,
    required String key,
    required String? ingredientId,
  });
}
