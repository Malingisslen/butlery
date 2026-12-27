// BUT-2569: saving and withdrawing the user's own allergy list. An unread
// profile writes nothing, a withdrawal takes the household shares first, and
// the consent evidence is logged when the record appears or goes.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_household_allergen_share_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/family/own_allergen_share_mirror.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/own_allergen_list_base.dart';
import 'package:butlery/services/user_service/own_allergen_settings_writer.dart';
import 'package:butlery/services/user_service/own_profile_port.dart';
import 'package:butlery/viewmodels/allergen_preferences_viewmodel.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _MockRepository extends Mock implements UserRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

/// The own-list half of [UserService], over the writer under test.
class _Users extends Mock implements UserService {
  _Users(this._profile, this._writer);

  final UserProfile? Function() _profile;
  final OwnAllergenSettingsWriter Function() _writer;

  final _listeners = <VoidCallback>{};

  void changed() {
    for (final listener in [..._listeners]) {
      listener();
    }
  }

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  @override
  UserProfile? get currentUserProfile => _profile();

  @override
  Future<bool> updateAllergenPreferences(
    UserAllergenPreferences preferences, {
    required OwnAllergenListBase builtOn,
  }) => _writer().update(preferences, builtOn: builtOn);

  @override
  Future<bool> withdrawAllergenConsent() => _writer().withdraw();
}

/// The real repository, with the connection lost after the first delete.
class _SecondDeleteFails extends FirebaseHouseholdAllergenShareRepository {
  _SecondDeleteFails({
    required super.householdRepository,
    required super.firestore,
    required super.authRepository,
  });

  var _deletes = 0;

  @override
  Future<void> delete(String id) => ++_deletes == 2
      ? Future<void>.error(StateError('offline'))
      : super.delete(id);
}

const _me = 'me';
final _givenAt = DateTime.utc(2026, 10, 1);
final _stored = const UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {'vegansk'},
  showCoverage: false,
).withOwnConsent(_givenAt);

