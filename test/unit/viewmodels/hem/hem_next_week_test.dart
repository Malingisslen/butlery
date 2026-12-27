/// "Inte i kväll", "Nästa vecka" (BUT-2541): tonight's dish is asked for and
/// leaves the week in one tap, and Ångra takes back both. The real plan edits
/// over one week held in memory; the asking is a mock.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/hem/hem_dinner_mover.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_evenings.dart';

import '../../services/menu/leftover_dinner_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockNextWeek extends Mock implements NextWeekService {}

class _FakeWeek extends Fake implements WeeklyMenuPlan {}

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

class _OneWeek extends WeeklyMenuPlanService {
  _OneWeek(this.stored)
    : super(repository: _MockRepo(), userService: _MockUserService());

  WeeklyMenuPlan stored;
  bool refuses = false;

  @override
  Future<WeeklyMenuPlanRead> readWeek(DateTime date) async =>
      WeeklyMenuPlanRead(plan: stored, readFailed: false);

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    if (refuses) throw Exception('refused');
    stored = plan;
  }
}

Recipe _dish(String id, String title) => leftoverRecipe(id, title).copyWith(
  tagResult: TagResult(
    tags: const {},
    allergenStatus: const {},
    dietaryStatus: const {},
    coverage: 1,
    generatedAt: DateTime(2026),
    generatorVersion: kTagGeneratorVersion,
  ),
);

NextWeekMark _mark(NextWeekMarkOutcome outcome) => NextWeekMark(
  outcome: outcome,
  recipeId: 'stew',
  title: 'Linsgryta',
  ownerId: 'u',
);

const _mon = DayOfWeek.mon;
const _wed = DayOfWeek.wed;
final _monday = DateTime(2026, 4, 6, 17);

void main() {
  late _OneWeek weeks;
  late _MockNextWeek nextWeek;
  late HemDinnerMover mover;
  final recipes = {
    for (final r in [_dish('stew', 'Linsgryta'), _dish('safe', 'Pizza')])
      r.id: r,
  };

  setUpAll(() {
    registerFallbackValue(_FakeWeek());
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(_mark(NextWeekMarkOutcome.marked));
  });

  setUp(() {
    // Monday's stew is also Wednesday's evening of leftovers.
    weeks = _OneWeek(
      leftoverWeek(
        middagar: {_mon: 'stew'},
        boxes: {middagAt(_wed): eveningFrom(_mon)},
      ),
    );
    nextWeek = _MockNextWeek();
    when(() => nextWeek.canMarkEntry(any(), any())).thenReturn(true);
    when(
      () => nextWeek.markEntry(any(), any()),
    ).thenAnswer((_) async => _mark(NextWeekMarkOutcome.marked));
    when(
      () => nextWeek.undo(any()),
    ).thenAnswer((_) async => NextWeekUndo.undone);
    final evenings = hemLeftoverEvenings(
      service: weeks,
      recipeById: (id) => recipes[id],
      library: () => [recipes['safe']!],
      householdPrefs: () async => UserAllergenPreferences.none,
      readDislikes: () async => const {},
      householdSize: (_) => 2,
    );
    mover = HemDinnerMover(
      write: (move) async => throw UnimplementedError(),
      recipeById: (id) => recipes[id],
      strike: (strike, {required undo}) => hemStrikeDinner(
        weeks,
        strike,
        undo: undo,
        recipeById: (id) => recipes[id],
        profile: () => null,
        evenings: evenings,
      ),
      fitsTonight: (_) => true,
      enabled: () => true,
      plan: () => weeks.stored,
      hero: () {
        final entry = weeks.stored.entryAt(_mon, MealSlot.middag);
        return entry == null ? null : HemHero(entry: entry, isTonight: true);
      },
      fixedDays: () => const {},
      isAdult: () => true,
      reload: () async {},
      now: clock.now,
      nextWeek: () => nextWeek,
    );
  });

  tearDown(() => mover.dispose());

  Future<void> tonight(Future<void> Function() body) =>
      withClock(Clock.fixed(_monday), body);

  String? on(DayOfWeek day) =>
      weeks.stored.entryAt(day, MealSlot.middag)?.recipeId;

  test(
    'the dish is asked for, leaves the week, and the evening that lived '
    'on it gets a dish; Ångra takes all of it back',
    () => tonight(() async {
      expect(mover.canTakeNextWeek, isTrue);
      final result = await mover.takeNextWeek();

      expect(result.status, HemMoveStatus.moved);
      expect(on(_mon), isNull);
      expect(on(_wed), 'safe');
      expect(weeks.stored.leftoverEvenings, isEmpty);
      expect(mover.struck?.nextWeek?.title, 'Linsgryta');
      expect(mover.freedRecipeId, 'stew');

      expect((await mover.undo()).status, HemMoveStatus.moved);
      expect(on(_mon), 'stew');
      expect(on(_wed), isNull);
      expect(weeks.stored.leftoverEvenings[_wed]?.fromDay, _mon);
      verify(() => nextWeek.undo(any())).called(1);
      expect(mover.struck, isNull);
    }),
  );

  test(
    'a dish that could not be asked for stays in the week',
    () => tonight(() async {
      when(
        () => nextWeek.markEntry(any(), any()),
      ).thenAnswer((_) async => _mark(NextWeekMarkOutcome.full));
      final result = await mover.takeNextWeek();
      expect(result.status, HemMoveStatus.saveFailed);
      expect(result.mark?.outcome, NextWeekMarkOutcome.full);
      expect(on(_mon), 'stew');
      expect(mover.struck, isNull);
    }),
  );

  test(
    'when the week refuses, the asking is taken back',
    () => tonight(() async {
      weeks.refuses = true;
      final result = await mover.takeNextWeek();
      expect(result.status, HemMoveStatus.saveFailed);
      expect(on(_mon), 'stew');
      verify(() => nextWeek.undo(any())).called(1);
      expect(mover.struck, isNull);
    }),
  );

  test(
    'Ångra that cannot take the asking back says so, the dish is back',
    () => tonight(() async {
      await mover.takeNextWeek();
      when(
        () => nextWeek.undo(any()),
      ).thenAnswer((_) async => NextWeekUndo.offline);
      final result = await mover.undo();
      expect(result.status, HemMoveStatus.moved);
      expect(result.markKept, isNotNull);
      expect(on(_mon), 'stew');
    }),
  );

  test(
    'Stryk asks for nothing',
    () => tonight(() async {
      await mover.strikeTonight();
      expect(mover.struck?.nextWeek, isNull);
      await mover.undo();
      verifyNever(() => nextWeek.markEntry(any(), any()));
      verifyNever(() => nextWeek.undo(any()));
    }),
  );

  test(
    'is not offered for an evening of leftovers, or a dish that cannot be '
    'asked for',
    () => tonight(() async {
      weeks.stored = weeks.stored.copyWith(entries: const []);
      expect(mover.canTakeNextWeek, isFalse);
      expect((await mover.takeNextWeek()).status, HemMoveStatus.unchanged);

      weeks.stored = leftoverWeek(middagar: {_mon: 'stew'});
      expect(mover.canTakeNextWeek, isTrue);
      when(() => nextWeek.canMarkEntry(any(), any())).thenReturn(false);
      expect(mover.canTakeNextWeek, isFalse);
    }),
  );
}
