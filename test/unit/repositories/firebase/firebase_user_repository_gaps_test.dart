/// Gap-filling tests for FirebaseUserRepository.
///
/// The existing FirebaseUserRepository tests cover permission validators.
/// This file targets the still-uncovered methods that fake_cloud_firestore
/// can reach:
/// - saveProfile (writes public_profiles + settings)
/// - fetchProfile (merges private settings for current user)
/// - fetchProfiles (whereIn batching)
/// - updateProfileStats / updateOnlineStatus
/// - updateFCMToken / updateNotificationSettings / clearFCMToken
/// - updateAllergenPreferences
/// - searchProfiles (indexed path + email path)
/// - isDisplayNameAvailable
/// - ensureBaseUserDocument
/// - deletePublicProfile / deleteUserRootDoc
library;

// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:butlery/models/profile_field.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show UserMetadata;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';
import 'package:butlery/repositories/firebase/startup_account_fields.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart'
    show AllergenListChangedException;

import '../../../infrastructure/mocks/production_mocks.dart';

class _SignedInUser extends FakeUser {
  _SignedInUser({required super.uid});
  @override
  UserMetadata get metadata => _SignInMetadata();
}

class _SignInMetadata extends Fake implements UserMetadata {
  @override
  DateTime get lastSignInTime => DateTime.utc(2026, 12, 30);
}

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _FakeSettingsDoc extends Fake
    implements DocumentReference<Map<String, dynamic>> {}

class _MockTransaction extends Mock implements Transaction {}

class _MockSnapshot extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

class _CachedMetadata extends Fake implements SnapshotMetadata {
  @override
  bool get isFromCache => true;
}

DocumentSnapshot<Map<String, dynamic>> _cachedSnapshot(
  Map<String, dynamic>? data,
) {
  final snapshot = _MockSnapshot();
  when(() => snapshot.id).thenReturn(_alice);
  when(() => snapshot.exists).thenReturn(data != null);
  when(snapshot.data).thenReturn(data);
  when(() => snapshot.metadata).thenReturn(_CachedMetadata());
  return snapshot;
}

Future<void> _noTransaction(Transaction transaction) async {}

const _alice = 'user-alice';
const _bob = 'user-bob';

FirebaseUserRepository _repo(
  FakeFirebaseFirestore firestore, {
  String authedUserId = _alice,
}) {
  final mockAuth = FakeAuthRepository();
  mockAuth.setAuthState(
    user: _SignedInUser(uid: authedUserId),
    userId: authedUserId,
    isAuthenticated: true,
  );
  return FirebaseUserRepository(
    firestore: firestore,
    authRepository: mockAuth,
  );
}

UserProfile _profile({
  String uid = _alice,
  String displayName = 'Alice',
  String email = 'alice@example.com',
  bool isSearchable = true,
  bool isHidden = false,
  bool allowEmailSearch = false,
}) {
  return UserProfile(
    uid: uid,
    displayName: displayName,
    email: email,
    isSearchable: isSearchable,
    isHidden: isHidden,
    allowEmailSearch: allowEmailSearch,
    joinedAt: DateTime.utc(2026, 1, 1),
    lastActiveAt: DateTime.utc(2026, 1, 1),
  );
}

Future<void> _seedProfile(
  FakeFirebaseFirestore firestore,
  UserProfile profile,
) async {
  final data = profile.toFirestore();
  data['displayNameLower'] = profile.displayName.toLowerCase();
  await firestore.collection('public_profiles').doc(profile.uid).set(data);
}

