import 'package:firebase_core/firebase_core.dart' show FirebaseException;

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/user_service/own_profile_port.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// "Mitt hem" for [UserService] (BUT-2561 del 5c): the callable writes it, and
/// the profile in memory follows only once the server has answered.
class HomeHouseholdWriter {
  HomeHouseholdWriter({
    required OwnProfilePort port,
    required UserRepository repository,
  }) : _port = port,
       _repository = repository;

  final OwnProfilePort _port;
  final UserRepository _repository;

  /// The codes for a call that never reached a decision for lack of a
  /// connection.
  static const Set<String> _offlineCodes = {'unavailable', 'deadline-exceeded'};

  /// Sets or clears (null) "Mitt hem", then updates the profile and notifies
  /// its listeners, which is what moves the household scopes
  /// (`HomeHouseholdScopeSync`). On failure the profile is left as it was and
  /// a [HomeHouseholdChangeException] says why.
  Future<HomeHouseholdChange> setHomeHousehold(String? householdId) async {
    final userId = _port.userId;
    if (userId == null) throw const HomeHouseholdChangeFailedException();
    final HomeHouseholdChange result;
    try {
      result = await _repository.setHomeHousehold(userId, householdId);
    } on FirebaseException catch (e) {
      AppLogger.error('setHomeHousehold failed: ${e.code}');
      if (e.code == 'failed-precondition') {
        throw const HomeHouseholdRefusedException();
      }
      if (_offlineCodes.contains(e.code)) {
        throw const HomeHouseholdOfflineException();
      }
      throw const HomeHouseholdChangeFailedException();
    } catch (e) {
      AppLogger.error('setHomeHousehold failed: $e');
      throw const HomeHouseholdChangeFailedException();
    }
    // Re-read after the await: a sign-out may have replaced the profile.
    final current = _port.profile;
    if (current != null && current.uid == userId) {
      final updated = current.copyWith(homeHouseholdId: householdId);
      _port.profile = updated;
      _port.cacheProfile(userId, updated);
    }
    _port.notifyListeners();
    return result;
  }
}
