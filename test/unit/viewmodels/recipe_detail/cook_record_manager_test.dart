/// Tests for [CookRecordManager]: the recipe the detail screen shows after
/// Klart and after Ångra, the token it keeps between them, and the echo
/// guard that stops a stream snapshot landing mid-write from being counted
/// on top of the local update.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/viewmodels/recipe_detail/cook_record_manager.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _MockWeekReview extends Mock implements WeekReviewService {}

class _MockFeed extends Mock implements ActivityFeedService {}

void main() {
  final yesterday = DateTime(2026, 12, 8, 19);
  final cookedAt = DateTime(2026, 12, 9, 18, 30);

  late MockRecipeCookingService service;
  late CookRecordManager manager;
  late Recipe shown;

  Recipe recipe({int? cookCount = 2, DateTime? lastCookedAt}) =>
      Recipe.personal(
        title: 'Köttbullar',
        description: '',
        ingredients: const ['köttfärs'],
        instructions: const ['stek'],
        mealType: 'Middag',
        createdBy: 'user-alice',
      ).copyWith(cookCount: cookCount, lastCookedAt: lastCookedAt);

  void markAnswers(Future<CookUndoToken?> Function() answer) {
    when(
      () => service.markAsCooked(
        any(),
        attendeeMemberIds: any(named: 'attendeeMemberIds'),
        previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ownsRecipe: any(named: 'ownsRecipe'),
      ),
    ).thenAnswer((_) => answer());
  }

  CookUndoToken tokenFor(Recipe before) => cookUndoTokenForTest(
    recipeId: before.id,
    cookedAt: cookedAt,
    previousLastCookedAt: before.lastCookedAt,
  );

  setUpAll(() {
    registerFallbackValue(cookUndoTokenForTest());
    registerFallbackValue(recipe());
    registerFallbackValue(cookedAt);
  });

  setUp(() {
    service = MockRecipeCookingService();
    manager = CookRecordManager(service);
    shown = recipe(lastCookedAt: yesterday);
  });

  Future<void> cook() async {
    final before = shown;
    markAnswers(() async => tokenFor(before));
    shown = (await manager.markAsCooked(() => shown))!;
  }

  group('markAsCooked', () {
    test('shows one more cook at the time the record was written, and '
        'passes the time before it to the service', () async {
      final before = shown;
      await cook();

      expect(shown.core.cookCount, 3);
      expect(shown.lastCookedAt, cookedAt);
      expect(manager.undoToken?.recipeId, before.id);
      verify(
        () => service.markAsCooked(
          before.id,
          attendeeMemberIds: const <String>[],
          previousLastCookedAt: yesterday,
        ),
      ).called(1);
    });

    test('a legacy recipe without a count shows 1', () async {
      shown = recipe(cookCount: null);
      await cook();
      expect(shown.core.cookCount, 1);
    });

    test(
      'does not count again when the echo landed during the write',
      () async {
        final before = shown;
        final echo = before.copyWith(cookCount: 3, lastCookedAt: cookedAt);
        markAnswers(() async {
          shown = echo;
          return tokenFor(before);
        });

        final result = await manager.markAsCooked(() => shown);

        expect(result!.core.cookCount, 3);
      },
    );

    test('nothing recorded leaves no token', () async {
      markAnswers(() async => null);

      expect(await manager.markAsCooked(() => shown), isNull);
      expect(manager.undoToken, isNull);
    });
  });

  group('undo', () {
    void undoAnswers(Future<CookUndoOutcome> Function() answer) {
      when(() => service.undoCooked(any())).thenAnswer((_) => answer());
    }

    test(
      'restores the count and the previous time, and spends the token',
      () async {
        await cook();
        final token = manager.undoToken!;
        undoAnswers(() async => CookUndoOutcome.undone);

        final restored = await manager.undo(() => shown);

        expect(restored!.core.cookCount, 2);
        expect(restored.lastCookedAt, yesterday);
        expect(manager.undoToken, isNull);
        verify(() => service.undoCooked(token)).called(1);
      },
    );

    test('restores no time to a recipe that had none', () async {
      shown = recipe(cookCount: 0);
      await cook();
      undoAnswers(() async => CookUndoOutcome.undone);

      final restored = await manager.undo(() => shown);

      expect(restored!.core.cookCount, 0);
      expect(restored.lastCookedAt, isNull);
    });

    test(
      'does not lower again when the echo of the undo landed first',
      () async {
        await cook();
        final echo = shown.copyWith(cookCount: 2, lastCookedAt: yesterday);
        undoAnswers(() async {
          shown = echo;
          return CookUndoOutcome.undone;
        });

        final restored = await manager.undo(() => shown);

        expect(restored!.core.cookCount, 2);
      },
    );

    test('keeps a later cook time it did not write', () async {
      await cook();
      final later = cookedAt.add(const Duration(hours: 1));
      shown = shown.copyWith(lastCookedAt: later);
      undoAnswers(() async => CookUndoOutcome.undone);

      final restored = await manager.undo(() => shown);

      expect(restored!.core.cookCount, 2);
      expect(restored.lastCookedAt, later);
    });

    test(
      'an event already gone changes nothing shown but spends the token',
      () async {
        await cook();
        undoAnswers(() async => CookUndoOutcome.alreadyGone);

        final restored = await manager.undo(() => shown);

        expect(restored!.core.cookCount, 3);
        expect(manager.undoToken, isNull);
      },
    );

    test(
      'a failed undo returns null and keeps the token for a retry',
      () async {
        await cook();
        undoAnswers(() async => CookUndoOutcome.failed);

        expect(await manager.undo(() => shown), isNull);
        expect(manager.undoToken, isNotNull);
      },
    );

    test('without a recorded cook nothing is sent', () async {
      expect(await manager.undo(() => shown), isNull);
      verifyNever(() => service.undoCooked(any()));
    });
  });

  group('household week mark (Lagat idag, P4)', () {
    late _MockWeekReview weekReview;
    const ref = WeekCookedMarkRef('hh1', '2026-W50', 'd1');

    setUp(() {
      weekReview = _MockWeekReview();
      manager = CookRecordManager(service, weekReview: weekReview);
      registerFallbackValue(ref);
      when(() => weekReview.unmarkCooked(any())).thenAnswer((_) async {});
    });

    test('Klart marks the dish cooked and Ångra takes the mark off', () async {
      when(() => weekReview.markCooked(any())).thenAnswer((_) async => ref);
      final id = shown.id;
      await cook();
      verify(() => weekReview.markCooked(id)).called(1);

      when(
        () => service.undoCooked(any()),
      ).thenAnswer((_) async => CookUndoOutcome.undone);
      await manager.undo(() => shown);
      await pumpEventQueue();
      verify(() => weekReview.unmarkCooked(ref)).called(1);
    });

    test('a failed Ångra keeps the mark, as the cook stands', () async {
      when(() => weekReview.markCooked(any())).thenAnswer((_) async => ref);
      await cook();
      when(
        () => service.undoCooked(any()),
      ).thenAnswer((_) async => CookUndoOutcome.failed);
      expect(await manager.undo(() => shown), isNull);
      await pumpEventQueue();
      verifyNever(() => weekReview.unmarkCooked(any()));
    });

    test('a Klart that recorded nothing marks nothing', () async {
      markAnswers(() async => null);
      expect(await manager.markAsCooked(() => shown), isNull);
      verifyNever(() => weekReview.markCooked(any()));
    });

    test('no mark written leaves nothing to take off', () async {
      when(() => weekReview.markCooked(any())).thenAnswer((_) async => null);
      await cook();
      when(
        () => service.undoCooked(any()),
      ).thenAnswer((_) async => CookUndoOutcome.undone);
      await manager.undo(() => shown);
      await pumpEventQueue();
      verifyNever(() => weekReview.unmarkCooked(any()));
    });
  });

  group("the friends' feed (BUT-2647)", () {
    late _MockFeed feed;
    late DateTime? shownAt;

    setUp(() {
      feed = _MockFeed();
      shownAt = null;
      manager = CookRecordManager(service, feed: feed);
      shown = recipe();
      when(
        () => feed.emitCooked(any(), cookedAt: any(named: 'cookedAt')),
      ).thenAnswer((inv) async {
        shownAt = inv.namedArguments[#cookedAt] as DateTime;
        return true;
      });
      when(
        () => feed.retractCooked(any(), cookedAt: any(named: 'cookedAt')),
      ).thenAnswer((_) async {});
    });

    void verifyShown(int times) => times == 0
        ? verifyNever(
            () => feed.emitCooked(any(), cookedAt: any(named: 'cookedAt')),
          )
        : verify(
            () => feed.emitCooked(any(), cookedAt: any(named: 'cookedAt')),
          ).called(times);

    void verifyTakenBack(int times) => times == 0
        ? verifyNever(
            () => feed.retractCooked(any(), cookedAt: any(named: 'cookedAt')),
          )
        : verify(
            () => feed.retractCooked(shown.id, cookedAt: shownAt!),
          ).called(times);

    test('a cook of another household member\'s recipe makes no row, and only '
        'the event is asked for', () async {
      markAnswers(() async => tokenFor(shown));

      final after = await manager.markAsCooked(() => shown, ownsRecipe: false);

      expect(after, isNotNull);
      verifyShown(0);
      verify(
        () => service.markAsCooked(
          shown.id,
          previousLastCookedAt: shown.lastCookedAt,
          ownsRecipe: false,
        ),
      ).called(1);
    });

    test('a recorded cook is shown once, and Ångra takes back that row', () {
      fakeAsync((async) {
        markAnswers(() async => tokenFor(shown));
        when(
          () => service.undoCooked(any()),
        ).thenAnswer((_) async => CookUndoOutcome.undone);

        unawaited(manager.markAsCooked(() => shown));
        async.elapse(const Duration(seconds: 10));
        verifyShown(1);

        unawaited(manager.undo(() => shown));
        async.elapse(const Duration(seconds: 10));
        verifyTakenBack(1);
      });
    });

    test('a feed that fails costs neither the cook nor its Ångra', () async {
      when(
        () => feed.emitCooked(any(), cookedAt: any(named: 'cookedAt')),
      ).thenThrow(StateError('feed down'));
      when(
        () => feed.retractCooked(any(), cookedAt: any(named: 'cookedAt')),
      ).thenThrow(StateError('feed down'));
      markAnswers(() async => tokenFor(shown));
      when(
        () => service.undoCooked(any()),
      ).thenAnswer((_) async => CookUndoOutcome.undone);

      expect(await manager.markAsCooked(() => shown), isNotNull);
      expect(await manager.undo(() => shown), isNotNull);
    });

    test('a cook that was not recorded is not shown', () async {
      markAnswers(() async => null);
      await manager.markAsCooked(() => shown);
      verifyShown(0);
      verifyTakenBack(0);
    });

    test('without a connection the row is queued beside the cook, once', () {
      fakeAsync((async) {
        final server = Completer<CookUndoToken?>();
        markAnswers(() => server.future);

        unawaited(manager.markAsCooked(() => shown));
        async.elapse(const Duration(seconds: 1));
        verifyShown(0);
        async.elapse(const Duration(seconds: 2));
        verifyShown(1);

        server.complete(tokenFor(shown));
        async.flushMicrotasks();
        verifyShown(0);
        verifyTakenBack(0);
      });
    });

    test('a queued cook the server refuses takes its row back', () {
      fakeAsync((async) {
        final server = Completer<CookUndoToken?>();
        markAnswers(() => server.future);
        unawaited(manager.markAsCooked(() => shown));
        async.elapse(const Duration(seconds: 3));

        server.complete(null);
        async.flushMicrotasks();
        verifyTakenBack(1);
      });
    });

    test('an Ångra without a connection queues the removal beside it', () {
      fakeAsync((async) {
        markAnswers(() async => tokenFor(shown));
        unawaited(manager.markAsCooked(() => shown));
        async.flushMicrotasks();

        final server = Completer<CookUndoOutcome>();
        when(() => service.undoCooked(any())).thenAnswer((_) => server.future);
        unawaited(manager.undo(() => shown));
        async.elapse(const Duration(seconds: 3));
        verifyTakenBack(1);

        server.complete(CookUndoOutcome.undone);
        async.flushMicrotasks();
        verifyTakenBack(0);
      });
    });

    test('an Ångra that failed keeps the row, as the cook stands', () async {
      markAnswers(() async => tokenFor(shown));
      await manager.markAsCooked(() => shown);
      when(
        () => service.undoCooked(any()),
      ).thenAnswer((_) async => CookUndoOutcome.failed);
      await manager.undo(() => shown);
      verifyTakenBack(0);
    });

    test(
      'an Ångra leaves the row a photo made before the cook was marked',
      () async {
        when(
          () => feed.emitCooked(any(), cookedAt: any(named: 'cookedAt')),
        ).thenAnswer((_) async => false);
        markAnswers(() async => tokenFor(shown));
        await manager.markAsCooked(() => shown);
        await pumpEventQueue();
        when(
          () => service.undoCooked(any()),
        ).thenAnswer((_) async => CookUndoOutcome.undone);
        await manager.undo(() => shown);
        verifyTakenBack(0);
      },
    );
  });
}
