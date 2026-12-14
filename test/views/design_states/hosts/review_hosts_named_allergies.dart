/// Hosts for the household allergy names under consent v3 (samtycke-namn):
/// "Vilka äter?" with a named clash next to someone not known, and the
/// shopping list with reminders that name members.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/category_preferences_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/modules/shopping_category_preferences_module.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';
import 'package:butlery/viewmodels/shopping/household_shopping_choices.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/views/unified_shopping_view.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../state_host.dart';

class _MockOwnProfile extends Mock implements OwnProfileReader {}

class _MockLookup extends Mock implements IngredientLookupService {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

class _MockProfiles extends Mock implements ProfileDirectory {}

class _MockCategoryPreferences extends Mock
    implements CategoryPreferencesRepository {}

const _me = 'test-user-123';
final _at = DateTime(2026, 12, 1, 9);

UserProfile _profile(String uid, String name, {Set<String>? allergens}) =>
    UserProfile(
      uid: uid,
      displayName: name,
      email: '$uid@example.com',
      joinedAt: _at,
      lastActiveAt: _at,
      settingsMerged: allergens != null,
      allergenPreferences: allergens == null
          ? null
          : UserAllergenPreferences(
              trackedAllergens: allergens,
              trackedDietary: const {},
            ),
    );

HouseholdAllergenShare _share(String uid, Set<String> allergens, String v) =>
    HouseholdAllergenShare(
      householdId: 'hh',
      userId: uid,
      trackedAllergens: allergens,
      trackedDietary: const {},
      includeUnknownInMenu: true,
      consentGranted: true,
      consentVersion: v,
      consentGrantedAt: _at,
      updatedAt: _at,
    );

/// Properties the ingredient data gives each row's name.
const _properties = <String, Set<String>>{
  'Smör': {'contains-lactose', 'dairy'},
  'Pasta': {'contains-gluten'},
  'Jordnötssmör': {'peanut'},
  'Gul lök': {'plant-based'},
};

/// The viewer avoids lactose; Anna (v3) lactose and peanuts; Bo (v3) gluten;
/// Cia shares under v2, so her nuts count without her name.
Future<Widget> _namedShoppingList(HostContext ctx) async {
  HouseholdShoppingChoices.forget();
  ctx.disposers.add(HouseholdShoppingChoices.forget);

  final own = _MockOwnProfile();
  when(
    () => own.currentUserProfile,
  ).thenReturn(_profile(_me, 'Malin', allergens: {'laktos'}));
  final lookup = _MockLookup();
  when(() => lookup.lookupFromRaw(any())).thenAnswer((call) async {
    final names = call.positionalArguments.first as List<String>;
    return IngredientLookupResult(
      matched: const [],
      unmatched: const [],
      coverage: 1,
      lines: [
        for (final name in names)
          IngredientLine(
            names: [name],
            ingredients: [
              IngredientData(
                id: name,
                swedish: name,
                english: name,
                group: 'x',
                properties: _properties[name] ?? const {},
              ),
            ],
            known: true,
          ),
      ],
    );
  });
  final flags = _MockFlags();
  when(() => flags.isEnabled(any())).thenReturn(false);
  when(
    () => flags.isEnabled(FeatureFlags.enableHouseholdAllergenSharing),
  ).thenReturn(true);
  final households = _MockHouseholds();
  when(() => households.getForUser(any())).thenAnswer((_) async => []);
  when(() => households.ensureForUser(any())).thenAnswer(
    (_) async => Household.create(creatorId: _me),
  );
  when(() => households.getActiveForUser(_me)).thenAnswer(
    (_) async => Household(
      id: 'hh',
      name: Household.defaultName,
      members: const [],
      createdBy: _me,
      createdAt: _at,
      updatedAt: _at,
    ),
  );
  final shares = _MockShares();
  when(() => shares.getByHousehold('hh')).thenAnswer(
    (_) async => [
      _share('anna', {'laktos', 'jordnötter'}, 'v3'),
      _share('bo', {'gluten'}, 'v3'),
      _share('cia', {'jordnötter'}, 'v2'),
    ],
  );
  final profiles = _MockProfiles();
  when(() => profiles.getUserProfiles(any())).thenAnswer(
    (_) async => ProfileBatchLookup(
      profiles: [_profile('anna', 'Anna'), _profile('bo', 'Bo')],
      missingIds: const {},
      unavailableIds: const {},
    ),
  );

  final service = MockUnifiedShoppingService()
    ..setShoppingState(
      lists: [
        ShoppingListFactory.build(
          id: 'list-vecka',
          name: 'Veckans inköp',
          ownerId: _me,
          ownerDisplayName: 'Malin',
          createdAt: _at,
          updatedAt: _at,
          items: [
            for (final (id, name, amount, unit, category) in const [
              ('i1', 'Smör', 500.0, 'g', 'Mejeri'),
              ('i2', 'Pasta', 1.0, 'paket', 'Torrvaror'),
              ('i3', 'Jordnötssmör', 1.0, 'burk', 'Torrvaror'),
              ('i4', 'Gul lök', 2.0, 'st', 'Frukt & grönt'),
            ])
              ShoppingListFactory.buildItem(
                id: id,
                name: name,
                amount: amount,
                unit: unit,
                category: category,
                addedAt: _at,
              ),
          ],
        ),
      ],
      activeListId: 'list-vecka',
    );
  when(service.loadLists).thenAnswer((_) async {});
  when(service.initialize).thenAnswer((_) async {});
  final repository = _MockCategoryPreferences();
  when(repository.getPreferences).thenAnswer((_) async => null);
  final preferences = ShoppingCategoryPreferencesModule(repository: repository);
  when(() => service.categoryPreferences).thenReturn(preferences);

  TestServiceLocator.registerMock<OwnProfileReader>(own);
  TestServiceLocator.registerMock<IngredientLookupService>(lookup);
  TestServiceLocator.registerMock<FeatureFlagService>(flags);
  TestServiceLocator.registerMock<HouseholdRepository>(households);
  TestServiceLocator.registerMock<HouseholdAllergenShareRepository>(shares);
  TestServiceLocator.registerMock<ProfileDirectory>(profiles);
  TestServiceLocator.registerMock<UnifiedShoppingService>(service);
  TestServiceLocator.registerMock<UnifiedShoppingViewModel>(
    UnifiedShoppingViewModel(),
  );
  return const UnifiedShoppingView();
}

const _roster = [
  HouseholdRosterMember(
    memberId: _me,
    type: HouseholdMemberType.user,
    displayName: 'Malin',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'anna',
    type: HouseholdMemberType.user,
    displayName: 'Anna',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'ester',
    type: HouseholdMemberType.profile,
    displayName: 'Ester',
    isMinor: true,
  ),
  HouseholdRosterMember(
    memberId: 'bo',
    type: HouseholdMemberType.user,
    displayName: 'Bo',
    isMinor: false,
  ),
];

/// What `MealEaterAllergenReader` returns for this roster: Malin from her own
/// settings, Anna from a v3 share, Ester from her profile, Bo unknown (v2).
MealEaterAllergens _milkDishCheck() {
  final base = RecipeFactory.build(id: 'dish', title: 'Krämig pasta');
  final dish = Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {'mjölk': TriState.contains},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: _at,
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
  UserAllergenPreferences avoids(Set<String> keys) => UserAllergenPreferences(
    trackedAllergens: keys,
    trackedDietary: const {},
  );
  return MealEaterAllergens.check(dish, [
    EaterAllergenSource.known(_me, avoids(const {})),
    EaterAllergenSource.known('anna', avoids(const {'mjölk'})),
    EaterAllergenSource.known('ester', avoids(const {})),
    const EaterAllergenSource.unknown('bo'),
  ]);
}

Future<Widget> _eatersHome(HostContext ctx) async => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        key: const ValueKey('open-eaters'),
        onPressed: () => showEatersSheet(
          context,
          roster: _roster,
          subtitle: 'Middag på torsdag',
          presentIds: null,
          count: null,
          perMealAllergens: true,
          allergens: _milkDishCheck(),
        ),
        child: const Text('Vilka äter?'),
      ),
    ),
  ),
);

Future<void> _openEaters(WidgetTester tester, HostContext ctx) async {
  await tester.tap(find.byKey(const ValueKey('open-eaters')));
  await tester.pumpAndSettle();
}

final reviewNamedAllergyHosts = <String, StateHost>{
  'Vilka äter? med namngiven allergi': StateHost(
    build: _eatersHome,
    reach: _openEaters,
  ),
  'Inköpslista med namngivna påminnelser': StateHost(
    build: _namedShoppingList,
  ),
};
