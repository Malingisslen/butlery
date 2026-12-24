/// Tests for [RecipeCookingService] — verifies atomic cook-event wiring and
/// per-session dedup.
///
/// Two behavioural contracts under test:
/// 1. A single `markAsCooked` call drives exactly one atomic write through
///    the repository ([CookEventRepository.logCookEvent] — event doc +
///    cookCount bump in one batch, BUT-838).
/// 2. Rapid same-day double-tap on the same recipe counts once; a second
///    call on a different day (simulated via package:clock) counts again.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';

class _MockCookEventRepository extends Mock implements CookEventRepository {}

class _FakeDateTime extends Fake implements DateTime {}

var _eventSeq = 0;

/// What the real repository returns on commit: a receipt for the call.
Future<CookEventReceipt?> _logged(Invocation inv) async => CookEventReceipt(
  eventId: 'ev-${++_eventSeq}',
  recipeId: inv.positionalArguments[0] as String,
  cookedAt: inv.positionalArguments[1] as DateTime,
);

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeDateTime());
  });

  group('RecipeCookingService.markAsCooked', () {
    late _MockCookEventRepository repo;
    late RecipeCookingService service;

    setUp(() {
      repo = _MockCookEventRepository();
      service = RecipeCookingService(cookEventRepository: repo);
    });

    test('single call writes once via logCookEvent', () async {
      when(() => repo.logCookEvent(any(), any())).thenAnswer(_logged);

      await withClock(Clock.fixed(DateTime(2026, 4, 18, 18, 30)), () async {
        final ok = await service.markAsCooked('r1');
        expect(ok, isNotNull);
      });

      verify(() => repo.logCookEvent('r1', any())).called(1);
    });

    test('rapid same-day double call only logs once', () async {
      when(() => repo.logCookEvent(any(), any())).thenAnswer(_logged);

      await withClock(Clock.fixed(DateTime(2026, 4, 18, 18, 30)), () async {
        final first = await service.markAsCooked('r1');
        final second = await service.markAsCooked('r1');
        expect(first, isNotNull, reason: 'first tap should commit');
        expect(
          second,
          isNull,
          reason: 'second same-day tap must be swallowed by session guard',
        );
      });

      verify(() => repo.logCookEvent('r1', any())).called(1);
    });

    test(
      'different recipes on the same day each count independently',
      () async {
        when(
          () => repo.logCookEvent(any(), any()),
        ).thenAnswer(_logged);

        await withClock(Clock.fixed(DateTime(2026, 4, 18, 19, 00)), () async {
          await service.markAsCooked('r1');
          await service.markAsCooked('r2');
        });

        verify(() => repo.logCookEvent('r1', any())).called(1);
        verify(() => repo.logCookEvent('r2', any())).called(1);
      },
    );

    test('next-day call after same-recipe counts again', () async {
      when(() => repo.logCookEvent(any(), any())).thenAnswer(_logged);

      await withClock(Clock.fixed(DateTime(2026, 4, 18, 23, 59)), () async {
        final dayOne = await service.markAsCooked('r1');
        expect(dayOne, isNotNull);
      });
      await withClock(Clock.fixed(DateTime(2026, 4, 19, 7, 00)), () async {
        final dayTwo = await service.markAsCooked('r1');
        expect(
          dayTwo,
          isNotNull,
          reason:
              'session guard is day-bucketed so cooking the same recipe '
              'the next day must be counted',
        );
      });

      verify(() => repo.logCookEvent('r1', any())).called(2);
    });

    test(
      'empty recipeId short-circuits without touching the repository',
      () async {
        final ok = await service.markAsCooked('');
        expect(ok, isNull);
        verifyNever(() => repo.logCookEvent(any(), any()));
      },
    );

    test(
      'repository failure bubbles up and does NOT poison the guard',
      () async {
        when(
          () => repo.logCookEvent(any(), any()),
        ).thenAnswer((_) async => null);

        await withClock(Clock.fixed(DateTime(2026, 4, 18, 10, 00)), () async {
          final firstAttempt = await service.markAsCooked('r1');
          expect(firstAttempt, isNull);

          when(
            () => repo.logCookEvent(any(), any()),
          ).thenAnswer(_logged);

          final retry = await service.markAsCooked('r1');
          expect(
            retry,
            isNotNull,
            reason:
                'a failed write must NOT mark the recipe as counted — '
                'the user needs to be able to retry',
          );
        });

        verify(() => repo.logCookEvent('r1', any())).called(2);
      },
    );

    test('passes a DateTime close to clock.now() to the repository', () async {
      DateTime? captured;
      when(() => repo.logCookEvent(any(), any())).thenAnswer((inv) async {
        captured = inv.positionalArguments[1] as DateTime;
        return _logged(inv);
      });

      final fixed = DateTime(2026, 4, 18, 12, 34, 56);
      await withClock(Clock.fixed(fixed), () async {
        await service.markAsCooked('r1');
      });

      expect(captured, equals(fixed));
    });

    test('threads attendeeMemberIds through to logCookEvent', () async {
      List<String>? captured;
      when(
        () => repo.logCookEvent(
          any(),
          any(),
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
        ),
      ).thenAnswer((inv) async {
        captured = inv.namedArguments[#attendeeMemberIds] as List<String>;
        return _logged(inv);
      });

      await withClock(Clock.fixed(DateTime(2026, 4, 20, 18)), () async {
        await service.markAsCooked(
          'r1',
          attendeeMemberIds: const ['liam', 'u1'],
        );
      });

      expect(captured, ['liam', 'u1']);
    });

    test('tells the repository when the recipe is another member\'s', () async {
      when(
        () => repo.logCookEvent(any(), any(), ownsRecipe: false),
      ).thenAnswer(_logged);

      expect(await service.markAsCooked('r1', ownsRecipe: false), isNotNull);

      verify(
        () => repo.logCookEvent('r1', any(), ownsRecipe: false),
      ).called(1);
    });

    test(
      'session guard suppresses a same-day repeat even when attendees differ',
      () async {
        when(
          () => repo.logCookEvent(
            any(),
            any(),
            attendeeMemberIds: any(named: 'attendeeMemberIds'),
          ),
        ).thenAnswer(_logged);

        await withClock(Clock.fixed(DateTime(2026, 4, 21, 18)), () async {
          final first = await service.markAsCooked(
            'r1',
            attendeeMemberIds: const ['liam'],
          );
          final second = await service.markAsCooked(
            'r1',
            attendeeMemberIds: const ['emma'],
          );
          expect(first, isNotNull);
          // Dedup key is recipe|day, NOT attendee-aware — a different attendee
          // set on the same recipe/day must still be one write, or rapid taps
          // would double-count.
          expect(second, isNull);
        });

        verify(
          () => repo.logCookEvent(
            'r1',
            any(),
            attendeeMemberIds: any(named: 'attendeeMemberIds'),
          ),
        ).called(1);
      },
    );
  });

  group('RecipeCookingService.saveCookDetails', () {
    late _MockCookEventRepository repo;
    late RecipeCookingService service;

    setUp(() {
      repo = _MockCookEventRepository();
      service = RecipeCookingService(cookEventRepository: repo);
    });

    test('names the recipe the stars also go on', () async {
      when(() => repo.lastLoggedEventId).thenReturn('ev-stars');
      when(
        () => repo.updateCookEventDetails(
          any(),
          rating: any(named: 'rating'),
          note: any(named: 'note'),
          snapId: any(named: 'snapId'),
          ownRecipeId: any(named: 'ownRecipeId'),
        ),
      ).thenAnswer((_) async => true);

      await service.saveCookDetails(rating: 2, ownRecipeId: 'r1');
      await service.saveCookDetails(rating: 3);

      verifyInOrder([
        () => repo.updateCookEventDetails(
          'ev-stars',
          rating: 2,
          ownRecipeId: 'r1',
        ),
        () => repo.updateCookEventDetails('ev-stars', rating: 3),
      ]);
    });

    test('writes onto the event the repository last logged', () async {
      when(() => repo.logCookEvent(any(), any())).thenAnswer(_logged);
      when(() => repo.lastLoggedEventId).thenReturn('evt-9');
      when(
        () => repo.updateCookEventDetails(
          any(),
          rating: any(named: 'rating'),
          note: any(named: 'note'),
          snapId: any(named: 'snapId'),
          ownRecipeId: any(named: 'ownRecipeId'),
        ),
      ).thenAnswer((_) async => true);

      await service.markAsCooked('r1');
      final ok = await service.saveCookDetails(rating: 4, note: 'mer lime');

      expect(ok, isTrue);
      verify(
        () => repo.updateCookEventDetails(
          'evt-9',
          rating: 4,
          note: 'mer lime',
          snapId: null,
        ),
      ).called(1);
    });

    test('writes nothing when no event id is known', () async {
      when(() => repo.lastLoggedEventId).thenReturn(null);

      final ok = await service.saveCookDetails(rating: 5);

      expect(ok, isFalse);
      verifyNever(
        () => repo.updateCookEventDetails(
          any(),
          rating: any(named: 'rating'),
          note: any(named: 'note'),
          snapId: any(named: 'snapId'),
          ownRecipeId: any(named: 'ownRecipeId'),
        ),
      );
    });
  });

  group('RecipeCookingService.undoCooked', () {
    late _MockCookEventRepository repo;
    late RecipeCookingService service;
    final day = DateTime(2026, 12, 9, 18);
    final yesterday = DateTime(2026, 12, 8, 19);

    setUp(() {
      repo = _MockCookEventRepository();
      service = RecipeCookingService(cookEventRepository: repo);
      when(() => repo.logCookEvent(any(), any())).thenAnswer(_logged);
    });

    void undoAnswers(CookUndoOutcome outcome) {
      when(
        () => repo.undoCookEvent(
          any(),
          any(),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ),
      ).thenAnswer((_) async => outcome);
    }

    test(
      'the token carries the event id and the time before the cook',
      () async {
        final token = await withClock(
          Clock.fixed(day),
          () => service.markAsCooked(
            'r1',
            previousLastCookedAt: yesterday,
          ),
        );

        expect(token!.recipeId, 'r1');
        expect(token.cookedAt, day);
        expect(token.eventId, startsWith('ev-'));
        expect(token.previousLastCookedAt, yesterday);
      },
    );

    test(
      'undo passes the explicit ids and the previous time to the repository',
      () async {
        undoAnswers(CookUndoOutcome.undone);
        final token = await withClock(
          Clock.fixed(day),
          () => service.markAsCooked('r1', previousLastCookedAt: yesterday),
        );

        final outcome = await service.undoCooked(token!);

        expect(outcome, CookUndoOutcome.undone);
        verify(
          () => repo.undoCookEvent(
            token.eventId,
            'r1',
            previousLastCookedAt: yesterday,
          ),
        ).called(1);
      },
    );

    test('a successful undo reopens the day for that recipe', () async {
      undoAnswers(CookUndoOutcome.undone);
      await withClock(Clock.fixed(day), () async {
        final token = await service.markAsCooked('r1');
        // Premise: the guard is set.
        expect(await service.markAsCooked('r1'), isNull);

        await service.undoCooked(token!);

        expect(await service.markAsCooked('r1'), isNotNull);
      });
      verify(() => repo.logCookEvent('r1', any())).called(2);
    });

    test('an event already gone also reopens the day', () async {
      undoAnswers(CookUndoOutcome.alreadyGone);
      await withClock(Clock.fixed(day), () async {
        final token = await service.markAsCooked('r1');
        await service.undoCooked(token!);
        expect(await service.markAsCooked('r1'), isNotNull);
      });
    });

    test('a failed undo keeps the day guard', () async {
      undoAnswers(CookUndoOutcome.failed);
      await withClock(Clock.fixed(day), () async {
        final token = await service.markAsCooked('r1');
        expect(await service.undoCooked(token!), CookUndoOutcome.failed);
        expect(await service.markAsCooked('r1'), isNull);
      });
      verify(() => repo.logCookEvent('r1', any())).called(1);
    });

    test('undo of a token for another event leaves this day guard', () async {
      undoAnswers(CookUndoOutcome.undone);
      await withClock(Clock.fixed(day), () async {
        final real = await service.markAsCooked('r1');
        final other = CookUndoToken(
          eventId: 'not-${real!.eventId}',
          recipeId: 'r1',
          cookedAt: day,
        );

        await service.undoCooked(other);

        expect(await service.markAsCooked('r1'), isNull);
      });
    });

    test('a failed log leaves no guard and no token to undo', () async {
      when(() => repo.logCookEvent(any(), any())).thenAnswer((_) async => null);
      await withClock(Clock.fixed(day), () async {
        expect(await service.markAsCooked('r1'), isNull);
        when(() => repo.logCookEvent(any(), any())).thenAnswer(_logged);
        expect(await service.markAsCooked('r1'), isNotNull);
      });
      verifyNever(
        () => repo.undoCookEvent(
          any(),
          any(),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ),
      );
    });
  });
}
