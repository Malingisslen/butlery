/// Hushållet del 6b: a dish wish read back from Firestore, its heart count,
/// the 28-day limit and the order the wishes page and the placement share.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household_dish_wish.dart';

HouseholdDishWish _wish(
  String id, {
  List<String> votes = const [],
  List<String> kids = const [],
  DateTime? createdAt,
}) => HouseholdDishWish(
  id: id,
  recipeId: 'r-$id',
  recipeOwnerId: 'owner',
  recipeTitle: 'Rätt $id',
  votedInBy: votes,
  forProfileIds: kids,
  createdAt: createdAt,
);

void main() {
  group('fromMap', () {
    test('reads every field the rules allow', () {
      final wish = HouseholdDishWish.fromMap('alice_r1', {
        'recipeId': 'r1',
        'recipeOwnerId': 'alice',
        'recipeTitle': 'Lasagne',
        'proposedBy': 'bob',
        'votedInBy': ['bob', 'alice'],
        'forProfileIds': ['kid1'],
        'contributorUserIds': ['bob', 'alice'],
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
        'updatedAt': Timestamp.fromDate(DateTime(2026, 12, 2)),
      });
      expect(wish.id, 'alice_r1');
      expect(wish.recipeId, 'r1');
      expect(wish.recipeOwnerId, 'alice');
      expect(wish.recipeTitle, 'Lasagne');
      expect(wish.proposedBy, 'bob');
      expect(wish.votedInBy, ['bob', 'alice']);
      expect(wish.forProfileIds, ['kid1']);
      expect(wish.contributorUserIds, ['bob', 'alice']);
      expect(wish.createdAt, DateTime(2026, 12, 1));
      expect(wish.updatedAt, DateTime(2026, 12, 2));
    });

    test('a wish whose proposer was erased reads with no proposer', () {
      final wish = HouseholdDishWish.fromMap('alice_r1', {
        'recipeId': 'r1',
        'recipeOwnerId': 'alice',
        'recipeTitle': 'Lasagne',
        'proposedBy': null,
        'votedInBy': ['carol'],
        'forProfileIds': <String>[],
      });
      expect(wish.proposedBy, isNull);
      expect(wish.contributorUserIds, isEmpty);
      expect(wish.createdAt, isNull);
    });
  });

  test('idFor is the owner and the recipe joined by an underscore', () {
    expect(HouseholdDishWish.idFor('alice', 'r1'), 'alice_r1');
  });

  test('heartCount counts account hearts and children', () {
    expect(_wish('a', votes: ['u1', 'u2'], kids: ['k1']).heartCount, 3);
    expect(_wish('b').heartCount, 0);
  });

  group('isFresh', () {
    final now = DateTime(2026, 12, 29, 12);

    test('a wish exactly 28 days old is still shown', () {
      expect(
        _wish('a', createdAt: now.subtract(const Duration(days: 28))).isFresh(
          now,
        ),
        isTrue,
      );
    });

    test('a wish older than 28 days is not', () {
      expect(
        _wish(
          'a',
          createdAt: now.subtract(const Duration(days: 28, seconds: 1)),
        ).isFresh(now),
        isFalse,
      );
    });

    test('a wish whose server time is still pending counts as new', () {
      expect(_wish('a').isFresh(now), isTrue);
    });
  });

  test('ordered puts most hearts first, then the oldest, then the newest '
      'pending one', () {
    final ordered = HouseholdDishWish.ordered([
      _wish('new', votes: ['u1'], createdAt: DateTime(2026, 12, 10)),
      _wish('pending', votes: ['u1']),
      _wish('many', votes: ['u1'], kids: ['k1', 'k2']),
      _wish('old', votes: ['u2'], createdAt: DateTime(2026, 12, 1)),
    ]);
    expect(ordered.map((w) => w.id), ['many', 'old', 'new', 'pending']);
  });
}
