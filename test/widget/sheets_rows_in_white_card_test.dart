// U-13: sheet rows stand in one white card, and a sheet whose rows hide
// themselves leaves no empty card behind.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/views/settings/widgets/household_allergen_filter_tile.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/menu/calendar/ovrigt_sheet.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_rows.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';
import 'package:butlery/widgets/social/household_allergens_sheet.dart';

import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/factories/recipe_factory.dart';
import '../infrastructure/helpers/widget_test_app.dart';

class _Household extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

class _Users extends Mock implements UserService {}

/// A joined household with no group marked: known only once it has been read.
class _JoinedHousehold extends Fake implements HouseholdService {
  bool _found = false;

  @override
  bool get hasHousehold => _found;

  @override
  Future<bool?> checkHousehold() async => _found = true;
}

void main() {
  setUpAll(() => production.ServiceLocator.initialize(DIContainer()));
  setUp(TestServiceLocator.initialize);
  tearDown(TestServiceLocator.reset);

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext context) show,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => show(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder inCard(Finder row, [Type card = ButlerySheetListCard]) =>
      find.ancestor(of: row, matching: find.byType(card));

  testWidgets('övrigt dishes are rows in the card', (tester) async {
    await open(
      tester,
      (context) => showOvrigtSheet(
        context,
        dayName: 'Måndag',
        entries: const [
          WeeklyMenuPlanEntry(
            id: 'e1',
            day: DayOfWeek.mon,
            slot: MealSlot.ovrigt,
            recipeId: 'r1',
            recipeTitle: 'Bullar',
          ),
        ],
        titleOf: (entry) => entry.recipeTitle,
      ),
    );

    expect(inCard(find.text('Bullar')), findsOneWidget);
  });

  testWidgets('the box beside the övrigt dishes is a row with its warning, '
      'and a tap chooses it', (tester) async {
    OvrigtSheetResult? picked;
    await open(
      tester,
      (context) async => picked = await showOvrigtSheet(
        context,
        dayName: 'Måndag',
        entries: const [
          WeeklyMenuPlanEntry(
            id: 'e1',
            day: DayOfWeek.mon,
            slot: MealSlot.ovrigt,
            recipeId: 'r1',
            recipeTitle: 'Bullar',
          ),
        ],
        titleOf: (entry) => entry.recipeTitle,
        warningOf: (_) => const Text('bulle-varning'),
        box: (title: 'Matlåda: Gryta', warning: const Text('låd-varning')),
      ),
    );

    expect(inCard(find.text('låd-varning')), findsOneWidget);
    expect(inCard(find.text('bulle-varning')), findsOneWidget);
    await tester.tap(find.text('Matlåda: Gryta'));
    await tester.pumpAndSettle();
    expect(picked, isA<OvrigtPickBox>());
  });

  testWidgets('the duplicate comparison rows are in the card', (tester) async {
    Recipe recipe(String id) => RecipeFactory.build(id: id, title: 'Soppa');
    await open(
      tester,
      (context) => showDuplicateMergeSheet(
        context: context,
        existingRecipe: recipe('a'),
        newRecipe: recipe('b'),
        similarityScore: 0.9,
      ),
    );

    expect(inCard(find.byType(DuplicateMergeFieldRow).first), findsOneWidget);
  });

  group('household allergen switches', () {
    void stub({required bool hasHousehold}) {
      final household = _Household();
      when(() => household.hasHousehold).thenReturn(hasHousehold);
      final users = _Users();
      when(() => users.currentUserProfile).thenReturn(null);
      TestServiceLocator.registerMock<HouseholdService>(household);
      TestServiceLocator.registerMock<UserService>(users);
    }

    testWidgets('with a household they are in the card', (tester) async {
      stub(hasHousehold: true);
      await open(tester, showHouseholdAllergensSheet);

      expect(inCard(find.byType(HouseholdAllergenFilterTile)), findsOneWidget);
    });

    testWidgets('a household found after the sheet opened puts them in the '
        'card (BUT-2858)', (tester) async {
      final users = _Users();
      when(() => users.currentUserProfile).thenReturn(null);
      TestServiceLocator.registerMock<HouseholdService>(_JoinedHousehold());
      TestServiceLocator.registerMock<UserService>(users);
      await open(tester, showHouseholdAllergensSheet);

      expect(inCard(find.byType(HouseholdAllergenFilterTile)), findsOneWidget);
    });

    testWidgets('without one there is no empty card', (tester) async {
      stub(hasHousehold: false);
      await open(tester, showHouseholdAllergensSheet);

      expect(find.byType(ButlerySheetListCard), findsNothing);
    });
  });
}