void main() {
  late _MockRepository repository;
  late _MockShares shares;
  late String signedIn;
  late UserProfile? profile;
  late List<String> errors;
  late OwnAllergenSettingsWriter writer;
  late VoidCallback profileChanged;

  UserProfile profileWith(
    UserAllergenPreferences? preferences, {
    bool settingsMerged = true,
    String uid = _me,
  }) => UserProfile(
    uid: uid,
    displayName: 'Test',
    email: 'test@example.com',
    joinedAt: DateTime(2026),
    lastActiveAt: DateTime(2026),
    allergenPreferences: preferences,
    settingsMerged: settingsMerged,
  );

  OwnAllergenSettingsWriter writerFor(
    HouseholdAllergenShareRepository? shareRepository,
  ) => OwnAllergenSettingsWriter(
    port: OwnProfilePort(
      userId: () => signedIn,
      readProfile: () => profile,
      writeProfile: (value) => profile = value,
      cacheProfile: (_, _) {},
      notifyListeners: () => profileChanged(),
      setError: errors.add,
      clearError: () {},
      setLoading: (_) {},
      hasError: () => errors.isNotEmpty,
      setTermsPending: (_) {},
    ),
    repository: repository,
    shareMirror: OwnAllergenShareMirror(
      HouseholdLinks(
        featureFlags: () => null,
        households: () => null,
        dinerProfiles: () => null,
        roster: () => null,
        householdService: () => null,
        allergenShares: () => shareRepository,
        currentUserId: () => _me,
      ),
    ),
  );

  Future<bool> save(
    UserAllergenPreferences list, {
    OwnAllergenListBase? builtOn,
  }) => writer.update(
    list,
    builtOn:
        builtOn ??
        OwnAllergenListBase(
          profile?.allergenPreferences ?? UserAllergenPreferences.none,
        ),
  );

  setUpAll(() => registerFallbackValue(UserAllergenPreferences.none));

  setUp(() {
    repository = _MockRepository();
    shares = _MockShares();
    signedIn = _me;
    profile = profileWith(_stored);
    errors = [];
    profileChanged = () {};
    when(
      () => repository.updateAllergenPreferences(
        any(),
        any(),
        replaces: any(named: 'replaces'),
        sharedCopies: any(named: 'sharedCopies'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repository.logOwnAllergenConsent(
        any(),
        granted: any(named: 'granted'),
        version: any(named: 'version'),
      ),
    ).thenAnswer((_) async {});
    when(shares.revokeAll).thenAnswer((_) async {});
    writer = writerFor(shares);
  });

  void verifyNothingWritten() {
    verifyNever(
      () => repository.updateAllergenPreferences(
        any(),
        any(),
        replaces: any(named: 'replaces'),
        sharedCopies: any(named: 'sharedCopies'),
      ),
    );
    verifyNever(shares.revokeAll);
    verifyNever(
      () => repository.logOwnAllergenConsent(
        any(),
        granted: any(named: 'granted'),
        version: any(named: 'version'),
      ),
    );
  }

  group('a profile whose settings were not read', () {
    setUp(() => profile = profileWith(null, settingsMerged: false));

    test('refuses a save and writes nothing', () async {
      expect(await save(_stored), isFalse);

      verifyNothingWritten();
      expect(errors, hasLength(1));
      expect(profile!.allergenPreferences, isNull);
    });

    test('refuses a withdrawal and keeps the household shares', () async {
      expect(await writer.withdraw(), isFalse);

      verifyNothingWritten();
    });
  });

  test("another account's profile is not written under this one", () async {
    profile = profileWith(_stored, uid: 'someone-else');

    expect(await save(_stored), isFalse);

    verifyNothingWritten();
  });

  group('withdraw', () {
    test('deletes the shares before it empties the list', () async {
      expect(await writer.withdraw(), isTrue);

      final written =
          verifyInOrder([
                () => shares.revokeAll(),
                () => repository.updateAllergenPreferences(
                  _me,
                  captureAny(),
                  replaces: null,
                ),
              ]).captured.expand((c) => c).single
              as UserAllergenPreferences;
      expect(written.trackedAllergens, isEmpty);
      expect(written.trackedDietary, isEmpty);
      expect(written.hasOwnConsent, isFalse);
      expect(written.showCoverage, isFalse);
      expect(profile!.allergenPreferences, written);
      verify(
        () => repository.logOwnAllergenConsent(
          _me,
          granted: false,
          version: UserAllergenPreferences.currentConsentVersion,
        ),
      ).called(1);
    });

    test('with no share repository to ask, nothing is withdrawn', () async {
      writer = writerFor(null);

      expect(await writer.withdraw(), isFalse);

      verifyNever(
        () => repository.updateAllergenPreferences(
          any(),
          any(),
          replaces: any(named: 'replaces'),
          sharedCopies: any(named: 'sharedCopies'),
        ),
      );
      verifyNever(
        () => repository.logOwnAllergenConsent(
          any(),
          granted: any(named: 'granted'),
          version: any(named: 'version'),
        ),
      );
      expect(profile!.allergenPreferences, _stored);
      expect(errors, hasLength(1));
    });

    test('a share that cannot be revoked leaves the list in place', () async {
      when(shares.revokeAll).thenThrow(StateError('offline'));

      expect(await writer.withdraw(), isFalse);

      verifyNever(
        () => repository.updateAllergenPreferences(
          any(),
          any(),
          replaces: any(named: 'replaces'),
          sharedCopies: any(named: 'sharedCopies'),
        ),
      );
      verifyNever(
        () => repository.logOwnAllergenConsent(
          any(),
          granted: any(named: 'granted'),
          version: any(named: 'version'),
        ),
      );
      expect(profile!.allergenPreferences, _stored);
      expect(errors, hasLength(1));
    });
  });

  test('a save hands the repository the list the edit was made from', () async {
    await save(_stored.copyWith(trackedAllergens: {'ägg'}));

    verify(
      () => repository.updateAllergenPreferences(
        _me,
        any(),
        replaces: _stored,
        sharedCopies: any(named: 'sharedCopies'),
      ),
    ).called(1);
  });

  test('a save refused because the consent changed elsewhere shows the stored '
      'list and reports the failure', () async {
    final elsewhere = UserAllergenPreferences.none;
    when(
      () => repository.updateAllergenPreferences(
        any(),
        any(),
        replaces: any(named: 'replaces'),
        sharedCopies: any(named: 'sharedCopies'),
      ),
    ).thenThrow(AllergenListChangedException(elsewhere));

    expect(
      await save(_stored.copyWith(trackedAllergens: {'ägg'})),
      isFalse,
    );

    expect(profile!.allergenPreferences, elsewhere);
    expect(errors, hasLength(1));
    verifyNever(
      () => repository.logOwnAllergenConsent(
        any(),
        granted: any(named: 'granted'),
        version: any(named: 'version'),
      ),
    );
  });

  group('two quick ticks', () {
    late UserAllergenPreferences server;

    void serverHolds(UserAllergenPreferences list) {
      server = list;
      when(
        () => repository.updateAllergenPreferences(
          any(),
          any(),
          replaces: any(named: 'replaces'),
          sharedCopies: any(named: 'sharedCopies'),
        ),
      ).thenAnswer((call) async {
        final replaces =
            call.namedArguments[#replaces] as UserAllergenPreferences?;
        if (replaces != null && !server.isSameListAs(replaces)) {
          throw AllergenListChangedException(server);
        }
        server = call.positionalArguments[1] as UserAllergenPreferences;
      });
    }

    test('both land, the second built on the first', () async {
      serverHolds(_stored);
      final page = OwnAllergenListBase(_stored);
      final one = _stored.trackAllergen('ägg');
      final two = one.trackAllergen('fisk');
      expect(
        await Future.wait([save(one, builtOn: page), save(two, builtOn: page)]),
        [
          true,
          true,
        ],
      );
      expect(server.trackedAllergens, {'gluten', 'ägg', 'fisk'});
    });

    test('one asked for while a withdrawal runs does not bring the list '
        'back', () async {
      serverHolds(_stored);
      expect(
        await Future.wait([
          writer.withdraw(),
          save(_stored.trackAllergen('ägg')),
        ]),
        [true, false],
      );
      expect(server.hasAnyPreferences, isFalse);
      expect(server.hasOwnConsent, isFalse);
      expect(profile!.allergenPreferences!.hasAnyPreferences, isFalse);
    });

    test('a list changed elsewhere refuses both, so neither drops what was '
        'added there', () async {
      final elsewhere = _stored.trackAllergen('nötter');
      serverHolds(elsewhere);
      final page = OwnAllergenListBase(_stored);
      final one = _stored.trackAllergen('ägg');
      final two = one.trackAllergen('fisk');
      expect(
        await Future.wait([save(one, builtOn: page), save(two, builtOn: page)]),
        [
          false,
          false,
        ],
      );
      expect(server, elsewhere);
      expect(profile!.allergenPreferences, elsewhere);
      expect(await save(elsewhere.trackAllergen('ägg')), isTrue);
      expect(server.trackedAllergens, {'gluten', 'nötter', 'ägg'});
    });

    group('a page left open while the list changes elsewhere in the app', () {
      late _Users users;

      AllergenPreferencesViewModel open() {
        final page = AllergenPreferencesViewModel(userService: users);
        addTearDown(page.dispose);
        return page;
      }

      setUp(() {
        serverHolds(_stored);
        users = _Users(() => profile, () => writer);
        profileChanged = users.changed;
      });

      test(
        'shows an allergy added there, and the next tick keeps it',
        () async {
          final page = open();
          final offer = open()..toggleAllergen('nötter');
          expect(await offer.save(), isTrue);
          expect(page.isAllergenTracked('nötter'), isTrue);

          page.toggleAllergen('ägg');
          expect(await page.save(), isTrue);
          expect(server.trackedAllergens, {'gluten', 'nötter', 'ägg'});
        },
      );

      test('a tick made before the change is refused, and the page then shows '
          'the stored list', () async {
        final page = open()..toggleAllergen('ägg');
        final offer = open()..toggleAllergen('nötter');
        expect(await offer.save(), isTrue);

        expect(await page.save(), isFalse);
        expect(server.trackedAllergens, {'gluten', 'nötter'});
        expect(page.trackedAllergens, {'gluten', 'nötter'});

        page.toggleAllergen('ägg');
        expect(await page.save(), isTrue);
        expect(server.trackedAllergens, {'gluten', 'nötter', 'ägg'});
      });

      test('a tick made before a withdrawal does not bring the list or the '
          'consent back', () async {
        final page = open()..toggleAllergen('ägg');
        expect(await users.withdrawAllergenConsent(), isTrue);

        expect(await page.save(), isFalse);
        expect(server.hasAnyPreferences, isFalse);
        expect(server.hasOwnConsent, isFalse);
        expect(page.trackedAllergens, isEmpty);
      });

      test('a profile read again under an unsaved tick does not make the old '
          'list pass', () async {
        final page = open()..toggleAllergen('ägg');
        server = _stored.trackAllergen('nötter');
        profile = profileWith(server);
        users.changed();

        expect(await page.save(), isFalse);
        expect(server.trackedAllergens, {'gluten', 'nötter'});
      });

      test('two quick ticks on one page both land', () async {
        final page = open()..toggleAllergen('ägg');
        final first = page.save();
        page.toggleAllergen('fisk');
        expect(await Future.wait([first, page.save()]), [true, true]);
        expect(server.trackedAllergens, {'gluten', 'ägg', 'fisk'});
      });
    });
  });

  test('an audit row that never completes does not hold up the save', () {
    fakeAsync((async) {
      profile = profileWith(null);
      final never = Completer<void>();
      when(
        () => repository.logOwnAllergenConsent(
          any(),
          granted: any(named: 'granted'),
          version: any(named: 'version'),
        ),
      ).thenAnswer((_) => never.future);
      bool? saved;
      // The write queue starts in the zone the writer was built in.
      writer = writerFor(shares);

      save(_stored).then((value) => saved = value);
      async.flushMicrotasks();

      expect(saved, isTrue);
      expect(profile!.allergenPreferences, _stored);
    });
  });

  test('a withdrawal that loses the second share keeps the own list and leaves '
      'that share as it was', () async {
    final firestore = FakeFirebaseFirestore();
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _me),
        userId: _me,
        isAuthenticated: true,
      );
    for (final householdId in ['hh-1', 'hh-2']) {
      final share = HouseholdAllergenShare(
        householdId: householdId,
        userId: _me,
        trackedAllergens: const {'gluten'},
        trackedDietary: const {},
        includeUnknownInMenu: true,
        consentGranted: true,
        consentVersion: HouseholdAllergenShare.currentConsentVersion,
        consentGrantedAt: _givenAt,
        updatedAt: _givenAt,
      );
      await firestore
          .collection('household_allergen_shares')
          .doc(share.id)
          .set(share.toFirestore());
    }
    final realShares = _SecondDeleteFails(
      firestore: firestore,
      authRepository: auth,
      householdRepository: FirebaseHouseholdRepository(
        homeHouseholdFor: (_) => null,
        firestore: firestore,
        authRepository: auth,
      ),
    );
    writer = writerFor(realShares);

    expect(await writer.withdraw(), isFalse);

    final left = await firestore.collection('household_allergen_shares').get();
    expect(left.docs, hasLength(1));
    expect(left.docs.single.data()['trackedAllergens'], ['gluten']);
    expect(profile!.allergenPreferences, _stored);
    verifyNever(
      () => repository.updateAllergenPreferences(
        any(),
        any(),
        replaces: any(named: 'replaces'),
        sharedCopies: any(named: 'sharedCopies'),
      ),
    );
  });

  group('two writes asked for at once', () {
    final first = _stored.copyWith(trackedAllergens: {'gluten', 'ägg'});
    final second = _stored.copyWith(
      trackedAllergens: {'gluten', 'ägg', 'soja'},
    );
    late Completer<void> firstAnswer;
    late List<UserAllergenPreferences> written;

    setUp(() {
      firstAnswer = Completer<void>();
      written = [];
      when(
        () => repository.updateAllergenPreferences(
          any(),
          any(),
          replaces: any(named: 'replaces'),
          sharedCopies: any(named: 'sharedCopies'),
        ),
      ).thenAnswer((invocation) {
        written.add(
          invocation.positionalArguments[1] as UserAllergenPreferences,
        );
        return written.length == 1 ? firstAnswer.future : Future.value();
      });
    });

    test('the second waits for the first and ends up stored', () async {
      final firstResult = save(first);
      final secondResult = save(second);
      await pumpEventQueue();
      expect(written, [first]);

      firstAnswer.complete();

      expect(await firstResult, isTrue);
      expect(await secondResult, isTrue);
      expect(written, [first, second]);
      expect(profile!.allergenPreferences, second);
    });

    test('a failed first does not block the second', () async {
      final firstResult = save(first);
      final secondResult = save(second);
      await pumpEventQueue();

      firstAnswer.completeError(StateError('offline'));

      expect(await firstResult, isFalse);
      expect(await secondResult, isTrue);
      expect(profile!.allergenPreferences, second);
    });

    test('one queued before an account switch writes nothing for the new '
        'account', () async {
      final firstResult = save(first);
      final secondResult = writer.withdraw();
      await pumpEventQueue();
      signedIn = 'u2';
      profile = profileWith(_stored, uid: 'u2');

      firstAnswer.complete();
      await firstResult;

      expect(await secondResult, isFalse);
      expect(written, [first]);
      verifyNever(shares.revokeAll);
      expect(profile!.allergenPreferences, _stored);
    });
  });

  group('the consent evidence', () {
    test('a first consented save logs one grant with its version', () async {
      profile = profileWith(null);

      expect(await save(_stored), isTrue);

      verify(
        () => repository.logOwnAllergenConsent(
          _me,
          granted: true,
          version: UserAllergenPreferences.currentConsentVersion,
        ),
      ).called(1);
    });

    test('an ordinary edit under the same consent logs nothing', () async {
      expect(
        await save(_stored.copyWith(trackedAllergens: {'ägg'})),
        isTrue,
      );

      expect(profile!.allergenPreferences!.consentGrantedAt, _givenAt);
      verifyNever(
        () => repository.logOwnAllergenConsent(
          any(),
          granted: any(named: 'granted'),
          version: any(named: 'version'),
        ),
      );
    });

    test('a refused write logs no grant and keeps the old profile', () async {
      profile = profileWith(null);
      when(
        () => repository.updateAllergenPreferences(
          any(),
          any(),
          replaces: any(named: 'replaces'),
          sharedCopies: any(named: 'sharedCopies'),
        ),
      ).thenThrow(StateError('refused'));

      expect(await save(_stored), isFalse);

      verifyNever(
        () => repository.logOwnAllergenConsent(
          any(),
          granted: any(named: 'granted'),
          version: any(named: 'version'),
        ),
      );
      expect(profile!.allergenPreferences, isNull);
    });
  });
}
