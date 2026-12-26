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
  }) => RemovedRecipeTags.takenOff(
    recipe,
    data,
    ref,
    (tag) async => stillThere.contains(tag.id),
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
