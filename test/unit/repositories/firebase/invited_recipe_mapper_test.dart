/// The reading copy as a [Recipe]: the owner's content, this user's own part
/// laid over it, and nothing of the invitation in anything stored from it.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/invited_recipe_mapper.dart';

final _cooked = DateTime.utc(2026, 12, 20, 18);

Map<String, dynamic> _copy({
  Map<String, dynamic> core = const {},
  Object? mine = const {
    'isFavorite': true,
    'personalTagIds': ['t1'],
    'personalTags': [
      {
        'tagId': 't1',
        'name': 'Fredag',
        'sources': ['manual'],
      },
    ],
    'cookCount': 3,
  },
}) => {
  'ownerId': 'anna',
  'recipeId': 'r1',
  'ownerDisplayName': 'Anna',
  'state': 'active',
  'acceptedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 1)),
  'core': {
    'title': 'Lasagne',
    'ingredients': ['1 ägg'],
    'instructions': ['Blanda'],
    ...core,
  },
  'mine': mine,
};

void main() {
  test("the owner's content with this user's own part over it", () {
    final recipe = invitedRecipeFrom('anna_r1', _copy())!;

    expect(recipe.id, 'r1');
    expect(recipe.title, 'Lasagne');
    expect(recipe.isPersonal, isTrue);
    expect(recipe.isFavorite, isTrue);
    expect(recipe.cookCount, 3);
    expect(recipe.core.personalTagIds, ['t1']);
    expect(recipe.core.personalTags!.single.name, 'Fredag');
    expect(recipe.invitation!.copyId, 'anna_r1');
    expect(recipe.invitation!.ownerId, 'anna');
    expect(recipe.invitation!.ownerDisplayName, 'Anna');
  });

  test("this user's own last cooked date is read back", () {
    final recipe = invitedRecipeFrom(
      'anna_r1',
      _copy(mine: {'lastCookedAt': Timestamp.fromDate(_cooked)}),
    )!;

    expect(recipe.lastCookedAt!.toUtc(), _cooked);
  });

  test('what core says under the same names never shows as this user\'s', () {
    final core = {
      'isFavorite': true,
      'personalTagIds': ['x'],
      'personalTags': [
        {'tagId': 'x', 'name': 'Annas'},
      ],
      'cookCount': 9,
      'lastCookedAt': Timestamp.fromDate(_cooked),
    };
    for (final mine in [null, const <String, dynamic>{}, 'trasig']) {
      final recipe = invitedRecipeFrom(
        'anna_r1',
        _copy(core: core, mine: mine),
      )!;
      expect(recipe.isFavorite, isFalse);
      expect(recipe.core.personalTagIds ?? const [], isEmpty);
      expect(recipe.core.personalTags ?? const [], isEmpty);
      expect(recipe.cookCount, 0);
      expect(recipe.lastCookedAt, isNull);
    }
  });

  test('the recipe is the owner\'s whatever core says', () {
    final recipe = invitedRecipeFrom(
      'anna_r1',
      _copy(core: {'createdBy': 'bob'}),
    )!;

    expect(recipe.core.createdBy, 'anna');
  });

  test('ids and names that disagree still open, the ids deciding', () {
    final recipe = invitedRecipeFrom(
      'anna_r1',
      _copy(
        mine: {
          'personalTagIds': ['t1', 't2', 't2', ''],
          'personalTags': [
            {'tagId': 't1', 'name': 'Fredag'},
            {'tagId': 't9', 'name': 'Borttagen'},
          ],
        },
      ),
    )!;

    expect(recipe.core.personalTagIds, ['t1', 't2']);
    expect(recipe.core.personalTags!.map((t) => t.name), ['Fredag', 't2']);
  });

  test('a paused or broken copy is not shown', () {
    for (final change in [
      {'state': 'trashed'},
      {'state': null},
      {'core': null},
      {'ownerId': ''},
      {'recipeId': null},
      {
        'core': {'schemaVersion': 'ett'},
      },
    ]) {
      expect(
        invitedRecipeFrom('anna_r1', {..._copy(), ...change}),
        isNull,
        reason: '$change',
      );
    }
  });

  test('the invitation follows copyWith and is in nothing stored', () {
    final recipe = invitedRecipeFrom('anna_r1', _copy())!;

    expect(recipe.copyWith(title: 'Ny').invitation, same(recipe.invitation));
    for (final stored in [recipe.toFirestore(), recipe.toJson()]) {
      expect(stored.toString(), isNot(contains('anna_r1')));
      expect(stored.containsKey('invitation'), isFalse);
    }
    expect(Recipe.fromJson(recipe.toJson()).invitation, isNull);
  });
}
