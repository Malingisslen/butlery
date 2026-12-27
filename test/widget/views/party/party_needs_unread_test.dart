/// BUT-2546: a recipe added from outside the week asks about the guests, and
/// adds nothing when what they need cannot be read.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/selection_app_bar.dart';
import 'package:butlery/widgets/common/dialogs/slot_picker_dialog.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';

class _Flags extends Mock implements FeatureFlagService {}

class _Recipes extends Mock implements RecipeListViewModel {}

class _Service extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

void main() {
  late _Service service;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(DateTime(2026));
  });

  setUp(() {
    service = _Service();
    final flags = _Flags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    TestServiceLocator.registerSingleton<FeatureFlagService>(flags);
    TestServiceLocator.registerSingleton<WeeklyMenuPlanService>(service);
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  DateTime monday(Invocation invocation) => IsoWeekUtils.weekStartOf(
    invocation.positionalArguments.single as DateTime,
  );

  WeeklyMenuPlanRead empty(DateTime week, {bool failed = false}) =>
      WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(userId: 'u', date: week),
        readFailed: failed,
      );

  /// Eight recipes from Monday's middag, the last one into next week.
  Future<void> bulkAddOverTwoWeeks(
    WidgetTester tester,
    List<Recipe> recipes,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final list = _Recipes();
    when(() => list.selectedRecipes).thenReturn(recipes);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => minaReceptBulkAddToMenu(context, list),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('mån').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('nu, 1 i vecka'));
    await tester.pumpAndSettle();
    expect(find.byType(SlotPickerDialog), findsNothing);
  }

  final eight = [for (var i = 0; i < 7; i++) wishRecipe('r$i'), nutDish];

  void verifyNothingAdded() => verifyNever(
    () => service.bulkAssignRecipes(
      weekStart: any(named: 'weekStart'),
      startDay: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipes: any(named: 'recipes'),
    ),
  );

  testWidgets('next week\'s party is asked about for what spills over', (
    tester,
  ) async {
    final thisWeek = IsoWeekUtils.weekStartOf(DateTime.now());
    when(() => service.readWeek(any())).thenAnswer((invocation) async {
      final week = monday(invocation);
      if (week == thisWeek) return empty(week);
      return WeeklyMenuPlanRead(
        plan: partyWeek(monday: week, parties: {DayOfWeek.sat: nutFree}),
        readFailed: false,
      );
    });

    await bulkAddOverTwoWeeks(tester, eight);

    expect(find.text('Lägg till ändå?'), findsOneWidget);
    expect(find.textContaining('nut innehåller'), findsOneWidget);
    verifyNothingAdded();
  });

  testWidgets('next week unread adds nothing and says so', (tester) async {
    final thisWeek = IsoWeekUtils.weekStartOf(DateTime.now());
    when(() => service.readWeek(any())).thenAnswer((invocation) async {
      final week = monday(invocation);
      return empty(week, failed: week != thisWeek);
    });

    await bulkAddOverTwoWeeks(tester, eight);

    final l10n = AppLocalizations.of(tester.element(find.text('open')));
    expect(
      find.textContaining(l10n.weekTemplatePreviewFailed),
      findsOneWidget,
    );
    verifyNothingAdded();
  });
}
