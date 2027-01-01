// H-56/H-57/H-82: who in a household a choice on its shared week is made for.
//
// Only a diner profile (a child or guest the household entered) and a member
// who shares their allergies with the household (any valid consent) can cause
// a choice there. The common-allergen floor, the week's wish and the fallback
// union never do: they belong to no one the row under the dish could name.
// No person is stored on the week; the name is worked out on the phone from
// the sources read here, so it goes the moment the source does.
library;

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

/// One person a household week's choice may be made for.
@immutable
class HouseholdChoiceSource {
  const HouseholdChoiceSource({
    required this.allergens,
    required this.diets,
    this.name,
    this.isSelf = false,
    this.memberId,
    this.unanswered = false,
  });

  /// The diner profile's or account's id. In memory only.
  final String? memberId;

  /// A share without a single allergen and no word that there are none: the
  /// household cannot say what this person is free to eat.
  final bool unanswered;

  /// Shown by name: a diner profile, or an adult sharing under a consent
  /// that names them ([HouseholdAllergenShare.showsMemberName]) whose
  /// display name was read. Null otherwise.
  final String? name;

  /// The signed-in person's own share.
  final bool isSelf;
  final Set<String> allergens;
  final Set<String> diets;

  bool avoids(String key) => allergens.contains(key) || diets.contains(key);
}

/// Who a choice for one key is made for, as the row under the dish says it:
/// [self] ("dig"), then [names], then [unnamed] people without a name.
typedef HouseholdChoiceWho = ({bool self, List<String> names, int unnamed});

/// The sources of one household, read together.
@immutable
class HouseholdChoiceSnapshot {
  const HouseholdChoiceSnapshot(this.sources, {this.readAt});

  /// Built from what the household's readers return. [shares] are the valid
  /// shares ([HouseholdAllergenShareRepository.getByHousehold] returns no
  /// other); [userId] is the signed-in person; [names] maps a member's id to
  /// their display name, used only for a share whose consent names them.
  factory HouseholdChoiceSnapshot.of({
    required List<DinerProfile> diners,
    required List<HouseholdAllergenShare> shares,
    required String? userId,
    Map<String, String> names = const {},
    DateTime? readAt,
  }) {
    String? nameOf(HouseholdAllergenShare share) {
      if (!share.showsMemberName) return null;
      final name = names[share.userId]?.trim();
      return name == null || name.isEmpty ? null : name;
    }

    return HouseholdChoiceSnapshot(readAt: readAt, [
      for (final share in shares)
        if (share.isValidConsent)
          HouseholdChoiceSource(
            memberId: share.userId,
            unanswered: share.allergensUnanswered,
            isSelf: share.userId == userId,
            name: share.userId == userId ? null : nameOf(share),
            allergens: share.trackedAllergens,
            diets: share.trackedDietary,
          ),
      for (final diner in diners)
        if (diner.allergenPreferences case final prefs?)
          HouseholdChoiceSource(
            memberId: diner.id,
            name: diner.name.trim().isEmpty ? null : diner.name.trim(),
            allergens: prefs.trackedAllergens,
            diets: prefs.trackedDietary,
          ),
    ]);
  }

  final List<HouseholdChoiceSource> sources;

  /// When the sources were read; null for a snapshot built in memory.
  final DateTime? readAt;

  /// Read within [HouseholdChoiceSources.ttl]: only then may a choice no
  /// source explains be taken away, never on a snapshot that may be behind.
  bool get isFresh =>
      readAt != null &&
      clock.now().difference(readAt!) <= HouseholdChoiceSources.ttl;

  /// Everything the sources avoid: what a household week's choices are made
  /// against.
  UserAllergenPreferences get avoided => UserAllergenPreferences.none.copyWith(
    trackedAllergens: {for (final s in sources) ...s.allergens},
    trackedDietary: {for (final s in sources) ...s.diets},
  );

  /// Who a choice for [reasonKey] is made for, or null when no source avoids
  /// it.
  HouseholdChoiceWho? whoFor(String? reasonKey) {
    if (reasonKey == null) return null;
    var self = false;
    final names = <String>[];
    var unnamed = 0;
    for (final s in sources.where((s) => s.avoids(reasonKey))) {
      if (s.isSelf) {
        self = true;
      } else if (s.name case final name?) {
        names.add(name);
      } else {
        unnamed++;
      }
    }
    if (!self && names.isEmpty && unnamed == 0) return null;
    return (self: self, names: names, unnamed: unnamed);
  }
}

