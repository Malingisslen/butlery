/// "Vilka äter?" with a dish: which line the sheet shows under the person
/// chips, and that it follows who is ticked.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/meal_eater_allergen_reader.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

class _MockFlags extends Mock implements FeatureFlagService {}

const _roster = [
  HouseholdRosterMember(
    memberId: 'a',
    type: HouseholdMemberType.user,
    displayName: 'Malin',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'b',
    type: HouseholdMemberType.profile,
    displayName: 'Ester',
    isMinor: true,
  ),
  HouseholdRosterMember(
    memberId: 'c',
    type: HouseholdMemberType.user,
    displayName: 'Alex',
    isMinor: false,
  ),
];

Recipe _dish(Map<String, TriState> allergen) {
  final base = RecipeFactory.build(id: 'dish', title: 'Rätt');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: allergen,
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

EaterAllergenSource _avoids(String id, Set<String> keys) =>
    EaterAllergenSource.known(
      id,
      UserAllergenPreferences(
        trackedAllergens: keys,
        trackedDietary: const {},
        includeUnknownInMenu: true,
      ),
    );

Future<void> _open(
  WidgetTester tester,
  MealEaterAllergens? allergens, {
  List<String>? presentIds,
}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    createLocalizedTestApp(
      child: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showEatersSheet(
              context,
              roster: _roster,
              subtitle: 'Middag på torsdag',
              presentIds: presentIds,
              count: null,
              perMealAllergens: true,
              allergens: allergens,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

const _conflictLine =
    'Rätten innehåller Mjölk, som Ester inte tål. Ta bort Ester eller byt rätt.';
const _clearLine = 'Inget i rätten krockar med någons allergi.';
const _unknownLine = 'Vi vet inte vad Alex tål.';
const _oldNote = 'Allergier kollas mot dem som äter.';

void main() {
  final milk = _dish({'mjölk': TriState.contains});

  testWidgets('names who cannot eat the dish and what it contains', (
    tester,
  ) async {
    final check = MealEaterAllergens.check(milk, [
      _avoids('a', {}),
      _avoids('b', {'mjölk'}),
      _avoids('c', {}),
    ]);
    await _open(tester, check);
    expect(find.text(_conflictLine), findsOneWidget);
    expect(find.text(_clearLine), findsNothing);
  });

  testWidgets('a clashing chip has a red edge and a warning icon', (
    tester,
  ) async {
    final check = MealEaterAllergens.check(milk, [
      _avoids('a', {}),
      _avoids('b', {'mjölk'}),
      _avoids('c', {}),
    ]);
    await _open(tester, check);

    Finder chip(String name) => find
        .ancestor(
          of: find.text(name),
          matching: find.byType(ButleryOutlinedBox),
        )
        .first;
    Finder warning(String name) => find.descendant(
      of: chip(name),
      matching: find.byWidgetPredicate(
        (w) => w is ButleryIcon && w.icon == ButleryIcons.triangleAlert,
      ),
    );
    Color? edge(String name) =>
        tester.widget<ButleryOutlinedBox>(chip(name)).borderColor;
    final error = Theme.of(tester.element(chip('Ester'))).colorScheme.error;

    expect(edge('Ester'), error);
    expect(warning('Ester'), findsOneWidget);
    expect(edge('Malin'), isNot(error));
    expect(warning('Malin'), findsNothing);
  });

  testWidgets('a clashing chip has no thinner edge than a chosen one', (
    tester,
  ) async {
    final check = MealEaterAllergens.check(milk, [
      _avoids('a', {}),
      _avoids('b', {'mjölk'}),
      _avoids('c', {}),
    ]);
    await _open(tester, check);

    double edge(String name) => tester
        .widget<ButleryOutlinedBox>(
          find.ancestor(
            of: find.text(name),
            matching: find.byType(ButleryOutlinedBox),
          ),
        )
        .borderWidth;
    expect(edge('Ester'), greaterThanOrEqualTo(edge('Malin')));
  });

  testWidgets('the line goes when the person is unticked', (tester) async {
    final check = MealEaterAllergens.check(milk, [
      _avoids('a', {}),
      _avoids('b', {'mjölk'}),
      _avoids('c', {}),
    ]);
    await _open(tester, check);
    await tester.tap(find.text('Ester'));
    await tester.pumpAndSettle();
    expect(find.text(_conflictLine), findsNothing);
    expect(find.text(_clearLine), findsOneWidget);
  });

  testWidgets('says nothing clashes only when everyone ticked was checked', (
    tester,
  ) async {
    final check = MealEaterAllergens.check(milk, [
      _avoids('a', {}),
      _avoids('b', {}),
      _avoids('c', {}),
    ]);
    await _open(tester, check);
    expect(find.text(_clearLine), findsOneWidget);
  });

  testWidgets('a person whose allergies are unknown is never called clear', (
    tester,
  ) async {
    final check = MealEaterAllergens.check(milk, [
      _avoids('a', {}),
      _avoids('b', {}),
      const EaterAllergenSource.unknown('c'),
    ]);
    await _open(tester, check);
    expect(find.text(_unknownLine), findsOneWidget);
    expect(find.text(_clearLine), findsNothing);

    await tester.tap(find.text('Alex'));
    await tester.pumpAndSettle();
    expect(find.text(_unknownLine), findsNothing);
    expect(find.text(_clearLine), findsOneWidget);
  });

  testWidgets('a dish not checked for what someone avoids is not clear', (
    tester,
  ) async {
    final unchecked = _dish({'mjölk': TriState.unknown});
    final check = MealEaterAllergens.check(unchecked, [
      _avoids('a', {}),
      _avoids('b', {'mjölk'}),
      _avoids('c', {}),
    ]);
    await _open(tester, check);
    expect(
      find.text('Rätten är inte kontrollerad för allt som Ester undviker.'),
      findsOneWidget,
    );
    expect(find.text(_clearLine), findsNothing);
  });

  testWidgets('without a judged dish the sheet keeps its old allergy note', (
    tester,
  ) async {
    await _open(tester, MealEaterAllergens.check(null, const []));
    expect(find.text(_oldNote), findsOneWidget);
    expect(find.text(_clearLine), findsNothing);
  });

  // The production reader over Alex's share: the consent version alone
  // decides whether the sheet may say which allergy is Alex's.
  group('another adult\'s share, through the production reader', () {
    Future<MealEaterAllergens> checkWithAlexSharing(String version) async {
      final households = _MockHouseholds();
      final shares = _MockShares();
      final flags = _MockFlags();
      when(() => flags.isEnabled(any())).thenReturn(true);
      when(() => households.getActiveForUser('a')).thenAnswer(
        (_) async => Household(
          id: 'hh',
          name: Household.defaultName,
          members: const [],
          createdBy: 'a',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      when(() => shares.getByHousehold('hh')).thenAnswer(
        (_) async => [
          HouseholdAllergenShare(
            householdId: 'hh',
            userId: 'c',
            trackedAllergens: const {'mjölk'},
            trackedDietary: const {},
            includeUnknownInMenu: true,
            consentGranted: true,
            consentVersion: version,
            consentGrantedAt: DateTime(2026, 12, 1),
            updatedAt: DateTime(2026, 12, 1),
          ),
        ],
      );
      final reader = MealEaterAllergenReader(
        links: HouseholdLinks(
          featureFlags: () => flags,
          households: () => households,
          dinerProfiles: () => null,
          roster: () => null,
          householdService: () => null,
          allergenShares: () => shares,
          currentUserId: () => 'a',
        ),
        ownProfile: () => null,
      );
      final sources = await reader.sourcesFor(_roster);
      return MealEaterAllergens.check(milk, [
        for (final s in sources)
          // Malin's own settings and Ester's profile are not what is tested
          // here; both are declared clear so only Alex's line can show.
          s.memberId == 'c' ? s : _avoids(s.memberId, {}),
      ]);
    }

    testWidgets('a v3 share names Alex and the allergen', (tester) async {
      final check = await tester.runAsync(() => checkWithAlexSharing('v3'));
      await _open(tester, check);
      expect(
        find.text(
          'Rätten innehåller Mjölk, som Alex inte tål. '
          'Ta bort Alex eller byt rätt.',
        ),
        findsOneWidget,
      );
      expect(find.text(_unknownLine), findsNothing);
    });

    testWidgets('a v2 share leaves Alex unknown', (tester) async {
      final check = await tester.runAsync(() => checkWithAlexSharing('v2'));
      await _open(tester, check);
      expect(find.text(_unknownLine), findsOneWidget);
      expect(find.textContaining('som Alex inte tål'), findsNothing);
    });
  });
}
