/// Hushållet del 8: a week's `review` and `cooked` marks survive every way the
/// week is rebuilt and saved. `firestore.rules` (`weekReviewLocked`) refuses a
/// save that drops or changes them, so a path that loses them is a refused
/// save, not a quiet difference.
library;

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/week_review.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

// Microseconds on purpose: a server timestamp has them and a web DateTime
// only milliseconds, so the stored map must be written back as read.
final _at = Timestamp(1766300000, 123456000);

Map<String, dynamic> _storedReview() => {
  'at': _at,
  'auto': true,
  'undone': false,
  'futureKey': 'kept',
};

WeeklyMenuPlan _plan({
  WeekReview? review,
  WeekCookedMarks cooked = WeekCookedMarks.empty,
  String? householdId,
}) => WeeklyMenuPlan(
  id: 'u_2026-W51',
  userId: householdId ?? 'u',
  weekStartDate: DateTime(2026, 12, 14),
  entries: const [],
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
  revId: 'rev1',
  householdId: householdId,
  review: review,
  cooked: cooked,
);

void main() {
  final review = WeekReview.fromFirestore(_storedReview())!;
  final cooked = WeekCookedMarks({
    'e1': _at,
    'e2': Timestamp(1766300001, 5000),
  });

  group('WeekReview.fromFirestore', () {
    test('reads at, auto and undone and keeps the raw map', () {
      expect(review.auto, isTrue);
      expect(review.undone, isFalse);
      expect(review.at.toUtc().millisecondsSinceEpoch, 1766300000123);
      expect(review.stored['futureKey'], 'kept');
      expect(review.stored['at'], _at);
    });

    test('undone is read as true only for a real true', () {
      final undone = WeekReview.fromFirestore({
        'at': _at,
        'auto': false,
        'undone': true,
      });
      final junk = WeekReview.fromFirestore({
        'at': _at,
        'undone': 'yes',
      });

      expect(undone!.undone, isTrue);
      expect(undone.auto, isFalse);
      expect(junk!.undone, isFalse);
    });

    test('anything that is not a map with a readable time is no review', () {
      expect(WeekReview.fromFirestore(null), isNull);
      expect(WeekReview.fromFirestore('x'), isNull);
      expect(WeekReview.fromFirestore({'auto': true}), isNull);
      expect(
        WeekReview.fromFirestore({'at': 'not a time', 'auto': true}),
        isNull,
      );
    });
  });

  group('WeekCookedMarks', () {
    test('answers per entry id and lists the ids', () {
      expect(cooked.isCooked('e1'), isTrue);
      expect(cooked.isCooked('e3'), isFalse);
      expect(cooked.entryIds, {'e1', 'e2'});
      expect(cooked.isEmpty, isFalse);
    });

    test('a missing or malformed field is the empty marks', () {
      expect(WeekCookedMarks.fromFirestore(null).isEmpty, isTrue);
      expect(WeekCookedMarks.fromFirestore([1, 2]).isEmpty, isTrue);
    });
  });

  group('the week carries review and cooked through every rebuild', () {
    final base = _plan(review: review, cooked: cooked, householdId: 'hh1');

    test('copyWith', () {
      final copy = base.copyWith(entries: const []);
      expect(identical(copy.review, review), isTrue);
      expect(copy.cooked.stored, cooked.stored);
    });

    test('nextRevision mints a new revId on top of the old one and keeps '
        'both marks', () {
      final next = base.nextRevision();

      expect(next.revId, isNot('rev1'));
      expect(next.baseRevId, 'rev1');
      expect(identical(next.review, review), isTrue);
      expect(next.cooked.stored, cooked.stored);
    });

    test('withContentOf another week keeps THIS week\'s marks, not the '
        'other\'s', () {
      final other = _plan(householdId: 'hh1');

      final merged = base.withContentOf(other);

      expect(identical(merged.review, review), isTrue);
      expect(merged.cooked.stored, cooked.stored);
    });

    test('withoutEntriesFromToday keeps them', () {
      final trimmed = base.withoutEntriesFromToday(DateTime(2026, 12, 16));
      expect(trimmed.review, isNotNull);
      expect(trimmed.cooked.isEmpty, isFalse);
    });
  });

  group('toFirestore and fromMap', () {
    test('write review and cooked back exactly as read, Timestamp with '
        'microseconds included', () {
      final map = _plan(
        review: review,
        cooked: cooked,
        householdId: 'hh1',
      ).toFirestore();

      expect(map['review'], _storedReview());
      expect((map['review'] as Map)['at'], same(_at));
      expect((map['cooked'] as Map)['e1'], _at);
      expect(((map['cooked'] as Map)['e2'] as Timestamp).nanoseconds, 5000);
    });

    test('a saved and re-read week still has both marks, unchanged', () {
      final map = _plan(
        review: review,
        cooked: cooked,
        householdId: 'hh1',
      ).toFirestore();

      final back = WeeklyMenuPlan.fromMap('u_2026-W51', map);

      expect(back.review!.stored, _storedReview());
      expect(back.review!.auto, isTrue);
      expect(back.cooked.stored, cooked.stored);
    });

    test('an own week carries review too', () {
      final map = _plan(review: review).toFirestore();
      expect(map['review'], _storedReview());
    });

    test('a week without the marks writes neither key, so an old-shape '
        'document does not grow dead fields', () {
      final map = _plan().toFirestore();

      expect(map.containsKey('review'), isFalse);
      expect(map.containsKey('cooked'), isFalse);
    });

    test('a document read without the fields has no review and no marks', () {
      final back = WeeklyMenuPlan.fromMap('x', _plan().toFirestore());

      expect(back.review, isNull);
      expect(back.cooked.isEmpty, isTrue);
    });

    test('an undone review round-trips as undone', () {
      final undone = WeekReview.fromFirestore({
        'at': _at,
        'auto': false,
        'undone': true,
      })!;
      final back = WeeklyMenuPlan.fromMap(
        'x',
        _plan(review: undone).toFirestore(),
      );

      expect(back.review!.undone, isTrue);
      expect(back.review!.stored['undone'], true);
    });
  });
}