/// Reads a household's choice sources: its diner profiles and its shares, at
/// most one query each, kept five minutes per household like the shared
/// recipe reader. Any failed read gives no snapshot, so nothing is chosen and
/// nothing is taken away on a read that may be partial.
class HouseholdChoiceSources {
  HouseholdChoiceSources({
    HouseholdLinks Function()? links,
    Future<Map<String, String>> Function(String householdId)? namesFor,
  }) : _links = links ?? householdLinksFromLocator,
       _namesFor = namesFor;

  static const ttl = Duration(minutes: 5);

  final HouseholdLinks Function() _links;
  final Future<Map<String, String>> Function(String householdId)? _namesFor;
  final Map<
    String,
    ({
      DateTime at,
      int started,
      bool hasNames,
      HouseholdChoiceSnapshot snapshot,
    })
  >
  _cache = {};
  final Map<String, Future<HouseholdChoiceSnapshot?>> _inFlight = {};
  String? _readAs;
  ({DateTime at, String? id})? _activeHousehold;
  Future<HouseholdChoiceSnapshot?>? _activeInFlight;
  int _generation = 0;
  int _started = 0;

  /// The last snapshot read for [householdId], however old, else null. A
  /// save never waits for a read: [ensure] keeps it fresh in the background.
  HouseholdChoiceSnapshot? latest(String householdId) =>
      _cache[householdId]?.snapshot;

  /// The active household's already-loaded snapshot in memory, or the most
  /// recently cached snapshot if only one has been read. Never triggers IO.
  HouseholdChoiceSnapshot? get latestActive {
    final uid = _links().currentUserId();
    if (uid != null && _readAs != null && uid != _readAs) return null;
    final activeId = _activeHousehold?.id;
    if (activeId != null) return _cache[activeId]?.snapshot;
    if (_cache.isEmpty) return null;
    var best = _cache.values.first;
    for (final entry in _cache.values.skip(1)) {
      if (entry.at.isAfter(best.at)) best = entry;
    }
    return best.snapshot;
  }

  /// Whether a fresh snapshot for the active household is already in memory.
  bool get hasFreshActive {
    final uid = _links().currentUserId();
    if (uid != null && _readAs != null && uid != _readAs) return false;
    final active = _activeHousehold;
    if (active != null && clock.now().difference(active.at) <= ttl) {
      if (active.id == null) return true;
      final hit = _cache[active.id!];
      return hit != null && clock.now().difference(hit.at) <= ttl;
    }
    return _cache.values.any((e) => clock.now().difference(e.at) <= ttl);
  }

  /// Forgets what was read.
  void invalidate() {
    _generation++;
    _cache.clear();
    _inFlight.clear();
    _activeHousehold = null;
    _activeInFlight = null;
  }

  void _syncUser(String? uid) {
    if (uid != null && _readAs != null && uid != _readAs) invalidate();
    if (uid != null) _readAs = uid;
  }

  /// Ensures the active household's snapshot is loaded and cached for [ttl].
  /// Reuses any fresh snapshot already loaded (e.g. from the weekly menu)
  /// without reading Firestore again. With [includeNames] false, skips the
  /// extra roster-name read when only the allergen/diet sets are needed.
  Future<HouseholdChoiceSnapshot?> ensureActive({bool includeNames = false}) {
    final links = _links();
    final uid = links.currentUserId();
    if (uid == null) return Future.value();
    _syncUser(uid);
    final active = _activeHousehold;
    if (active != null && clock.now().difference(active.at) <= ttl) {
      final id = active.id;
      if (id == null) return Future.value();
      return _ensure(id, includeNames: includeNames);
    }
    // Reuse a fresh snapshot already loaded for a household (e.g. via the
    // weekly menu) without an extra active-household lookup.
    for (final MapEntry(key: id, value: hit) in _cache.entries) {
      if (clock.now().difference(hit.at) <= ttl &&
          (!includeNames || hit.hasNames)) {
        _activeHousehold = (at: hit.at, id: id);
        return Future.value(hit.snapshot);
      }
    }
    final generation = _generation;
    return _activeInFlight ??=
        _readActive(
          uid,
          includeNames: includeNames,
        ).whenComplete(() {
          if (generation == _generation) _activeInFlight = null;
        });
  }

