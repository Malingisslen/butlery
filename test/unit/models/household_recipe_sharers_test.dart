/// BUT-2561 del 3b: `recipeSharerIds` is written only by the server callable;
/// the client reads it and must never send it back (`firestore.rules` would
/// refuse the whole household save).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household.dart';

Map<String, dynamic> _doc({Object? sharers}) => {
  'name': 'Vi',
  'members': [
    {
      'userId': 'me',
      'permission': 'admin',
      'addedAt': DateTime(2026).toIso8601String(),
    },
  ],
  'createdBy': 'me',
  'createdAt': DateTime(2026).toIso8601String(),
  'updatedAt': DateTime(2026).toIso8601String(),
  'recipeSharerIds': ?sharers,
};

void main() {
  test('fromMap reads recipeSharerIds, and an absent field reads as none', () {
    expect(
      Household.fromMap('h', _doc(sharers: ['me', 'anna'])).recipeSharerIds,
      ['me', 'anna'],
    );
    expect(Household.fromMap('h', _doc()).recipeSharerIds, isEmpty);
  });

  test('toFirestore never writes recipeSharerIds', () {
    final h = Household.fromMap('h', _doc(sharers: ['me']));
    expect(h.recipeSharerIds, ['me'], reason: 'premise: the field is set');
    expect(h.toFirestore().containsKey('recipeSharerIds'), isFalse);
  });

  test('copyWith keeps recipeSharerIds', () {
    final h = Household.fromMap('h', _doc(sharers: ['me', 'anna']));
    expect(h.copyWith(name: 'Nytt').recipeSharerIds, ['me', 'anna']);
  });
}
