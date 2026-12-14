/// BUT-2483 D3: "Lägg i menyn" from a recipe, the multi-select and copying a
/// week put a dish's choice on the person's own week as they save it, with
/// no read beyond the week reads each path already made; a household week
/// and a week whose cap is full get none.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'entry_choice_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

/// Avoids milk, so "smör eller margarin" reads margarine.
UserProfile _profile() => UserProfile(
  uid: 'u',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 1, 1),
  allergenPreferences: const UserAllergenPreferences(
    trackedAllergens: {'mjölk'},
    trackedDietary: {},
  ),
  settingsMerged: true,
);

EntryVariant _variant(int index, {String chosen = 'margarin'}) => EntryVariant(
  ingredientIndex: index,
  lineHash: LineChoices.hashOf(smorEllerMargarin),
  chosen: chosen,
  reasonKey: 'mjölk',
  auto: true,
);

WeeklyMenuPlan _week(
  DateTime weekStart, {
  List<WeeklyMenuPlanEntry> entries = const [],
  String? household,
}) => WeeklyMenuPlan(
  id: 'u_${weekStart.toIso8601String()}',
  userId: 'u',
  weekStartDate: weekStart,
  entries: entries,
  createdAt: DateTime(2026, 4, 1),
  updatedAt: DateTime(2026, 4, 1),
  householdId: household,
);

/// A dish holding all [kMaxWeekVariants] rows, in övrigt on Sunday so it
/// takes no lunch or middag a path places on.
WeeklyMenuPlanEntry _fullDish() => WeeklyMenuPlanEntry(
  id: 'full',
  day: DayOfWeek.sun,
  slot: MealSlot.ovrigt,
  recipeId: 'other',
  recipeTitle: 'other',
  variants: [for (var i = 0; i < kMaxWeekVariants; i++) _variant(i)],
);

/// Kaka already on the week with no choice: the person took it away, so a
/// later save must not put one back.
WeeklyMenuPlanEntry _keptPlain() => const WeeklyMenuPlanEntry(
  id: 'plain',
  day: DayOfWeek.mon,
  slot: MealSlot.ovrigt,
  recipeId: 'kaka',
  recipeTitle: 'kaka',
);