  Future<HouseholdChoiceSnapshot?> _readActive(
    String uid, {
    required bool includeNames,
  }) async {
    final generation = _generation;
    final households = _links().households();
    if (households == null) return null;
    try {
      final household = await households.getActiveForUser(uid);
      if (generation != _generation) return null;
      _activeHousehold = (at: clock.now(), id: household?.id);
      if (household == null) return null;
      return _ensure(household.id, includeNames: includeNames);
    } catch (e) {
      debugPrint('HouseholdChoiceSources: active household read failed: $e');
      return null;
    }
  }

  /// The snapshot for [householdId], read again when it is missing or older
  /// than [ttl], or when [fresh]. Null when that read failed or a reader is
  /// not wired; the last good snapshot then stays in [latest]. A read never
  /// takes the place of one that began later, and an ordinary one waits for a
  /// [fresh] one already on its way.
  Future<HouseholdChoiceSnapshot?> ensure(
    String householdId, {
    bool fresh = false,
  }) => _ensure(householdId, fresh: fresh, includeNames: true);

  Future<HouseholdChoiceSnapshot?> _ensure(
    String householdId, {
    bool fresh = false,
    bool includeNames = true,
  }) {
    _syncUser(_links().currentUserId());
    final hit = _cache[householdId];
    if (!fresh &&
        hit != null &&
        (!includeNames || hit.hasNames) &&
        clock.now().difference(hit.at) <= ttl) {
      return Future.value(hit.snapshot);
    }
    if (!fresh) {
      if (_inFlight['$householdId true true'] case final fresher?) {
        return fresher.then(
          (snapshot) =>
              snapshot ?? _ensure(householdId, includeNames: includeNames),
        );
      }
      if (!includeNames) {
        if (_inFlight['$householdId false true'] case final named?) {
          return named.then(
            (snapshot) => snapshot ?? _ensure(householdId, includeNames: false),
          );
        }
      }
    }
    final generation = _generation;
    final flight = '$householdId $fresh $includeNames';
    return _inFlight[flight] ??= _read(householdId, includeNames: includeNames)
        .whenComplete(() {
          if (generation != _generation) return;
          // A block body: returning the removed future would make it wait on
          // itself.
          _inFlight.remove(flight);
        });
  }

  Future<HouseholdChoiceSnapshot?> _read(
    String householdId, {
    required bool includeNames,
  }) async {
    final generation = _generation;
    final started = ++_started;
    final links = _links();
    final dinerRepo = links.dinerProfiles();
    final shareRepo = links.allergenShares();
    if (dinerRepo == null || shareRepo == null) return null;
    try {
      final (diners, shares) = await (
        dinerRepo.getByHousehold(householdId),
        shareRepo.getByHousehold(householdId),
      ).wait;
      final userId = links.currentUserId();
      final named = !includeNames
          ? const <String>{}
          : {
              for (final s in shares)
                if (s.showsMemberName && s.userId != userId) s.userId,
            };
      // Display names cost a roster read, so only when a share names someone.
      final names = named.isEmpty
          ? const <String, String>{}
          : await (_namesFor ?? _rosterNames(links))(householdId);
      final at = clock.now();
      final snapshot = HouseholdChoiceSnapshot.of(
        diners: diners,
        shares: shares,
        userId: userId,
        names: names,
        readAt: at,
      );
      if (generation != _generation) return snapshot;
      final kept = _cache[householdId];
      if (kept != null &&
          kept.started > started &&
          (kept.hasNames || !includeNames)) {
        return kept.snapshot;
      }
      _cache[householdId] = (
        at: at,
        started: started,
        hasNames: includeNames,
        snapshot: snapshot,
      );
      return snapshot;
    } catch (e) {
      debugPrint('HouseholdChoiceSources: read failed: $e');
      return null;
    }
  }

  /// Account holders' display names from the household roster; empty when
  /// the roster cannot be read, so a named sharer reads "en i hushållet".
  static Future<Map<String, String>> Function(String householdId) _rosterNames(
    HouseholdLinks links,
  ) => (householdId) async {
    final roster = await links.roster()?.tryGetRoster(householdId);
    return {
      for (final m in roster ?? const <HouseholdRosterMember>[])
        if (m.isUser) m.memberId: m.displayName,
    };
  };
}
