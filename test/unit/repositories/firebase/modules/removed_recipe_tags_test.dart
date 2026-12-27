/// Unit tests for [RemovedRecipeTags] (BUT-2690): what a save from an older
/// copy keeps of the personal tags a recipe says were deleted or merged.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/repositories/firebase/modules/removed_recipe_tags.dart';

final _updatedAt = DateTime.utc(2026, 12, 1);

Recipe _recipe(List<String> tagIds, {bool withNames = true}) => Recipe(
  type: RecipeType.personal,
  core: RecipeCore(
    id: 'r1',
    title: 'Gryta',
    description: '',
    mealType: 'Middag',
    ingredients: const ['2 dl linser'],
    instructions: const ['Koka'],
    personalTagIds: tagIds,
    personalTags: withNames
        ? [
            for (final id in tagIds)
              RecipePersonalTag.manual(tagId: id, name: 'namn-$id'),
          ]
        : null,
    createdAt: _updatedAt,
    updatedAt: _updatedAt,
  ),
);

void main() {
  late DocumentReference<Map<String, dynamic>> ref;

  setUp(() {
    ref = FakeFirebaseFirestore()
        .collection('users')
        .doc('alice')
        .collection('recipes')
        .doc('r1');
  });

  Future<Recipe> takenOff(
    Recipe recipe,
    Map<String, dynamic> data, {
    Set<String> stillThere = const {},
    Set<String> unanswered = const {},
  }) => RemovedRecipeTags.takenOff(
    recipe,
    data,
    ref,
    (tag) async =>
        unanswered.contains(tag.id) ? null : stillThere.contains(tag.id),
  );

  test('a tag marked as deleted is left out, by id and by name', () async {
    final result = await takenOff(_recipe(['a', 'b']), {
      RemovedRecipeTags.field: [
        {'tagId': 'a'},
      ],
    });

    expect(result.core.personalTagIds, ['b']);
    expect(result.core.personalTags!.map((t) => t.tagId), ['b']);
    expect(result.updatedAt, _updatedAt);
  });

  test('a marked tag whose document is still there is kept', () async {
    final recipe = _recipe(['a']);

    final result = await takenOff(
      recipe,
      {
        RemovedRecipeTags.field: [
          {'tagId': 'a'},
        ],
      },
      stillThere: {'a'},
    );

    expect(result, same(recipe));
  });

  test('a merged tag is written as the one it ended up in', () async {
    final result = await takenOff(_recipe(['a']), {
      RemovedRecipeTags.field: [
        {'tagId': 'a', 'into': 'b'},
        {'tagId': 'b', 'into': 'c'},
      ],
      'core': {
        'personalTags': [
          {'tagId': 'c', 'name': 'Vardag'},
        ],
      },
    });

    expect(result.core.personalTagIds, ['c']);
    expect(result.core.personalTags!.single.name, 'Vardag');
  });

  test('a merged tag already on the server copy keeps how it was '
      'applied (BUT-2715)', () async {
    final result = await takenOff(_recipe(['a']), {
      RemovedRecipeTags.field: [
        {'tagId': 'a', 'into': 'b'},
      ],
      'core': {
        'personalTags': [
          {
            'tagId': 'b',
            'name': 'Vardag',
            'sources': ['rule-1'],
          },
        ],
      },
    });

    expect(result.core.personalTags!.single.sources, ['rule-1']);
  });

  test('a merge into a tag deleted since, without a mark, leaves nothing '
      '(BUT-2715)', () async {
    const marked = {
      RemovedRecipeTags.field: [
        {'tagId': 'a', 'into': 'b'},
      ],
    };

    final gone = await takenOff(_recipe(['a', 'c']), marked);
    expect(gone.core.personalTagIds, ['c']);
    expect(gone.core.personalTags!.map((t) => t.tagId), ['c']);

    final there = await takenOff(_recipe(['a']), marked, stillThere: {'b'});
    expect(there.core.personalTagIds, ['b']);

    // Offline nobody can say that it is gone.
    final unread = await takenOff(
      _recipe(['a']),
      marked,
      unanswered: {'a', 'b'},
    );
    expect(unread.core.personalTagIds, ['b']);
  });

  test('a tag renamed since the copy was read keeps its new name '
      '(BUT-2715)', () async {
    final result = await takenOff(_recipe(['a', 'b']), {
      'core': {
        'personalTags': [
          {'tagId': 'a', 'name': 'Nytt namn'},
          {'tagId': 'b', 'name': ''},
        ],
      },
    });

    expect(result.core.personalTags!.map((t) => t.name), [
      'Nytt namn',
      'namn-b',
    ]);
    expect(result.updatedAt, _updatedAt);
  });

  group('onlyExisting', () {
    test('drops the tags that are gone and renames the others', () {
      final result = RemovedRecipeTags.onlyExisting(_recipe(['a', 'b']), {
        'b': 'Nytt namn',
      });

      expect(result.core.personalTagIds, ['b']);
      expect(result.core.personalTags!.single.name, 'Nytt namn');
      expect(result.updatedAt, _updatedAt);
    });

    test('changes nothing when every tag is there', () {
      final recipe = _recipe(['a']);
      expect(
        RemovedRecipeTags.onlyExisting(recipe, {'a': 'namn-a'}),
        same(recipe),
      );
    });

    test('a recipe without tags is left as it is', () {
      final recipe = _recipe([]);
      expect(RemovedRecipeTags.onlyExisting(recipe, {}), same(recipe));
    });
  });

  test('a merge into a tag that was then deleted leaves nothing', () async {
    final result = await takenOff(_recipe(['a']), {
      RemovedRecipeTags.field: [
        {'tagId': 'a', 'into': 'b'},
        {'tagId': 'b'},
      ],
    });

    expect(result.core.personalTagIds, isEmpty);
    expect(result.core.personalTags, isEmpty);
  });

  test('a recipe without named tags stays without them', () async {
    final result = await takenOff(_recipe(['a', 'b'], withNames: false), {
      RemovedRecipeTags.field: [
        {'tagId': 'a'},
      ],
    });

    expect(result.core.personalTagIds, ['b']);
    expect(result.core.personalTags, isNull);
  });

  test('a mark field of the wrong shape changes nothing', () async {
    final recipe = _recipe(['a']);

    final result = await takenOff(recipe, {RemovedRecipeTags.field: 'a'});

    expect(result, same(recipe));
  });
}