void main() {
  final mon = DateTime(2026, 4, 6);
  final nextMon = DateTime(2026, 4, 13);
  final kaka = butterOrMargarine();

  late _MockRepo repo;
  late WeeklyMenuPlanService service;
  late List<WeeklyMenuPlan> saved;

  /// What the service finds in memory. "Lägg i menyn" and the multi-select
  /// hand in the recipe themselves, so their groups find nothing here.
  late Recipe? Function(String id) inMemory;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    saved = [];
    inMemory = (id) => id == kaka.id ? kaka : null;
    repo = _MockRepo();
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(_profile());
    when(() => repo.save(any())).thenAnswer((inv) async {
      saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(
      repository: repo,
      userService: userService,
      recipeById: (id) => inMemory(id),
    );
  });

  tearDown(() => service.onDispose());

  void stored(DateTime weekStart, WeeklyMenuPlan? plan) {
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: weekStart,
      ),
    ).thenAnswer((_) async => plan);
  }

  void expectNoExtraRead({required int weekReads}) {
    verify(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).called(weekReads);
    verify(() => repo.save(any())).called(1);
    verifyNoMoreInteractions(repo);
  }

  WeeklyMenuPlanEntry added(String recipeId) => saved.single.entries
      .singleWhere((e) => e.recipeId == recipeId && e.id != 'plain');

  WeeklyMenuPlanEntry kept() =>
      saved.single.entries.singleWhere((e) => e.id == 'plain');

  group('Lägg i menyn (assignRecipeToTargets)', () {
    setUp(() => inMemory = (_) => null);

    Future<void> assign() => service.assignRecipeToTargets(
      weekStart: mon,
      recipe: kaka,
      targets: const [(day: DayOfWeek.tue, slot: MealSlot.middag)],
    );

    test('the dish gets the choice on the own week', () async {
      stored(mon, null);

      await assign();

      expect(added('kaka').variants.single.chosen, 'margarin');
      expectNoExtraRead(weekReads: 1);
    });

    test('a household week gets none', () async {
      stored(mon, _week(mon, household: 'h1'));

      await assign();

      expect(added('kaka').variants, isEmpty);
    });

    test('a week whose cap is full gets none', () async {
      stored(mon, _week(mon, entries: [_fullDish()]));

      await assign();

      expect(added('kaka').variants, isEmpty);
      expectNoExtraRead(weekReads: 1);
    });

    test('a dish already on the week gets no choice back', () async {
      stored(mon, _week(mon, entries: [_keptPlain()]));

      await assign();

      expect(kept().variants, isEmpty);
      expect(added('kaka').variants.single.chosen, 'margarin');
    });
  });

  group('the multi-select (bulkAssignRecipes)', () {
    setUp(() => inMemory = (_) => null);

    Future<void> assign() => service.bulkAssignRecipes(
      weekStart: mon,
      startDay: DayOfWeek.tue,
      slot: MealSlot.middag,
      recipes: [kaka],
    );

    test('the dish gets the choice on the own week', () async {
      stored(mon, null);

      await assign();

      expect(added('kaka').variants.single.chosen, 'margarin');
      expectNoExtraRead(weekReads: 1);
    });

    test('a household week gets none', () async {
      stored(mon, _week(mon, household: 'h1'));

      await assign();

      expect(added('kaka').variants, isEmpty);
    });

    test('a week whose cap is full gets none', () async {
      stored(mon, _week(mon, entries: [_fullDish()]));

      await assign();

      expect(added('kaka').variants, isEmpty);
      expectNoExtraRead(weekReads: 1);
    });

    test('a dish already on the week gets no choice back', () async {
      stored(mon, _week(mon, entries: [_keptPlain()]));

      await assign();

      expect(kept().variants, isEmpty);
      expect(added('kaka').variants.single.chosen, 'margarin');
    });
  });

  group('copying a week (copyWeek)', () {
    // The source dish carries a choice the person made by hand; the copy
    // does not take it but makes its own for the new week.
    final source = _week(
      mon,
      entries: [
        WeeklyMenuPlanEntry(
          id: 'src',
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          recipeId: 'kaka',
          recipeTitle: 'kaka',
          variants: [_variant(0, chosen: 'smör')],
        ),
      ],
    );

    Future<int> copy() =>
        service.copyWeek(fromWeekStart: mon, toWeekStart: nextMon);

    test('the copied dish gets a new choice for the new week, not the old '
        'one', () async {
      stored(mon, source);
      stored(nextMon, null);

      expect(await copy(), 1);

      final variant = added('kaka').variants.single;
      expect(variant.chosen, 'margarin');
      expect(variant.reasonKey, 'mjölk');
      expectNoExtraRead(weekReads: 2);
    });

    test('a household week gets none', () async {
      stored(mon, source);
      stored(nextMon, _week(nextMon, household: 'h1'));

      expect(await copy(), 1);

      expect(added('kaka').variants, isEmpty);
    });

    test('a week whose cap is full gets none', () async {
      stored(mon, source);
      stored(nextMon, _week(nextMon, entries: [_fullDish()]));

      expect(await copy(), 1);

      expect(added('kaka').variants, isEmpty);
      expectNoExtraRead(weekReads: 2);
    });

    test('a dish already on the new week gets no choice back', () async {
      stored(mon, source);
      stored(nextMon, _week(nextMon, entries: [_keptPlain()]));

      expect(await copy(), 1);

      expect(kept().variants, isEmpty);
      expect(added('kaka').variants.single.chosen, 'margarin');
    });
  });
}
