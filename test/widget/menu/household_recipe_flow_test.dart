/// Another household member's recipe opened from the week: the read-only
/// detail says who can change it, and the tap flow ends in the right place for
/// each outcome.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/viewmodels/menu/household_recipe_opener.dart';
import 'package:butlery/widgets/menu/calendar/household_recipe_flow.dart';
import 'package:butlery/widgets/menu/household_recipe_notice.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import 'household_week_harness.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockRecipeRepository extends Mock implements RecipeRepository {}

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Linssoppa',
    description: '',
    ingredients: const ['x'],
    instructions: const ['y'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

void main() {
  group('HouseholdRecipeNotice', () {
    testWidgets('names the owner', (tester) async {
      late String expected;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) {
              expected = context.l10n.householdRecipeOwnerNote('Malin');
              return const HouseholdRecipeNotice(ownerName: 'Malin');
            },
          ),
        ),
      );
      expect(expected, contains('Malin'));
      expect(find.text(expected), findsOneWidget);
    });

    testWidgets('without a name it says "ägaren"', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: const HouseholdRecipeNotice(ownerName: '  '),
        ),
      );
      expect(
        find.textContaining('Bara ägaren kan ändra receptet.'),
        findsOneWidget,
      );
    });
  });

  test('the route decodes the household arguments', () {
    final args = decodeRecipeDetailRouteArgs({
      'recipe': _recipe(),
      'readOnly': true,
      'householdRecipe': true,
      'householdOwnerName': 'Malin',
    });
    expect(args.readOnly, isTrue);
    expect(args.householdRecipe, isTrue);
    expect(args.householdOwnerName, 'Malin');
    expect(decodeRecipeDetailRouteArgs(_recipe()).householdRecipe, isFalse);
  });

  group('openHouseholdRecipe', () {
    final today = DateTime(2026, 12, 9);
    const roster = [
      HouseholdRosterMember(
        memberId: 'someone-else',
        type: HouseholdMemberType.user,
        displayName: 'Decoy',
        isMinor: false,
      ),
      HouseholdRosterMember(
        memberId: 'owner',
        type: HouseholdMemberType.user,
        displayName: 'Malin',
        isMinor: false,
      ),
    ];
    final plan =
        WeeklyMenuPlan.emptyHousehold(
          householdId: 'hh1',
          date: today,
        ).copyWith(
          entries: [
            WeeklyMenuPlanEntry(
              id: 'e1',
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              recipeId: 'r1',
              recipeTitle: 'Linssoppa',
              recipeOwnerId: 'owner',
            ),
          ],
        );

    Future<RouteSettings?> tapWith(
      WidgetTester tester,
      Future<Recipe?> Function() read, {
      WeeklyMenuPlan? onWeek,
      String? entryId,
    }) async {
      RouteSettings? pushed;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('sv'),
          onGenerateRoute: (settings) {
            if (settings.name == Routes.recipeDetail) {
              pushed = settings;
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Text('detail'),
              );
            }
            return null;
          },
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openHouseholdRecipe(
                  context,
                  plan: onWeek ?? plan,
                  recipeId: 'r1',
                  entryId: entryId,
                  currentUserId: 'me',
                  roster: roster,
                  presentServings: 3,
                  opener: HouseholdRecipeOpener(
                    now: () => today,
                    retryPause: Duration.zero,
                    read: ({required ownerId, required recipeId}) => read(),
                  ),
                ),
                child: const Text('tap'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('tap'));
      await tester.pumpAndSettle();
      return pushed;
    }

    testWidgets('success opens the detail read-only with the owner name', (
      tester,
    ) async {
      final pushed = await tapWith(tester, () async => _recipe());

      final args = decodeRecipeDetailRouteArgs(pushed?.arguments);
      expect(args.recipe?.id, 'r1');
      expect(args.readOnly, isTrue);
      expect(args.householdRecipe, isTrue);
      expect(args.householdOwnerName, 'Malin');
      expect(args.presentServings, 3);
    });

    testWidgets('the choices made on the dish go with it to the detail', (
      tester,
    ) async {
      final variant = EntryVariant(
        ingredientIndex: 0,
        lineHash: '0123456789abcdef',
        chosen: 'margarin',
        reasonKey: 'mjölk',
        auto: true,
      );
      final withVariant = plan.copyWith(
        entries: [
          plan.entries.single.copyWith(variants: [variant]),
        ],
      );

      final pushed = await tapWith(
        tester,
        () async => _recipe(),
        onWeek: withVariant,
      );

      expect(decodeRecipeDetailRouteArgs(pushed?.arguments).weekVariants, [
        variant,
      ]);
    });

    testWidgets('the same recipe twice opens as the dish that was tapped', (
      tester,
    ) async {
      const swap = EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: '0123456789abcdef',
        chosen: 'havregrädde',
      );
      final first = plan.entries.single;
      final twice = plan.copyWith(
        entries: [
          first,
          WeeklyMenuPlanEntry(
            id: 'e2',
            day: DayOfWeek.tue,
            slot: first.slot,
            recipeId: first.recipeId,
            recipeTitle: first.recipeTitle,
            recipeOwnerId: first.recipeOwnerId,
            variants: const [swap],
          ),
        ],
      );
      final pushed = await tapWith(
        tester,
        () async => _recipe(),
        onWeek: twice,
        entryId: 'e2',
      );
      expect(decodeRecipeDetailRouteArgs(pushed?.arguments).weekVariants, [
        swap,
      ]);
    });

    testWidgets("a party dish takes the guests' needs along", (tester) async {
      production.ServiceLocator.initialize(DIContainer());
      final flags = _MockFlags();
      when(() => flags.isEnabled(any())).thenReturn(true);
      TestServiceLocator.registerMock<FeatureFlagService>(flags);
      final party = plan.copyWith(
        parties: {
          DayOfWeek.mon: {'nötter'},
        },
      );

      final pushed = await withClock(
        Clock.fixed(plan.weekStartDate),
        () => tapWith(tester, () async => _recipe(), onWeek: party),
      );
      TestServiceLocator.unregister<FeatureFlagService>();

      expect(
        decodeRecipeDetailRouteArgs(pushed?.arguments).guestNeeds,
        const GuestNeeds({'nötter'}),
      );
    });

    testWidgets('a dish with no choices opens the detail with none', (
      tester,
    ) async {
      final pushed = await tapWith(tester, () async => _recipe());

      expect(decodeRecipeDetailRouteArgs(pushed?.arguments).weekVariants, []);
    });

    testWidgets('a recipe that is gone says so and opens nothing', (
      tester,
    ) async {
      final pushed = await tapWith(tester, () async => null);

      expect(pushed, isNull);
      expect(find.text('Receptet går inte att öppna längre'), findsOneWidget);
    });

    testWidgets('a failed read offers "Försök igen", which reads again', (
      tester,
    ) async {
      var reads = 0;
      final pushed = await tapWith(tester, () async {
        reads++;
        if (reads == 1) throw Exception('x');
        return _recipe();
      });

      expect(pushed, isNull);
      expect(reads, 1);
      await tester.tap(find.text('Försök igen'));
      await tester.pumpAndSettle();

      expect(reads, 2);
      expect(find.text('detail'), findsOneWidget);
    });
  });

  group('tapping another member\'s dish in the household week', () {
    late _MockRecipeRepository repo;

    setUp(() async {
      await BaseUnitTest.setupUnitWithProductionLocator();
      repo = _MockRecipeRepository();
      TestServiceLocator.registerSingleton<RecipeRepository>(repo);
    });

    tearDown(() async {
      await TestServiceLocator.reset();
    });

    WeeklyMenuPlanEntry dish(
      String? owner, {
      MealSlot slot = MealSlot.ovrigt,
    }) => WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.mon,
      slot: slot,
      recipeId: 'r1',
      recipeTitle: 'Linssoppa',
      recipeOwnerId: owner,
    );

    // A household dish whose recipe this device cannot read has no "open"
    // choice on the meal sheet, so the övrigt list is where a tap on it
    // reaches the hand-off.
    Future<void> tapDish(WidgetTester tester) async {
      await tester.tap(find.text('Linssoppa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Linssoppa').last);
      await tester.pumpAndSettle();
      final open = find.text('Visa receptet');
      if (open.evaluate().isNotEmpty) {
        await tester.tap(open);
        await tester.pumpAndSettle();
      }
    }

    testWidgets('a cache miss reads the owner\'s recipe and opens it '
        'read-only as a household recipe', (tester) async {
      when(
        () => repo.readSharedRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      ).thenAnswer((_) async => _recipe());
      final rig = await pumpHouseholdCalendar(
        tester,
        hhWeek([dish('erik')]),
      );

      await tapDish(tester);

      verify(
        () => repo.readSharedRecipe(ownerId: 'erik', recipeId: 'r1'),
      ).called(1);
      final route = rig.opened.singleWhere(
        (r) => r.name == Routes.recipeDetail,
      );
      final args = decodeRecipeDetailRouteArgs(route.arguments);
      expect(args.recipe?.id, 'r1');
      expect(args.readOnly, isTrue);
      expect(args.householdRecipe, isTrue);
      expect(args.householdOwnerName, 'Erik');
      await hhLeave(tester);
    });

    testWidgets('a dish with no other owner is not read from anyone', (
      tester,
    ) async {
      final rig = await pumpHouseholdCalendar(tester, hhWeek([dish(null)]));

      await tapDish(tester);

      verifyNever(
        () => repo.readSharedRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      );
      expect(rig.opened.where((r) => r.name == Routes.recipeDetail), isEmpty);
      await hhLeave(tester);
    });

    void stubRead() => when(
      () => repo.readSharedRecipe(
        ownerId: any(named: 'ownerId'),
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer((_) async => _recipe());

    testWidgets('a middag dish of another member offers "Visa receptet" '
        'and opens it as a household recipe', (tester) async {
      stubRead();
      final rig = await pumpHouseholdCalendar(
        tester,
        hhWeek([dish('erik', slot: MealSlot.middag)]),
      );

      await tester.tap(find.text('Linssoppa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Visa receptet'));
      await tester.pumpAndSettle();

      verify(
        () => repo.readSharedRecipe(ownerId: 'erik', recipeId: 'r1'),
      ).called(1);
      final route = rig.opened.singleWhere(
        (r) => r.name == Routes.recipeDetail,
      );
      expect(
        decodeRecipeDetailRouteArgs(route.arguments).householdRecipe,
        true,
      );
      await hhLeave(tester);
    });

    testWidgets('a middag dish with no owner and no cached recipe offers '
        'nothing to open', (tester) async {
      await pumpHouseholdCalendar(
        tester,
        hhWeek([dish(null, slot: MealSlot.middag)]),
      );

      await tester.tap(find.text('Linssoppa'));
      await tester.pumpAndSettle();

      expect(find.text('Flytta'), findsOneWidget, reason: 'the sheet is up');
      expect(find.text('Visa receptet'), findsNothing);
      await hhLeave(tester);
    });

    testWidgets('a read-only reader tapping another member\'s middag dish '
        'reaches the owner\'s recipe', (tester) async {
      stubRead();
      final rig = await pumpHouseholdCalendar(
        tester,
        hhWeek([dish('erik', slot: MealSlot.middag)]),
        adult: false,
      );

      await tester.tap(find.text('Linssoppa'));
      await tester.pumpAndSettle();

      verify(
        () => repo.readSharedRecipe(ownerId: 'erik', recipeId: 'r1'),
      ).called(1);
      expect(
        rig.opened.where((r) => r.name == Routes.recipeDetail),
        hasLength(1),
      );
      await hhLeave(tester);
    });
  });
}
