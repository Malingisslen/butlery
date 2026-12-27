/// Unit tests for [WeeklyMenuPlanViewModel] (BUT-361).
///
/// Focuses on behaviour the view contracts against:
///  * loadWeek short-circuits when the target week is already resident
///  * applyGeneratedMenu single-flight guard blocks concurrent taps
///  * moveEntry / removeEntry / clearWeek short-circuit when nothing changes
///    (no notify + no save)
///  * assignFromOverflow prunes the tray
///  * previousWeek / nextWeek arithmetic survives ISO year boundaries
///  * Service errors surface via BaseViewModel.error + hasError
///
/// Mocks the `WeeklyMenuPlanService` and `UnifiedRecipeService` layers so
/// the VM's orchestration logic (and only that) is exercised.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

/// BUT-1939: the viewmodels read through `readWeek`, which carries the
/// `readFailed` bit beside the plan. Every stub here answers a SUCCESSFUL
/// read; the refusal cases build their own with `readFailed: true`.
WeeklyMenuPlanRead _read(WeeklyMenuPlan plan) =>
    WeeklyMenuPlanRead(plan: plan, readFailed: false);

class _MockWeeklyMenuPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockUnifiedRecipeService extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockMenuShoppingListGenerator extends Mock
    implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

WeeklyMenuPlan _plan({
  String userId = 'u-1',
  DateTime? weekStart,
  List<WeeklyMenuPlanEntry> entries = const [],
}) {
  final ws = IsoWeekUtils.weekStartOf(weekStart ?? DateTime(2026, 4, 13));
  final now = DateTime(2026, 4, 18, 12);
  return WeeklyMenuPlan(
    id: IsoWeekUtils.weekIdFor(userId, ws),
    userId: userId,
    weekStartDate: ws,
    entries: entries,
    createdAt: now,
    updatedAt: now,
  );
}

/// BUT-2215: the viewmodel publishes and saves `nextRevision()` of what the
/// service computed — a new instance carrying the SAME entries and presence
/// instances, as a new revision. This matcher keeps the identity checks those
/// tests were written with.
Matcher _shows(WeeklyMenuPlan expected) => isA<WeeklyMenuPlan>()
    .having((p) => p.id, 'id', expected.id)
    .having((p) => p.entries, 'entries', same(expected.entries))
    .having(
      (p) => p.presenceBySlot,
      'presenceBySlot',
      same(expected.presenceBySlot),
    );

WeeklyMenuPlanEntry _entry({
  required DayOfWeek day,
  required MealSlot slot,
  String id = 'entry-1',
  String recipeId = 'r-1',
  String title = 'Test Recipe',
}) {
  return WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: recipeId,
    recipeTitle: title,
  );
}

