/// "Vilka äter?": whose allergies the sheet may name. A child from the roster,
/// the signed-in user from their own read settings, another adult only under a
/// share consent that names them; anything else is unknown, never "none".
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_eater_allergen_reader.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

class _MockFlags extends Mock implements FeatureFlagService {}

const _me = 'me';
const _anna = 'anna';
const _hh = 'hh1';

/// A wording that names the member, standing in for one not written yet.
const _naming = 'v-named';

UserAllergenPreferences _prefs(Set<String> allergens) =>
    UserAllergenPreferences(
      trackedAllergens: allergens,
      trackedDietary: const {},
    );

HouseholdAllergenShare _share(
  String userId,
  Set<String> allergens, {
  String version = _naming,
  bool granted = true,
  bool noAllergies = false,
}) => HouseholdAllergenShare(
  householdId: _hh,
  userId: userId,
  trackedAllergens: allergens,
  trackedDietary: const {},
  includeUnknownInMenu: true,
  noAllergies: noAllergies,
  consentGranted: granted,
  consentVersion: version,
  consentGrantedAt: DateTime(2026, 11, 1),
  updatedAt: DateTime(2026, 11, 1),
);

UserProfile _profile(
  String uid, {
  Set<String>? allergens,
  bool merged = true,
}) => UserProfile(
  uid: uid,
  displayName: uid,
  email: '$uid@example.com',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 1, 1),
  allergenPreferences: allergens == null ? null : _prefs(allergens),
  settingsMerged: merged,
);

HouseholdRosterMember _adult(String uid) =>
    HouseholdRosterMember.fromUser(userId: uid, displayName: uid);

HouseholdRosterMember _child(String id, UserAllergenPreferences? prefs) =>
    HouseholdRosterMember.fromDinerProfile(
      DinerProfile(
        id: id,
        householdId: _hh,
        name: id,
        ageBand: DinerAgeBand.child,
        allergenPreferences: prefs,
        createdBy: _me,
      ),
    );

