/// BUT-2561 del 5c: every pick of the person's active household in the two
/// household repositories takes "Mitt hem" first, through the
/// `homeHouseholdFor` each is built with. One test per place that picks:
/// `getActiveForUser`, `shareStanding` and `householdWeekOwner`.
///
/// The person is in two linked households of two: their own group's, which
/// the ranking picks, and one they joined, which is their home. A closure
/// answering null leaves the ranking's pick.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';

import '../../infrastructure/mocks/production_mocks.dart';

const _me = 'user-me';
const _partner = 'user-partner';
const _other = 'user-other';
const _ranked = 'hh-own';
const _home = 'hh-joined';

Household _household(
  String id, {
  required String owner,
  required String with_,
}) {
  final at = DateTime.utc(2026, 1, 1);
  return Household(
    id: id,
    name: id,
    members: [
      for (final uid in [owner, with_])
        HouseholdMember(
          userId: uid,
          permission: SharedListPermission.edit,
          addedAt: at,
        ),
    ],
    createdBy: owner,
    createdAt: at,
    updatedAt: at,
    sourceGroupId: 'group-of-$owner',
    sourceGroupOwnerId: owner,
  );
}

Future<FakeFirebaseFirestore> _seeded() async {
  final fs = FakeFirebaseFirestore();
  final households = fs.collection(FirestoreCollections.households);
  // Linked to the person's own group: the ranking's first choice.
  await households
      .doc(_ranked)
      .set(_household(_ranked, owner: _me, with_: _partner).toFirestore());
  // Linked to a group they joined; only the home makes it win. Its week has
  // started and the person's pantry is merged into it, so the answers below
  // show which household's document was read.
  await households.doc(_home).set({
    ..._household(_home, owner: _other, with_: _me).toFirestore(),
    'householdWeekStartedAt': Timestamp.fromDate(DateTime.utc(2026, 2, 1)),
    'pantryMergedBy': {_me: Timestamp.fromDate(DateTime.utc(2026, 2, 2))},
  });
  return fs;
}

FakeAuthRepository _auth() => FakeAuthRepository()
  ..setAuthState(
    user: FakeUser(uid: _me),
    userId: _me,
    isAuthenticated: true,
  );

void main() {
  late FakeFirebaseFirestore fs;
  late List<String> asked;

  setUp(() async {
    fs = await _seeded();
    asked = [];
  });

  HomeHouseholdLookup answering(String? home) => (userId) {
    asked.add(userId);
    return home;
  };

  FirebaseHouseholdRepository households(String? home) =>
      FirebaseHouseholdRepository(
        firestore: fs,
        authRepository: _auth(),
        homeHouseholdFor: answering(home),
      );

  FirebaseHouseholdWeekPlanRepository weeks(String? home) =>
      FirebaseHouseholdWeekPlanRepository(
        firestore: fs,
        authRepository: _auth(),
        homeHouseholdFor: answering(home),
      );

  group('getActiveForUser', () {
    test('picks the home over the ranking', () async {
      final active = await households(_home).getActiveForUser(_me);
      expect(active?.id, _home);
      expect(asked, [_me]);
    });

    test('with no home the ranking decides', () async {
      expect((await households(null).getActiveForUser(_me))?.id, _ranked);
    });

    test('a home the person is not a member of is no choice', () async {
      expect(
        (await households('hh-elsewhere').getActiveForUser(_me))?.id,
        _ranked,
      );
    });
  });

  group('shareStanding', () {
    test('stands in the home, read from its own document', () async {
      final standing = await households(_home).shareStanding(_me);
      expect(standing?.householdId, _home);
      expect(standing?.shared, isTrue);
      expect(standing?.pantryMerged, isTrue);
      expect(asked, [_me]);
    });

    test('with no home the ranking decides', () async {
      final standing = await households(null).shareStanding(_me);
      expect(standing?.householdId, _ranked);
      expect(standing?.pantryMerged, isFalse);
    });
  });

  group('householdWeekOwner', () {
    test('the week is the home household\'s', () async {
      final owner = await weeks(_home).householdWeekOwner(_me);
      expect(owner, (householdId: _home, started: true));
      expect(asked, [_me]);
    });

    test('with no home the ranking decides', () async {
      final owner = await weeks(null).householdWeekOwner(_me);
      expect(owner, (householdId: _ranked, started: false));
    });
  });
}
