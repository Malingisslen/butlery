/// "Hur gick veckan", "Ta med nästa vecka" (BUT-2541): the unticked dinners
/// the person chose are asked for once the week is settled, and the band's
/// Ångra takes back only what the answer itself made, after a restart too.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/week_review.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';

import '../infrastructure/factories/recipe_factory.dart';

class _MockRepo extends Mock implements WeekReviewRepository {}

class _MockNextWeek extends Mock implements NextWeekService {}

class _FakeWeek extends Fake implements WeeklyMenuPlan {}

// A Monday: the card asks about the week of 2026-12-14.
final _monday = DateTime(2026, 12, 21, 12);
final _earlier = DateTime(2026, 12, 1);

WeeklyMenuPlanEntry _entry(String recipeId, DayOfWeek day) =>
    WeeklyMenuPlanEntry(
      id: 'e-$recipeId',
      day: day,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
    );

NextWeekMark _mark(
  WeeklyMenuPlanEntry entry,
  NextWeekMarkOutcome outcome, {
  DateTime? previousAt,
}) => NextWeekMark(
  outcome: outcome,
  recipeId: entry.recipeId,
  title: entry.recipeTitle,
  ownerId: 'u1',
  previousAt: previousAt,
);

void main() {
  late _MockRepo repo;
  late _MockNextWeek nextWeek;
  late WeeklyMenuPlan stored;
  final week =
      WeeklyMenuPlan.empty(
            userId: 'u1',
            date: DateTime(2026, 12, 14),
          )
          .copyWith(
            entries: [
              _entry('a', DayOfWeek.mon),
              _entry('b', DayOfWeek.tue),
              _entry('c', DayOfWeek.wed),
            ],
          )
          .nextRevision();

  setUpAll(() {
    registerFallbackValue(_FakeWeek());
    registerFallbackValue(_entry('x', DayOfWeek.mon));
    registerFallbackValue(
      _mark(_entry('x', DayOfWeek.mon), NextWeekMarkOutcome.marked),
    );
    registerFallbackValue(
      const WeekReviewTarget(
        householdId: null,
        ownerId: '',
        weekKey: '',
        storedRevId: null,
      ),
    );
    registerFallbackValue(<WeekReviewPantryTake>[]);
    registerFallbackValue(<WeekReviewCook>[]);
    registerFallbackValue(<WeekReviewUnbump>[]);
    registerFallbackValue(<String>[]);
    registerFallbackValue(DateTime(2026));
    registerFallbackValue((Object e) {});
  });

  WeekReviewService open() {
    final service = WeekReviewService(
      repository: repo,
      currentUserId: () => 'u1',
      weekHouseholdIdFor: (_) async => null,
      pantryHouseholdIdFor: (_) async => null,
      readPantry: (_) async => const [],
      libraryRecipe: (id) =>
          RecipeFactory.build(id: id, title: id, createdBy: 'u1'),
      otherRecipe: (owner, id) async => null,
      enabled: () => true,
      nextWeek: () => nextWeek,
    );
    addTearDown(service.dispose);
    return service;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = _MockRepo();
    nextWeek = _MockNextWeek();
    stored = week;
    when(
      () => repo.readWeekFromServer(
        householdId: any(named: 'householdId'),
        ownerId: any(named: 'ownerId'),
        weekKey: any(named: 'weekKey'),
      ),
    ).thenAnswer((_) async => stored);
    when(
      () => repo.cookEventsBetween(any(), any(), any()),
    ).thenAnswer((_) async => const []);
    when(
      () => repo.settle(
        userId: any(named: 'userId'),
        week: any(named: 'week'),
        auto: any(named: 'auto'),
        pantryHouseholdId: any(named: 'pantryHouseholdId'),
        takes: any(named: 'takes'),
        cooks: any(named: 'cooks'),
        marks: any(named: 'marks'),
        onLateRefusal: any(named: 'onLateRefusal'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.undo(
        userId: any(named: 'userId'),
        week: any(named: 'week'),
        pantryHouseholdId: any(named: 'pantryHouseholdId'),
        takes: any(named: 'takes'),
        eventIds: any(named: 'eventIds'),
        unbumps: any(named: 'unbumps'),
        marks: any(named: 'marks'),
      ),
    ).thenAnswer((_) async {});
    when(() => nextWeek.canMarkEntry(any(), any())).thenReturn(true);
    when(() => nextWeek.markEntry(any(), any())).thenAnswer((i) async {
      final entry = i.positionalArguments[1] as WeeklyMenuPlanEntry;
      return entry.recipeId == 'c'
          ? _mark(entry, NextWeekMarkOutcome.alreadyMarked)
          : _mark(entry, NextWeekMarkOutcome.marked, previousAt: _earlier);
    });
    when(
      () => nextWeek.undo(any()),
    ).thenAnswer((_) async => NextWeekUndo.undone);
  });

  Future<void> at(Future<void> Function() body) =>
      withClock(Clock.fixed(_monday), body);

  Future<WeekReviewCard> cardOf(WeekReviewService service) async =>
      await service.check(sundayDinnerCooked: false) as WeekReviewCard;

  test(
    'only the chosen unticked dinners are asked for',
    () => at(() async {
      final service = open();
      final marks = await service.answer(
        await cardOf(service),
        {'e-a'},
        nextWeekEntryIds: {'e-a', 'e-b'},
      );
      expect(marks.map((m) => m.recipeId), ['b']);
      final asked = verify(
        () => nextWeek.markEntry(any(), captureAny()),
      ).captured.cast<WeeklyMenuPlanEntry>();
      expect(asked.map((e) => e.id), ['e-b']);
    }),
  );

  test(
    'answered as before, nothing is asked for',
    () => at(() async {
      final service = open();
      expect(await service.answer(await cardOf(service), {'e-a'}), isEmpty);
      verifyNever(() => nextWeek.markEntry(any(), any()));
    }),
  );

  test(
    'Ångra after a restart takes back what the answer made, with the date '
    'that stood before, and leaves a heart that was there',
    () => at(() async {
      final service = open();
      await service.answer(
        await cardOf(service),
        const {},
        nextWeekEntryIds: {'e-b', 'e-c'},
      );

      stored = WeeklyMenuPlan(
        id: week.id,
        userId: week.userId,
        weekStartDate: week.weekStartDate,
        entries: week.entries,
        createdAt: week.createdAt,
        updatedAt: week.updatedAt,
        revId: week.revId,
        review: WeekReview.fromFirestore({
          'at': Timestamp.fromDate(_monday),
          'auto': false,
          'undone': false,
        }),
      );
      final later = open();
      await later.undo();
      final undone = verify(
        () => nextWeek.undo(captureAny()),
      ).captured.cast<NextWeekMark>();
      expect(undone.single.recipeId, 'b');
      expect(undone.single.previousAt, _earlier);
      expect(undone.single.created, isTrue);
    }),
  );

  test(
    'a dinner that cannot be asked for is not offered',
    () => at(() async {
      when(() => nextWeek.canMarkEntry(any(), any())).thenReturn(false);
      final service = open();
      final card = await cardOf(service);
      expect(service.canTakeNextWeek(card, card.dinners.first), isFalse);
      await service.answer(card, const {}, nextWeekEntryIds: {'e-a'});
      verifyNever(() => nextWeek.markEntry(any(), any()));
    }),
  );
}
