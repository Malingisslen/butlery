import 'dart:async';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// How long a sheet or a merge of the week waits for a roster read now, before
/// it goes on with what it has (BUT-2729).
const Duration rosterPatience = Duration(seconds: 2);

/// Resolves a household's full roster — account holders plus non-account diner
/// profiles — into one unified [HouseholdRosterMember] list.
///
/// This is the single source of "who is in this household" for family rating,
/// who's-eating attendance, and present-aware menu personalization. Reads are
/// membership-gated by the underlying repositories; a non-member caller (or an
/// unknown household) yields an empty roster rather than an error.
class HouseholdRosterService extends BaseService {
  HouseholdRosterService({
    required HouseholdRepository householdRepository,
    required DinerProfileRepository dinerProfileRepository,
    required ProfileDirectory userService,
  }) : _householdRepository = householdRepository,
       _dinerProfileRepository = dinerProfileRepository,
       _userService = userService;

  @override
  String get serviceName => 'HouseholdRosterService';

  final HouseholdRepository _householdRepository;
  final DinerProfileRepository _dinerProfileRepository;
  final ProfileDirectory _userService;

  final StreamController<void> _dinersChanged =
      StreamController<void>.broadcast();

  /// This device saved or deleted a diner profile, so a roster read earlier
  /// and still on screen is out of date (BUT-2729).
  Stream<void> get dinersChanged => _dinersChanged.stream;

  void notifyDinersChanged() {
    if (!_dinersChanged.isClosed) _dinersChanged.add(null);
  }

  @override
  Future<void> onDispose() => _dinersChanged.close();

  /// Resolve every member of [householdId] — accounts first (in stored member
  /// order), then diner profiles. Returns an empty list if the household is
  /// missing or the caller is not a member.
  Future<List<HouseholdRosterMember>> getRoster(String householdId) async =>
      await tryGetRoster(householdId) ?? const <HouseholdRosterMember>[];

  /// [getRoster], except that a FAILED read returns null rather than an empty
  /// list. A caller deciding what is safe to eat must be able to tell "nobody
  /// is in this household" from "we could not find out" (BUT-2076).
  Future<List<HouseholdRosterMember>?> tryGetRoster(String householdId) =>
      executeServiceOperation(
        () => _resolveRoster(householdId),
        operationName: 'getRoster',
      );

  Future<List<HouseholdRosterMember>> _resolveRoster(
    String householdId,
  ) async {
    final household = await _householdRepository.read(householdId);
    if (household == null) return const <HouseholdRosterMember>[];

    final members = <HouseholdRosterMember>[];

    // Account holders. Batch the profile fetch so a five-person household is one
    // read, not five; fall back to the bare userId for a display name if a
    // profile can't be resolved (deleted account, transient miss).
    //
    // A failed read (BUT-2027's `unavailableIds`) is logged rather than
    // silently absorbed into the same fallback as a confirmed-absent
    // profile.
    final userIds = household.members.map((m) => m.userId).toList();
    final batch = userIds.isEmpty
        ? const ProfileBatchLookup(
            profiles: [],
            missingIds: {},
            unavailableIds: {},
          )
        : await _userService.getUserProfiles(userIds);
    if (batch.unavailableIds.isNotEmpty) {
      AppLogger.warning(
        'HouseholdRosterService: could not read '
        '${batch.unavailableIds.length}/${userIds.length} member profile(s) '
        'for household $householdId',
      );
    }
    final profiles = {for (final p in batch.profiles) p.uid: p};
    for (final member in household.members) {
      final profile = profiles[member.userId];
      members.add(
        HouseholdRosterMember.fromUser(
          userId: member.userId,
          displayName: profile?.displayName ?? member.userId,
          allergenPreferences: profile?.allergenPreferences,
        ),
      );
    }

    // Non-account diners.
    final diners = await _dinerProfileRepository.getByHousehold(householdId);
    for (final diner in diners) {
      members.add(HouseholdRosterMember.fromDinerProfile(diner));
    }

    return members;
  }
}

/// One roster across several households (BUT-2274): a user who joined someone
/// else's household still eats with the people of their own. An extension so a
/// stubbed [HouseholdRosterService] still merges.
extension MergedRoster on HouseholdRosterService {
  /// Each member once, in [householdIds] order — the user is on both rosters.
  Future<List<HouseholdRosterMember>> getRosters(
    Iterable<String> householdIds,
  ) async => _merge([for (final id in householdIds) await getRoster(id)]);

  /// [getRosters], except that ANY failed read makes the whole result null: a
  /// roster missing one household is missing people who may be eating.
  Future<List<HouseholdRosterMember>?> tryGetRosters(
    Iterable<String> householdIds,
  ) async {
    final rosters = <List<HouseholdRosterMember>>[];
    for (final id in householdIds) {
      final roster = await tryGetRoster(id);
      if (roster == null) return null;
      rosters.add(roster);
    }
    return _merge(rosters);
  }

  static List<HouseholdRosterMember> _merge(
    List<List<HouseholdRosterMember>> rosters,
  ) {
    final seen = <String>{};
    return [
      for (final roster in rosters)
        for (final member in roster)
          if (seen.add(member.memberId)) member,
    ];
  }
}
