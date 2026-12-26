/// "Hur gick veckan" on Hem (hushållet del 8): what the controller shows
/// from the service's answer, and how it handles the card's cross, the
/// band's Ångra and a write that fails. The service is a mock; its own
/// suite is test/unit/week_review_test.dart.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/next_week_mark.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_week_review_controller.dart';

import '../../../widget/views/hem/week_review_test_data.dart';

class _MockService extends Mock implements WeekReviewService {}

class _MockHem extends Mock implements HemViewModel {}

void main() {
  late _MockService service;
  late StreamController<String> refusals;
  late HemWeekReviewController controller;
  var sundayCooked = false;

  setUpAll(() {
    registerFallbackValue(weekReviewTestCard());
    registerFallbackValue(
      const WeekReviewBand(weekKey: '', canUndo: false, groceriesTaken: true),
    );
  });

  setUp(() {
    service = _MockService();
    refusals = StreamController<String>.broadcast();
    sundayCooked = false;
    when(() => service.lateRefusals).thenAnswer((_) => refusals.stream);
    when(() => service.isEnabled).thenReturn(true);
    when(() => service.hide(any())).thenAnswer((_) async {});
    when(() => service.closeBand(any())).thenAnswer((_) async {});
    controller = HemWeekReviewController(
      service: service,
      sundayDinnerCooked: () => sundayCooked,
    );
  });

  tearDown(() async {
    controller.dispose();
    await refusals.close();
  });

  void checkAnswers(WeekReviewState state) => when(
    () => service.check(sundayDinnerCooked: any(named: 'sundayDinnerCooked')),
  ).thenAnswer((_) async => state);

  test('refresh shows what the service answers and passes the Sunday dinner '
      'flag', () async {
    final card = weekReviewTestCard();
    checkAnswers(card);
    sundayCooked = true;

    await controller.refresh();

    expect(controller.state, same(card));
    verify(() => service.check(sundayDinnerCooked: true)).called(1);
  });

  test('a later refresh wins over an earlier one still running', () async {
    final slow = Completer<WeekReviewState>();
    when(
      () => service.check(sundayDinnerCooked: any(named: 'sundayDinnerCooked')),
    ).thenAnswer((_) => slow.future);
    final first = controller.refresh();

    const band = WeekReviewBand(
      weekKey: '2026-W28',
      canUndo: true,
      groceriesTaken: true,
    );
    checkAnswers(band);
    await controller.refresh();
    slow.complete(weekReviewTestCard());
    await first;

    expect(controller.state, same(band));
  });

  test('the cross hides the card at once, and a check still running does '
      'not bring it back', () async {
    final slow = Completer<WeekReviewState>();
    when(
      () => service.check(sundayDinnerCooked: any(named: 'sundayDinnerCooked')),
    ).thenAnswer((_) => slow.future);
    final pending = controller.refresh();
    final card = weekReviewTestCard();

    await controller.hide(card);
    slow.complete(card);
    await pending;

    expect(controller.state, isA<WeekReviewNone>());
    verify(() => service.hide(card)).called(1);
  });

  test('a late refusal reads again', () async {
    checkAnswers(const WeekReviewNone());
    await controller.refresh();
    final card = weekReviewTestCard(refusedBefore: true);
    checkAnswers(card);

    refusals.add('2026-W28');
    await pumpEventQueue();

    expect(controller.state, same(card));
  });

  group('answer', () {
    test('writes, then reads again', () async {
      final card = weekReviewTestCard();
      when(
        () => service.answer(any(), any()),
      ).thenAnswer((_) async => const []);
      checkAnswers(
        const WeekReviewBand(
          weekKey: '2026-W28',
          canUndo: true,
          groceriesTaken: true,
        ),
      );

      await controller.answer(card, {'a', 'c'});

      verify(() => service.answer(card, {'a', 'c'})).called(1);
      expect(controller.state, isA<WeekReviewBand>());
      expect(controller.failed, isFalse);
      expect(controller.busy, isFalse);
    });

    test('a second answer while the first is written is dropped', () async {
      final gate = Completer<List<NextWeekMark>>();
      when(() => service.answer(any(), any())).thenAnswer((_) => gate.future);
      checkAnswers(const WeekReviewNone());
      final card = weekReviewTestCard();

      final first = controller.answer(card, {'a'});
      await controller.answer(card, {'a'});
      gate.complete(const []);
      await first;

      verify(() => service.answer(any(), any())).called(1);
    });

    test('a failed write keeps the card and says so', () async {
      final card = weekReviewTestCard();
      checkAnswers(card);
      await controller.refresh();
      when(
        () => service.answer(any(), any()),
      ).thenAnswer((_) async => throw Exception('refused'));

      await controller.answer(card, {'a'});

      expect(controller.failed, isTrue);
      expect(controller.state, same(card));
    });
  });

  group('undo', () {
    setUp(() async {
      checkAnswers(
        const WeekReviewBand(
          weekKey: '2026-W28',
          canUndo: true,
          groceriesTaken: true,
        ),
      );
      await controller.refresh();
    });

    test('puts back and takes the band away', () async {
      when(() => service.undo()).thenAnswer((_) async {});

      expect(await controller.undo(), isTrue);
      expect(controller.state, isA<WeekReviewNone>());
    });

    test('before the settling reached the server it keeps the band and asks '
        'to try again later', () async {
      when(() => service.undo()).thenThrow(StateError('not yet'));

      expect(await controller.undo(), isFalse);
      expect(controller.retryLater, isTrue);
      expect(controller.failed, isFalse);
      expect(controller.state, isA<WeekReviewBand>());
    });

    test('any other failure keeps the band and says so', () async {
      when(() => service.undo()).thenAnswer((_) async => throw Exception('x'));

      expect(await controller.undo(), isFalse);
      expect(controller.failed, isTrue);
      expect(controller.retryLater, isFalse);
      expect(controller.state, isA<WeekReviewBand>());
    });
  });

  test('closing the band takes it away on this phone', () async {
    const band = WeekReviewBand(
      weekKey: '2026-W28',
      canUndo: false,
      groceriesTaken: true,
    );
    checkAnswers(band);
    await controller.refresh();

    await controller.closeBand(band);

    expect(controller.state, isA<WeekReviewNone>());
    verify(() => service.closeBand(band)).called(1);
  });

  test('without the service nothing is read or shown', () async {
    final none = HemWeekReviewController(
      service: null,
      sundayDinnerCooked: () => false,
    );
    await none.refresh();
    expect(none.enabled, isFalse);
    expect(none.state, isA<WeekReviewNone>());
    none.dispose();
  });

  group('hemSundayDinnerCooked', () {
    // Sunday 12 July 2026, evening.
    final sunday = DateTime(2026, 7, 12, 20);

    HemViewModel hemWith({
      DayOfWeek day = DayOfWeek.sun,
      bool tonight = true,
      DateTime? cookedAt,
    }) {
      final hem = _MockHem();
      when(() => hem.hero).thenReturn(
        HemHero(
          entry: WeeklyMenuPlanEntry(
            id: 'e',
            day: day,
            slot: MealSlot.middag,
            recipeId: 'r',
            recipeTitle: 'Soppa',
          ),
          isTonight: tonight,
          recipe: Recipe.personal(
            title: 'Soppa',
            description: '',
            ingredients: const ['vatten'],
            instructions: const ['koka'],
            mealType: 'Middag',
            createdBy: 'u',
          ).copyWith(lastCookedAt: cookedAt),
        ),
      );
      return hem;
    }

    bool at(DateTime now, HemViewModel hem) =>
        withClock(Clock.fixed(now), () => hemSundayDinnerCooked(hem));

    test('true when tonight\'s Sunday dinner was cooked today', () {
      expect(at(sunday, hemWith(cookedAt: DateTime(2026, 7, 12, 18))), isTrue);
    });

    test('false when it was cooked on another day', () {
      expect(at(sunday, hemWith(cookedAt: DateTime(2026, 7, 5, 18))), isFalse);
    });

    test('false when it is not cooked', () {
      expect(at(sunday, hemWith()), isFalse);
    });

    test('false on another weekday', () {
      expect(
        at(
          DateTime(2026, 7, 11, 20),
          hemWith(day: DayOfWeek.sat, cookedAt: DateTime(2026, 7, 11, 18)),
        ),
        isFalse,
      );
    });

    test('false when the hero is not tonight\'s dinner', () {
      expect(
        at(sunday, hemWith(tonight: false, cookedAt: DateTime(2026, 7, 12))),
        isFalse,
      );
    });
  });
}
