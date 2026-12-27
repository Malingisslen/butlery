/// Unit tests for MinFamiljViewModel.
///
/// The subject is the two-tier GDPR consent gating and the CRUD flow for
/// non-account family members. A REAL FirebaseDinerProfileRepository +
/// FirebaseHouseholdRepository on a fake store exercise the consent invariants
/// end-to-end (the repo also enforces them); the ViewModel's job is to surface
/// the gates as user errors and shape the consent record correctly.
library;

import 'package:clock/clock.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/firebase/firebase_diner_profile_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/family/min_familj_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/fake_own_profile.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'package:butlery/core/l10n/app_locale.dart';

const _malin = 'user-malin';

MinFamiljViewModel _vm() => MinFamiljViewModel();

const _johan = 'user-johan';

void main() {
  late DinerProfileRepository dinerRepo;
  late FakeFirebaseFirestore fs;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(
          user: FakeUser(uid: _malin),
          userId: _malin,
          isAuthenticated: true,
        );
    (TestServiceLocator.get<UserService>() as MockUserService).setUserState(
      users: {
        _malin: MockFactory.createUserProfile(
          userId: _malin,
          displayName: 'Malin',
        ),
      },
    );
    TestServiceLocator.registerSingleton<PermissionService>(
      MockFactory.createPermissionService(currentUserId: _malin),
    );

    TestServiceLocator.registerSingleton<OwnProfileReader>(
      FakeOwnProfile.adult(),
    );

    fs = FakeFirebaseFirestore();
    final householdRepo = FirebaseHouseholdRepository(
      homeHouseholdFor: (_) => null,
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
    );
    dinerRepo = FirebaseDinerProfileRepository(
      firestore: fs,
      authRepository: TestServiceLocator.get<AuthRepository>(),
      householdRepository: householdRepo,
    );
    TestServiceLocator.registerSingleton<HouseholdRepository>(householdRepo);
    TestServiceLocator.registerSingleton<DinerProfileRepository>(dinerRepo);
    TestServiceLocator.registerSingleton<HouseholdRosterService>(
      HouseholdRosterService(
        householdRepository: householdRepo,
        dinerProfileRepository: dinerRepo,
        userService: TestServiceLocator.get<UserService>(),
      ),
    );
  });

  group('load', () {
    test('resolves the household and lists the account holder', () async {
      final vm = _vm();
      await vm.load();

      expect(vm.hasError, isFalse);
      expect(vm.householdId, isNotNull);
      expect(vm.accounts.map((a) => a.displayName), contains('Malin'));
      expect(vm.isAdmin(_malin), isTrue);
      expect(vm.familyMembers, isEmpty);
    });
  });

  group('saveFamilyMember — consent gates', () {
    test(
      'a minor without guardian consent is rejected, nothing persisted',
      () async {
        final vm = _vm();
        await vm.load();

        final ok = await vm.saveFamilyMember(
          name: 'Liam',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: false,
          allergenConsentGiven: false,
        );

        expect(ok, isFalse);
        expect(vm.hasError, isTrue);
        expect(vm.error, AppLocale.current.familyMemberSaveFailed);
        expect(vm.familyMembers, isEmpty);
      },
    );

    test('allergens without explicit allergen consent are rejected', () async {
      final vm = _vm();
      await vm.load();

      final ok = await vm.saveFamilyMember(
        name: 'Liam',
        ageBand: DinerAgeBand.child,
        guardianConsentGiven: true,
        allergenConsentGiven: false,
        allergenKeys: {'gluten'},
      );

      expect(ok, isFalse);
      expect(vm.familyMembers, isEmpty);
    });

    test('a diet without explicit consent is rejected', () async {
      final vm = _vm();
      await vm.load();

      final ok = await vm.saveFamilyMember(
        name: 'Elsa',
        ageBand: DinerAgeBand.child,
        guardianConsentGiven: true,
        allergenConsentGiven: false,
        dietaryKeys: {'vegetarisk'},
      );

      expect(ok, isFalse);
      expect(vm.familyMembers, isEmpty);
    });

    test('an empty name is rejected', () async {
      final vm = _vm();
      await vm.load();

      final ok = await vm.saveFamilyMember(
        name: '   ',
        ageBand: DinerAgeBand.adult,
        guardianConsentGiven: false,
        allergenConsentGiven: false,
      );

      expect(ok, isFalse);
      expect(vm.familyMembers, isEmpty);
    });
  });

  group('saveFamilyMember — happy paths', () {
    test(
      'a minor with consent + allergens persists with the right consent',
      () async {
        final vm = _vm();
        await vm.load();

        final ok = await vm.saveFamilyMember(
          name: 'Liam',
          ageBand: DinerAgeBand.child,
          avatarColor: '#3E6F8E',
          guardianConsentGiven: true,
          allergenConsentGiven: true,
          allergenKeys: {'gluten', 'mjölk'},
        );

        expect(ok, isTrue);
        expect(vm.familyMembers, hasLength(1));
        final liam = vm.familyMembers.single;
        expect(liam.name, 'Liam');
        expect(liam.ageBand, DinerAgeBand.child);
        expect(liam.guardianConsent, isNotNull);
        expect(liam.hasAllergenConsent, isTrue);
        expect(
          liam.allergenPreferences?.trackedAllergens,
          containsAll(<String>['gluten', 'mjölk']),
        );
      },
    );

    test(
      'a diet alone is stored with the consent, and withdrawing erases it',
      () async {
        final vm = _vm();
        await vm.load();

        final ok = await vm.saveFamilyMember(
          name: 'Elsa',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: true,
          allergenConsentGiven: true,
          dietaryKeys: {'vegetarisk'},
        );

        expect(ok, isTrue);
        final elsa = vm.familyMembers.single;
        expect(elsa.allergenPreferences?.trackedDietary, {'vegetarisk'});
        expect(elsa.allergenPreferences?.trackedAllergens, isEmpty);
        expect(elsa.hasAllergenConsent, isTrue);

        expect(await vm.withdrawAllergenConsent(elsa), isTrue);
        final stored = await fs.collection('diner_profiles').doc(elsa.id).get();
        expect(stored.exists, isTrue);
        expect(stored.data()?['allergenPreferences'], isNull);
        expect(vm.familyMembers.single.hasAllergenConsent, isFalse);
      },
    );

    test('an adult is refused allergies and diets, whoever ticks', () async {
      final vm = _vm();
      await vm.load();

      for (final (allergens, diets) in [
        (<String>{}, {'halalanpassad'}),
        ({'gluten'}, <String>{}),
      ]) {
        final ok = await vm.saveFamilyMember(
          name: 'Farmor',
          ageBand: DinerAgeBand.adult,
          guardianConsentGiven: true,
          allergenConsentGiven: true,
          allergenKeys: allergens,
          dietaryKeys: diets,
        );
        expect(ok, isFalse);
      }
      expect((await fs.collection('diner_profiles').get()).docs, isEmpty);
    });

    test('an adult guest with no allergens needs no consent record', () async {
      final vm = _vm();
      await vm.load();

      final ok = await vm.saveFamilyMember(
        name: 'Mormor',
        ageBand: DinerAgeBand.adult,
        guardianConsentGiven: false,
        allergenConsentGiven: false,
      );

      expect(ok, isTrue);
      final mormor = vm.familyMembers.single;
      expect(mormor.guardianConsent, isNull);
      expect(mormor.allergenPreferences, isNull);
    });
  });

  group('edit + consent withdrawal + delete', () {
    Future<DinerProfile> seedLiam(MinFamiljViewModel vm) async {
      await vm.saveFamilyMember(
        name: 'Liam',
        ageBand: DinerAgeBand.child,
        guardianConsentGiven: true,
        allergenConsentGiven: true,
        allergenKeys: {'gluten'},
      );
      return vm.familyMembers.single;
    }

    test('a child made an adult keeps no allergies and no consent', () async {
      final vm = _vm();
      await vm.load();
      final liam = await seedLiam(vm);

      final ok = await vm.saveFamilyMember(
        existing: liam,
        name: 'Liam',
        ageBand: DinerAgeBand.adult,
        guardianConsentGiven: true,
        allergenConsentGiven: false,
      );

      expect(ok, isTrue);
      final stored = await fs.collection('diner_profiles').doc(liam.id).get();
      expect(stored.data()!.containsKey('allergenPreferences'), isFalse);
      expect(stored.data()!.containsKey('guardianConsent'), isFalse);
    });

    test("an adult's old consent does not become a guardian's", () async {
      final vm = _vm();
      await vm.load();
      final adult = (await seedLiam(vm)).copyWith(
        ageBand: DinerAgeBand.adult,
        guardianConsent: GuardianConsent(
          byUid: 'someone-else',
          at: DateTime.utc(2026),
          consentVersion: 'v1',
          includesAllergenConsent: true,
        ),
      );

      await vm.saveFamilyMember(
        existing: adult,
        name: 'Liam',
        ageBand: DinerAgeBand.child,
        guardianConsentGiven: true,
        allergenConsentGiven: false,
      );

      final consent = vm.familyMembers.single.guardianConsent!;
      expect(consent.byUid, isNot('someone-else'));
      expect(consent.consentVersion, DinerProfile.currentConsentVersion);
      expect(consent.includesAllergenConsent, isFalse);
    });

    test('editing preserves the original consent attestation date', () async {
      final vm = _vm();
      await vm.load();
      final liam = await withClock(
        Clock.fixed(DateTime.utc(2026, 6, 1)),
        () => seedLiam(vm),
      );
      final originalAt = liam.guardianConsent!.at;

      await withClock(
        Clock.fixed(DateTime.utc(2026, 7, 1)),
        () => vm.saveFamilyMember(
          existing: liam,
          name: 'Liam B',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: true,
          allergenConsentGiven: true,
          allergenKeys: {'gluten'},
        ),
      );

      final updated = vm.familyMembers.single;
      expect(updated.name, 'Liam B');
      expect(updated.guardianConsent!.at.isAtSameMomentAs(originalAt), isTrue);
    });

    test(
      'withdrawing allergen consent erases allergens, keeps base consent',
      () async {
        final vm = _vm();
        await vm.load();
        final liam = await seedLiam(vm);

        final ok = await vm.withdrawAllergenConsent(liam);

        expect(ok, isTrue);
        final updated = vm.familyMembers.single;
        expect(updated.allergenPreferences, isNull);
        expect(updated.guardianConsent, isNotNull); // base consent stays
        expect(updated.hasAllergenConsent, isFalse);
      },
    );

    test('deleting removes the family member', () async {
      final vm = _vm();
      await vm.load();
      final liam = await seedLiam(vm);

      final ok = await vm.deleteFamilyMember(liam);

      expect(ok, isTrue);
      expect(vm.familyMembers, isEmpty);
    });

    test('a diner saved, changed or deleted is told to the rosters on '
        'screen, a refused save is not (BUT-2729)', () async {
      var told = 0;
      final sub = TestServiceLocator.get<HouseholdRosterService>().dinersChanged
          .listen((_) => told++);
      addTearDown(sub.cancel);
      final vm = _vm();
      await vm.load();

      await vm.saveFamilyMember(
        name: 'Liam',
        ageBand: DinerAgeBand.child,
        guardianConsentGiven: false,
        allergenConsentGiven: false,
      );
      await pumpEventQueue();
      expect(told, 0);

      final liam = await seedLiam(vm);
      await pumpEventQueue();
      expect(told, 1);

      await vm.withdrawAllergenConsent(liam);
      await pumpEventQueue();
      expect(told, 2);

      await vm.deleteFamilyMember(liam);
      await pumpEventQueue();
      expect(told, 3);
    });
  });

  group('only an adult manages a child (BUT-2751)', () {
    void signInAs(OwnProfileReader own) =>
        TestServiceLocator.registerSingleton<OwnProfileReader>(own);

    Future<bool> save(
      MinFamiljViewModel vm,
      DinerAgeBand band, {
      DinerProfile? existing,
    }) => vm.saveFamilyMember(
      existing: existing,
      name: 'Liam',
      ageBand: band,
      guardianConsentGiven: true,
      allergenConsentGiven: false,
    );

    for (final band in DinerAgeBand.values.where((b) => b.isMinor)) {
      test('a teenager cannot add a ${band.name}', () async {
        signInAs(FakeOwnProfile.teen());
        final vm = _vm();
        await vm.load();

        expect(vm.isTeen, isTrue);
        expect(await save(vm, band), isFalse);
        expect(await dinerRepo.getByHousehold(vm.householdId!), isEmpty);
      });
    }

    test('a teenager can add an adult guest', () async {
      signInAs(FakeOwnProfile.teen());
      final vm = _vm();
      await vm.load();

      expect(await save(vm, DinerAgeBand.adult), isTrue);
      expect(vm.familyMembers.single.ageBand, DinerAgeBand.adult);
      expect(await vm.deleteFamilyMember(vm.familyMembers.single), isTrue);
    });

    test('a teenager cannot change, withdraw for or remove a child', () async {
      final adult = _vm();
      await adult.load();
      expect(await save(adult, DinerAgeBand.child), isTrue);
      final liam = adult.familyMembers.single;

      signInAs(FakeOwnProfile.teen());
      final vm = _vm();
      await vm.load();
      expect(await save(vm, DinerAgeBand.child, existing: liam), isFalse);
      expect(await save(vm, DinerAgeBand.adult, existing: liam), isFalse);
      expect(await vm.withdrawAllergenConsent(liam), isFalse);
      expect(await vm.deleteFamilyMember(liam), isFalse);

      final stored = await dinerRepo.getByHousehold(vm.householdId!);
      expect(stored.single.ageBand, DinerAgeBand.child);
    });

    test('a teenager cannot turn an adult guest into a child', () async {
      signInAs(FakeOwnProfile.teen());
      final vm = _vm();
      await vm.load();
      await save(vm, DinerAgeBand.adult);
      final guest = vm.familyMembers.single;

      expect(await save(vm, DinerAgeBand.child, existing: guest), isFalse);
      expect(vm.familyMembers.single.ageBand, DinerAgeBand.adult);
    });

    test('a profile that loads late opens it for the adult', () async {
      final own = FakeOwnProfile.notLoaded();
      signInAs(own);
      final vm = _vm();
      await vm.load();
      expect(vm.isTeen, isFalse);
      expect(vm.canManageChildren, isFalse);
      expect(await save(vm, DinerAgeBand.child), isFalse);

      var told = 0;
      vm.addListener(() => told++);
      own.loadAdult();
      expect(told, 1);
      expect(vm.canManageChildren, isTrue);
      vm.dispose();
    });
  });

  void actAs(String uid) {
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(
          user: FakeUser(uid: uid),
          userId: uid,
          isAuthenticated: true,
        );
    TestServiceLocator.registerSingleton<PermissionService>(
      MockFactory.createPermissionService(currentUserId: uid),
    );
  }

  Future<void> seedDuoHousehold() async {
    final hh = Household(
      id: 'hh-duo',
      name: Household.defaultName,
      members: [
        HouseholdMember(
          userId: _malin,
          permission: SharedListPermission.admin,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
        HouseholdMember(
          userId: _johan,
          permission: SharedListPermission.admin,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
      ],
      createdBy: _malin,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    await fs.collection('households').doc(hh.id).set(hh.toFirestore());
  }

  // BUT-2494: the wording version is what lets a diner's allergens reach the
  // shopping list, so an edit must not relabel an old consent.
  group('consent wording version on save', () {
    Future<DinerProfile> seedV1Liam(MinFamiljViewModel vm) async {
      await vm.saveFamilyMember(
        name: 'Liam',
        ageBand: DinerAgeBand.child,
        guardianConsentGiven: true,
        allergenConsentGiven: true,
        allergenKeys: {'gluten'},
      );
      final liam = vm.familyMembers.single;
      await dinerRepo.update(
        liam.copyWith(
          guardianConsent: liam.guardianConsent!.copyWith(consentVersion: 'v1'),
        ),
      );
      await vm.load();
      final stored = vm.familyMembers.single;
      expect(stored.guardianConsent!.consentVersion, 'v1');
      return stored;
    }

    test('a fresh grant is written under the current wording', () async {
      final vm = _vm();
      await vm.load();

      await vm.saveFamilyMember(
        name: 'Liam',
        ageBand: DinerAgeBand.child,
        guardianConsentGiven: true,
        allergenConsentGiven: true,
        allergenKeys: {'gluten'},
      );

      final liam = vm.familyMembers.single;
      expect(liam.guardianConsent!.consentVersion, 'v2');
      expect(liam.allergensCoverShoppingList, isTrue);
    });

    test(
      'editing a v1 diner without renewing keeps v1, attester and date',
      () async {
        final vm = _vm();
        await vm.load();
        final v1 = await seedV1Liam(vm);

        await withClock(
          Clock.fixed(DateTime.utc(2030, 1, 1)),
          () => vm.saveFamilyMember(
            existing: v1,
            name: 'Liam B',
            ageBand: DinerAgeBand.child,
            guardianConsentGiven: true,
            allergenConsentGiven: true,
            allergenKeys: {'gluten', 'mjölk'},
          ),
        );

        final after = vm.familyMembers.single;
        expect(after.name, 'Liam B');
        expect(after.guardianConsent!.consentVersion, 'v1');
        expect(
          after.guardianConsent!.at.isAtSameMomentAs(v1.guardianConsent!.at),
          isTrue,
        );
        expect(after.allergensCoverShoppingList, isFalse);
      },
    );

    test('adding a diet to a v1 diner keeps v1 and its date', () async {
      final vm = _vm();
      await vm.load();
      final v1 = await seedV1Liam(vm);

      await withClock(
        Clock.fixed(DateTime.utc(2030, 1, 1)),
        () => vm.saveFamilyMember(
          existing: v1,
          name: 'Liam',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: true,
          allergenConsentGiven: true,
          allergenKeys: {'gluten'},
          dietaryKeys: {'vegetarisk'},
        ),
      );

      final after = vm.familyMembers.single;
      expect(after.allergenPreferences?.trackedAllergens, {'gluten'});
      expect(after.allergenPreferences?.trackedDietary, {'vegetarisk'});
      expect(after.guardianConsent!.consentVersion, 'v1');
      expect(
        after.guardianConsent!.at.isAtSameMomentAs(v1.guardianConsent!.at),
        isTrue,
      );
    });

    test(
      'ticking the renewal moves a v1 diner to the current wording and '
      'credits the renewing guardian at the renewal time',
      () async {
        await seedDuoHousehold();
        actAs(_malin);
        final vmMalin = _vm();
        await vmMalin.load();
        final seededAt = DateTime.utc(2026, 6, 1);
        final v1 = await withClock(
          Clock.fixed(seededAt),
          () => seedV1Liam(vmMalin),
        );
        expect(v1.guardianConsent!.byUid, _malin);

        actAs(_johan);
        final vmJohan = _vm();
        await vmJohan.load();
        final renewedAt = DateTime.utc(2030, 1, 1);
        await withClock(
          Clock.fixed(renewedAt),
          () => vmJohan.saveFamilyMember(
            existing: vmJohan.familyMembers.single,
            name: 'Liam',
            ageBand: DinerAgeBand.child,
            guardianConsentGiven: true,
            allergenConsentGiven: true,
            allergenConsentRenewed: true,
            allergenKeys: {'gluten'},
          ),
        );

        final after = vmJohan.familyMembers.single;
        expect(after.guardianConsent!.consentVersion, 'v2');
        expect(after.allergensCoverShoppingList, isTrue);
        expect(after.guardianConsent!.byUid, _johan);
        expect(after.guardianConsent!.at.isAtSameMomentAs(renewedAt), isTrue);
      },
    );

    test(
      'adding allergens to a base-consent diner upgrades to the current wording',
      () async {
        final vm = _vm();
        await vm.load();
        await vm.saveFamilyMember(
          name: 'Liam',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: true,
          allergenConsentGiven: false,
        );
        final base = vm.familyMembers.single;
        await dinerRepo.update(
          base.copyWith(
            guardianConsent: base.guardianConsent!.copyWith(
              consentVersion: 'v1',
            ),
          ),
        );
        await vm.load();

        await vm.saveFamilyMember(
          existing: vm.familyMembers.single,
          name: 'Liam',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: true,
          allergenConsentGiven: true,
          allergenKeys: {'gluten'},
        );

        expect(vm.familyMembers.single.guardianConsent!.consentVersion, 'v2');
      },
    );
  });

  group('consent attribution', () {
    test('isCurrentUser names only the signed-in account', () async {
      await seedDuoHousehold();

      actAs(_malin);
      final vmMalin = _vm();
      await vmMalin.load();
      expect(vmMalin.isCurrentUser(_malin), isTrue);
      expect(vmMalin.isCurrentUser(_johan), isFalse);

      actAs(_johan);
      final vmJohan = _vm();
      await vmJohan.load();
      expect(vmJohan.isCurrentUser(_johan), isTrue);
      expect(vmJohan.isCurrentUser(_malin), isFalse);
    });

    test(
      'a second admin who adds allergen consent is credited, not the first',
      () async {
        await seedDuoHousehold();

        // Malin creates Liam with base (Art. 6) consent only — no allergens.
        actAs(_malin);
        final vmMalin = _vm();
        await vmMalin.load();
        await vmMalin.saveFamilyMember(
          name: 'Liam',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: true,
          allergenConsentGiven: false,
        );
        expect(vmMalin.familyMembers.single.guardianConsent!.byUid, _malin);

        // Johan later upgrades: adds allergens + Art. 9 allergen consent.
        actAs(_johan);
        final vmJohan = _vm();
        await vmJohan.load();
        await vmJohan.saveFamilyMember(
          existing: vmJohan.familyMembers.single,
          name: 'Liam',
          ageBand: DinerAgeBand.child,
          guardianConsentGiven: true,
          allergenConsentGiven: true,
          allergenKeys: {'gluten'},
        );

        final upgraded = vmJohan.familyMembers.single;
        expect(upgraded.hasAllergenConsent, isTrue);
        expect(
          upgraded.guardianConsent!.byUid,
          _johan,
          reason: 'the allergen consent must credit whoever actually gave it',
        );
      },
    );
  });
}