void main() {
  group('saveProfile', () {
    test('writes profile + settings docs', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await repo.saveProfile(_profile(), fields: ProfileField.all);

      final publicDoc = await firestore
          .collection('public_profiles')
          .doc(_alice)
          .get();
      expect(publicDoc.exists, isTrue);
      expect(publicDoc.data()?['displayNameLower'], 'alice');

      final settingsDoc = await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .get();
      expect(settingsDoc.exists, isTrue);
    });

    test('rejects when current user is not the profile owner', () async {
      final repo = _repo(FakeFirebaseFirestore(), authedUserId: _bob);

      expect(
        () => repo.saveProfile(_profile(), fields: ProfileField.all),
        throwsA(anything),
      );
    });
  });

  group('fetchProfile / fetchProfiles', () {
    test('fetchProfile returns null when missing', () async {
      final repo = _repo(FakeFirebaseFirestore());
      expect(await repo.fetchProfile('ghost'), isNull);
    });

    test('fetchProfile merges private settings for self', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await _seedProfile(firestore, _profile());
      await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .set({
            'fcmToken': 'tok-123',
            'preferredLocale': 'sv',
            'notificationsEnabled': false,
            'hasCompletedOnboarding': true,
          });

      final got = await repo.fetchProfile(_alice);
      expect(got, isNotNull);
      expect(got!.fcmToken, 'tok-123');
      expect(got.preferredLocale, 'sv');
      expect(got.notificationsEnabled, isFalse);
      expect(got.hasCompletedOnboarding, isTrue);
    });

    test('fetchProfile does NOT merge settings for another user', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, authedUserId: _alice);
      await _seedProfile(firestore, _profile(uid: _bob, displayName: 'Bob'));
      await firestore
          .collection('users')
          .doc(_bob)
          .collection('settings')
          .doc('preferences')
          .set({'fcmToken': 'bob-tok'});

      final got = await repo.fetchProfile(_bob);
      expect(got, isNotNull);
      // Alice fetching Bob's profile shouldn't see his fcmToken.
      expect(got!.fcmToken, isNull);
    });

    test(
      'BUT-1663: another member DECLARES allergens and they are still '
      'unreadable — an empty allergen set is never a declaration',
      () async {
        // The structural fact the whole household allergen rule rests on.
        // What this test pins is the CLIENT-side guard at
        // firebase_user_repository.dart (`currentUserId == userId`) — remove
        // it and Bob's peanut allergy merges in and this test fails.
        // FakeFirebaseFirestore enforces no security rules, so the server-side
        // half (`allow read: if isOwner(userId)`) is proven separately in
        // functions/src/__tests__/firestore-rules.test.ts. Both must hold: if
        // either stops holding, HouseholdService keeping the common-allergen
        // floor for other members becomes wrong rather than conservative.
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore, authedUserId: _alice);
        await _seedProfile(firestore, _profile(uid: _bob, displayName: 'Bob'));
        await firestore
            .collection('users')
            .doc(_bob)
            .collection('settings')
            .doc('preferences')
            .set({
              'allergenPreferences': const UserAllergenPreferences(
                trackedAllergens: {'jordnötter'},
                trackedDietary: {},
              ).toFirestore(),
            });

        final got = await repo.fetchProfile(_bob);

        expect(got, isNotNull);
        // Bob really did declare a peanut allergy. Alice cannot see it.
        expect(got!.allergenPreferences, isNull);
        // No merge was even attempted for another user, so provenance is
        // false: "we did not read this", which is the truthful answer and the
        // reason HouseholdService keeps the floor for other members.
        expect(got.settingsMerged, isFalse);
      },
    );

    test(
      'BUT-1663: reading your OWN declared allergens works, and does not set '
      'the settings-unavailable flag',
      () async {
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore, authedUserId: _alice);
        await _seedProfile(firestore, _profile());
        await firestore
            .collection('users')
            .doc(_alice)
            .collection('settings')
            .doc('preferences')
            .set({
              'allergenPreferences': const UserAllergenPreferences(
                trackedAllergens: {'ägg'},
                trackedDietary: {},
              ).withOwnConsent(DateTime.utc(2026, 12, 21)).toFirestore(),
            });

        final got = await repo.fetchProfile(_alice);

        expect(got!.allergenPreferences?.trackedAllergens, {'ägg'});
        expect(got.settingsMerged, isTrue);
      },
    );

    test('BUT-2569: your own list stored without a consent record reads as '
        'nothing tracked', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, authedUserId: _alice);
      await _seedProfile(firestore, _profile());
      await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .set({
            'allergenPreferences': {
              'trackedAllergens': ['ägg'],
              'trackedDietary': ['vegansk'],
              'showCoverage': false,
            },
          });

      final got = await repo.fetchProfile(_alice);

      // Read, so "nothing tracked" is not a failed merge.
      expect(got!.settingsMerged, isTrue);
      expect(got.allergenPreferences!.trackedAllergens, isEmpty);
      expect(got.allergenPreferences!.trackedDietary, isEmpty);
      expect(got.allergenPreferences!.showCoverage, isFalse);
    });

    test(
      'BUT-1663: a settings read that THROWS is flagged, not silently '
      'returned as "declared nothing"',
      () async {
        // The one branch that sets the flag. Without a test here, a refactor
        // moving the settings merge outside its try/catch would leave the flag
        // permanently false, and the household allergen union would go back to
        // reading a broken read as "she has no allergies" — with a green suite.
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore, authedUserId: _alice);
        await _seedProfile(firestore, _profile());
        await firestore
            .collection('users')
            .doc(_alice)
            .collection('settings')
            .doc('preferences')
            // A String where the merge casts to Map<String, dynamic> — throws
            // inside the try, which is the shape a real read failure takes.
            .set({'allergenPreferences': 'not-a-map'});

        final got = await repo.fetchProfile(_alice);

        expect(got, isNotNull);
        // Provenance NOT granted — nothing may read this null as a declaration.
        expect(got!.settingsMerged, isFalse);
        expect(got.allergenPreferences, isNull);
      },
    );

    test(
      'BUT-1663: a user who never opened the allergen screen reads back as '
      'no preferences with no failure flag',
      () async {
        // This is the ONE case that is a genuine declaration of "no
        // allergies" — the settings doc simply has nothing in it.
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore, authedUserId: _alice);
        await _seedProfile(firestore, _profile());

        final got = await repo.fetchProfile(_alice);

        expect(got!.allergenPreferences, isNull);
        // We looked and there was nothing there — that IS a declaration, and
        // the flag says so. This is the one null the household union may treat
        // as "no allergies".
        expect(got.settingsMerged, isTrue);
      },
    );

    test('fetchProfiles returns batched results', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await _seedProfile(firestore, _profile(uid: 'u1'));
      await _seedProfile(firestore, _profile(uid: 'u2'));
      await _seedProfile(firestore, _profile(uid: 'u3'));

      final profiles = await repo.fetchProfiles(['u1', 'u2', 'u3', 'nope']);
      expect(profiles.map((p) => p.uid).toSet(), {'u1', 'u2', 'u3'});
    });

    test('fetchProfiles empty list returns empty', () async {
      final repo = _repo(FakeFirebaseFirestore());
      expect(await repo.fetchProfiles([]), isEmpty);
    });
  });

  group('updateProfileStats / updateOnlineStatus', () {
    test('updateProfileStats writes friendsCount', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await _seedProfile(firestore, _profile());

      await repo.updateProfileStats(_alice, friendsCount: 5);

      final doc = await firestore
          .collection('public_profiles')
          .doc(_alice)
          .get();
      expect(doc.data()?['friendsCount'], 5);
    });

    test('updateProfileStats no-op when no args given', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await _seedProfile(firestore, _profile());

      // Should not throw; no update issued.
      await repo.updateProfileStats(_alice);
    });

    test('updateOnlineStatus flips isOnline + sets lastActiveAt', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await _seedProfile(firestore, _profile());

      await repo.updateOnlineStatus(_alice, true);
      final doc = await firestore
          .collection('public_profiles')
          .doc(_alice)
          .get();
      expect(doc.data()?['isOnline'], isTrue);
      expect(doc.data()?['lastActiveAt'], isNotNull);
    });

    test('updateOnlineStatus rejects for another user', () async {
      final repo = _repo(FakeFirebaseFirestore(), authedUserId: _bob);

      expect(
        () => repo.updateOnlineStatus(_alice, true),
        throwsA(anything),
      );
    });
  });

  group('FCM token + notification settings + allergen prefs', () {
    test('updateFCMToken writes settings doc', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await repo.updateFCMToken(_alice, 'tok-xyz');

      final s = await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .get();
      expect(s.data()?['fcmToken'], 'tok-xyz');
    });

    test('updateNotificationSettings writes boolean', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await repo.updateNotificationSettings(_alice, false);
      final s = await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .get();
      expect(s.data()?['notificationsEnabled'], isFalse);
    });

    test(
      'updatePreferredLocale stores the language the server reads',
      () async {
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore);

        await repo.updatePreferredLocale(_alice, 'en');
        final s = await firestore
            .collection('users')
            .doc(_alice)
            .collection('settings')
            .doc('preferences')
            .get();
        expect(s.data()?['preferredLocale'], 'en');
      },
    );

    test('clearFCMToken sets fcmToken to null', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      // Pre-set a token.
      await repo.updateFCMToken(_alice, 'old');

      await repo.clearFCMToken(_alice);
      final s = await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .get();
      expect(s.data()?['fcmToken'], isNull);
    });

    test('updateAllergenPreferences writes preferences map', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      final prefs = const UserAllergenPreferences(
        trackedAllergens: {'gluten'},
        trackedDietary: {'vegansk'},
      ).withOwnConsent(DateTime.utc(2026, 12, 21));
      await repo.updateAllergenPreferences(
        _alice,
        prefs,
        replaces: UserAllergenPreferences.none,
      );

      final s = await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .get();
      expect(s.data()?['allergenPreferences'], isNotNull);
    });

    test('BUT-2569: a list without a consent record is refused and nothing is '
        'written', () async {
      final firestore = FakeFirebaseFirestore();

      await expectLater(
        _repo(firestore).updateAllergenPreferences(
          _alice,
          const UserAllergenPreferences(
            trackedAllergens: {'gluten'},
            trackedDietary: {},
          ),
          replaces: UserAllergenPreferences.none,
        ),
        throwsA(isA<SecurityViolationException>()),
      );

      final settings = await firestore
          .collection('users')
          .doc(_alice)
          .collection('settings')
          .doc('preferences')
          .get();
      expect(settings.exists, isFalse);
    });

    test('BUT-2569: a withdrawal clears the stored consent record, not only '
        'the list', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final given = const UserAllergenPreferences(
        trackedAllergens: {'gluten'},
        trackedDietary: {'vegansk'},
      ).withOwnConsent(DateTime.utc(2026, 12, 21));
      await repo.updateAllergenPreferences(
        _alice,
        given,
        replaces: UserAllergenPreferences.none,
      );

      await repo.updateAllergenPreferences(
        _alice,
        given.withoutChoices(),
        replaces: null,
      );

      final stored =
          (await firestore
                      .collection('users')
                      .doc(_alice)
                      .collection('settings')
                      .doc('preferences')
                      .get())
                  .data()!['allergenPreferences']
              as Map<String, dynamic>;
      expect(stored['trackedAllergens'], isEmpty);
      expect(stored['trackedDietary'], isEmpty);
      expect(stored['consentVersion'], isNull);
      expect(stored['consentGrantedAt'], isNull);
    });

    group('carries the member\'s own shares in the same write (BUT-2267)', () {
      HouseholdAllergenShare share({
        String userId = _alice,
        bool consent = true,
      }) => HouseholdAllergenShare(
        householdId: 'hh-1',
        userId: userId,
        trackedAllergens: const {'jordnötter'},
        trackedDietary: const {},
        includeUnknownInMenu: true,
        consentGranted: consent,
        consentVersion: HouseholdAllergenShare.currentConsentVersion,
        consentGrantedAt: DateTime.utc(2026, 8, 12),
        updatedAt: DateTime.utc(2026, 10, 6),
      );
      // Consented, so a refusal below comes from the share guard and not from
      // the list's own consent check.
      final prefs = const UserAllergenPreferences(
        trackedAllergens: {'jordnötter'},
        trackedDietary: {},
      ).withOwnConsent(DateTime.utc(2026, 8, 12));
      Future<Map<String, dynamic>?> settingsOf(
        FakeFirebaseFirestore fs,
      ) async =>
          (await fs
                  .collection('users')
                  .doc(_alice)
                  .collection('settings')
                  .doc('preferences')
                  .get())
              .data();

      test('the share is overwritten with the new list', () async {
        final firestore = FakeFirebaseFirestore();
        await firestore
            .collection('household_allergen_shares')
            .doc(share().id)
            .set({
              ...share().toFirestore(),
              'trackedAllergens': ['jordnötter', 'ägg'],
            });

        await _repo(
          firestore,
        ).updateAllergenPreferences(
          _alice,
          prefs,
          replaces: UserAllergenPreferences.none,
          sharedCopies: [share()],
        );

        final stored = await firestore
            .collection('household_allergen_shares')
            .doc(share().id)
            .get();
        expect(
          HouseholdAllergenShare.fromMap(
            stored.id,
            stored.data()!,
          ).trackedAllergens,
          {'jordnötter'},
        );
        expect(await settingsOf(firestore), isNotNull);
      });

      test('a stored "no allergies" is cleared by a save that adds an '
          'allergen (BUT-2606)', () async {
        final firestore = FakeFirebaseFirestore();
        final doc = firestore
            .collection('household_allergen_shares')
            .doc(share().id);
        await doc.set({
          ...share().toFirestore(),
          'trackedAllergens': <String>[],
          'noAllergies': true,
        });

        await _repo(firestore).updateAllergenPreferences(
          _alice,
          prefs,
          replaces: UserAllergenPreferences.none,
          sharedCopies: [share()],
        );

        final stored = (await doc.get()).data()!;
        expect(stored['trackedAllergens'], ['jordnötter']);
        expect(stored['noAllergies'], isFalse);
      });

      test('a share revoked before the write is not re-created', () async {
        final firestore = FakeFirebaseFirestore();
        final refusals = <Object>[];
        final done = Completer<void>();

        // The fake's transaction does not await its writes, so the refusal of
        // an update on a missing document arrives in the zone, not the future.
        runZonedGuarded(() async {
          await _repo(firestore).updateAllergenPreferences(
            _alice,
            prefs,
            replaces: UserAllergenPreferences.none,
            sharedCopies: [share()],
          );
          await pumpEventQueue();
          done.complete();
        }, (error, _) => refusals.add(error));
        await done.future;

        expect(refusals.single.toString(), contains('not-found'));
        final stored = await firestore
            .collection('household_allergen_shares')
            .doc(share().id)
            .get();
        expect(stored.exists, isFalse);
      });

      test(
        'a share about someone else is refused and nothing is written',
        () async {
          final firestore = FakeFirebaseFirestore();

          await expectLater(
            _repo(firestore).updateAllergenPreferences(
              _alice,
              prefs,
              replaces: UserAllergenPreferences.none,
              sharedCopies: [share(userId: _bob)],
            ),
            throwsA(isA<SecurityViolationException>()),
          );
          expect(await settingsOf(firestore), isNull);
        },
      );

      test(
        'a share without consent is refused and nothing is written',
        () async {
          final firestore = FakeFirebaseFirestore();

          await expectLater(
            _repo(firestore).updateAllergenPreferences(
              _alice,
              prefs,
              replaces: UserAllergenPreferences.none,
              sharedCopies: [share(consent: false)],
            ),
            throwsA(isA<SecurityViolationException>()),
          );
          expect(await settingsOf(firestore), isNull);
          final shares = await firestore
              .collection('household_allergen_shares')
              .get();
          expect(shares.docs, isEmpty);
        },
      );
    });
  });

  group('the consent on the server decides a save (BUT-2569)', () {
    final given = DateTime.utc(2026, 12, 1, 8);
    final consented = const UserAllergenPreferences(
      trackedAllergens: {'gluten'},
      trackedDietary: {},
    ).withOwnConsent(given);

    late FakeFirebaseFirestore firestore;
    late FirebaseUserRepository repo;

    setUp(() {
      firestore = FakeFirebaseFirestore();
      repo = _repo(firestore);
    });

    DocumentReference<Map<String, dynamic>> settingsDoc() => firestore
        .collection('users')
        .doc(_alice)
        .collection('settings')
        .doc('preferences');

    Future<void> seed(UserAllergenPreferences list) =>
        settingsDoc().set({'allergenPreferences': list.toOwnSettings()});

    Future<Object?> storedList() async =>
        (await settingsDoc().get()).data()!['allergenPreferences'];

    test('withdrawn elsewhere: an old copy under the old consent is refused '
        'and nothing is written', () async {
      await seed(consented.withoutChoices());
      final before = await storedList();

      await expectLater(
        repo.updateAllergenPreferences(
          _alice,
          consented.copyWith(trackedAllergens: {'gluten', 'ägg'}),
          replaces: consented,
        ),
        throwsA(
          isA<AllergenListChangedException>().having(
            (e) => e.stored.hasAnyPreferences,
            'stored',
            isFalse,
          ),
        ),
      );

      expect(await storedList(), before);
    });

    test('consented elsewhere: an old copy without consent is refused and '
        'neither the list nor the share changes', () async {
      final share = HouseholdAllergenShare(
        householdId: 'hh-1',
        userId: _alice,
        trackedAllergens: const {'gluten'},
        trackedDietary: const {},
        includeUnknownInMenu: true,
        consentGranted: true,
        consentVersion: HouseholdAllergenShare.currentConsentVersion,
        consentGrantedAt: given,
        updatedAt: given,
      );
      final shareDoc = firestore
          .collection('household_allergen_shares')
          .doc(share.id);
      await shareDoc.set(share.toFirestore());
      await seed(consented);
      final before = await storedList();

      await expectLater(
        repo.updateAllergenPreferences(
          _alice,
          UserAllergenPreferences.none,
          replaces: UserAllergenPreferences.none,
          sharedCopies: [share.copyWith(trackedAllergens: const {})],
        ),
        throwsA(
          isA<AllergenListChangedException>().having(
            (e) => e.stored,
            'stored',
            consented,
          ),
        ),
      );

      expect(await storedList(), before);
      expect((await shareDoc.get()).data()!['trackedAllergens'], ['gluten']);
    });

    test('an allergy added elsewhere under the same consent is not dropped by '
        'an old copy', () async {
      await seed(consented.trackAllergen('fisk'));
      final before = await storedList();

      await expectLater(
        repo.updateAllergenPreferences(
          _alice,
          consented.trackAllergen('nötter'),
          replaces: consented,
        ),
        throwsA(
          isA<AllergenListChangedException>().having(
            (e) => e.stored.trackedAllergens,
            'stored',
            {'gluten', 'fisk'},
          ),
        ),
      );

      expect(await storedList(), before);
    });

    test('a diet added elsewhere under the same consent is not dropped by an '
        'old copy', () async {
      await seed(consented.trackDietary('graviditetssäker'));
      final before = await storedList();

      await expectLater(
        repo.updateAllergenPreferences(
          _alice,
          consented.trackAllergen('nötter'),
          replaces: consented,
        ),
        throwsA(isA<AllergenListChangedException>()),
      );

      expect(await storedList(), before);
    });

    test(
      'a display switch changed elsewhere does not refuse an allergy',
      () async {
        await seed(consented.copyWith(showCoverage: !consented.showCoverage));

        await repo.updateAllergenPreferences(
          _alice,
          consented.trackAllergen('nötter'),
          replaces: consented,
        );

        final stored = await storedList() as Map<String, dynamic>;
        expect(
          stored['trackedAllergens'],
          unorderedEquals(['gluten', 'nötter']),
        );
      },
    );

    test('a repeat of a save that landed is not refused', () async {
      final after = consented.trackAllergen('nötter');
      await seed(after);
      await repo.updateAllergenPreferences(_alice, after, replaces: consented);
      final stored = await storedList() as Map<String, dynamic>;
      expect(stored['trackedAllergens'], unorderedEquals(['gluten', 'nötter']));
    });

    test('two saves in a row under a first consent both land', () async {
      await repo.updateAllergenPreferences(
        _alice,
        consented,
        replaces: UserAllergenPreferences.none,
      );
      await repo.updateAllergenPreferences(
        _alice,
        consented.copyWith(trackedAllergens: {'gluten', 'ägg'}),
        replaces: consented,
      );

      final stored = await storedList() as Map<String, dynamic>;
      expect(stored['trackedAllergens'], unorderedEquals(['gluten', 'ägg']));
    });

    test('a withdrawal overwrites whatever consent is stored', () async {
      await seed(consented);

      await repo.updateAllergenPreferences(
        _alice,
        UserAllergenPreferences.none,
        replaces: null,
      );

      final stored = await storedList() as Map<String, dynamic>;
      expect(stored['trackedAllergens'], isEmpty);
      expect(stored['consentVersion'], isNull);
    });
  });

  // The fake's transaction drops SetOptions and overwrites the document, so
  // only the arguments show what a merge write on the server would keep.
  test('BUT-2569: a withdrawal merges explicit nulls over the stored consent '
      'record', () async {
    registerFallbackValue(_FakeSettingsDoc());
    registerFallbackValue(SetOptions(merge: true));
    registerFallbackValue(<String, dynamic>{});
    registerFallbackValue(_noTransaction);
    registerFallbackValue(Duration.zero);
    final firestore = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final transaction = _MockTransaction();
    when(() => firestore.collection(any())).thenReturn(collection);
    when(() => collection.doc(any())).thenReturn(doc);
    when(() => doc.collection(any())).thenReturn(collection);
    when(
      () => transaction.set<Map<String, dynamic>>(any(), any(), any()),
    ).thenReturn(transaction);
    when(
      () => firestore.runTransaction<void>(
        any(),
        timeout: any(named: 'timeout'),
        maxAttempts: any(named: 'maxAttempts'),
      ),
    ).thenAnswer(
      (i) => (i.positionalArguments.first as TransactionHandler<void>)(
        transaction,
      ),
    );
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _alice),
        userId: _alice,
        isAuthenticated: true,
      );

    await FirebaseUserRepository(
      firestore: firestore,
      authRepository: auth,
    ).updateAllergenPreferences(
      _alice,
      UserAllergenPreferences.none,
      replaces: null,
    );

    final captured = verify(
      () => transaction.set<Map<String, dynamic>>(
        any(),
        captureAny(),
        captureAny(),
      ),
    ).captured;
    final map =
        (captured[0] as Map<String, dynamic>)['allergenPreferences']
            as Map<String, dynamic>;
    expect(map.containsKey('consentVersion'), isTrue);
    expect(map.containsKey('consentGrantedAt'), isTrue);
    expect(map['consentVersion'], isNull);
    expect(map['consentGrantedAt'], isNull);
    expect((captured[1] as SetOptions).merge, isTrue);
  });

  group('logOwnAllergenConsent (BUT-2569)', () {
    for (final (granted, operation) in [
      (true, 'consent_granted'),
      (false, 'consent_revoked'),
    ]) {
      test(
        'writes one $operation row naming the version and no allergens',
        () async {
          final firestore = FakeFirebaseFirestore();
          final auth = FakeAuthRepository()
            ..setAuthState(
              user: FakeUser(uid: _alice),
              userId: _alice,
              isAuthenticated: true,
            );
          final repo = FirebaseUserRepository(
            firestore: firestore,
            authRepository: auth,
            consentAudit: FirebaseAuditRepository(firestore),
          );

          await repo.logOwnAllergenConsent(
            _alice,
            granted: granted,
            version: 'v1',
          );

          final row = (await firestore.collection('audit_logs').get())
              .docs
              .single
              .data();
          expect(row['userId'], _alice);
          expect(row['operation'], operation);
          expect(row['resourceType'], 'own_allergen_preferences');
          expect(row['resourceId'], _alice);
          // The whole metadata map: an allergen has nowhere else to ride along.
          expect(row['metadata'], {'consentVersion': 'v1'});
        },
      );
    }
  });

  group('searchProfiles', () {
    test('indexed search finds match on displayNameLower prefix', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, authedUserId: 'me');
      await _seedProfile(firestore, _profile(uid: 'u1', displayName: 'Anna'));
      await _seedProfile(firestore, _profile(uid: 'u2', displayName: 'Anders'));
      await _seedProfile(firestore, _profile(uid: 'u3', displayName: 'Bertil'));

      final results = await repo.searchProfiles('an');
      expect(results.map((p) => p.uid).toSet(), {'u1', 'u2'});
    });

    test('searchProfiles filters out current user from results', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, authedUserId: 'u1');
      await _seedProfile(firestore, _profile(uid: 'u1', displayName: 'Anna'));
      await _seedProfile(firestore, _profile(uid: 'u2', displayName: 'Anders'));

      final results = await repo.searchProfiles('an');
      expect(results.map((p) => p.uid), ['u2']);
    });

    test('searchProfiles returns empty for empty query', () async {
      final repo = _repo(FakeFirebaseFirestore());
      expect(await repo.searchProfiles(''), isEmpty);
      expect(await repo.searchProfiles('   '), isEmpty);
    });
  });

  group('isDisplayNameAvailable', () {
    test('true when no profile has that name', () async {
      final repo = _repo(FakeFirebaseFirestore());
      expect(await repo.isDisplayNameAvailable('NewName'), isTrue);
    });

    test('false when someone else has that name', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, authedUserId: _bob);
      await _seedProfile(firestore, _profile(uid: _alice));

      expect(await repo.isDisplayNameAvailable('Alice'), isFalse);
    });

    test('true when only the current user has that name', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, authedUserId: _alice);
      await _seedProfile(firestore, _profile(uid: _alice));

      expect(await repo.isDisplayNameAvailable('Alice'), isTrue);
    });
  });

  group('fetchProfile without a connection (BUT-2817)', () {
    late _MockDoc profileDoc;
    late _MockDoc settingsDoc;
    late FirebaseUserRepository repo;

    setUpAll(() => registerFallbackValue(const GetOptions()));

    setUp(() {
      final firestore = _MockFirestore();
      final profiles = _MockCollection();
      final users = _MockCollection();
      final settings = _MockCollection();
      final userDoc = _MockDoc();
      profileDoc = _MockDoc();
      settingsDoc = _MockDoc();
      when(() => firestore.collection('public_profiles')).thenReturn(profiles);
      when(() => profiles.doc(_alice)).thenReturn(profileDoc);
      when(() => firestore.collection('users')).thenReturn(users);
      when(() => users.doc(_alice)).thenReturn(userDoc);
      when(() => userDoc.collection('settings')).thenReturn(settings);
      when(() => settings.doc('preferences')).thenReturn(settingsDoc);
      repo = FirebaseUserRepository(
        firestore: firestore,
        authRepository: FakeAuthRepository()
          ..setAuthState(
            user: FakeUser(uid: _alice),
            userId: _alice,
            isAuthenticated: true,
          ),
      );
    });

    Future<UserProfile?> fetchWith(Map<String, dynamic>? settings) {
      final profile = _cachedSnapshot(_profile().toFirestore());
      final stored = _cachedSnapshot(settings);
      when(() => profileDoc.get(any())).thenAnswer((_) async => profile);
      when(() => settingsDoc.get(any())).thenAnswer((_) async => stored);
      when(() => settingsDoc.get()).thenAnswer((_) async => stored);
      return repo.fetchProfile(_alice);
    }

    test('a cached copy holding only a later change is not read as "no '
        'allergies"', () async {
      final got = await fetchWith({'useHouseholdAllergens': false});

      expect(got?.displayName, 'Alice');
      expect(got?.settingsMerged, isFalse);
    });

    test('a cached absence of the settings is not read as "no '
        'allergies"', () async {
      final got = await fetchWith(null);

      expect(got?.displayName, 'Alice');
      expect(got?.settingsMerged, isFalse);
    });

    test('a whole cached copy gives the stored allergies', () async {
      final got = await fetchWith({
        'hasCompletedOnboarding': true,
        'isMinor': false,
        'allergenPreferences': const UserAllergenPreferences(
          trackedAllergens: {'gluten'},
          trackedDietary: {},
        ).withOwnConsent(DateTime.utc(2026)).toOwnSettings(),
      });

      expect(got?.settingsMerged, isTrue);
      expect(got?.allergenPreferences?.trackedAllergens, {'gluten'});
    });

    test('a whole cached copy without allergies is still an answer', () async {
      for (final whole in [
        {'hasCompletedOnboarding': true, 'isMinor': false},
        {'hasCompletedOnboarding': true, 'allergenPreferences': null},
      ]) {
        final got = await fetchWith(whole);
        expect(got?.settingsMerged, isTrue, reason: '$whole');
        expect(got?.hasCompletedOnboarding, isTrue, reason: '$whole');
      }
    });

    test('a remembered absence is a failed read, not a missing profile, so '
        'nothing is created over the stored one', () async {
      final absent = _cachedSnapshot(null);
      when(() => profileDoc.get(any())).thenAnswer((i) async {
        final options = i.positionalArguments.first as GetOptions;
        if (options.source == Source.cache) return absent;
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
        );
      });

      await expectLater(
        repo.fetchProfile(_alice),
        throwsA(isA<FirebaseException>()),
      );
    });
  });

  group('ensureBaseUserDocument', () {
    test('creates users/{uid} with merge=true', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      await repo.ensureBaseUserDocument(_alice);
      final doc = await firestore.collection('users').doc(_alice).get();
      expect(doc.exists, isTrue);
      expect(doc.data()?['uid'], _alice);
      expect(doc.data()?['initialized'], isTrue);
    });
  });

  group('GDPR cascade deletes', () {
    test('deletePublicProfile deletes the doc when caller owns it', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await _seedProfile(firestore, _profile());

      expect(await repo.deletePublicProfile(_alice), isTrue);
      expect(
        (await firestore.collection('public_profiles').doc(_alice).get())
            .exists,
        isFalse,
      );
    });

    test('deletePublicProfile rejects when caller is not owner', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore, authedUserId: _bob);
      await _seedProfile(firestore, _profile());

      expect(
        () => repo.deletePublicProfile(_alice),
        throwsA(anything),
      );
    });

    test('deleteUserRootDoc removes users/{uid}', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await firestore.collection('users').doc(_alice).set({'uid': _alice});

      expect(await repo.deleteUserRootDoc(_alice), isTrue);
      expect(
        (await firestore.collection('users').doc(_alice).get()).exists,
        isFalse,
      );
    });
  });

  group('setShowNameOnSharedDishes (BUT-2221)', () {
    Future<Map<String, dynamic>?> publicDoc(
      FakeFirebaseFirestore firestore,
      String uid,
    ) async =>
        (await firestore.collection('public_profiles').doc(uid).get()).data();

    test('writes the flag and a change time on the public profile', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedProfile(firestore, _profile());

      await _repo(firestore).setShowNameOnSharedDishes(_alice, true);

      final data = await publicDoc(firestore, _alice);
      expect(data!['showNameOnSharedDishes'], isTrue);
      expect(data.containsKey('showNameOnSharedDishesChangedAt'), isTrue);
      expect(data['showNameOnSharedDishesChangedAt'], isNotNull);
    });

    test(
      'turning it off writes false and keeps the rest of the profile',
      () async {
        final firestore = FakeFirebaseFirestore();
        await _seedProfile(firestore, _profile());
        final repo = _repo(firestore);
        await repo.setShowNameOnSharedDishes(_alice, true);

        await repo.setShowNameOnSharedDishes(_alice, false);

        final data = await publicDoc(firestore, _alice);
        expect(data!['showNameOnSharedDishes'], isFalse);
        expect(data['displayName'], 'Alice');
      },
    );

    test('another user\'s uid is refused and nothing is written', () async {
      final firestore = FakeFirebaseFirestore();
      await _seedProfile(firestore, _profile(uid: _bob, displayName: 'Bob'));

      await expectLater(
        _repo(firestore).setShowNameOnSharedDishes(_bob, true),
        throwsA(isA<PermissionDeniedException>()),
      );

      final data = await publicDoc(firestore, _bob);
      expect(data!.containsKey('showNameOnSharedDishes'), isFalse);
      expect(data.containsKey('showNameOnSharedDishesChangedAt'), isFalse);
    });
  });
  group('fetchSessionsRevokedAt (BUT-2481)', () {
    test('only the same sign-in reuses the notice for winback', () async {
      final store = FakeFirebaseFirestore();
      final ref = store.collection('users').doc(_alice);
      await ref.set({'lastWinBackVariant': 'before'});
      final repo = _repo(store);
      await repo.fetchSessionsRevokedAt(_alice);
      await ref.update({'lastWinBackVariant': 'after'});
      Future<String?> read(DateTime signIn) async {
        final fields = await StartupAccountFields.read(
          firestore: store,
          userId: _alice,
          lastSignIn: signIn,
          reader: AccountReader.winback,
          load: () async => (await ref.get()).data(),
        );
        return fields['lastWinBackVariant'] as String?;
      }

      expect(await read(_SignInMetadata().lastSignInTime), 'before');
      await repo.fetchSessionsRevokedAt(_alice);
      await ref.update({'lastWinBackVariant': 'new session'});
      expect(await read(DateTime.utc(2026, 12, 31)), 'new session');
    });

    test('reads the server stamp from users/{uid}', () async {
      final firestore = FakeFirebaseFirestore();
      final at = DateTime.utc(2026, 11, 7, 12);
      await firestore.collection('users').doc(_alice).set({
        'sessionsRevokedAt': Timestamp.fromDate(at),
      });

      final read = await _repo(firestore).fetchSessionsRevokedAt(_alice);
      expect(read!.isAtSameMomentAs(at), isTrue);
    });

    test('is null when the account never pressed the button', () async {
      final firestore = FakeFirebaseFirestore();
      await firestore.collection('users').doc(_alice).set({'uid': _alice});

      expect(await _repo(firestore).fetchSessionsRevokedAt(_alice), isNull);
    });

    test("another user's uid is refused", () async {
      final firestore = FakeFirebaseFirestore();

      await expectLater(
        _repo(firestore).fetchSessionsRevokedAt(_bob),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });
}