void main() {
  late _MockHouseholds households;
  late _MockShares shares;
  late _MockFlags flags;
  late String? signedIn;
  late UserProfile? own;

  HouseholdLinks links() => HouseholdLinks(
    featureFlags: () => flags,
    households: () => households,
    dinerProfiles: () => null,
    roster: () => null,
    householdService: () => null,
    allergenShares: () => shares,
    currentUserId: () => signedIn,
  );

  MealEaterAllergenReader naming() =>
      MealEaterAllergenReader.withShareConsentVersions(
        links: links(),
        ownProfile: () => own,
        shareConsentVersions: const {_naming},
      );

  MealEaterAllergenReader production() =>
      MealEaterAllergenReader(links: links(), ownProfile: () => own);

  void stubShares(List<HouseholdAllergenShare> list) =>
      when(() => shares.getByHousehold(_hh)).thenAnswer((_) async => list);

  /// Each source judged against a dish containing gluten, so "known with
  /// gluten", "known without" and "unknown" read apart.
  Map<String, String> verdicts(List<EaterAllergenSource> sources) {
    final base = RecipeFactory.build(id: 'dish', title: 'Rätt');
    final dish = Recipe(
      core: base.core.copyWith(
        tagResult: TagResult(
          tags: const {},
          allergenStatus: const {'gluten': TriState.contains},
          dietaryStatus: const {},
          coverage: 1.0,
          generatedAt: DateTime(2026),
          generatorVersion: kTagGeneratorVersion,
        ),
      ),
      type: base.type,
    );
    final checked = MealEaterAllergens.check(dish, sources);
    return {
      for (final s in sources)
        s.memberId: switch (checked.findingFor(s.memberId)!) {
          final f when f.allergiesUnknown => 'unknown',
          final f when f.hasConflict => 'conflict',
          final f when f.isClear => 'clear',
          _ => 'unchecked',
        },
    };
  }

  setUp(() {
    households = _MockHouseholds();
    shares = _MockShares();
    flags = _MockFlags();
    signedIn = _me;
    own = _profile(_me, allergens: {'gluten'});
    when(() => flags.isEnabled(any())).thenReturn(true);
    when(() => households.getActiveForUser(_me)).thenAnswer(
      (_) async => Household(
        id: _hh,
        name: Household.defaultName,
        members: const [],
        createdBy: _me,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    stubShares(const []);
  });

  group('another adult', () {
    test('a v2 share does not name them', () async {
      stubShares([
        _share(_anna, {'gluten'}, version: 'v2'),
      ]);

      final sources = await production().sourcesFor([_adult(_anna)]);

      expect(verdicts(sources), {_anna: 'unknown'});
      verify(() => shares.getByHousehold(_hh)).called(1);
    });

    test('a v1 share does not name them', () async {
      stubShares([
        _share(_anna, {'gluten'}, version: 'v1'),
      ]);

      final sources = await production().sourcesFor([_adult(_anna)]);

      expect(verdicts(sources), {_anna: 'unknown'});
    });

    test('the production reader names a v3 share', () async {
      stubShares([
        _share(_anna, {'gluten'}, version: 'v3'),
      ]);

      final sources = await production().sourcesFor([_adult(_anna)]);

      expect(verdicts(sources), {_anna: 'conflict'});
    });

    test('a share under a naming wording names them', () async {
      stubShares([
        _share(_anna, {'gluten'}),
      ]);

      expect(verdicts(await naming().sourcesFor([_adult(_anna)])), {
        _anna: 'conflict',
      });
    });

    test('a v3 share with an empty, unanswered list is unknown', () async {
      stubShares([_share(_anna, const {}, version: 'v3')]);

      expect(verdicts(await production().sourcesFor([_adult(_anna)])), {
        _anna: 'unknown',
      });
    });

    test('a naming share answered "no allergies" is known', () async {
      stubShares([_share(_anna, const {}, noAllergies: true)]);

      expect(verdicts(await naming().sourcesFor([_adult(_anna)])), {
        _anna: 'clear',
      });
    });

    test('no share is unknown, never "no allergies"', () async {
      expect(verdicts(await naming().sourcesFor([_adult(_anna)])), {
        _anna: 'unknown',
      });
    });

    test('a share read that throws is unknown', () async {
      when(
        () => shares.getByHousehold(_hh),
      ).thenThrow(const HouseholdTooLargeForSharesException('too many'));

      expect(verdicts(await naming().sourcesFor([_adult(_anna)])), {
        _anna: 'unknown',
      });
    });

    test('a household read that fails is unknown', () async {
      when(
        () => households.getActiveForUser(_me),
      ).thenThrow(Exception('offline'));
      stubShares([
        _share(_anna, {'gluten'}),
      ]);

      expect(verdicts(await naming().sourcesFor([_adult(_anna)])), {
        _anna: 'unknown',
      });
    });

    test('sharing switched off is unknown and reads no shares', () async {
      when(() => flags.isEnabled(any())).thenReturn(false);
      stubShares([
        _share(_anna, {'gluten'}),
      ]);

      expect(verdicts(await naming().sourcesFor([_adult(_anna)])), {
        _anna: 'unknown',
      });
      verifyNever(() => shares.getByHousehold(any()));
    });

    test(
      'a v1 or v2 share is unknown even where a naming one counts',
      () async {
        stubShares([
          _share(_anna, {'gluten'}, version: 'v1'),
          _share('bo', {'gluten'}, version: 'v2'),
          _share('cia', {'gluten'}),
        ]);

        final sources = await naming().sourcesFor([
          _adult(_anna),
          _adult('bo'),
          _adult('cia'),
        ]);

        expect(verdicts(sources), {
          _anna: 'unknown',
          'bo': 'unknown',
          'cia': 'conflict',
        });
      },
    );

    test('a withdrawn share is unknown', () async {
      stubShares([
        _share(_anna, {'gluten'}, granted: false),
      ]);

      expect(verdicts(await naming().sourcesFor([_adult(_anna)])), {
        _anna: 'unknown',
      });
    });

    test('one reader reads the household once', () async {
      stubShares([
        _share(_anna, {'gluten'}),
      ]);
      final reader = naming();

      await reader.sourcesFor([_adult(_anna)]);
      await reader.sourcesFor([_adult(_anna), _adult(_me)]);

      verify(() => shares.getByHousehold(_hh)).called(1);
      verify(() => households.getActiveForUser(_me)).called(1);
    });
  });

  group('the signed-in user', () {
    test('reads their own settings, never their share', () async {
      own = _profile(_me, allergens: const {});
      stubShares([
        _share(_me, {'gluten'}),
      ]);

      expect(verdicts(await naming().sourcesFor([_adult(_me)])), {
        _me: 'clear',
      });
    });

    test('settings that list an allergen conflict', () async {
      expect(verdicts(await production().sourcesFor([_adult(_me)])), {
        _me: 'conflict',
      });
    });

    test('read settings with nothing set are a declaration', () async {
      own = _profile(_me);

      expect(verdicts(await production().sourcesFor([_adult(_me)])), {
        _me: 'clear',
      });
    });

    test('settings not read are unknown', () async {
      own = _profile(_me, allergens: const {}, merged: false);

      expect(verdicts(await production().sourcesFor([_adult(_me)])), {
        _me: 'unknown',
      });
    });

    test('a profile for another account is unknown', () async {
      own = _profile('someone-else', allergens: const {});

      expect(verdicts(await production().sourcesFor([_adult(_me)])), {
        _me: 'unknown',
      });
    });

    test('no profile is unknown', () async {
      own = null;

      expect(verdicts(await production().sourcesFor([_adult(_me)])), {
        _me: 'unknown',
      });
    });

    test('signed out, no adult is known', () async {
      signedIn = null;

      expect(verdicts(await naming().sourcesFor([_adult(_me)])), {
        _me: 'unknown',
      });
    });
  });

  group('a child', () {
    test('their recorded allergies are named', () async {
      expect(
        verdicts(
          await production().sourcesFor([
            _child('liv', _prefs({'gluten'})),
          ]),
        ),
        {'liv': 'conflict'},
      );
    });

    test('none recorded is a declaration, not unknown', () async {
      expect(
        verdicts(await production().sourcesFor([_child('liv', null)])),
        {'liv': 'clear'},
      );
    });

    test('a roster of only children and me reads nothing', () async {
      await naming().sourcesFor([_adult(_me), _child('liv', null)]);

      verifyNever(() => households.getActiveForUser(any()));
      verifyNever(() => shares.getByHousehold(any()));
    });
  });

  test('sources follow roster order', () async {
    final sources = await production().sourcesFor([
      _child('liv', null),
      _adult(_anna),
      _adult(_me),
    ]);

    expect(sources.map((s) => s.memberId), ['liv', _anna, _me]);
  });

  group('mealRecipe', () {
    final dish = RecipeFactory.build(id: 'r1', title: 'Rätt');
    Recipe? resolve(String id) => id == 'r1' ? dish : null;

    WeeklyMenuPlanEntry meal(String recipeId) => WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: 'Rätt',
    );

    test('resolves a loaded recipe', () {
      expect(mealRecipe(meal('r1'), resolve), same(dish));
    });

    test('an unloaded recipe is null', () {
      expect(mealRecipe(meal('gone'), resolve), isNull);
    });
  });
}
