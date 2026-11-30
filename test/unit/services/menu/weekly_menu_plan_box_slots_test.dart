/// A box can stand at lunch, middag or övrigt (meny-inkop, 2026-11-30). A box
/// at lunch or middag IS that meal, so no placement path may put a dish
/// there; a box at övrigt sits beside the dishes and blocks nothing.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/week_template_apply.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

const _box = Lunchbox(
  source: LunchboxSource.prepDay,
  recipeId: 'chili',
  recipeTitle: 'Chili',
);

BoxSlot _at(DayOfWeek day, MealSlot slot) => (day: day, slot: slot);

Recipe _recipe(String id) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: const ['x'],
    instructions: const ['y'],
    mealType: 'Lunch',
  ),
  type: RecipeType.personal,
);

WeeklyMenuPlanEntry _entry(DayOfWeek day, MealSlot slot, String id) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: slot,
      recipeId: id,
      recipeTitle: id,
    );

/// Where each dish stands, by recipe. An entry's `==` compares only its id.
List<String> _places(WeeklyMenuPlan plan) => [
  for (final e in plan.entries) '${e.recipeId}@${e.day.name}.${e.slot.name}',
];

void main() {
  final mon = DateTime(2026, 4, 6);
  final nextMon = mon.add(const Duration(days: 7));
  final monMiddag = _at(DayOfWeek.mon, MealSlot.middag);
  final monOvrigt = _at(DayOfWeek.mon, MealSlot.ovrigt);

  late _MockRepo repo;
  late _MockUserService userService;
  late WeeklyMenuPlanService service;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    repo = _MockRepo();
    userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026, 1, 1),
        lastActiveAt: DateTime(2026, 1, 1),
      ),
    );
    when(() => repo.save(any())).thenAnswer((_) async {});
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
  });

  void stubWeek(DateTime weekStart, WeeklyMenuPlan? plan) {
    when(
      () => repo.fetchForWeek(userId: 'u', weekStart: weekStart),
    ).thenAnswer((_) async => plan);
  }

  WeeklyMenuPlan week({
    DateTime? date,
    List<WeeklyMenuPlanEntry> entries = const [],
    Map<BoxSlot, Lunchbox> boxes = const {},
  }) => WeeklyMenuPlan.empty(
    userId: 'u',
    date: date ?? mon,
  ).copyWith(entries: entries, lunchboxes: boxes);

  WeeklyMenuPlan savedPlan() =>
      verify(() => repo.save(captureAny())).captured.single as WeeklyMenuPlan;

  group('moveBox', () {
    test('a box moved onto a middag dish swaps: the dish takes the box\'s '
        'lunch', () {
      final dish = _entry(DayOfWeek.mon, MealSlot.middag, 'soup');
      final plan = week(
        entries: [dish],
        boxes: {_at(DayOfWeek.mon, MealSlot.lunch): _box},
      );

      final moved = service.moveBox(
        plan: plan,
        from: _at(DayOfWeek.mon, MealSlot.lunch),
        to: monMiddag,
      );

      expect(moved.lunchboxes, {monMiddag: _box});
      expect(_places(moved), ['soup@mon.lunch']);
    });

    test('moveLunchbox is the same move between two lunches', () {
      final plan = week(boxes: {_at(DayOfWeek.mon, MealSlot.lunch): _box});

      final moved = service.moveLunchbox(
        plan: plan,
        fromDay: DayOfWeek.mon,
        toDay: DayOfWeek.wed,
      );

      expect(moved.lunchboxes, {_at(DayOfWeek.wed, MealSlot.lunch): _box});
    });
  });

  group('moveEntry onto a box', () {
    test('a lunch dish dropped on a middag box swaps with it', () {
      final dish = _entry(DayOfWeek.tue, MealSlot.lunch, 'soup');
      final plan = week(entries: [dish], boxes: {monMiddag: _box});

      final moved = service.moveEntry(
        plan: plan,
        entryId: dish.id,
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.middag,
      );

      expect(_places(moved), ['soup@mon.middag']);
      expect(moved.lunchboxes, {_at(DayOfWeek.tue, MealSlot.lunch): _box});
    });

    test('an övrigt dish dropped on a middag box takes the middag and the '
        'box joins övrigt', () {
      final dish = _entry(DayOfWeek.tue, MealSlot.ovrigt, 'fika');
      final other = _entry(DayOfWeek.tue, MealSlot.ovrigt, 'bulle');
      final plan = week(entries: [dish, other], boxes: {monMiddag: _box});

      final moved = service.moveEntry(
        plan: plan,
        entryId: dish.id,
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.middag,
      );

      expect(_places(moved), ['fika@mon.middag', 'bulle@tue.ovrigt']);
      expect(moved.lunchboxes, {_at(DayOfWeek.tue, MealSlot.ovrigt): _box});
    });

    test('an övrigt dish is not moved onto a box when a box already stands '
        'at its own övrigt, as the two boxes would swap instead', () {
      final dish = _entry(DayOfWeek.tue, MealSlot.ovrigt, 'fika');
      final plan = week(
        entries: [dish],
        boxes: {
          _at(DayOfWeek.tue, MealSlot.lunch): _box,
          _at(DayOfWeek.tue, MealSlot.ovrigt): _box,
        },
      );

      final moved = service.moveEntry(
        plan: plan,
        entryId: dish.id,
        toDay: DayOfWeek.tue,
        toSlot: MealSlot.lunch,
      );

      expect(moved, same(plan));
    });

    test('an övrigt dish dropped on a box made from a middag is refused when '
        'the box would land on or before that middag', () {
      const fromWed = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.wed,
      );
      final dish = _entry(DayOfWeek.mon, MealSlot.ovrigt, 'fika');
      final plan = week(
        entries: [dish, _entry(DayOfWeek.wed, MealSlot.middag, 'gryta')],
        boxes: {_at(DayOfWeek.fri, MealSlot.lunch): fromWed},
      );

      final moved = service.moveEntry(
        plan: plan,
        entryId: dish.id,
        toDay: DayOfWeek.fri,
        toSlot: MealSlot.lunch,
      );

      expect(moved, same(plan));
    });
  });

  group('a box at övrigt blocks nothing, a box at middag blocks that meal', () {
    test('addEntry places an övrigt dish beside a box and refuses a middag '
        'dish on a middag box', () {
      final plan = week(boxes: {monOvrigt: _box, monMiddag: _box});

      final ovrigt = service.addEntry(
        plan: plan,
        day: DayOfWeek.mon,
        slot: MealSlot.ovrigt,
        recipe: _recipe('fika'),
      );
      final middag = service.addEntry(
        plan: plan,
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipe: _recipe('soup'),
      );

      expect(_places(ovrigt), ['fika@mon.ovrigt']);
      expect(middag, same(plan));
    });

    test('assignRecipeToTargets counts the övrigt target and not the middag '
        'box', () async {
      stubWeek(mon, week(boxes: {monOvrigt: _box, monMiddag: _box}));

      final placed = await service.assignRecipeToTargets(
        weekStart: mon,
        recipe: _recipe('soup'),
        targets: [
          (day: DayOfWeek.mon, slot: MealSlot.ovrigt),
          (day: DayOfWeek.mon, slot: MealSlot.middag),
        ],
      );

      expect(placed, 1);
      expect(_places(savedPlan()), ['soup@mon.ovrigt']);
    });

    test('bulkMoveEntries moves a dish onto an övrigt that holds a box and '
        'moves nothing onto a middag box', () async {
      final a = _entry(DayOfWeek.tue, MealSlot.lunch, 'a');
      stubWeek(
        mon,
        week(entries: [a], boxes: {monOvrigt: _box, monMiddag: _box}),
      );

      final toMiddag = await service.bulkMoveEntries(
        weekStart: mon,
        entryIds: [a.id],
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.middag,
      );
      expect(toMiddag, 0);
      verifyNever(() => repo.save(any()));

      final toOvrigt = await service.bulkMoveEntries(
        weekStart: mon,
        entryIds: [a.id],
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.ovrigt,
      );
      expect(toOvrigt, 1);
      expect(_places(savedPlan()), ['a@mon.ovrigt']);
    });

    test('copyWeek copies an övrigt dish onto a destination övrigt box and '
        'skips a middag dish onto a destination middag box', () async {
      stubWeek(
        mon,
        week(
          entries: [
            _entry(DayOfWeek.mon, MealSlot.ovrigt, 'fika'),
            _entry(DayOfWeek.mon, MealSlot.middag, 'stew'),
          ],
        ),
      );
      stubWeek(
        nextMon,
        week(date: nextMon, boxes: {monOvrigt: _box, monMiddag: _box}),
      );

      final copied = await service.copyWeek(
        fromWeekStart: mon,
        toWeekStart: nextMon,
      );

      expect(copied, 1);
      expect(_places(savedPlan()), ['fika@mon.ovrigt']);
    });

    group('the suggested week', () {
      test('a generated middag skips the day whose middag is a box and an '
          'övrigt dish still lands on the day whose övrigt holds one', () {
        final result = service.distributeFromGeneratedMenu(
          generated: {
            'middag': [_recipe('stew')],
            'ovrigt': [_recipe('fika')],
          },
          weekStart: mon,
          existing: week(boxes: {monOvrigt: _box, monMiddag: _box}),
          now: mon,
        );

        expect(result.plan.entryAt(DayOfWeek.mon, MealSlot.middag), isNull);
        expect(
          result.plan.entryAt(DayOfWeek.tue, MealSlot.middag)?.recipeId,
          'stew',
        );
        expect(
          result.plan.entryAt(DayOfWeek.mon, MealSlot.ovrigt)?.recipeId,
          'fika',
        );
      });

      test('a week whose every middag is a box overflows the middag', () {
        final result = service.distributeFromGeneratedMenu(
          generated: {
            'middag': [_recipe('stew')],
          },
          weekStart: mon,
          existing: week(
            boxes: {
              for (final d in DayOfWeek.values) _at(d, MealSlot.middag): _box,
            },
          ),
          now: mon,
        );

        expect(result.overflow.map((r) => r.id), ['stew']);
        expect(result.plan.entries, isEmpty);
      });
    });

    group('WeekTemplateApply', () {
      TemplateDish dish(MealSlot slot, String id) => TemplateDish(
        entry: WeekTemplateEntry(
          day: DayOfWeek.mon,
          slot: slot,
          recipeId: id,
          recipeTitle: id,
        ),
        state: TemplateDishState.unverified,
      );

      for (final mode in WeekTemplateApplyMode.values) {
        test('${mode.name} leaves a middag box to the box and puts the övrigt '
            'dish beside an övrigt box', () {
          final result = WeekTemplateApply.apply(
            plan: week(boxes: {monOvrigt: _box, monMiddag: _box}),
            dishes: [
              dish(MealSlot.middag, 'stew'),
              dish(MealSlot.ovrigt, 'fika'),
            ],
            mode: mode,
          );

          expect(_places(result.plan), ['fika@mon.ovrigt']);
        });
      }

      test('undo does not return a middag under a box set since, but does '
          'return an övrigt dish beside one', () {
        final before = week(
          entries: [
            _entry(DayOfWeek.mon, MealSlot.middag, 'old-middag'),
            _entry(DayOfWeek.mon, MealSlot.ovrigt, 'old-fika'),
          ],
        );
        final applied = WeekTemplateApply.apply(
          plan: before,
          dishes: [
            dish(MealSlot.middag, 'new'),
            dish(MealSlot.ovrigt, 'newer'),
          ],
          mode: WeekTemplateApplyMode.replace,
        );
        final boxedSince = applied.plan
            .withBox(monMiddag, _box)
            .withBox(monOvrigt, _box);

        final undone = WeekTemplateApply.undo(boxedSince, applied);

        expect(undone.entryAt(DayOfWeek.mon, MealSlot.middag), isNull);
        expect(
          _places(undone),
          contains('old-fika@mon.ovrigt'),
          reason: 'övrigt is not blocked by its box',
        );
        expect(undone.lunchboxes.keys, containsAll([monMiddag, monOvrigt]));
      });
    });

    test('restoreWeek drops a dish at a meal that became a box and keeps the '
        'övrigt dish and the lunch dish', () {
      final restored = service.restoreWeek(
        week(boxes: {monMiddag: _box, monOvrigt: _box}),
        [
          _entry(DayOfWeek.mon, MealSlot.lunch, 'lunch'),
          _entry(DayOfWeek.mon, MealSlot.middag, 'middag'),
          _entry(DayOfWeek.mon, MealSlot.ovrigt, 'fika'),
        ],
      );

      expect(_places(restored), ['lunch@mon.lunch', 'fika@mon.ovrigt']);
    });
  });
}
