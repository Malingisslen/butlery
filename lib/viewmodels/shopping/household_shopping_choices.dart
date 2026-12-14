import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/family/active_household.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/shopping/shopping_dietary_hints.dart';

export 'package:butlery/services/shopping/shopping_dietary_hints.dart'
    show HouseholdChoices;

/// The allergen choices the shopping-list reminder counts for the person
/// looking at the list (BUT-2494), read on their device and kept in memory.
///
/// Deliberately NOT the menu's household resolution (`resolveHousehold`):
/// that one widens an unreadable member with the common-allergen floor, which
/// is right for a menu that must stay safe and wrong for a reminder, where a
/// guessed allergen would put boxes on half the list. Here a source that
/// cannot be read simply contributes nothing.
class HouseholdShoppingChoices {
  HouseholdShoppingChoices({
    required HouseholdLinks links,
    required UserProfile? Function() ownProfile,
    Future<ProfileBatchLookup> Function(List<String> userIds)? profiles,
    this.includeDinerProfiles = true,
  }) : _links = links,
       _ownProfile = ownProfile,
       _profiles = profiles;

  final HouseholdLinks _links;
  final UserProfile? Function() _ownProfile;

  /// Other members' profiles, for the names of those who shared under a
  /// wording that names them. The uid comes from the share (permission side),
  /// the name from the profile, never the other way round.
  final Future<ProfileBatchLookup> Function(List<String> userIds)? _profiles;

  /// Children's and guests' profiles count only under the v2 guardian consent
  /// that names the shopping list (ADR-0044); off in tests that isolate the
  /// share path.
  final bool includeDinerProfiles;

  static const Duration cacheFor = Duration(minutes: 10);
  static const String _logTag = 'HouseholdShoppingChoices';

  /// Only what was read from Firestore. The viewer's own settings are in
  /// memory already and are added fresh on every [load], so a profile that
  /// merges or changes shows on the next open.
  static ({String uid, DateTime at, HouseholdChoices choices})? _cache;

  /// Drops the cached answer, so the next [load] reads again.
  static void forget() => _cache = null;

  @visibleForTesting
  static void seedCache(String uid, HouseholdChoices choices) =>
      _cache = (uid: uid, at: clock.now(), choices: choices);

  Future<HouseholdChoices> load() async {
    final uid = _links.currentUserId();
    if (uid == null) return const HouseholdChoices();
    final cached = _cache;
    if (cached != null &&
        cached.uid == uid &&
        clock.now().difference(cached.at) < cacheFor) {
      return cached.choices.withUnnamed(_ownChoices(uid));
    }

    final shared = await _sharedChoices(uid);
    final diners = includeDinerProfiles
        ? await _dinerChoices(uid)
        : const <String>{};
    final household = (shared?.choices ?? const HouseholdChoices()).withUnnamed(
      {...?diners},
    );

    // A failed read is not cached, so the next open tries again; an answer
    // for an account that signed out meanwhile is not kept either. Nor is one
    // whose names could not all be read: a name missing for ten minutes over
    // a passing failure would be a reminder that names less than it may.
    if (shared != null &&
        shared.namesComplete &&
        diners != null &&
        _links.currentUserId() == uid) {
      _cache = (uid: uid, at: clock.now(), choices: household);
    }
    return household.withUnnamed(_ownChoices(uid));
  }

  /// The signed-in user's own settings, only when they were actually read:
  /// an unread profile is not "no allergies" and not the defaults either.
  Set<String> _ownChoices(String uid) {
    final profile = _ownProfile();
    if (profile == null || profile.uid != uid || !profile.settingsMerged) {
      return const {};
    }
    return profile.allergenPreferences?.trackedAllergens ?? const {};
  }

  /// Other members' shared lists, counted only under a consent that named the
  /// shopping list, and named only under one that named the member. Null when
  /// the read failed.
  Future<({HouseholdChoices choices, bool namesComplete})?> _sharedChoices(
    String uid,
  ) async {
    const none = (choices: HouseholdChoices(), namesComplete: true);
    final active = await ActiveHousehold.resolve(_logTag, _links);
    if (active.readFailed) return null;
    final household = active.household;
    final repository = _links.allergenShares();
    if (!active.sharingOn || household == null || repository == null) {
      return none;
    }
    final unnamed = <String>{};
    final namedByUid = <String, Set<String>>{};
    try {
      for (final share in await repository.getByHousehold(household.id)) {
        if (share.userId == uid || !share.coversShoppingList) continue;
        if (share.showsMemberName) {
          namedByUid[share.userId] = share.trackedAllergens;
        } else {
          unnamed.addAll(share.trackedAllergens);
        }
      }
    } catch (e) {
      // HouseholdTooLargeForSharesException lands here too: no shares counted.
      AppLogger.warning('Could not read shared allergen lists: $e', _logTag);
      return null;
    }
    if (namedByUid.isEmpty) {
      return (choices: HouseholdChoices.unnamed(unnamed), namesComplete: true);
    }

    final names = await _namesOf(namedByUid.keys.toList());
    final namesByKey = <String, Set<String>>{};
    namedByUid.forEach((memberId, keys) {
      final name = names.byUid[memberId];
      for (final key in keys) {
        if (name == null) {
          unnamed.add(key);
        } else {
          (namesByKey[key] ??= <String>{}).add(name);
        }
      }
    });
    return (
      choices: HouseholdChoices(namesByKey: namesByKey, unnamedKeys: unnamed),
      namesComplete: names.complete,
    );
  }

  /// Display names by uid. A member whose profile is missing, unreadable or
  /// nameless is left out and counted without a name; a uid is never a name.
  Future<({Map<String, String> byUid, bool complete})> _namesOf(
    List<String> userIds,
  ) async {
    final profiles = _profiles;
    if (profiles == null) {
      return (byUid: const <String, String>{}, complete: true);
    }
    try {
      final lookup = await profiles(userIds);
      return (
        byUid: {
          for (final profile in lookup.profiles)
            if (userIds.contains(profile.uid) &&
                profile.displayName.trim().isNotEmpty)
              profile.uid: profile.displayName.trim(),
        },
        complete: lookup.isComplete,
      );
    } catch (e) {
      AppLogger.warning('Could not read member names: $e', _logTag);
      return (byUid: const <String, String>{}, complete: false);
    }
  }

  Future<Set<String>?> _dinerChoices(String uid) async {
    final households = _links.households();
    final diners = _links.dinerProfiles();
    if (households == null || diners == null) return const {};
    try {
      return {
        for (final household in await households.eatingHouseholdsFor(uid))
          for (final diner in await diners.getByHousehold(household.id))
            if (diner.allergensCoverShoppingList)
              ...?diner.allergenPreferences?.trackedAllergens,
      };
    } catch (e) {
      AppLogger.warning('Could not read diner profiles: $e', _logTag);
      return null;
    }
  }
}