Recipe _recipe({String id = 'r-new', String title = 'Ny rätt'}) {
  return RecipeFactory.build(
    id: id,
    title: title,
    description: '',
    ingredients: const [],
    instructions: const [],
    mealType: 'middag',
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeWeeklyMenuPlan());
    registerFallbackValue(RecipeFactory.build(id: 'fallback-recipe'));
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  group('WeeklyMenuPlanViewModel', () {
    late WeeklyMenuPlanViewModel viewModel;
    late _MockWeeklyMenuPlanService mockService;
    late _MockUnifiedRecipeService mockRecipeService;
    late _MockMenuShoppingListGenerator mockGenerator;
    late StreamController<String?> weekWrites;
    late StreamController<LateWeekConflict> lateConflicts;
    late StreamController<RecipeServiceState> recipeStates;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      mockService = _MockWeeklyMenuPlanService();
      mockRecipeService = _MockUnifiedRecipeService();
      mockGenerator = _MockMenuShoppingListGenerator();
      weekWrites = StreamController<String?>.broadcast();
      when(() => mockService.weekWrites).thenAnswer((_) => weekWrites.stream);
      lateConflicts = StreamController.broadcast();
      when(
        () => mockService.lateConflicts,
      ).thenAnswer((_) => lateConflicts.stream);
      recipeStates = StreamController<RecipeServiceState>.broadcast();
      when(
        () => mockRecipeService.stateStream,
      ).thenAnswer((_) => recipeStates.stream);

      // Most tests don't exercise save; stub a permissive default that
      // individual tests can override with `when(...).thenAnswer(...)`.
      when(
        () => mockService.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer((_) async {});

      viewModel = WeeklyMenuPlanViewModel(
        service: mockService,
        recipeService: mockRecipeService,
        shoppingListGenerator: mockGenerator,
      );
    });

    tearDown(() async {
      viewModel.dispose();
      await weekWrites.close();
      await lateConflicts.close();
      await recipeStates.close();
    });

    group('entryTitle', () {
      test('shows the recipe\'s current title after a rename', () {
        when(
          () => mockRecipeService.getRecipeById('r-1'),
        ).thenReturn(_recipe(id: 'r-1', title: 'Nytt namn'));

        final entry = _entry(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          title: 'Gammalt namn',
        );

        expect(viewModel.entryTitle(entry), 'Nytt namn');
      });

      test('keeps the stored title while the recipe is not loaded', () {
        when(() => mockRecipeService.getRecipeById('r-1')).thenReturn(null);

        final entry = _entry(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          title: 'Gammalt namn',
        );

        expect(viewModel.entryTitle(entry), 'Gammalt namn');
      });

      // The calendar reads entryTitle in build, so a recipe list that arrives
      // after the week must repaint even for a user with no allergen scope.
      test('a recipe list change notifies without an allergen scope', () async {
        var notifications = 0;
        viewModel.addListener(() => notifications++);

        recipeStates.add(RecipeStateData(recipes: [_recipe()]));
        await pumpEventQueue();

        expect(notifications, 1);
      });
      test('a confirmed "free from" notifies, so the marks are read again '
          '(BUT-2607)', () {
        var notifications = 0;
        viewModel.addListener(() => notifications++);

        CorrectionTrust.notifyChanged();

        expect(notifications, 1);
      });
    });

    // BUT-1962 — a refused save must (a) say so and (b) put back the state it
    // replaced.
    //
    // Before this, `save()` swallowed every failure, so neither half happened:
    // the user's edit stayed on screen, was never written, and vanished on the
    // next load with no message.
    group('a refused save is visible and does not move the screen', () {
      /// Seeds a resident week so the operations under test have a `_plan`.
      Future<WeeklyMenuPlan> seed({List<WeeklyMenuPlanEntry>? entries}) async {
        final week = _plan(
          entries:
              entries ?? [_entry(day: DayOfWeek.mon, slot: MealSlot.middag)],
        );
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(week));
        await viewModel.loadWeek(week.weekStartDate);
        viewModel.clearError();
        return week;
      }

      void failTheSave() {
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(Exception('denied'));
      }

      /// Seeds a resident week AND a non-empty overflow tray.
      ///
      /// The tray is the half the plain `seed()` cannot stage: with an empty
      /// tray a rollback that forgets `_overflow` is indistinguishable from
      /// one that restores it, so every assertion about the tray passes for
      /// free. `clearWeek` wipes it and `undoClearWeek` restores it, which is
      /// exactly where a missed rollback loses the recipes permanently.
      Future<({WeeklyMenuPlan week, Recipe tray})> seedWithTray() async {
        final week = _plan(
          entries: [_entry(day: DayOfWeek.mon, slot: MealSlot.middag)],
        );
        final tray = _recipe(id: 'r-tray');
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(week));
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(plan: week, overflow: [tray]),
        );
        await viewModel.loadWeek(week.weekStartDate);
        await viewModel.applyGeneratedMenu({
          'middag': [tray],
        });
        expect(viewModel.overflow, hasLength(1));
        viewModel.clearError();
        return (week: week, tray: tray);
      }

      test('a refused clear leaves the overflow TRAY where it was', () async {
        final seeded = await seedWithTray();
        when(() => mockService.clearWeek(any())).thenReturn(
          _plan(entries: const []),
        );
        failTheSave();

        expect(await viewModel.clearWeek(), isFalse);

        expect(viewModel.plan, _shows(seeded.week));
        expect(
          viewModel.overflow,
          [seeded.tray],
          reason:
              'clearWeek wipes the tray before the save, so a refusal that '
              'restores only the plan loses the tray recipes for good',
        );
      });

      test(
        'a refused undo re-arms the snapshot AND puts the tray back',
        () async {
          final seeded = await seedWithTray();
          final cleared = _plan(entries: const []);
          when(() => mockService.clearWeek(any())).thenReturn(cleared);
          await viewModel.clearWeek();
          expect(viewModel.overflow, isEmpty);

          when(
            () => mockService.restoreWeek(any(), any()),
          ).thenReturn(seeded.week);
          failTheSave();

          await viewModel.undoClearWeek();

          expect(viewModel.plan, _shows(cleared));
          expect(
            viewModel.overflow,
            isEmpty,
            reason: 'the refused undo leaves the cleared state, tray included',
          );

          // The snapshot must survive, or the retry below restores nothing.
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) async {});
          await viewModel.undoClearWeek();
          expect(viewModel.plan, _shows(seeded.week));
          expect(
            viewModel.overflow,
            [seeded.tray],
            reason: 'the retried undo is what brings the tray recipes back',
          );
        },
      );

      // A PENDING save is the offline shape: `persistenceEnabled: true`
      // applies the write locally but leaves its future uncompleted until the
      // server acks (measured 2026-08-28 against the emulator, on the web
      // SDK).
      //
      // BUT-1975 reversed what that state means. It used to leave the VM
      // LOADING, which the calendar renders as a spinner because
      // `LoadingStateBuilder` returns its loading widget before it looks at
      // `data` — so the edit was invisible until the connection came back.
      // `assignRecipe` now runs through `_executeWrite`, which does not raise
      // the flag, and the edit is published before the save is awaited.
      //
      // Deliberately not awaited — that is the offline shape.
      test('a PENDING save shows the edit and does NOT hold the calendar in '
          'the loading state', () async {
        await seed();
        final edited = _plan(
          entries: [
            _entry(
              day: DayOfWeek.tue,
              slot: MealSlot.middag,
              id: 'e-offline',
              recipeId: 'r-offline',
            ),
          ],
        );
        when(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        ).thenReturn(edited);
        final pending = Completer<void>();
        addTearDown(() {
          if (!pending.isCompleted) pending.complete();
        });
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) => pending.future);

        unawaited(
          viewModel.assignRecipe(
            day: DayOfWeek.tue,
            slot: MealSlot.middag,
            recipe: _recipe(id: 'r-offline'),
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(
          viewModel.isLoading,
          isFalse,
          reason:
              'the loading flag belongs to READS; a write that owns it '
              'leaves the calendar a spinner until the server acks',
        );
        expect(
          viewModel.plan,
          _shows(edited),
          reason:
              'the whole point: the edit is on screen while the write is '
              'still out for delivery',
        );
        expect(viewModel.error, isNull);
        pending.complete();
      });

      test('assignRecipe', () async {
        final week = await seed();
        // Stubbing `addEntry` is load-bearing: unstubbed it throws first, the
        // error surfaces anyway, and the test goes green having never reached
        // the save.
        when(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        ).thenReturn(
          _plan(
            entries: [
              _entry(day: DayOfWeek.tue, slot: MealSlot.middag, id: 'e-added'),
            ],
          ),
        );
        failTheSave();

        await viewModel.assignRecipe(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          recipe: _recipe(id: 'r-new'),
        );

        expect(viewModel.error, contains('Kunde inte lägga till receptet'));
        expect(viewModel.plan, same(week));
      });

      test('moveEntry', () async {
        final week = await seed();
        when(
          () => mockService.moveEntry(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
            toDay: any(named: 'toDay'),
            toSlot: any(named: 'toSlot'),
          ),
        ).thenReturn(_plan(entries: const []));
        failTheSave();

        await viewModel.moveEntry(
          entryId: 'entry-1',
          toDay: DayOfWeek.wed,
          toSlot: MealSlot.middag,
        );

        expect(viewModel.error, contains('Kunde inte flytta receptet'));
        expect(viewModel.plan, same(week));
      });

      test('removeEntry', () async {
        final week = await seed();
        when(
          () => mockService.removeEntry(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
          ),
        ).thenReturn(_plan(entries: const []));
        failTheSave();

        await viewModel.removeEntry('entry-1');

        expect(viewModel.error, contains('Kunde inte ta bort receptet'));
        expect(viewModel.plan, same(week));
      });

      test('clearWeek — and the undo window is not opened', () async {
        final week = await seed();
        when(
          () => mockService.clearWeek(any()),
        ).thenReturn(_plan(entries: const []));
        failTheSave();

        // `_onClearWeek` gates the "Veckan rensad" snackbar on this bool, so
        // a refused clear no longer announces success with a dead "Ångra".
        expect(await viewModel.clearWeek(), isFalse);

        expect(viewModel.error, contains('Kunde inte rensa veckan'));
        expect(viewModel.plan, same(week));
        // A refused clear must leave no undo window armed — asserted through
        // behaviour because the window has no public getter: a later undo must
        // find no snapshot and return before reaching the service.
        await viewModel.undoClearWeek();
        verifyNever(() => mockService.restoreWeek(any(), any()));
      });

      test('undoClearWeek — and the snapshot survives for a retry', () async {
        final week = await seed();
        final cleared = _plan(entries: const []);
        when(() => mockService.clearWeek(any())).thenReturn(cleared);
        await viewModel.clearWeek();
        expect(
          viewModel.plan,
          _shows(cleared),
          reason: 'the clear must land first',
        );
        viewModel.clearError();

        when(() => mockService.restoreWeek(any(), any())).thenReturn(week);
        failTheSave();

        await viewModel.undoClearWeek();

        expect(viewModel.error, contains('Kunde inte ångra rensningen'));
        expect(viewModel.plan, _shows(cleared));
        // Consuming the snapshot before the write landed left the user with a
        // failed undo they could not repeat. A second attempt must still reach
        // the service, which is what proves the snapshot survived.
        await viewModel.undoClearWeek();
        verify(() => mockService.restoreWeek(any(), any())).called(2);
      });

      // The message the user sees is built from the call site's own prefix, so
      // it cannot pick up the exception. Asserted rather than eyeballed: a
      // future `setError('$errorPrefix: $e')` would leak the class name, and
      // for this repository the thrown object carries the uid in a field.
      test(
        'the surfaced text leaks no exception name, code, uid or path',
        () async {
          await seed();
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenThrow(
            PermissionDeniedException(
              'Weekly menu plan save denied',
              resource: 'weekly_menu_plans',
              operation: 'save',
              userId: 'u-1',
            ),
          );
          when(
            () => mockService.removeEntry(
              plan: any(named: 'plan'),
              entryId: any(named: 'entryId'),
            ),
          ).thenReturn(_plan(entries: const []));

          await viewModel.removeEntry('entry-1');

          // Pinning the WHOLE string is the assertion: `_executeWrite` calls
          // `setError(errorPrefix)` verbatim, so a future
          // `setError('$errorPrefix: $e')` — which is how the exception would
          // leak — changes this equality.
          expect(viewModel.error, 'Kunde inte ta bort receptet');
        },
      );

      // `assignFromOverflow`, found by the integration pass rather than by
      // me: it awaited `assignRecipe`, ignored the outcome
      // and pruned the tray regardless. The tray is in-memory only and
      // `_fetchWeek` does not repopulate it, so on a refused save the recipe
      // was gone until the menu was regenerated.
      test('assignFromOverflow keeps the chip in the tray', () async {
        final week = _plan();
        final tray = _recipe(id: 'r-tray');
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(week));
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(plan: week, overflow: [tray]),
        );
        await viewModel.loadWeek(week.weekStartDate);
        await viewModel.applyGeneratedMenu({
          'middag': [tray],
        });
        expect(viewModel.overflow, hasLength(1));
        viewModel.clearError();

        when(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        ).thenReturn(_plan());
        failTheSave();

        await viewModel.assignFromOverflow(
          recipe: tray,
          day: DayOfWeek.wed,
          slot: MealSlot.middag,
        );

        expect(viewModel.error, contains('Kunde inte lägga till receptet'));
        expect(
          viewModel.overflow,
          hasLength(1),
          reason: 'the tray is where the recipe still lives',
        );
      });

      // BUT-1986: the tray used to be pruned only once the save acked, so
      // offline the same chip could be dropped into a second slot.
      test(
        'the chip leaves the tray at publish, before the save acks',
        () async {
          final week = _plan();
          final tray = _recipe(id: 'r-tray');
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(week));
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(plan: week, overflow: [tray]),
          );
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) async {});
          await viewModel.loadWeek(week.weekStartDate);
          await viewModel.applyGeneratedMenu({
            'middag': [tray],
          });
          expect(viewModel.overflow, hasLength(1));

          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: any(named: 'recipe'),
            ),
          ).thenReturn(_plan());
          final unacked = Completer<void>();
          addTearDown(() {
            if (!unacked.isCompleted) unacked.complete();
          });
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) => unacked.future);

          unawaited(
            viewModel.assignFromOverflow(
              recipe: tray,
              day: DayOfWeek.wed,
              slot: MealSlot.middag,
            ),
          );
          await Future<void>.delayed(Duration.zero);

          expect(
            viewModel.overflow,
            isEmpty,
            reason: 'the chip is gone from the tray before the save acks',
          );
          unacked.complete();
        },
      );

      test('applyGeneratedMenu', () async {
        final week = await seed();
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(
            plan: _plan(
              entries: [
                _entry(day: DayOfWeek.fri, slot: MealSlot.middag, id: 'e-new'),
              ],
            ),
            overflow: const [],
          ),
        );
        failTheSave();

        final placed = await viewModel.applyGeneratedMenu({
          'middag': [_recipe(id: 'r-gen')],
        });

        expect(placed, isNull);
        expect(
          viewModel.error,
          'Veckan kunde inte sparas.',
        );
        expect(viewModel.plan, same(week));
      });
    });

    group('an unacked write (BUT-1975/BUT-1965)', () {
      /// Same shape as the refusal group's: a resident week so the operations
      /// under test have a `_plan` to build from.
      Future<WeeklyMenuPlan> seed() async {
        final week = _plan(
          entries: [_entry(day: DayOfWeek.mon, slot: MealSlot.middag)],
        );
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(week));
        await viewModel.loadWeek(week.weekStartDate);
        viewModel.clearError();
        return week;
      }

      test(
        'a generated week is RENDERED while its save is still pending',
        () async {
          // BUT-1965's own acceptance criterion, which it could not meet alone:
          // the old order awaited the save before assigning `_plan`, so offline
          // the distributed week never reached the screen at all.
          await seed();
          final distributed = _plan(
            entries: [
              _entry(
                day: DayOfWeek.wed,
                slot: MealSlot.middag,
                id: 'e-gen',
                recipeId: 'r-gen',
              ),
            ],
          );
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(plan: distributed, overflow: const []),
          );
          final pending = Completer<void>();
          addTearDown(() {
            if (!pending.isCompleted) pending.complete();
          });
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) => pending.future);

          final seenBusy = <bool>[];
          void record() => seenBusy.add(viewModel.isPlacingGeneratedMenu);
          viewModel.addListener(record);
          addTearDown(() => viewModel.removeListener(record));

          unawaited(
            viewModel.applyGeneratedMenu({
              'middag': [_recipe()],
            }),
          );
          await Future<void>.delayed(Duration.zero);

          expect(viewModel.plan, _shows(distributed));
          expect(viewModel.isLoading, isFalse);
          // BUT-1987: the flag the placement button reads is the same guard
          // that refuses the second tap, so it must still be true here — the
          // save has not acked, and a tap now would be refused in silence.
          expect(viewModel.isPlacingGeneratedMenu, isTrue);
          pending.complete();
          await Future<void>.delayed(Duration.zero);
          expect(viewModel.isPlacingGeneratedMenu, isFalse);
          // The footer reads the flag through `context.watch`, so a flip
          // nobody is notified about never reaches the screen.
          expect(seenBusy, contains(true));
          expect(seenBusy.last, isFalse);
        },
      );

      // BUT-1987: the refusal path releases it too. Without this, a
      // distribution that never reaches the publish point would leave the
      // button busy forever.
      test('the placement flag clears after a refused distribution', () async {
        await seed();
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenThrow(Exception('denied'));

        final placed = await viewModel.applyGeneratedMenu({
          'middag': [_recipe()],
        });

        expect(placed, isNull);
        expect(viewModel.isPlacingGeneratedMenu, isFalse);
      });

      test('a second edit is accepted while the first is still unacked, and '
          'builds ON it', () async {
        // `assignRecipe` releases the guard once it has published, not when
        // the save acks. Holding it to the ack would last the whole outage —
        // one offline edit, every later one silently dropped.
        await seed();
        final first = _plan(
          entries: [
            _entry(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              id: 'e-first',
              recipeId: 'r-first',
            ),
          ],
        );
        final second = _plan(
          entries: [
            _entry(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              id: 'e-first',
              recipeId: 'r-first',
            ),
            _entry(
              day: DayOfWeek.tue,
              slot: MealSlot.middag,
              id: 'e-second',
              recipeId: 'r-second',
            ),
          ],
        );
        final bases = <WeeklyMenuPlan>[];
        when(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        ).thenAnswer((inv) {
          bases.add(inv.namedArguments[#plan] as WeeklyMenuPlan);
          return bases.length == 1 ? first : second;
        });
        final pending = Completer<void>();
        addTearDown(() {
          if (!pending.isCompleted) pending.complete();
        });
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) => pending.future);

        unawaited(
          viewModel.assignRecipe(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipe: _recipe(id: 'r-first'),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        unawaited(
          viewModel.assignRecipe(
            day: DayOfWeek.tue,
            slot: MealSlot.middag,
            recipe: _recipe(id: 'r-second'),
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(
          bases,
          hasLength(2),
          reason: 'the second edit must not be dropped',
        );
        expect(
          bases[1],
          _shows(first),
          reason: 'it computes from the FIRST edit, not the pre-edit week',
        );
        expect(viewModel.plan, _shows(second));
        pending.complete();
      });
    });

    // BUT-2215: the week carries a revision the rules check, and a save that
    // lost to another device's save is a conflict notice, not an error.
    group('week revisions and conflicts (BUT-2215)', () {
      final stored = WeeklyMenuPlan(
        id: IsoWeekUtils.weekIdFor('u-1', DateTime(2026, 4, 13)),
        userId: 'u-1',
        weekStartDate: DateTime(2026, 4, 13),
        entries: [_entry(day: DayOfWeek.mon, slot: MealSlot.middag)],
        createdAt: DateTime(2026, 4, 1),
        updatedAt: DateTime(2026, 4, 1),
        revId: 'rev-stored',
      );
      // What the other device saved: another dish, a later revision.
      final remote = WeeklyMenuPlan(
        id: stored.id,
        userId: 'u-1',
        weekStartDate: stored.weekStartDate,
        entries: [
          _entry(day: DayOfWeek.fri, slot: MealSlot.middag, id: 'e-other'),
        ],
        createdAt: stored.createdAt,
        updatedAt: DateTime(2026, 4, 14),
        revId: 'rev-remote',
        baseRevId: 'rev-stored',
      );

      late List<WeekConflict> conflicts;
      late List<WeeklyMenuPlan> saved;

      setUp(() async {
        conflicts = [];
        viewModel.weekConflicts.listen(conflicts.add);
        saved = [];
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(stored));
        // A real-shaped addEntry: appends to the plan it is given, so the
        // revision it was built on travels with it.
        when(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        ).thenAnswer((inv) {
          final plan = inv.namedArguments[#plan] as WeeklyMenuPlan;
          final recipe = inv.namedArguments[#recipe] as Recipe;
          return plan.copyWith(
            entries: [
              ...plan.entries,
              _entry(
                day: inv.namedArguments[#day] as DayOfWeek,
                slot: inv.namedArguments[#slot] as MealSlot,
                id: 'e-${recipe.id}',
                recipeId: recipe.id,
              ),
            ],
          );
        });
        await viewModel.loadWeek(stored.weekStartDate);
      });

      Future<bool> add(String id) => viewModel.assignRecipe(
        day: DayOfWeek.tue,
        slot: MealSlot.ovrigt,
        recipe: _recipe(id: id),
      );

      test(
        'two quick edits are saved as a chain built on the read week, with no '
        'conflict',
        () async {
          final pending = Completer<void>();
          addTearDown(() {
            if (!pending.isCompleted) pending.complete();
          });
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((inv) {
            saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
            return pending.future;
          });

          unawaited(add('r-a'));
          await Future<void>.delayed(Duration.zero);
          unawaited(add('r-b'));
          await Future<void>.delayed(Duration.zero);
          pending.complete();
          await Future<void>.delayed(Duration.zero);

          expect(saved, hasLength(2));
          expect(saved[0].baseRevId, 'rev-stored');
          expect(saved[1].baseRevId, saved[0].revId);
          expect(saved[1].revId, isNot(saved[0].revId));
          expect(viewModel.plan, same(saved[1]));
          expect(conflicts, isEmpty);
        },
      );

      test('a conflict puts the server week on screen, sets no error and '
          'says so once', () async {
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(WeekPlanConflictException(remote));

        expect(await add('r-mine'), isFalse);
        await Future<void>.delayed(Duration.zero);

        expect(viewModel.plan, same(remote));
        expect(viewModel.error, isNull);
        expect(conflicts, hasLength(1));
        expect(conflicts.single.remote, same(remote));
        expect(
          conflicts.single.local.entries.map((e) => e.recipeId),
          contains('r-mine'),
        );
      });

      test(
        'of two refused saves in one run, only the last says anything',
        () async {
          final first = Completer<void>();
          final second = Completer<void>();
          var calls = 0;
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) {
            calls++;
            return calls == 1 ? first.future : second.future;
          });

          final a = add('r-a');
          await Future<void>.delayed(Duration.zero);
          final b = add('r-b');
          await Future<void>.delayed(Duration.zero);
          first.completeError(WeekPlanConflictException(remote));
          second.completeError(WeekPlanConflictException(remote));
          await Future.wait([a, b]);
          await Future<void>.delayed(Duration.zero);

          expect(conflicts, hasLength(1));
          expect(
            conflicts.single.local.entries.map((e) => e.recipeId),
            containsAll(['r-a', 'r-b']),
          );
          expect(viewModel.plan, same(remote));
        },
      );

      test(
        'keepMine writes my lunchboxes, not the server\'s (BUT-2486)',
        () async {
          // Both sides carry a box, on different days, so a write that kept the
          // server's boxes or merged the two would show.
          final mine = stored.copyWith(
            lunchboxes: {
              BoxSlots.lunch(DayOfWeek.mon): const Lunchbox(
                source: LunchboxSource.prepDay,
                recipeId: 'r-mine-box',
                takerIds: ['a'],
              ),
            },
          );
          final theirs = remote.copyWith(
            lunchboxes: {
              BoxSlots.lunch(DayOfWeek.thu): const Lunchbox(
                source: LunchboxSource.suggestion,
                recipeId: 'r-their-box',
              ),
            },
          );
          final conflict = WeekConflict(
            local: mine.nextRevision(),
            remote: theirs,
          );
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((inv) async {
            saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
          });

          expect(await viewModel.keepMine(conflict), isTrue);

          final boxes = saved.single.lunchboxes;
          expect(boxes.keys, [BoxSlots.lunch(DayOfWeek.mon)]);
          expect(boxes[BoxSlots.lunch(DayOfWeek.mon)]!.recipeId, 'r-mine-box');
          expect(boxes[BoxSlots.lunch(DayOfWeek.mon)]!.takerIds, ['a']);
        },
      );

      test(
        'keepMine writes my eater counts, so guests keep the allergen check '
        'on the whole household',
        () async {
          final mine = stored.copyWith(
            presenceBySlot: {
              DayOfWeek.sat: {
                MealSlot.middag: ['a'],
              },
            },
            awayBySlot: {
              DayOfWeek.sat: {
                MealSlot.middag: ['b'],
              },
            },
            eaterCounts: {
              DayOfWeek.sat: {MealSlot.middag: 6},
            },
          );
          final conflict = WeekConflict(
            local: mine.nextRevision(),
            remote: remote,
          );
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((inv) async {
            saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
          });

          expect(await viewModel.keepMine(conflict), isTrue);

          final week = saved.single;
          expect(week.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 6);
          expect(
            week.allergenAwayIdsFor(DayOfWeek.sat, MealSlot.middag),
            isEmpty,
          );
        },
      );

      test('keepMine writes my dishes with the server createdAt, built on the '
          "server's revId", () async {
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(WeekPlanConflictException(remote));
        await add('r-mine');
        await Future<void>.delayed(Duration.zero);
        final conflict = conflicts.single;

        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((inv) async {
          saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
        });
        expect(await viewModel.keepMine(conflict), isTrue);

        final written = saved.single;
        expect(written.baseRevId, remote.revId);
        expect(written.revId, isNot(remote.revId));
        expect(written.createdAt, remote.createdAt);
        expect(written.entries, same(conflict.local.entries));
        expect(viewModel.plan, same(written));
        expect(viewModel.error, isNull);
      });
    });

    // BUT-2215: another caller of the service wrote a week on this device (the
    // recipe scrub, the placement flow). The shown week is re-read, so the
    // next edit here is built on what was written rather than refused as a
    // save from another device.
    group('a week written elsewhere on this device is re-read (BUT-2215)', () {
      final shown = _plan(
        entries: [_entry(day: DayOfWeek.mon, slot: MealSlot.middag)],
      ).nextRevision();
      final written = shown.copyWith(entries: const []).nextRevision();

      setUp(() async {
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(shown));
        await viewModel.loadWeek(shown.weekStartDate);
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(written));
      });

      test(
        'a write of the shown week puts what was written on screen',
        () async {
          weekWrites.add(shown.id);
          await pumpEventQueue();

          expect(viewModel.plan, same(written));
          expect(viewModel.error, isNull);
          expect(viewModel.isLoading, isFalse);
        },
      );

      test('a write of any week (the recipe scrub) does too', () async {
        weekWrites.add(null);
        await pumpEventQueue();

        expect(viewModel.plan, same(written));
      });

      test('the next edit is built on what was written', () async {
        final saved = <WeeklyMenuPlan>[];
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((inv) async {
          saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
        });
        when(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        ).thenAnswer(
          (inv) => (inv.namedArguments[#plan] as WeeklyMenuPlan).copyWith(
            entries: [_entry(day: DayOfWeek.tue, slot: MealSlot.middag)],
          ),
        );
        weekWrites.add(null);
        await pumpEventQueue();

        await viewModel.assignRecipe(
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          recipe: _recipe(),
        );

        expect(saved.single.baseRevId, written.revId);
      });

      test('a queued save refused later is offered as a conflict, and the '
          'shown week is read again', () async {
        final conflicts = <WeekConflict>[];
        viewModel.weekConflicts.listen(conflicts.add);
        final sent = shown.copyWith(
          entries: [_entry(day: DayOfWeek.wed, slot: MealSlot.middag)],
        );
        lateConflicts.add((sent: sent, remote: written));
        await pumpEventQueue();

        expect(conflicts, hasLength(1));
        expect(conflicts.single.local, same(sent));
        expect(conflicts.single.remote, same(written));
        expect(viewModel.plan, same(written));
      });

      test('a write of another week reads nothing', () async {
        weekWrites.add('some-other-week');
        await pumpEventQueue();

        expect(viewModel.plan, same(shown));
        verify(() => mockService.readWeek(any())).called(1);
      });

      test(
        'a failed re-read leaves the shown week and sets no error',
        () async {
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: _plan(), readFailed: true),
          );
          weekWrites.add(shown.id);
          await pumpEventQueue();

          expect(viewModel.plan, same(shown));
          expect(viewModel.error, isNull);
        },
      );

      test('an edit published while the re-read is in flight is not '
          'overwritten', () async {
        final read = Completer<WeeklyMenuPlanRead>();
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) => read.future);
        when(
          () => mockService.removeEntry(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
          ),
        ).thenAnswer(
          (inv) => (inv.namedArguments[#plan] as WeeklyMenuPlan).copyWith(
            entries: const [],
          ),
        );
        weekWrites.add(shown.id);
        await Future<void>.delayed(Duration.zero);
        await viewModel.removeEntry('entry-1');
        final edited = viewModel.plan;
        read.complete(_read(written));
        await pumpEventQueue();

        expect(viewModel.plan, same(edited));
        expect(edited, isNot(same(written)));
      });
    });

    group('resolveForNavigation', () {
      test('returns the recipe from the service when found', () {
        final r = _recipe(id: 'r-nav');
        when(() => mockRecipeService.getRecipeById('r-nav')).thenReturn(r);

        expect(viewModel.resolveForNavigation('r-nav'), r);
        verify(() => mockRecipeService.getRecipeById('r-nav')).called(1);
      });

      test('returns null when the service reports a deleted recipe', () {
        when(() => mockRecipeService.getRecipeById('deleted')).thenReturn(null);

        expect(viewModel.resolveForNavigation('deleted'), isNull);
      });
    });

    // BUT-723: the dish a two-pane Meny shows before anything is picked.
    group('dishToOffer', () {
      // 2026-04-15 is a Wednesday in the week of the _plan default.
      final wednesday = DateTime(2026, 4, 15, 12);

      Future<void> load(List<WeeklyMenuPlanEntry> entries) async {
        final week = _plan(entries: entries);
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(week));
        await viewModel.loadWeek(week.weekStartDate);
      }

      String? offered() => withClock(
        Clock.fixed(wednesday),
        () => viewModel.dishToOffer?.id,
      );

      test('is nothing before a week is read or when it is empty', () async {
        expect(offered(), isNull);
        await load(const []);
        expect(offered(), isNull);
      });

      test('prefers today\'s middag over other days and övrigt', () async {
        await load([
          _entry(day: DayOfWeek.mon, slot: MealSlot.lunch, id: 'mon'),
          _entry(day: DayOfWeek.wed, slot: MealSlot.ovrigt, id: 'wed-ovrigt'),
          _entry(day: DayOfWeek.wed, slot: MealSlot.middag, id: 'wed-middag'),
        ]);
        expect(offered(), 'wed-middag');
      });

      test('prefers today\'s lunch over middag', () async {
        await load([
          _entry(day: DayOfWeek.wed, slot: MealSlot.middag, id: 'wed-middag'),
          _entry(day: DayOfWeek.wed, slot: MealSlot.lunch, id: 'wed-lunch'),
        ]);
        expect(offered(), 'wed-lunch');
      });

      test('takes today\'s övrigt when it is the only meal today', () async {
        await load([
          _entry(day: DayOfWeek.mon, slot: MealSlot.lunch, id: 'mon'),
          _entry(day: DayOfWeek.wed, slot: MealSlot.ovrigt, id: 'wed-ovrigt'),
        ]);
        expect(offered(), 'wed-ovrigt');
      });

      test(
        'falls back to the first dish of the week in calendar order',
        () async {
          await load([
            _entry(day: DayOfWeek.fri, slot: MealSlot.lunch, id: 'fri'),
            _entry(day: DayOfWeek.tue, slot: MealSlot.middag, id: 'tue-middag'),
            _entry(day: DayOfWeek.tue, slot: MealSlot.lunch, id: 'tue-lunch'),
          ]);
          expect(offered(), 'tue-lunch');
        },
      );

      test('is the first dish, not today\'s, on another week', () async {
        await load([
          _entry(day: DayOfWeek.wed, slot: MealSlot.lunch, id: 'wed'),
          _entry(day: DayOfWeek.mon, slot: MealSlot.lunch, id: 'mon'),
        ]);
        final nextWeek = withClock(
          Clock.fixed(DateTime(2026, 4, 22, 12)),
          () => viewModel.dishToOffer?.id,
        );
        expect(nextWeek, 'mon');
      });
    });

    group('a failed READ never becomes a save (BUT-1939)', () {
      test('publishes no plan and surfaces a retryable message', () async {
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: _plan(), readFailed: true),
        );

        await viewModel.loadWeek(DateTime(2026, 4, 15));

        expect(viewModel.plan, isNull);
        expect(viewModel.error, equals(weeklyPlanReadFailedMessage));
        verifyNever(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        );
      });

      test(
        'applyGeneratedMenu refuses — it has no _plan null guard of its own',
        () async {
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: _plan(), readFailed: true),
          );
          // Stubbed to SUCCEED, so the only thing that can stop the save is the
          // guard: without it `existing: null` builds a fresh week and upserts it
          // onto the deterministic doc id. `hasEntries` is false while `_plan` is
          // null, so the view's overwrite confirmation is skipped too.
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(plan: _plan(), overflow: const []),
          );
          await viewModel.loadWeek(DateTime(2026, 4, 15));

          final placed = await viewModel.applyGeneratedMenu(
            const {'middag': <Recipe>[]},
            replaceExisting: true,
          );

          expect(placed, isNull);
          verifyNever(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          );
        },
      );

      test(
        'the week-scoped writers refuse rather than retargeting THIS week',
        () async {
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: _plan(), readFailed: true),
          );
          await viewModel.loadWeek(DateTime(2026, 4, 15));

          await viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, [
            'm1',
          ]);
          await viewModel.setDayPresence(DayOfWeek.tue, ['m1']);
          final copied = await viewModel.copyWeekToNext();

          expect(copied, isNull);
          // BUT-1988: presence publishes from `_plan` and saves, so a refused
          // week shows as no save at all rather than as an unused service call.
          verifyNever(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          );
          verifyNever(
            () => mockService.copyWeek(
              fromWeekStart: any(named: 'fromWeekStart'),
              toWeekStart: any(named: 'toWeekStart'),
            ),
          );
        },
      );

      test(
        'bulkMoveSelected refuses on a failed read',
        () async {
          final week = _plan(
            entries: [
              _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'e-sel'),
            ],
          );
          var failNext = false;
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: week, readFailed: failNext),
          );
          await viewModel.loadWeek(DateTime(2026, 4, 15));
          viewModel.beginSelection();
          viewModel.toggleSelection('e-sel');
          expect(viewModel.selectedCount, 1);

          failNext = true;
          await viewModel.loadWeek(DateTime(2026, 4, 22));

          final moved = await viewModel.bulkMoveSelected(
            toDay: DayOfWeek.tue,
            toSlot: MealSlot.middag,
          );

          expect(moved, isNull);
          verifyNever(
            () => mockService.bulkMoveEntries(
              weekStart: any(named: 'weekStart'),
              entryIds: any(named: 'entryIds'),
              toDay: any(named: 'toDay'),
              toSlot: any(named: 'toSlot'),
              adjust: any(named: 'adjust'),
            ),
          );
        },
      );

      test(
        'currentWeekStart still names the REQUESTED week after a failed read',
        () async {
          // The getter is public and `veckomeny_view` hands it to the placement
          // session. Falling back to today would aim that session at a week the
          // user never chose — and that write lands, because the session reads
          // its own target fresh.
          final target = DateTime(2026, 4, 20);
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: _plan(), readFailed: true),
          );

          await viewModel.loadWeek(target);

          expect(viewModel.plan, isNull);
          expect(
            viewModel.currentWeekStart,
            equals(IsoWeekUtils.weekStartOf(target)),
          );
        },
      );

      test(
        'adoptPlan clears the refusal — a placement session recovers it',
        () async {
          // `loadWeek` short-circuits on a matching weekStartDate, so without
          // adoptPlan clearing the flag nothing would ever re-fetch and every
          // guarded action would stay silently inert for that week.
          final week = _plan();
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: week, readFailed: true),
          );
          when(
            () => mockService.copyWeek(
              fromWeekStart: any(named: 'fromWeekStart'),
              toWeekStart: any(named: 'toWeekStart'),
            ),
          ).thenAnswer((_) async => 3);
          await viewModel.loadWeek(week.weekStartDate);
          expect(viewModel.plan, isNull);

          viewModel.adoptPlan(week);

          final copied = await viewModel.copyWeekToNext();
          expect(copied, isNotNull);
          verify(
            () => mockService.copyWeek(
              fromWeekStart: any(named: 'fromWeekStart'),
              toWeekStart: any(named: 'toWeekStart'),
            ),
          ).called(1);
        },
      );

      test('and the entry mutators write nothing while it holds', () async {
        // A SUCCESSFUL load first, then a failed re-read of a DIFFERENT week:
        // without it the mutant that drops `_plan = null` is invisible,
        // because the plan was never resident to begin with.
        final week = _plan(
          entries: [
            _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'e-live'),
          ],
        );
        var failNext = false;
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: week, readFailed: failNext),
        );
        when(
          () => mockService.removeEntry(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
          ),
        ).thenReturn(_plan());
        await viewModel.loadWeek(DateTime(2026, 4, 13));
        expect(viewModel.plan, isNotNull);

        failNext = true;
        await viewModel.loadWeek(DateTime(2026, 4, 20));

        await viewModel.removeEntry('e-live');

        verifyNever(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        );
      });
    });

    group('loadWeek', () {
      test('fetches the plan for the ISO week containing the given date '
          'and notifies listeners', () async {
        final fetched = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: fetched, readFailed: false),
        );
        var notifications = 0;
        viewModel.addListener(() => notifications++);

        await viewModel.loadWeek(DateTime(2026, 4, 15)); // Wed of that week

        expect(viewModel.plan, same(fetched));
        // executeAsyncVoid fires at minimum: setLoading(true), success path
        // setLoading(false), plus explicit notifyListeners on plan assignment.
        expect(notifications, greaterThanOrEqualTo(1));
        verify(() => mockService.readWeek(fetched.weekStartDate)).called(1);
      });

      test('short-circuits when the target week is already loaded '
          '(no extra service call)', () async {
        final first = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: first, readFailed: false),
        );

        // First load pulls from the service.
        await viewModel.loadWeek(DateTime(2026, 4, 13));
        verify(() => mockService.readWeek(first.weekStartDate)).called(1);

        // Second call for ANY date in the same ISO week — must be a no-op.
        await viewModel.loadWeek(DateTime(2026, 4, 15));
        await viewModel.loadWeek(DateTime(2026, 4, 18));

        verifyNever(() => mockService.readWeek(any()));
      });

      test('two loads of the same week started together share ONE read and '
          'both complete with the plan loaded', () async {
        final week = _plan();
        final gate = Completer<WeeklyMenuPlanRead>();
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) => gate.future);

        // Different dates, same ISO week: the calendar and the screen's own
        // start do not ask with the same DateTime.
        final first = viewModel.loadWeek(DateTime(2026, 4, 13));
        final second = viewModel.loadWeek(DateTime(2026, 4, 15));
        gate.complete(_read(week));
        await Future.wait([first, second]);

        verify(() => mockService.readWeek(any())).called(1);
        expect(viewModel.plan, _shows(week));
      });

      test('another week reads again after a shared load', () async {
        final weekA = _plan(weekStart: DateTime(2026, 4, 13));
        final weekB = _plan(weekStart: DateTime(2026, 4, 20));
        final gate = Completer<WeeklyMenuPlanRead>();
        when(
          () => mockService.readWeek(weekA.weekStartDate),
        ).thenAnswer((_) => gate.future);
        when(
          () => mockService.readWeek(weekB.weekStartDate),
        ).thenAnswer((_) async => _read(weekB));

        final first = viewModel.loadWeek(DateTime(2026, 4, 13));
        final second = viewModel.loadWeek(DateTime(2026, 4, 14));
        gate.complete(_read(weekA));
        await Future.wait([first, second]);
        verify(() => mockService.readWeek(any())).called(1);

        await viewModel.loadWeek(DateTime(2026, 4, 20));
        verify(() => mockService.readWeek(weekB.weekStartDate)).called(1);
        expect(viewModel.plan, _shows(weekB));

        await viewModel.loadWeek(DateTime(2026, 4, 22));
        verifyNever(() => mockService.readWeek(any()));
      });

      test('a failed read of a week is read again by the next load of that '
          'week', () async {
        final week = _plan();
        var failNext = true;
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: week, readFailed: failNext),
        );

        await viewModel.loadWeek(DateTime(2026, 4, 13));
        expect(
          viewModel.plan,
          isNull,
          reason: 'premise: the first read failed',
        );

        failNext = false;
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        verify(() => mockService.readWeek(any())).called(2);
        expect(viewModel.plan, _shows(week));
      });

      test('a load for a different week is never shared with the one in '
          'flight, and the screen ends on the later week', () async {
        final weekA = _plan(weekStart: DateTime(2026, 4, 13));
        final weekB = _plan(weekStart: DateTime(2026, 4, 20));
        final gateA = Completer<WeeklyMenuPlanRead>();
        final gateB = Completer<WeeklyMenuPlanRead>();
        when(
          () => mockService.readWeek(weekA.weekStartDate),
        ).thenAnswer((_) => gateA.future);
        when(
          () => mockService.readWeek(weekB.weekStartDate),
        ).thenAnswer((_) => gateB.future);

        final loadA = viewModel.loadWeek(DateTime(2026, 4, 13));
        final loadB = viewModel.loadWeek(DateTime(2026, 4, 20));
        verify(() => mockService.readWeek(weekA.weekStartDate)).called(1);
        verify(() => mockService.readWeek(weekB.weekStartDate)).called(1);

        gateB.complete(_read(weekB));
        gateA.complete(_read(weekA));
        await Future.wait([loadA, loadB]);

        expect(viewModel.currentWeekStart, weekB.weekStartDate);
        expect(viewModel.plan, _shows(weekB));
      });

      test('sets the localized error string when the service throws', () async {
        when(
          () => mockService.readWeek(any()),
        ).thenThrow(StateError('network down'));

        // executeAsyncVoid swallows the throw and records the prefix as
        // the user-facing error message. The ViewModel call completes
        // normally (no rethrow), so no expectLater(throwsA).
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        expect(viewModel.hasError, isTrue);
        expect(viewModel.error, 'Kunde inte ladda veckomenyn');
        expect(viewModel.plan, isNull);
      });
    });

    group('previousWeek / nextWeek', () {
      test(
        'nextWeek advances by 7 days from the current week anchor',
        () async {
          final week1 = _plan(weekStart: DateTime(2026, 4, 13));
          final week2 = _plan(weekStart: DateTime(2026, 4, 20));
          when(
            () => mockService.readWeek(week1.weekStartDate),
          ).thenAnswer((_) async => _read(week1));
          when(
            () => mockService.readWeek(week2.weekStartDate),
          ).thenAnswer((_) async => _read(week2));

          await viewModel.loadWeek(DateTime(2026, 4, 13));
          await viewModel.nextWeek();

          expect(viewModel.currentWeekStart, week2.weekStartDate);
          verify(() => mockService.readWeek(week2.weekStartDate)).called(1);
        },
      );

      test('BUT-2275: a slow read of the opening week does not take the week '
          'back after nextWeek', () async {
        final week1 = _plan(weekStart: DateTime(2026, 4, 13));
        final week2 = _plan(weekStart: DateTime(2026, 4, 20));
        final slow = Completer<WeeklyMenuPlanRead>();
        when(
          () => mockService.readWeek(week1.weekStartDate),
        ).thenAnswer((_) => slow.future);
        when(
          () => mockService.readWeek(week2.weekStartDate),
        ).thenAnswer((_) async => _read(week2));

        // The list view and the calendar both ask for the opening week; they
        // share one read, which is still out when the user moves on.
        final first = viewModel.loadWeek(DateTime(2026, 4, 13));
        final second = viewModel.loadWeek(DateTime(2026, 4, 13));
        verify(() => mockService.readWeek(week1.weekStartDate)).called(1);

        await viewModel.nextWeek();
        expect(viewModel.currentWeekStart, week2.weekStartDate);

        slow.complete(_read(week1));
        await first;
        await second;

        expect(viewModel.currentWeekStart, week2.weekStartDate);
        expect(viewModel.plan, same(week2));
      });

      test('a slow read of the week the user left that then fails does not '
          'put its error over the week now shown', () async {
        final week1 = _plan(weekStart: DateTime(2026, 4, 13));
        final week2 = _plan(weekStart: DateTime(2026, 4, 20));
        final slow = Completer<WeeklyMenuPlanRead>();
        when(
          () => mockService.readWeek(week1.weekStartDate),
        ).thenAnswer((_) => slow.future);
        when(
          () => mockService.readWeek(week2.weekStartDate),
        ).thenAnswer((_) async => _read(week2));

        final first = viewModel.loadWeek(DateTime(2026, 4, 13));
        await viewModel.loadWeek(DateTime(2026, 4, 20));
        expect(viewModel.plan, same(week2), reason: 'premise: week 2 is shown');

        slow.completeError(StateError('network down'));
        await first;

        expect(viewModel.hasError, isFalse);
        expect(viewModel.plan, same(week2));
        expect(viewModel.currentWeekStart, week2.weekStartDate);
      });

      test('a slow read of the week still shown that then fails does set '
          'the load error', () async {
        final week1 = _plan(weekStart: DateTime(2026, 4, 13));
        final slow = Completer<WeeklyMenuPlanRead>();
        when(
          () => mockService.readWeek(week1.weekStartDate),
        ).thenAnswer((_) => slow.future);

        final first = viewModel.loadWeek(DateTime(2026, 4, 13));
        slow.completeError(StateError('network down'));
        await first;

        expect(viewModel.error, 'Kunde inte ladda veckomenyn');
        expect(viewModel.plan, isNull);
      });

      test(
        'previousWeek rewinds by 7 days from the current week anchor',
        () async {
          final week1 = _plan(weekStart: DateTime(2026, 4, 13));
          final prev = _plan(weekStart: DateTime(2026, 4, 6));
          when(
            () => mockService.readWeek(week1.weekStartDate),
          ).thenAnswer((_) async => _read(week1));
          when(
            () => mockService.readWeek(prev.weekStartDate),
          ).thenAnswer((_) async => _read(prev));

          await viewModel.loadWeek(DateTime(2026, 4, 13));
          await viewModel.previousWeek();

          expect(viewModel.currentWeekStart, prev.weekStartDate);
          verify(() => mockService.readWeek(prev.weekStartDate)).called(1);
        },
      );

      test('crosses ISO year boundary (2026-W53 → 2027-W01) without skipping '
          'or duplicating a week', () async {
        // 2026 has 53 ISO weeks because Jan 1 2026 is a Thursday.
        // Week 53 starts Mon 2026-12-28; the following week is 2027-W01.
        final w53 = _plan(
          userId: 'u-boundary',
          weekStart: DateTime(2026, 12, 28),
        );
        final w1 = _plan(
          userId: 'u-boundary',
          weekStart: DateTime(2027, 1, 4),
        );
        when(
          () => mockService.readWeek(w53.weekStartDate),
        ).thenAnswer((_) async => _read(w53));
        when(
          () => mockService.readWeek(w1.weekStartDate),
        ).thenAnswer((_) async => _read(w1));

        await viewModel.loadWeek(DateTime(2026, 12, 30));
        // Confirm we landed on week 53 of 2026.
        expect(IsoWeekUtils.isoWeekNumber(viewModel.currentWeekStart), 53);
        expect(IsoWeekUtils.isoWeekYear(viewModel.currentWeekStart), 2026);

        await viewModel.nextWeek();

        expect(IsoWeekUtils.isoWeekNumber(viewModel.currentWeekStart), 1);
        expect(IsoWeekUtils.isoWeekYear(viewModel.currentWeekStart), 2027);
      });
    });

    group('applyGeneratedMenu', () {
      test('distributes the generated menu, persists, and updates plan '
          '+ overflow state', () async {
        final initial = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        final distributedPlan = initial.copyWith(
          entries: [
            _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'e-m'),
          ],
        );
        final overflowRecipe = _recipe(id: 'overflow-r', title: 'Too Many');
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(
            plan: distributedPlan,
            overflow: [overflowRecipe],
          ),
        );

        await viewModel.applyGeneratedMenu({
          'middag': [_recipe(id: 'r-m')],
        });

        expect(viewModel.plan, _shows(distributedPlan));
        expect(viewModel.overflow, [overflowRecipe]);
        expect(viewModel.hasOverflow, isTrue);
        verify(
          () => mockService.saveRevision(
            any(that: _shows(distributedPlan)),
            previous: any(named: 'previous'),
          ),
        ).called(1);
      });

      test('uses replaceExisting=true to clear prior entries before '
          'distribution', () async {
        final initial = _plan(
          entries: [
            _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'pre-1'),
          ],
        );
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        final result = WeeklyMenuDistributionResult(
          plan: initial.copyWith(entries: const []),
          overflow: const [],
        );
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(result);

        await viewModel.applyGeneratedMenu(
          {
            'middag': [_recipe(id: 'r')],
          },
          replaceExisting: true,
        );

        // Captured `existing` arg must be an empty-entries clone.
        final captured =
            verify(
                  () => mockService.distributeFromGeneratedMenu(
                    generated: any(named: 'generated'),
                    weekStart: any(named: 'weekStart'),
                    existing: captureAny(named: 'existing'),
                    now: any(named: 'now'),
                    dayPins: any(named: 'dayPins'),
                  ),
                ).captured.single
                as WeeklyMenuPlan?;
        expect(captured, isNotNull);
        expect(captured!.entries, isEmpty);
      });

      test('replaceExisting on Thursday keeps Mon-Wed and clears Thu-Sun '
          '(BUT-2532)', () async {
        final initial = _plan(
          entries: [
            for (final d in DayOfWeek.values)
              _entry(day: d, slot: MealSlot.middag, id: 'pre-${d.name}'),
          ],
        );
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 16));
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(plan: initial, overflow: const []),
        );

        await viewModel.applyGeneratedMenu(
          {
            'middag': [_recipe(id: 'r')],
          },
          replaceExisting: true,
          now: DateTime(2026, 4, 16, 12),
        );

        final captured =
            verify(
                  () => mockService.distributeFromGeneratedMenu(
                    generated: any(named: 'generated'),
                    weekStart: any(named: 'weekStart'),
                    existing: captureAny(named: 'existing'),
                    now: any(named: 'now'),
                    dayPins: any(named: 'dayPins'),
                  ),
                ).captured.single
                as WeeklyMenuPlan?;
        expect(captured!.entries.map((e) => e.day).toSet(), {
          DayOfWeek.mon,
          DayOfWeek.tue,
          DayOfWeek.wed,
        });
      });

      test(
        'persists the parsed request on the view model for UI chips',
        () async {
          final initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(
              plan: initial,
              overflow: const [],
            ),
          );

          final parsed = ParsedMenuRequest.empty('5 middagar');
          await viewModel.applyGeneratedMenu(
            const {'middag': []},
            parsedRequest: parsed,
          );

          expect(viewModel.lastParsedRequest, same(parsed));
        },
      );

      test('the write-in-flight guard blocks a concurrent second call '
          '(only the first distributes + saves)', () async {
        final initial = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        var distributeCalls = 0;
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenAnswer((_) {
          distributeCalls++;
          return WeeklyMenuDistributionResult(
            plan: initial,
            overflow: const [],
          );
        });

        // Fire the two calls back-to-back WITHOUT awaiting the first. The
        // first marks a write in flight synchronously, before its first
        // await, so the second sees the guard and early-returns.
        clearInteractions(mockService);
        final first = viewModel.applyGeneratedMenu(const {'middag': []});
        final second = viewModel.applyGeneratedMenu(const {'middag': []});
        await Future.wait([first, second]);

        expect(
          distributeCalls,
          1,
          reason: 'the second call must early-return on the in-flight guard',
        );
        verify(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).called(1);
        // The refusal is deliberately SILENT (BUT-1987). A message here would
        // land on a surface where `LoadingStateBuilder` ranks error above
        // data, replacing the whole calendar — including the week the first
        // tap just placed. Pinned so re-introducing `setError` on this branch
        // cannot go green.
        expect(viewModel.error, isNull);
      });
    });

    group('assignRecipe', () {
      test('is a no-op when no plan is loaded', () async {
        // Guard: current == null triggers early-return before _executeWrite.
        await viewModel.assignRecipe(
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipe: _recipe(),
        );

        verifyNever(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: any(named: 'recipe'),
          ),
        );
        verifyNever(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        );
      });

      test(
        'delegates to service.addEntry, persists, and updates plan',
        () async {
          final initial = _plan();
          final recipe = _recipe(id: 'r-add');
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          final updated = initial.copyWith(
            entries: [
              _entry(day: DayOfWeek.tue, slot: MealSlot.lunch, id: 'e-added'),
            ],
          );
          when(
            () => mockService.addEntry(
              plan: initial,
              day: DayOfWeek.tue,
              slot: MealSlot.lunch,
              recipe: recipe,
            ),
          ).thenReturn(updated);

          await viewModel.assignRecipe(
            day: DayOfWeek.tue,
            slot: MealSlot.lunch,
            recipe: recipe,
          );

          expect(viewModel.plan, _shows(updated));
          verify(
            () => mockService.saveRevision(
              any(that: _shows(updated)),
              previous: any(named: 'previous'),
            ),
          ).called(1);
        },
      );
    });

    group('moveEntry', () {
      test(
        'self-drop skips notify + save (identical(updated, current))',
        () async {
          // Service returns the very same plan instance — the VM must detect
          // that via `identical` and short-circuit.
          final initial = _plan(
            entries: [
              _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'e-self'),
            ],
          );
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          when(
            () => mockService.moveEntry(
              plan: initial,
              entryId: 'e-self',
              toDay: DayOfWeek.mon,
              toSlot: MealSlot.middag,
            ),
          ).thenReturn(initial); // self-drop — identical returned

          // The plan reference before and after self-drop must be identical —
          // the VM must not reassign `_plan` when service.moveEntry returns
          // the very same instance. Combined with verifyNever(save) below,
          // that pins the `identical(updated, current)` short-circuit.
          final planBefore = viewModel.plan;

          final result = await viewModel.moveEntry(
            entryId: 'e-self',
            toDay: DayOfWeek.mon,
            toSlot: MealSlot.middag,
          );

          expect(result, isFalse, reason: 'nothing moved, so no Ångra');

          verifyNever(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          );
          // Plan reference unchanged: _plan never reassigned.
          expect(
            identical(viewModel.plan, planBefore),
            isTrue,
            reason:
                'self-drop must skip the `_plan = updated` + notify + save path',
          );
        },
      );

      test('real move persists the updated plan', () async {
        final initial = _plan(
          entries: [
            _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'e-move'),
          ],
        );
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        final moved = initial.copyWith(
          entries: [
            _entry(day: DayOfWeek.tue, slot: MealSlot.middag, id: 'e-move'),
          ],
        );
        when(
          () => mockService.moveEntry(
            plan: initial,
            entryId: 'e-move',
            toDay: DayOfWeek.tue,
            toSlot: MealSlot.middag,
          ),
        ).thenReturn(moved);

        final result = await viewModel.moveEntry(
          entryId: 'e-move',
          toDay: DayOfWeek.tue,
          toSlot: MealSlot.middag,
        );

        expect(result, isTrue, reason: 'a published move offers Ångra');
        expect(viewModel.plan, _shows(moved));
        verify(
          () => mockService.saveRevision(
            any(that: _shows(moved)),
            previous: any(named: 'previous'),
          ),
        ).called(1);
      });

      test('is a no-op when no plan is loaded', () async {
        final result = await viewModel.moveEntry(
          entryId: 'any',
          toDay: DayOfWeek.wed,
          toSlot: MealSlot.lunch,
        );

        expect(result, isFalse);
        verifyNever(
          () => mockService.moveEntry(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
            toDay: any(named: 'toDay'),
            toSlot: any(named: 'toSlot'),
          ),
        );
      });

      test('a refused save returns false even though the plan changed on '
          'screen first', () async {
        final initial = _plan(
          entries: [
            _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'e-fail'),
          ],
        );
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(initial));
        await viewModel.loadWeek(DateTime(2026, 4, 13));
        final moved = initial.copyWith(
          entries: [
            _entry(day: DayOfWeek.tue, slot: MealSlot.middag, id: 'e-fail'),
          ],
        );
        when(
          () => mockService.moveEntry(
            plan: initial,
            entryId: 'e-fail',
            toDay: DayOfWeek.tue,
            toSlot: MealSlot.middag,
          ),
        ).thenReturn(moved);
        when(
          () => mockService.saveRevision(
            any(),
            previous: any(named: 'previous'),
          ),
        ).thenThrow(Exception('offline refused'));

        final result = await viewModel.moveEntry(
          entryId: 'e-fail',
          toDay: DayOfWeek.tue,
          toSlot: MealSlot.middag,
        );

        expect(result, isFalse);
        expect(viewModel.plan, _shows(initial), reason: 'rolled back');
      });
    });

    group('removeEntry', () {
      test(
        'skips save when the service returns the same plan (unknown id)',
        () async {
          final initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          when(
            () => mockService.removeEntry(
              plan: initial,
              entryId: 'unknown',
            ),
          ).thenReturn(initial); // identical — id didn't match

          await viewModel.removeEntry('unknown');

          verifyNever(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          );
        },
      );

      test(
        'persists the updated plan when the entry is actually removed',
        () async {
          final initial = _plan(
            entries: [
              _entry(
                day: DayOfWeek.mon,
                slot: MealSlot.middag,
                id: 'to-delete',
              ),
            ],
          );
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          final stripped = initial.copyWith(entries: const []);
          when(
            () => mockService.removeEntry(
              plan: initial,
              entryId: 'to-delete',
            ),
          ).thenReturn(stripped);

          await viewModel.removeEntry('to-delete');

          expect(viewModel.plan, _shows(stripped));
          verify(
            () => mockService.saveRevision(
              any(that: _shows(stripped)),
              previous: any(named: 'previous'),
            ),
          ).called(1);
        },
      );

      test('is a no-op when no plan is loaded', () async {
        await viewModel.removeEntry('whatever');
        verifyNever(
          () => mockService.removeEntry(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
          ),
        );
      });
    });

    group('clearWeek', () {
      test('short-circuits when plan is empty AND overflow is empty '
          '(no service call fired)', () async {
        final empty = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: empty, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        expect(await viewModel.clearWeek(), isFalse);

        verifyNever(() => mockService.clearWeek(any()));
        verifyNever(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        );
      });

      test(
        'clears overflow when present, even if plan was already empty',
        () async {
          // This path proves overflow-only clears are still observable —
          // clearWeek returns the same (empty) plan so service.save is NOT
          // called, but the overflow list is wiped. The guard `isEmpty &&
          // overflow.isEmpty` means overflow alone is enough to enter the
          // _executeWrite path.
          final emptyPlan = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(emptyPlan));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          // Seed overflow via applyGeneratedMenu.
          final recipe = _recipe(id: 'overflow-1', title: 'Extra');
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(plan: emptyPlan, overflow: [recipe]),
          );
          await viewModel.applyGeneratedMenu(const {'middag': []});
          expect(viewModel.overflow, [recipe]);

          // BUT-2215: the resident plan is `emptyPlan.nextRevision()`, so the
          // stub answers with its own argument — "already empty".
          when(() => mockService.clearWeek(any())).thenAnswer(
            (inv) => inv.positionalArguments.first as WeeklyMenuPlan,
          );

          // Reset interactions BEFORE the action under test — the preceding
          // applyGeneratedMenu already called save() once, and we only care
          // about what clearWeek does on top of that.
          clearInteractions(mockService);

          await viewModel.clearWeek();

          expect(viewModel.overflow, isEmpty);
          // Plan was already empty → service.clearWeek returns the same plan →
          // `identical(cleared, current)` → save must NOT be fired by clearWeek.
          verifyNever(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          );
        },
      );

      test('persists the cleared plan when entries actually existed', () async {
        final populated = _plan(
          entries: [
            _entry(day: DayOfWeek.mon, slot: MealSlot.middag, id: 'e-x'),
          ],
        );
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(populated));
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        final cleared = populated.copyWith(entries: const []);
        when(() => mockService.clearWeek(populated)).thenReturn(cleared);

        expect(await viewModel.clearWeek(), isTrue);

        expect(viewModel.plan, _shows(cleared));
        verify(
          () => mockService.saveRevision(
            any(that: _shows(cleared)),
            previous: any(named: 'previous'),
          ),
        ).called(1);
      });

      test('is a no-op when no plan is loaded', () async {
        expect(await viewModel.clearWeek(), isFalse);
        verifyNever(() => mockService.clearWeek(any()));
      });
    });

    group('undoClearWeek', () {
      test(
        'restores the pre-clear entries, persists, and wipes the snapshot',
        () async {
          final entry = _entry(day: DayOfWeek.mon, slot: MealSlot.middag);
          final populated = _plan(entries: [entry]);
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(populated));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          final cleared = populated.copyWith(entries: const []);
          when(() => mockService.clearWeek(populated)).thenReturn(cleared);
          await viewModel.clearWeek();
          expect(viewModel.plan, _shows(cleared));

          // Undo: service.restoreWeek should put the snapshot entries back.
          final restored = cleared.copyWith(entries: [entry]);
          when(
            () => mockService.restoreWeek(any(that: _shows(cleared)), any()),
          ).thenReturn(restored);

          await viewModel.undoClearWeek();

          expect(viewModel.plan, _shows(restored));
          verify(
            () => mockService.saveRevision(
              any(that: _shows(restored)),
              previous: any(named: 'previous'),
            ),
          ).called(1);
          // Snapshot must be consumed so a second undo is a no-op.
          clearInteractions(mockService);
          await viewModel.undoClearWeek();
          verifyNever(() => mockService.restoreWeek(any(), any()));
          verifyNever(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          );
        },
      );

      test('is a no-op when called without a preceding clearWeek', () async {
        final initial = _plan(
          entries: [
            _entry(day: DayOfWeek.tue, slot: MealSlot.lunch),
          ],
        );
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        // No clearWeek called — snapshot is null.
        await viewModel.undoClearWeek();

        verifyNever(() => mockService.restoreWeek(any(), any()));
        verifyNever(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        );
      });

      test('restores the overflow tray on undo (overflow-only clear is not '
          'silently lost)', () async {
        // Reproduces the data-loss bug: an empty plan with a populated
        // overflow tray. clearWeek wipes the tray but service.save is NOT
        // called (entries didn't change). Tapping Ångra must bring the tray
        // back — the snapshot has to capture overflow, not just entries.
        final emptyPlan = _plan();
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(emptyPlan));
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        final overflowRecipe = _recipe(id: 'overflow-1', title: 'Extra');
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(
            plan: emptyPlan,
            overflow: [overflowRecipe],
          ),
        );
        await viewModel.applyGeneratedMenu(const {'middag': []});
        expect(viewModel.overflow, [overflowRecipe]);

        // BUT-2215: the resident plan is `emptyPlan.nextRevision()`, so the
        // stub answers with its own argument — "already empty".
        when(() => mockService.clearWeek(any())).thenAnswer(
          (inv) => inv.positionalArguments.first as WeeklyMenuPlan,
        );
        await viewModel.clearWeek();
        expect(
          viewModel.overflow,
          isEmpty,
          reason: 'clearWeek wipes the tray.',
        );

        // Undo. Plan is unchanged (still empty) but the tray must reappear.
        when(
          () => mockService.restoreWeek(any(), any()),
        ).thenReturn(emptyPlan);
        await viewModel.undoClearWeek();

        expect(
          viewModel.overflow,
          [overflowRecipe],
          reason:
              'undoClearWeek must restore the overflow tray, not leave '
              'the overflow recipes permanently lost.',
        );
      });
    });

    // P6-U02: the merge sheet's write. Three outcomes stay apart
    // a receipt, null for failure, and the
    // already-running sentinel, which the view renders as silence.
    group('applyShoppingMerge (P6-U02)', () {
      final merge = MenuShoppingListGenerator.preview(
        MenuShoppingListGenerator.sourceForMenu(
          const {},
          DateTime(2026, 4, 13),
        ),
        const MenuShoppingPantry.read([]),
        const MenuShoppingMergeOptions(),
      );
      const receipt = MenuShoppingMergeReceipt(
        listId: 'list-1',
        listName: 'Inköpslista v.16',
        addedItemIds: ['a'],
        removedItems: [],
        previousMenuItemIds: null,
        createdList: false,
      );

      test(
        'a second tap while writing is silent, and only one write runs',
        () async {
          final gate = Completer<MenuShoppingMergeReceipt?>();
          when(() => mockGenerator.apply(merge)).thenAnswer((_) => gate.future);

          final first = viewModel.applyShoppingMerge(merge);
          expect(viewModel.isMergingShoppingList, isTrue);
          final second = await viewModel.applyShoppingMerge(merge);
          gate.complete(receipt);

          expect(identical(second, shoppingMergeAlreadyRunning), isTrue);
          expect(await first, same(receipt));
          expect(viewModel.isMergingShoppingList, isFalse);
          verify(() => mockGenerator.apply(merge)).called(1);
        },
      );

      test('a second tap while the pantry is still being read opens no '
          'second sheet', () async {
        final pantry = Completer<MenuShoppingPantry>();
        when(
          () => mockGenerator.readPantry(),
        ).thenAnswer((_) => pantry.future);
        var sheets = 0;
        Future<void> flow() async {
          await viewModel.readPantryForShopping();
          sheets++; // the sheet would open here
        }

        final first = viewModel.runShoppingFlow(flow);
        expect(viewModel.isShoppingFlowRunning, isTrue);
        await viewModel.runShoppingFlow(flow);
        pantry.complete(const MenuShoppingPantry.read([]));
        await first;

        expect(sheets, 1);
        verify(() => mockGenerator.readPantry()).called(1);
        expect(viewModel.isShoppingFlowRunning, isFalse);
        // Once the flow has ended, the next tap starts a new one.
        await viewModel.runShoppingFlow(() async => sheets++);
        expect(sheets, 2);
      });

      test('a flow that throws still ends, so the FAB comes back', () async {
        await expectLater(
          viewModel.runShoppingFlow(() async => throw StateError('x')),
          throwsStateError,
        );
        expect(viewModel.isShoppingFlowRunning, isFalse);
      });

      test('a failed write is null, never the sentinel', () async {
        when(() => mockGenerator.apply(merge)).thenThrow(StateError('x'));

        final result = await viewModel.applyShoppingMerge(merge);

        expect(result, isNull);
        expect(viewModel.isMergingShoppingList, isFalse);
      });
    });

    group('assignFromOverflow', () {
      test(
        'prunes the recipe from overflow after a successful assign',
        () async {
          // Seed VM with a plan + overflow containing 2 recipes.
          final initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(DateTime(2026, 4, 13));

          final r1 = _recipe(id: 'o-1', title: 'Första');
          final r2 = _recipe(id: 'o-2', title: 'Andra');
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(
              plan: initial,
              overflow: [r1, r2],
            ),
          );
          await viewModel.applyGeneratedMenu(const {'middag': []});
          expect(viewModel.overflow, [r1, r2]);

          // Stub addEntry for r1.
          final updated = initial.copyWith(
            entries: [
              _entry(
                day: DayOfWeek.wed,
                slot: MealSlot.middag,
                id: 'e-from-overflow',
                recipeId: 'o-1',
                title: 'Första',
              ),
            ],
          );
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan', that: _shows(initial)),
              day: DayOfWeek.wed,
              slot: MealSlot.middag,
              recipe: r1,
            ),
          ).thenReturn(updated);

          // Act
          await viewModel.assignFromOverflow(
            recipe: r1,
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
          );

          // Assert — r1 removed from overflow, r2 remains.
          expect(viewModel.overflow, [r2]);
        },
      );

      test('does not notify listeners a second time when the recipe was '
          'not in the overflow', () async {
        final initial = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        // Overflow stays empty, but assignRecipe still runs.
        final recipe = _recipe(id: 'not-in-tray');
        when(
          () => mockService.addEntry(
            plan: initial,
            day: DayOfWeek.thu,
            slot: MealSlot.middag,
            recipe: recipe,
          ),
        ).thenReturn(initial);

        await viewModel.assignFromOverflow(
          recipe: recipe,
          day: DayOfWeek.thu,
          slot: MealSlot.middag,
        );

        expect(viewModel.overflow, isEmpty);
      });
    });

    // BUT-2125/BUT-2126: the NEGATIVE branch of the two restore conditions.
    //
    // `_publishThenSave` and `assignFromOverflow` both refuse to put state back
    // when the user has moved on while a refusal was in flight. That the
    // conditions EXIST was pinned; that they discriminate was not — no case let
    // a later change replace the plan or the tray first, so an unconditional
    // restore passed every assertion.
    group('a refusal that lands after the user moved on', () {
      late WeeklyMenuPlan initial;

      Future<({Recipe a, Recipe b})> seedTray() async {
        initial = _plan();
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(initial));
        await viewModel.loadWeek(initial.weekStartDate);
        final a = _recipe(id: 'o-a', title: 'Först');
        final b = _recipe(id: 'o-b', title: 'Sedan');
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(plan: initial, overflow: [a, b]),
        );
        await viewModel.applyGeneratedMenu(const {'middag': <Recipe>[]});
        viewModel.clearError();
        return (a: a, b: b);
      }

      WeeklyMenuPlan planWith(String recipeId) => initial.copyWith(
        entries: [
          _entry(
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
            id: 'e-$recipeId',
            recipeId: recipeId,
          ),
        ],
      );

      test(
        'BUT-2125: the first of two overlapping drags comes back to the tray',
        () async {
          final tray = await seedTray();
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: tray.a,
            ),
          ).thenReturn(planWith('o-a'));
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: tray.b,
            ),
          ).thenReturn(planWith('o-b'));

          final refusalA = Completer<void>();
          addTearDown(() {
            if (!refusalA.isCompleted) refusalA.complete();
          });
          var saves = 0;
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) {
            saves++;
            return saves == 1 ? refusalA.future : Future<void>.value();
          });

          final dragA = viewModel.assignFromOverflow(
            recipe: tray.a,
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
          );
          await Future<void>.delayed(Duration.zero);
          // The second drag prunes its own chip, which is what replaces the
          // list the first drag pruned — the state the old identity test could
          // not tell apart from "somebody else owns this tray now".
          await viewModel.assignFromOverflow(
            recipe: tray.b,
            day: DayOfWeek.thu,
            slot: MealSlot.middag,
          );
          expect(viewModel.overflow, isEmpty);

          refusalA.completeError(Exception('denied'));
          await dragA;

          expect(
            viewModel.overflow.map((r) => r.id),
            ['o-a'],
            reason: 'the refused drag owns the only copy of its recipe',
          );
        },
      );

      // Measured 2026-09-20: the OLD identity guard passes this case too — it
      // is the regression control on the widened test, not a case that
      // discriminates against what BUT-2125 replaced. The two cases either
      // side of it are the ones that redden without the fix.
      test(
        'BUT-2125: a recipe a later distribution PLACED is not resurrected',
        () async {
          final tray = await seedTray();
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: tray.a,
            ),
          ).thenReturn(planWith('o-a'));

          final refusal = Completer<void>();
          addTearDown(() {
            if (!refusal.isCompleted) refusal.complete();
          });
          var saves = 0;
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) {
            saves++;
            return saves == 1 ? refusal.future : Future<void>.value();
          });

          final drag = viewModel.assignFromOverflow(
            recipe: tray.a,
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
          );
          await Future<void>.delayed(Duration.zero);

          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(
              plan: planWith('o-a'),
              overflow: const [],
            ),
          );
          await viewModel.applyGeneratedMenu(const {'middag': <Recipe>[]});

          refusal.completeError(Exception('denied'));
          await drag;

          expect(
            viewModel.overflow,
            isEmpty,
            reason:
                'the week already holds it — a chip here would be a second '
                'copy of a dish that is planned',
          );
        },
      );

      test('BUT-2125: a refusal does not restore into another week', () async {
        final tray = await seedTray();
        when(
          () => mockService.addEntry(
            plan: any(named: 'plan'),
            day: any(named: 'day'),
            slot: any(named: 'slot'),
            recipe: tray.a,
          ),
        ).thenReturn(planWith('o-a'));

        final refusal = Completer<void>();
        addTearDown(() {
          if (!refusal.isCompleted) refusal.complete();
        });
        var saves = 0;
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) {
          saves++;
          return saves == 1 ? refusal.future : Future<void>.value();
        });

        final drag = viewModel.assignFromOverflow(
          recipe: tray.a,
          day: DayOfWeek.wed,
          slot: MealSlot.middag,
        );
        await Future<void>.delayed(Duration.zero);

        final next = _plan(
          weekStart: initial.weekStartDate.add(const Duration(days: 7)),
        );
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(next));
        await viewModel.nextWeek();

        refusal.completeError(Exception('denied'));
        await drag;

        expect(
          viewModel.overflow.map((r) => r.id),
          isNot(contains('o-a')),
          reason:
              'the tray on screen belongs to a week this drop never touched',
        );
      });

      // The two conjuncts below had no kill set when they were written: every
      // case above leaves the tray EMPTY, so deleting either left the suite
      // green. One fixture each.

      test(
        'BUT-2125: a refusal does not duplicate a chip a redistribution put back',
        () async {
          final tray = await seedTray();
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: tray.a,
            ),
          ).thenReturn(planWith('o-a'));

          final refusal = Completer<void>();
          addTearDown(() {
            if (!refusal.isCompleted) refusal.complete();
          });
          var saves = 0;
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) {
            saves++;
            return saves == 1 ? refusal.future : Future<void>.value();
          });

          final drag = viewModel.assignFromOverflow(
            recipe: tray.a,
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
          );
          await Future<void>.delayed(Duration.zero);

          // A later distribution overflows the SAME recipe again, so it is back
          // in the tray by the time the refusal lands.
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(plan: initial, overflow: [tray.a]),
          );
          await viewModel.applyGeneratedMenu(const {'middag': <Recipe>[]});
          expect(viewModel.overflow.map((r) => r.id), ['o-a']);

          refusal.completeError(Exception('denied'));
          await drag;

          expect(
            viewModel.overflow.map((r) => r.id),
            ['o-a'],
            reason:
                'one recipe, one chip — a second is a dish that does not '
                'exist',
          );
        },
      );

      test(
        'BUT-2125: a refused drop of a recipe the tray never held adds nothing',
        () async {
          initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(initial.weekStartDate);
          viewModel.clearError();

          // Never distributed, so the tray is empty and `indexWhere` answers -1.
          final stranger = _recipe(id: 'o-stranger');
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: stranger,
            ),
          ).thenReturn(planWith('o-stranger'));
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenThrow(Exception('denied'));

          await viewModel.assignFromOverflow(
            recipe: stranger,
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
          );

          // The `placed` conjunct can only stay out of the way while the
          // refusal has rolled `_plan` back to an entry-free week. Pinned, so
          // a change to that rollback reddens this case rather than quietly
          // making `index < 0` the guard nothing measures.
          expect(viewModel.plan, same(initial));
          expect(
            viewModel.overflow,
            isEmpty,
            reason:
                'a rollback restores what was there; it does not invent a '
                'chip',
          );
        },
      );

      group('BUT-2131: a tray emptied on purpose stays empty', () {
        late ({Recipe a, Recipe b}) tray;
        late Completer<void> refusal;
        late Future<void> drag;

        setUp(() async {
          tray = await seedTray();
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: tray.a,
            ),
          ).thenReturn(planWith('o-a'));
          refusal = Completer<void>();
          addTearDown(() {
            if (!refusal.isCompleted) refusal.complete();
          });
          var saves = 0;
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) {
            saves++;
            return saves == 1 ? refusal.future : Future<void>.value();
          });
          drag = viewModel.assignFromOverflow(
            recipe: tray.a,
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
          );
          await Future<void>.delayed(Duration.zero);
        });

        test('clearing the week retires the chip', () async {
          when(() => mockService.clearWeek(any())).thenReturn(initial);
          expect(await viewModel.clearWeek(), isTrue);

          refusal.completeError(Exception('denied'));
          await drag;

          expect(viewModel.overflow, isEmpty);
        });

        test('saving a placement retires the chip', () async {
          viewModel.adoptPlan(initial);

          refusal.completeError(Exception('denied'));
          await drag;

          expect(viewModel.overflow, isEmpty);
        });

        test('discarding the rest retires the chip', () async {
          // `b` is still in the tray, so the discard has something to throw
          // away; with the tray empty it would be a no-op and stage nothing.
          expect(viewModel.discardOverflow(), isNotNull);
          expect(viewModel.overflow, isEmpty);

          refusal.completeError(Exception('denied'));
          await drag;

          expect(viewModel.overflow, isEmpty);
        });

        test(
          'a new generation that left the dish out retires the chip',
          () async {
            // Neither other conjunct can answer here: the new tray does not hold
            // the recipe and the new week does not place it, so only the
            // lineage separates this tray from the one the chip came from.
            final other = _recipe(id: 'o-c', title: 'Annan');
            when(
              () => mockService.distributeFromGeneratedMenu(
                generated: any(named: 'generated'),
                weekStart: any(named: 'weekStart'),
                existing: any(named: 'existing'),
                now: any(named: 'now'),
                dayPins: any(named: 'dayPins'),
              ),
            ).thenReturn(
              WeeklyMenuDistributionResult(plan: initial, overflow: [other]),
            );
            await viewModel.applyGeneratedMenu(const {'middag': <Recipe>[]});
            expect(viewModel.overflow.map((r) => r.id), ['o-c']);

            refusal.completeError(Exception('denied'));
            await drag;

            expect(viewModel.overflow.map((r) => r.id), ['o-c']);
          },
        );
      });

      test(
        'BUT-2126: a superseded plan is not dragged back by a late refusal',
        () async {
          initial = _plan(
            entries: [_entry(day: DayOfWeek.mon, slot: MealSlot.middag)],
          );
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(initial.weekStartDate);
          viewModel.clearError();

          final first = _recipe(id: 'o-a');
          final second = _recipe(id: 'o-b');
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: first,
            ),
          ).thenReturn(planWith('o-a'));
          final laterPlan = planWith('o-b');
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: second,
            ),
          ).thenReturn(laterPlan);

          final refusal = Completer<void>();
          addTearDown(() {
            if (!refusal.isCompleted) refusal.complete();
          });
          var saves = 0;
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) {
            saves++;
            return saves == 1 ? refusal.future : Future<void>.value();
          });

          final refused = viewModel.assignRecipe(
            day: DayOfWeek.wed,
            slot: MealSlot.middag,
            recipe: first,
          );
          await Future<void>.delayed(Duration.zero);
          await viewModel.assignRecipe(
            day: DayOfWeek.thu,
            slot: MealSlot.middag,
            recipe: second,
          );
          expect(viewModel.plan, _shows(laterPlan));

          refusal.completeError(Exception('denied'));
          await refused;

          expect(
            viewModel.plan,
            _shows(laterPlan),
            reason: 'rolling back here would undo an edit that SUCCEEDED',
          );
        },
      );

      // BUT-2132: the message used to assert an undo that the code may not have
      // performed. Malin's call 2026-09-20 was one short message everywhere, so
      // these cases pin the SAME string on a pre-publish throw, on a refusal
      // that rolled back, and on a refusal whose rollback was skipped. What
      // they catch is a future edit that makes one of those paths describe the
      // undo again.
      //
      // The rolled-back case stopped discriminating when the second wording
      // went: the `applyGeneratedMenu` case in the refused-save group above
      // stages the same branch. It is kept for the one-case-per-path reading,
      // not because it guards something alone.

      test(
        'BUT-2132: a throw BEFORE the publish does not claim an undo',
        () async {
          initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(initial.weekStartDate);
          viewModel.clearError();

          // Synchronous, so it throws before anything reaches the screen.
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenThrow(Exception('distribution failed'));

          final placed = await viewModel.applyGeneratedMenu(
            const {'middag': <Recipe>[]},
          );

          expect(placed, isNull);
          expect(viewModel.error, 'Veckan kunde inte sparas.');
          verifyNever(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          );
          // P5-U15: nothing reached the week, so it may be called unchanged.
          expect(viewModel.lastApplyLeftWeekUnchanged, isTrue);
        },
      );

      test(
        'BUT-2132: a refusal that DID roll back says only that it failed',
        () async {
          initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(initial.weekStartDate);
          viewModel.clearError();
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(
              plan: planWith('o-a'),
              overflow: const [],
            ),
          );
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenThrow(Exception('denied'));

          await viewModel.applyGeneratedMenu(const {'middag': <Recipe>[]});

          expect(
            viewModel.error,
            'Veckan kunde inte sparas.',
          );
          expect(viewModel.plan, same(initial));
          // P5-U15: the undo happened, so the week may be called unchanged.
          expect(viewModel.lastApplyLeftWeekUnchanged, isTrue);
        },
      );

      test(
        'BUT-2132: a refusal whose rollback was SKIPPED does not claim one',
        () async {
          initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(initial.weekStartDate);
          viewModel.clearError();

          final distributed = planWith('o-a');
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(
              plan: distributed,
              overflow: const [],
            ),
          );

          // The distribution's save is held open, so a later edit can replace
          // `_plan` before the refusal lands — the state that makes
          // `identical(_plan, result.plan)` false and skips the rollback.
          final refusal = Completer<void>();
          addTearDown(() {
            if (!refusal.isCompleted) refusal.complete();
          });
          var saves = 0;
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) {
            saves++;
            return saves == 1 ? refusal.future : Future<void>.value();
          });

          final pending = viewModel.applyGeneratedMenu(
            const {'middag': <Recipe>[]},
          );
          await Future<void>.delayed(Duration.zero);
          expect(viewModel.plan, _shows(distributed));

          final later = _recipe(id: 'o-later');
          final laterPlan = planWith('o-later');
          when(
            () => mockService.addEntry(
              plan: any(named: 'plan'),
              day: any(named: 'day'),
              slot: any(named: 'slot'),
              recipe: later,
            ),
          ).thenReturn(laterPlan);
          await viewModel.assignRecipe(
            day: DayOfWeek.thu,
            slot: MealSlot.middag,
            recipe: later,
          );
          expect(viewModel.plan, _shows(laterPlan));

          refusal.completeError(Exception('denied'));
          await pending;

          expect(
            viewModel.error,
            'Veckan kunde inte sparas.',
            reason: 'the same string as every other path',
          );
          expect(viewModel.plan, _shows(laterPlan));
          // P5-U15: the rollback was skipped, so the view must not say the
          // week is unchanged (BUT-2132: claim only an undo that happened).
          expect(viewModel.lastApplyLeftWeekUnchanged, isFalse);
        },
      );

      test('BUT-2124: a throwing onPublished does not cost the save', () async {
        initial = _plan();
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(initial));
        await viewModel.loadWeek(initial.weekStartDate);
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(
          WeeklyMenuDistributionResult(
            plan: planWith('o-a'),
            overflow: const [],
          ),
        );
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        // The real callback reaches `PersistenceService` and `context.l10n`,
        // so a throw here is not hypothetical. Unwrapped it escapes the write
        // closure and the save never issues.
        await viewModel.applyGeneratedMenu(
          const {'middag': <Recipe>[]},
          onPublished: (_, _) => throw StateError('ui'),
        );

        verify(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).called(1);
        expect(viewModel.error, isNull);
      });

      test(
        'BUT-2124: the placed count is announced at publish, not at the ack',
        () async {
          initial = _plan();
          when(
            () => mockService.readWeek(any()),
          ).thenAnswer((_) async => _read(initial));
          await viewModel.loadWeek(initial.weekStartDate);
          when(
            () => mockService.distributeFromGeneratedMenu(
              generated: any(named: 'generated'),
              weekStart: any(named: 'weekStart'),
              existing: any(named: 'existing'),
              now: any(named: 'now'),
              dayPins: any(named: 'dayPins'),
            ),
          ).thenReturn(
            WeeklyMenuDistributionResult(
              plan: planWith('o-a'),
              overflow: const [],
            ),
          );
          final unacked = Completer<void>();
          addTearDown(() {
            if (!unacked.isCompleted) unacked.complete();
          });
          when(
            () => mockService.saveRevision(
              any(),
              previous: any(named: 'previous'),
            ),
          ).thenAnswer((_) => unacked.future);

          int? announced;
          WeeklyMenuPlan? builtOn;
          unawaited(
            viewModel.applyGeneratedMenu(
              const {'middag': <Recipe>[]},
              onPublished: (placed, base) {
                announced = placed;
                builtOn = base;
              },
            ),
          );
          await Future<void>.delayed(Duration.zero);

          expect(
            announced,
            1,
            reason: 'offline this is the only signal the caller ever gets',
          );
          expect(
            builtOn,
            same(initial),
            reason: 'BUT-2530: Ångra brings back the week it was built on',
          );
          unacked.complete();
        },
      );
    });

    group('BUT-1241 placement-flow additions', () {
      WeeklyMenuDistributionResult stubDistribution(WeeklyMenuPlan plan) {
        final result = WeeklyMenuDistributionResult(
          plan: plan,
          overflow: const [],
        );
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenReturn(result);
        return result;
      }

      test('applyGeneratedMenu returns the placed count and flags the new '
          'entries as recently placed (NY badge)', () async {
        final preExisting = _entry(
          day: DayOfWeek.mon,
          slot: MealSlot.lunch,
          id: 'old-1',
        );
        final initial = _plan(entries: [preExisting]);
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        stubDistribution(
          initial.copyWith(
            entries: [
              preExisting,
              _entry(day: DayOfWeek.tue, slot: MealSlot.middag, id: 'new-1'),
              _entry(day: DayOfWeek.wed, slot: MealSlot.middag, id: 'new-2'),
            ],
          ),
        );

        final placed = await viewModel.applyGeneratedMenu({
          'middag': [_recipe()],
        });

        expect(placed, 2);
        expect(viewModel.isRecentlyPlaced('new-1'), isTrue);
        expect(viewModel.isRecentlyPlaced('new-2'), isTrue);
        expect(
          viewModel.isRecentlyPlaced('old-1'),
          isFalse,
          reason: 'pre-existing entries are not "NY"',
        );
      });

      test('adoptPlan publishes a placement-saved plan without a Firestore '
          'read and carries the session NY flags', () async {
        final initial = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        final placedPlan = initial.copyWith(
          entries: [
            _entry(day: DayOfWeek.tue, slot: MealSlot.middag, id: 'manual-1'),
          ],
        );
        viewModel.adoptPlan(placedPlan, recentlyPlacedEntryIds: {'manual-1'});

        expect(viewModel.plan, same(placedPlan));
        expect(
          viewModel.isRecentlyPlaced('manual-1'),
          isTrue,
          reason: 'manual placements get the same NY badge as auto',
        );
        expect(
          viewModel.overflow,
          isEmpty,
          reason: 'a placement session supersedes any stale overflow tray',
        );
        // Exactly the initial fetch — adoption must not re-read the doc.
        verify(() => mockService.readWeek(any())).called(1);
      });

      test('applyGeneratedMenu returns null when the save fails — a success '
          'toast must never describe an unpersisted week', () async {
        final initial = _plan();
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: initial, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));

        stubDistribution(
          initial.copyWith(
            entries: [
              _entry(day: DayOfWeek.tue, slot: MealSlot.middag, id: 'new-1'),
            ],
          ),
        );
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(Exception('boom'));

        final placed = await viewModel.applyGeneratedMenu({
          'middag': [_recipe()],
        });

        expect(placed, isNull);
        expect(viewModel.hasError, isTrue);
      });
    });

    group('BUT-1043 copy-week + bulk-move', () {
      test('copyWeekToNext delegates to service.copyWeek with current → +7d '
          'and returns the copied count', () async {
        final plan = _plan(weekStart: DateTime(2026, 4, 13));
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));
        when(
          () => mockService.copyWeek(
            fromWeekStart: any(named: 'fromWeekStart'),
            toWeekStart: any(named: 'toWeekStart'),
          ),
        ).thenAnswer((_) async => 4);

        final copied = await viewModel.copyWeekToNext();

        expect(copied, 4);
        final from = plan.weekStartDate;
        verify(
          () => mockService.copyWeek(
            fromWeekStart: from,
            toWeekStart: from.add(const Duration(days: 7)),
          ),
        ).called(1);
      });

      test(
        'copyWeekToNext returns null and raises error state on failure',
        () async {
          final plan = _plan(weekStart: DateTime(2026, 4, 13));
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
          );
          await viewModel.loadWeek(DateTime(2026, 4, 13));
          when(
            () => mockService.copyWeek(
              fromWeekStart: any(named: 'fromWeekStart'),
              toWeekStart: any(named: 'toWeekStart'),
            ),
          ).thenThrow(Exception('boom'));

          final copied = await viewModel.copyWeekToNext();

          expect(copied, isNull);
          expect(viewModel.hasError, isTrue);
        },
      );

      // BUT-1972: the two outcomes drive different snackbars — `null` is the
      // failure message, `0` is "everything was already there".
      // The throw half is pinned by the failure test above; this pins that a
      // genuine 0 is NOT laundered into null on the way out.
      test('a genuine 0 from copyWeek comes back as 0, not null', () async {
        final plan = _plan(weekStart: DateTime(2026, 4, 13));
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));
        when(
          () => mockService.copyWeek(
            fromWeekStart: any(named: 'fromWeekStart'),
            toWeekStart: any(named: 'toWeekStart'),
          ),
        ).thenAnswer((_) async => 0);

        final copied = await viewModel.copyWeekToNext();

        expect(copied, 0);
        expect(viewModel.hasError, isFalse);
      });

      test(
        'beginSelection enters selection mode with an empty selection',
        () async {
          expect(viewModel.selectionMode, isFalse);

          viewModel.beginSelection();

          expect(viewModel.selectionMode, isTrue);
          expect(viewModel.selectedCount, 0);
        },
      );

      test(
        'toggleSelection adds then removes; emptying selection exits mode',
        () async {
          viewModel.beginSelection();

          viewModel.toggleSelection('e1');
          expect(viewModel.isSelected('e1'), isTrue);
          expect(viewModel.selectedCount, 1);

          viewModel.toggleSelection('e1');
          // Last item removed → selection mode auto-exits so cells revert to
          // navigate-on-tap.
          expect(viewModel.isSelected('e1'), isFalse);
          expect(viewModel.selectionMode, isFalse);
        },
      );

      test('clearSelection cancels mode and drops all selected ids', () {
        viewModel.beginSelection();
        viewModel.toggleSelection('e1');
        viewModel.toggleSelection('e2');

        viewModel.clearSelection();

        expect(viewModel.selectionMode, isFalse);
        expect(viewModel.selectedCount, 0);
      });

      test('bulkMoveSelected moves the selection via the service, re-fetches '
          'the week, and exits selection mode', () async {
        final plan = _plan(
          weekStart: DateTime(2026, 4, 13),
          entries: [
            _entry(day: DayOfWeek.mon, slot: MealSlot.ovrigt, id: 'e1'),
            _entry(day: DayOfWeek.tue, slot: MealSlot.ovrigt, id: 'e2'),
          ],
        );
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        await viewModel.loadWeek(DateTime(2026, 4, 13));
        when(
          () => mockService.bulkMoveEntries(
            weekStart: any(named: 'weekStart'),
            entryIds: any(named: 'entryIds'),
            toDay: any(named: 'toDay'),
            toSlot: any(named: 'toSlot'),
            adjust: any(named: 'adjust'),
          ),
        ).thenAnswer((_) async => 2);

        viewModel.beginSelection();
        viewModel.toggleSelection('e1');
        viewModel.toggleSelection('e2');

        final moved = await viewModel.bulkMoveSelected(
          toDay: DayOfWeek.fri,
          toSlot: MealSlot.ovrigt,
        );

        expect(moved, 2);
        expect(viewModel.selectionMode, isFalse);
        expect(viewModel.selectedCount, 0);
        final captured = verify(
          () => mockService.bulkMoveEntries(
            weekStart: any(named: 'weekStart'),
            entryIds: captureAny(named: 'entryIds'),
            toDay: DayOfWeek.fri,
            toSlot: MealSlot.ovrigt,
            adjust: any(named: 'adjust'),
          ),
        ).captured;
        expect((captured.single as List).toSet(), {'e1', 'e2'});
      });

      test(
        'bulkMoveSelected with no selection returns 0 without a service call',
        () async {
          final moved = await viewModel.bulkMoveSelected(
            toDay: DayOfWeek.mon,
            toSlot: MealSlot.middag,
          );

          expect(moved, 0);
          verifyNever(
            () => mockService.bulkMoveEntries(
              weekStart: any(named: 'weekStart'),
              entryIds: any(named: 'entryIds'),
              toDay: any(named: 'toDay'),
              toSlot: any(named: 'toSlot'),
              adjust: any(named: 'adjust'),
            ),
          );
        },
      );

      test(
        'bulkMoveSelected returns null on failure and still clears selection',
        () async {
          final plan = _plan(
            weekStart: DateTime(2026, 4, 13),
            entries: [
              _entry(day: DayOfWeek.mon, slot: MealSlot.ovrigt, id: 'e1'),
            ],
          );
          when(() => mockService.readWeek(any())).thenAnswer(
            (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
          );
          await viewModel.loadWeek(DateTime(2026, 4, 13));
          when(
            () => mockService.bulkMoveEntries(
              weekStart: any(named: 'weekStart'),
              entryIds: any(named: 'entryIds'),
              toDay: any(named: 'toDay'),
              toSlot: any(named: 'toSlot'),
              adjust: any(named: 'adjust'),
            ),
          ).thenThrow(Exception('boom'));

          viewModel.beginSelection();
          viewModel.toggleSelection('e1');

          final moved = await viewModel.bulkMoveSelected(
            toDay: DayOfWeek.fri,
            toSlot: MealSlot.ovrigt,
          );

          expect(moved, isNull);
          // A failed move must not trap the user in selection mode.
          expect(viewModel.selectionMode, isFalse);
          expect(viewModel.hasError, isTrue);
        },
      );
    });

    group('"Vilka äter?" counts', () {
      final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

      Future<void> loadPlan(WeeklyMenuPlan plan) async {
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});
        await viewModel.loadWeek(weekStart);
      }

      // Distribution echoes the week it was given, so what the saved plan
      // holds for counts comes from the view model, not from the stub.
      void echoExisting() {
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
          ),
        ).thenAnswer(
          (inv) => WeeklyMenuDistributionResult(
            plan: inv.namedArguments[#existing] as WeeklyMenuPlan,
            overflow: const [],
          ),
        );
      }

      WeeklyMenuPlan lastSaved() =>
          verify(
                () => mockService.saveRevision(
                  captureAny(),
                  previous: any(named: 'previous'),
                ),
              ).captured.last
              as WeeklyMenuPlan;

      ParsedMenuRequest wish(List<EaterCountPin> pins) => ParsedMenuRequest(
        slotRequests: const [],
        globalAllergenAvoid: const {},
        globalDietaryRequire: const {},
        dayPins: const [],
        eaterCounts: pins,
        trace: const ExtractionTrace(),
        rawPrompt: 'vi blir 8 på lördag',
      );

      test('a wish with "vi blir 8 på lördag" saves 8 on Saturday dinner in '
          'the same save as the placed week', () async {
        await loadPlan(_plan(weekStart: weekStart));
        echoExisting();

        await viewModel.applyGeneratedMenu(
          {
            'middag': [_recipe(id: 'r')],
          },
          parsedRequest: wish(const [
            EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: 8),
          ]),
        );

        expect(viewModel.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 8);
        expect(
          lastSaved().eaterCountFor(DayOfWeek.sat, MealSlot.middag),
          8,
        );
      });

      test('replaceExisting keeps an existing count when the new wish names '
          'none', () async {
        await loadPlan(
          _plan(weekStart: weekStart).copyWith(
            eaterCounts: {
              DayOfWeek.sat: {MealSlot.middag: 5},
            },
          ),
        );
        echoExisting();

        await viewModel.applyGeneratedMenu(
          {
            'middag': [_recipe(id: 'r')],
          },
          parsedRequest: wish(const []),
          replaceExisting: true,
        );

        expect(
          lastSaved().eaterCountFor(DayOfWeek.sat, MealSlot.middag),
          5,
        );
      });

      test(
        'a new wish count replaces the existing count for that meal only',
        () async {
          await loadPlan(
            _plan(weekStart: weekStart).copyWith(
              eaterCounts: {
                DayOfWeek.sat: {MealSlot.middag: 5, MealSlot.lunch: 3},
              },
            ),
          );
          echoExisting();

          await viewModel.applyGeneratedMenu(
            {
              'middag': [_recipe(id: 'r')],
            },
            parsedRequest: wish(const [
              EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: 8),
            ]),
            replaceExisting: true,
          );

          final saved = lastSaved();
          expect(saved.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 8);
          expect(saved.eaterCountFor(DayOfWeek.sat, MealSlot.lunch), 3);
        },
      );

      test('setSlotPresence with count: 6 stores the count; a second call '
          'without count clears it', () async {
        await loadPlan(_plan(weekStart: weekStart));

        await viewModel.setSlotPresence(
          DayOfWeek.mon,
          MealSlot.middag,
          ['m1'],
          count: 6,
        );
        expect(viewModel.eaterCountFor(DayOfWeek.mon, MealSlot.middag), 6);
        expect(lastSaved().eaterCountFor(DayOfWeek.mon, MealSlot.middag), 6);

        await viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, [
          'm1',
        ]);
        expect(viewModel.eaterCountFor(DayOfWeek.mon, MealSlot.middag), isNull);
      });

      test(
        'setDayPresence with count: 7 stores it on lunch and middag',
        () async {
          await loadPlan(_plan(weekStart: weekStart));

          await viewModel.setDayPresence(DayOfWeek.sat, ['m1'], count: 7);
          final saved = lastSaved();
          expect(saved.eaterCountFor(DayOfWeek.sat, MealSlot.lunch), 7);
          expect(saved.eaterCountFor(DayOfWeek.sat, MealSlot.middag), 7);
        },
      );
    });

    group('BUT-1611 per-slot presence', () {
      final weekStart = IsoWeekUtils.weekStartOf(DateTime(2026, 4, 13));

      Future<void> loadPlanWith(
        Map<DayOfWeek, Map<MealSlot, List<String>>> presence,
      ) async {
        final plan = _plan(weekStart: weekStart).copyWith(
          presenceBySlot: presence,
        );
        when(() => mockService.readWeek(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
        );
        await viewModel.loadWeek(weekStart);
      }

      test('setSlotPresence publishes the selection and saves it', () async {
        await loadPlanWith(const {});
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, ['m1']);

        expect(
          viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag),
          ['m1'],
        );
        final saved =
            verify(
                  () => mockService.saveRevision(
                    captureAny(),
                    previous: any(named: 'previous'),
                  ),
                ).captured.single
                as WeeklyMenuPlan;
        expect(saved.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), [
          'm1',
        ]);
      });

      // BUT-1988. The lost update this pins: both taps re-read the same week in
      // the service and the second save overwrote the first. Neither save is
      // acked while they run, which is the offline case.
      test('two presence taps on different cells both survive', () async {
        await loadPlanWith(const {});
        final firstSave = Completer<void>();
        addTearDown(() {
          if (!firstSave.isCompleted) firstSave.complete();
        });
        var saves = 0;
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {
          saves++;
          if (saves == 1) return firstSave.future;
          return;
        });

        unawaited(
          viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, ['m1']),
        );
        await Future<void>.delayed(Duration.zero);
        await viewModel.setSlotPresence(DayOfWeek.tue, MealSlot.lunch, ['m2']);

        expect(
          viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag),
          ['m1'],
          reason: 'the first tap must not be overwritten by the second',
        );
        expect(viewModel.presentMemberIdsFor(DayOfWeek.tue, MealSlot.lunch), [
          'm2',
        ]);
        firstSave.complete();
      });

      test('setSlotPresence leaves the day other meal untouched', () async {
        await loadPlanWith(const {});
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, ['m1']);

        // The control: without it, "wrote nothing at all" satisfies the
        // assertion below just as well as "wrote one meal".
        expect(viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), [
          'm1',
        ]);
        expect(
          viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.lunch),
          isNull,
          reason: 'the slot branch writes ONE meal; "hela dagen" writes both',
        );
      });

      // BUT-1988: the NULL branch of the merge — "everyone", which is what the
      // sheet stores when the whole roster is picked, and therefore the
      // commonest live value. `_withSlotPresence` survives the deletion and
      // still has to REMOVE the key rather than store an empty list, which
      // means "nobody home".
      test('null clears one meal and leaves the other', () async {
        await loadPlanWith({
          DayOfWeek.mon: {
            MealSlot.lunch: ['m0'],
            MealSlot.middag: ['m0'],
          },
        });
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, null);

        expect(
          viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag),
          isNull,
        );
        expect(viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.lunch), [
          'm0',
        ]);
        final saved =
            verify(
                  () => mockService.saveRevision(
                    captureAny(),
                    previous: any(named: 'previous'),
                  ),
                ).captured.single
                as WeeklyMenuPlan;
        expect(
          saved.presenceBySlot[DayOfWeek.mon]?.keys.toSet(),
          {MealSlot.lunch},
          reason: 'the cleared meal is REMOVED, not stored as an empty list',
        );
      });

      test('null on the whole day prunes the day entirely', () async {
        await loadPlanWith({
          DayOfWeek.mon: {
            MealSlot.middag: ['m0'],
          },
        });
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await viewModel.setDayPresence(DayOfWeek.mon, null);

        final saved =
            verify(
                  () => mockService.saveRevision(
                    captureAny(),
                    previous: any(named: 'previous'),
                  ),
                ).captured.single
                as WeeklyMenuPlan;
        expect(saved.presenceBySlot.containsKey(DayOfWeek.mon), isFalse);
      });

      test('setDayPresence writes both meals of the day', () async {
        await loadPlanWith(const {});
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        await viewModel.setDayPresence(DayOfWeek.mon, ['m1']);

        expect(viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.lunch), [
          'm1',
        ]);
        expect(viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), [
          'm1',
        ]);
        final saved =
            verify(
                  () => mockService.saveRevision(
                    captureAny(),
                    previous: any(named: 'previous'),
                  ),
                ).captured.single
                as WeeklyMenuPlan;
        expect(saved.presenceBySlot[DayOfWeek.mon]?.keys.toSet(), {
          MealSlot.lunch,
          MealSlot.middag,
        });
      });

      test('a refused presence save restores the previous selection', () async {
        // Seeded with a real previous value: from the empty default, "restored"
        // and "cleared" are the same observation.
        await loadPlanWith({
          DayOfWeek.mon: {
            MealSlot.middag: ['m0'],
          },
        });
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(Exception('offline'));

        final ok = await viewModel.setSlotPresence(
          DayOfWeek.mon,
          MealSlot.middag,
          ['m1'],
        );

        expect(ok, isFalse);
        expect(viewModel.presentMemberIdsFor(DayOfWeek.mon, MealSlot.middag), [
          'm0',
        ]);
      });

      test('presence refuses when no week is loaded', () async {
        // The service used to fetch-or-create the week; computing the merge in
        // the viewmodel means there is nothing to merge onto.
        expect(
          await viewModel.setSlotPresence(DayOfWeek.mon, MealSlot.middag, [
            'm1',
          ]),
          isFalse,
        );
        expect(await viewModel.setDayPresence(DayOfWeek.mon, ['m1']), isFalse);
        verifyNever(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        );
        // Without the guard the merge throws inside `_executeWrite`, which
        // also returns false — but it sets the error on the way out.
        expect(viewModel.error, isNull);
      });

      // Note: presence deliberately does NOT scope menu generation (that would
      // filter allergens below the household baseline — see BUT-1625). There is
      // therefore no presentUnionForGeneration to test; generation always uses
      // the safe household-aggregated filtering, covered in the generator suite.
    });

    // BUT-1625: dislikes are read fresh for every placement and generation,
    // so a presence change made between two calls is always seen.
    group('dislikes follow who is home (BUT-1625)', () {
      const kid = 'kid';
      const parent = 'parent';
      final onion = RecipeFactory.build(
        id: 'onion',
        title: 'Löksoppa',
        mealType: 'middag',
        ingredients: const ['1 gul lök, hackad'],
      );

      WeeklyMenuPlan weekWithKidAwayMonday() => _plan().copyWith(
        presenceBySlot: {
          DayOfWeek.mon: {
            MealSlot.middag: [parent],
          },
        },
      );

      WeeklyMenuPlanViewModel vmReading(
        Future<Map<String, Set<String>>> Function() readDislikes,
      ) {
        final vm = WeeklyMenuPlanViewModel(
          service: mockService,
          recipeService: mockRecipeService,
          shoppingListGenerator: mockGenerator,
          readDislikes: readDislikes,
        );
        addTearDown(vm.dispose);
        return vm;
      }

      Future<void> loadAndStubDistribution(
        WeeklyMenuPlanViewModel vm,
        WeeklyMenuPlan week,
      ) async {
        when(
          () => mockService.readWeek(any()),
        ).thenAnswer((_) async => _read(week));
        when(
          () => mockService.distributeFromGeneratedMenu(
            generated: any(named: 'generated'),
            weekStart: any(named: 'weekStart'),
            existing: any(named: 'existing'),
            now: any(named: 'now'),
            dayPins: any(named: 'dayPins'),
            dislikes: any(named: 'dislikes'),
          ),
        ).thenReturn(WeeklyMenuDistributionResult(plan: week, overflow: []));
        await vm.loadWeek(week.weekStartDate);
      }

      List<dynamic> dislikesPassed() => verify(
        () => mockService.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: any(named: 'weekStart'),
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
          dislikes: captureAny(named: 'dislikes'),
        ),
      ).captured;

      test('applyGeneratedMenu passes the roster dislikes over the loaded '
          "week's presence", () async {
        final vm = vmReading(
          () async => {
            kid: {'lök'},
          },
        );
        await loadAndStubDistribution(vm, weekWithKidAwayMonday());

        await vm.applyGeneratedMenu({
          'middag': [onion],
        });

        final passed = dislikesPassed().single as MealDislikes?;
        expect(passed, isNotNull);
        // The kid is away Monday middag, home on Tuesday.
        expect(passed!.avoids(onion, DayOfWeek.mon, MealSlot.middag), isFalse);
        expect(passed.avoids(onion, DayOfWeek.tue, MealSlot.middag), isTrue);
      });

      test('a dislikes read that throws places the week and frees the '
          'button', () async {
        final vm = vmReading(() async => throw StateError('roster down'));
        await loadAndStubDistribution(vm, _plan());
        when(
          () =>
              mockService.saveRevision(any(), previous: any(named: 'previous')),
        ).thenAnswer((_) async {});

        final first = await vm.applyGeneratedMenu({
          'middag': [onion],
        });

        expect(first, isNotNull);
        expect(dislikesPassed().single, isNull);
        expect(vm.isPlacingGeneratedMenu, isFalse);
        expect(
          await vm.applyGeneratedMenu({
            'middag': [onion],
          }),
          isNotNull,
          reason: 'a second apply must not be refused by a stuck flag',
        );
      });

      test(
        'nobody disliking anything passes null, not an empty object',
        () async {
          final vm = vmReading(() async => {});
          await loadAndStubDistribution(vm, _plan());

          await vm.applyGeneratedMenu({
            'middag': [onion],
          });

          expect(dislikesPassed().single, isNull);
        },
      );

      test(
        'the roster is read on every call and the newest answer is used',
        () async {
          var calls = 0;
          final answers = <Map<String, Set<String>>>[
            {},
            {
              kid: {'lök'},
            },
          ];
          final vm = vmReading(() async => answers[calls++]);
          await loadAndStubDistribution(vm, _plan());

          await vm.applyGeneratedMenu({
            'middag': [onion],
          });
          expect(calls, 1);
          await vm.applyGeneratedMenu({
            'middag': [onion],
          });
          expect(calls, 2);

          final passed = dislikesPassed();
          expect(passed, hasLength(2));
          expect(passed[0], isNull);
          expect(passed[1], isA<MealDislikes>());
        },
      );

      group('unplaceableRecipeIds (what generation down-weights)', () {
        test('is empty when nobody dislikes anything', () async {
          final vm = vmReading(() async => {});
          await loadAndStubDistribution(vm, _plan());

          expect(await vm.unplaceableRecipeIds([onion]), isEmpty);
        });

        test(
          'names a dish that every meal of the week has a disliker for',
          () async {
            final vm = vmReading(
              () async => {
                kid: {'lök'},
              },
            );
            await loadAndStubDistribution(vm, _plan());
            final plain = RecipeFactory.build(
              id: 'plain',
              mealType: 'middag',
              ingredients: const ['400 g pasta'],
            );

            expect(await vm.unplaceableRecipeIds([onion, plain]), {'onion'});
          },
        );

        test('one away meal on the week on screen frees the dish', () async {
          final vm = vmReading(
            () async => {
              kid: {'lök'},
            },
          );
          await loadAndStubDistribution(vm, weekWithKidAwayMonday());

          // Viewed from a week that is not the current one, Monday counts.
          await withClock(Clock.fixed(DateTime(2026, 4, 1)), () async {
            expect(await vm.unplaceableRecipeIds([onion]), isEmpty);
          });
        });

        test('in the current week, meals before today do not count', () async {
          final vm = vmReading(
            () async => {
              kid: {'lök'},
            },
          );
          await loadAndStubDistribution(vm, weekWithKidAwayMonday());

          // Wednesday of the displayed week: the away Monday has passed.
          await withClock(Clock.fixed(DateTime(2026, 4, 15, 10)), () async {
            expect(await vm.unplaceableRecipeIds([onion]), {'onion'});
          });
        });

        test('reads the roster each time it is asked', () async {
          var calls = 0;
          final vm = vmReading(() async {
            calls++;
            return calls == 1
                ? {
                    kid: {'lök'},
                  }
                : <String, Set<String>>{};
          });
          await loadAndStubDistribution(vm, _plan());

          expect(await vm.unplaceableRecipeIds([onion]), {'onion'});
          expect(await vm.unplaceableRecipeIds([onion]), isEmpty);
          expect(calls, 2);
        });
      });
    });
  });
}
