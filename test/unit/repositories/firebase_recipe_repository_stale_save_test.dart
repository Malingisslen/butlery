// claude:large-file-ok — every case shares one seeded server fixture.
/// BUT-2682: a save made from an older copy of a recipe does not write back
/// what the server or somebody else has changed since.
///
/// fake_cloud_firestore runs a transaction's body straight through and
/// enforces no rules, so these tests check what is written, not how
/// concurrent writes interleave. Its `update` merges a map into the stored
/// one where Firestore replaces it, so what a write takes out of a map is
/// read from the recipe the repository returns as written.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
// fake_cloud_firestore throws through it and does not export it.
// ignore: depend_on_referenced_packages
import 'package:mock_exceptions/mock_exceptions.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/modules/recipe_revision_operations.dart';

import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

const _uid = 'test-user-123';
final _t0 = DateTime(2026, 10, 8, 12);
final _t1 = DateTime(2026, 10, 9, 12);

/// What the server or another writer has put in `core` since the copy.
final _theirs = <String, Object>{
  'cookCount': 7,
  'lastCookedAt': Timestamp.fromDate(_t1),
  'undoneCookEventId': 'event-1',
  'ratingCount': 3,
  'averageRating': 4.0,
  'ratingDistribution': {'4': 3},
  'lastRatedAt': Timestamp.fromDate(_t1),
  'familyAverage': 3.5,
  'familyRatingCount': 2,
  'familyLowest': 3,
  'ownLatestStars': 2,
};

void main() {
  late FakeFirebaseFirestore fake;
  late FirebaseRecipeRepository repository;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    fake = FakeFirebaseFirestore();
    final auth = FakeAuthRepository()
      ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true);
    repository = FirebaseRecipeRepository(
      firestore: fake,
      authRepository: auth,
    );
  });

  DocumentReference<Map<String, dynamic>> doc() =>
      fake.collection('users').doc(_uid).collection('recipes').doc('r1');

  Future<Map<String, dynamic>> server() async => (await doc().get()).data()!;
  Future<Map<String, dynamic>> core() async =>
      (await server())['core'] as Map<String, dynamic>;

  RecipeCore content(
    String title, {
    TagResult? tagResult,
    bool shown = false,
    DateTime? shownAt,
    List<String>? headings,
  }) => RecipeCore(
    id: 'r1',
    title: title,
    description: '',
    mealType: 'Middag',
    ingredients: const ['2 dl linser'],
    instructions: const ['Koka'],
    instructionSections: headings,
    createdAt: _t0,
    updatedAt: _t0,
    createdBy: _uid,
    tagResult: tagResult,
    showOnProfile: shown,
    showOnProfileChangedAt: shownAt,
    cookCount: 1,
    familyLowest: 5,
    familyAverage: 5,
    familyRatingCount: 1,
  );

  Recipe personal(RecipeCore core) =>
      Recipe(core: core, type: RecipeType.personal, rev: 0);

  Future<void> seed(
    RecipeCore core, {
    Map<String, Object?> also = const {},
  }) async {
    await doc().set({...personal(core).toFirestore(), 'rev': 0});
    if (also.isNotEmpty) {
      await doc().update({
        for (final MapEntry(:key, :value) in also.entries) 'core.$key': value,
      });
    }
  }

  TagResult tagged(DateTime at, {String version = 'current'}) => TagResult(
    tags: const {},
    allergenStatus: const {},
    dietaryStatus: const {},
    coverage: 1,
    unknownIngredients: const [],
    generatedAt: at,
    generatorVersion: version,
  );

  DocumentReference<Map<String, dynamic>> tagDoc(String id) =>
      fake.collection('users').doc(_uid).collection('personal_tags').doc(id);

  /// The recipe as a phone holds it with the user's own [tags].
  Recipe holding(List<String> tags, {String title = 'Gryta'}) =>
      personal(content(title)).copyWith(
        personalTagIds: tags,
        personalTags: [
          for (final id in tags)
            RecipePersonalTag.manual(tagId: id, name: 'Namn $id'),
        ],
        updatedAt: _t0,
      );

  Future<void> seedTagged(List<String> tags) async {
    await doc().set({...holding(tags).toFirestore(), 'rev': 0});
    for (final id in {...tags, 'c'}) {
      await tagDoc(id).set({'name': 'Namn $id'});
    }
  }

  Future<void> deleteTag(String id) async {
    await repository.removePersonalTagFromRecipes(id);
    await tagDoc(id).delete();
  }

  Future<void> mergeTag(String from, String into) async {
    await repository.replaceTagInRecipes(
      from,
      into,
      RecipePersonalTag.manual(tagId: into, name: 'Namn $into').toMap(),
    );
    await tagDoc(from).delete();
  }

  Future<void> expectTags(List<String> ids) async {
    final after = await core();
    expect(after['personalTagIds'], ids);
    expect(
      [
        for (final tag in after['personalTags'] as List)
          (tag['tagId'], tag['name']),
      ],
      [for (final id in ids) (id, 'Namn $id')],
    );
  }

  /// Both ways a recipe's content is saved.
  final saves = <String, Future<void> Function(Recipe)>{
    'update': (r) => repository.update(r),
    'updateAtRevision': (r) => repository.updateAtRevision(r, expectedRev: 0),
  };

  for (final MapEntry(key: name, value: save) in saves.entries) {
    group(name, () {
      test('does not bring back a deleted tag, and keeps a tag put on in the '
          'same save (BUT-2690)', () async {
        await seedTagged(['a', 'b']);
        await deleteTag('a');

        await save(holding(['a', 'b', 'c'], title: 'Ny titel'));

        expect((await core())['title'], 'Ny titel');
        await expectTags(['b', 'c']);
      });

      test('writes the tag a merged one went into', () async {
        await seedTagged(['a', 'b']);
        await mergeTag('a', 'c');

        await save(holding(['a', 'b'], title: 'Ny titel'));

        await expectTags(['b', 'c']);
      });

      test('does not write a tag twice when the merged one went into a tag '
          'the recipe already has', () async {
        await seedTagged(['a', 'b']);
        await mergeTag('a', 'b');

        await save(holding(['a', 'b'], title: 'Ny titel'));

        await expectTags(['b']);
      });

      test('follows a merged tag to where it ended', () async {
        await seedTagged(['a', 'b']);
        await mergeTag('a', 'c');
        await deleteTag('c');

        await save(holding(['a', 'b'], title: 'Ny titel'));

        await expectTags(['b']);
      });

      test('a tag taken off one recipe can be put back', () async {
        await seedTagged(['a', 'b']);
        await save(holding(['b']));
        await expectTags(['b']);
        await doc().update({'rev': 0});

        await save(holding(['b', 'a']));

        await expectTags(['b', 'a']);
      });

      test('a tag whose delete stopped halfway can be put back', () async {
        await seedTagged(['a', 'b']);
        await repository.removePersonalTagFromRecipes('a');

        await save(holding(['b', 'a']));

        await expectTags(['b', 'a']);
      });

      test('leaves cooking and ratings as the server has them', () async {
        await seed(content('Gryta'), also: _theirs);

        await save(personal(content('Ny titel')));

        final after = await core();
        expect(after['title'], 'Ny titel');
        for (final MapEntry(:key, :value) in _theirs.entries) {
          expect(after[key], value, reason: key);
        }
        expect((await server())['rev'], 1);
      });

      test('does not write cooking or ratings the server lacks', () async {
        await seed(content('Gryta'));
        await doc().update({
          for (final key in _theirs.keys) 'core.$key': FieldValue.delete(),
        });

        await save(personal(content('Ny titel')));

        final after = await core();
        for (final key in _theirs.keys) {
          expect(after.containsKey(key), isFalse, reason: key);
        }
      });

      test('keeps the mark that the tags are outdated', () async {
        await seed(
          content('Gryta', tagResult: tagged(_t0)),
          also: {'tagResult.generatorVersion': 'stale-ingredient'},
        );

        await save(personal(content('Ny titel', tagResult: tagged(_t0))));

        final after = await core();
        expect(after['title'], 'Ny titel');
        expect(after['tagResult']['generatorVersion'], 'stale-ingredient');
      });

      test('writes the result of a new tagging', () async {
        await seed(
          content('Gryta', tagResult: tagged(_t0)),
          also: {'tagResult.generatorVersion': 'outdated'},
        );

        await save(personal(content('Gryta', tagResult: tagged(_t1))));

        final result = (await core())['tagResult'];
        expect(result['generatorVersion'], 'current');
        expect(result['generatedAt'], Timestamp.fromDate(_t1));
      });

      test('does not put a recipe back on the profile', () async {
        await seed(content('Gryta', shownAt: _t1));

        await save(personal(content('Ny titel', shown: true, shownAt: _t0)));

        final after = await core();
        expect(after['title'], 'Ny titel');
        expect(after['showOnProfile'], isFalse);
        expect(after['showOnProfileChangedAt'], Timestamp.fromDate(_t1));
      });

      test('does not take a recipe off the profile from a copy that never '
          'chose', () async {
        await seed(content('Gryta', shown: true, shownAt: _t1));

        await save(personal(content('Ny titel')));

        final after = await core();
        expect(after['showOnProfile'], isTrue);
        expect(after['showOnProfileChangedAt'], Timestamp.fromDate(_t1));
      });

      test('writes the owner\'s own choice about the profile', () async {
        await seed(content('Gryta', shownAt: _t0));
        await save(personal(content('Gryta', shown: true, shownAt: _t1)));
        expect((await core())['showOnProfile'], isTrue);

        // A phone whose clock is behind.
        await doc().update({'rev': 0});
        await save(personal(content('Gryta', shownAt: _t0)));
        expect((await core())['showOnProfile'], isFalse);
        expect(
          (await core())['showOnProfileChangedAt'],
          Timestamp.fromDate(_t1),
        );

        // A third copy, from while the recipe was shown.
        for (final at in [_t0.add(const Duration(hours: 6)), _t1]) {
          await doc().update({'rev': 0});
          await save(personal(content('Gryta', shown: true, shownAt: at)));
          expect((await core())['showOnProfile'], isFalse, reason: '$at');
        }
      });
    });
  }

  test('a send repeated after the server marked the tags or changed the '
      'profile choice counts as done', () async {
    await seed(content('Gryta', tagResult: tagged(_t0), shown: true));
    final edit = personal(
      content('Ny titel', tagResult: tagged(_t0), shown: true, shownAt: _t0),
    );
    expect(await repository.updateAtRevision(edit, expectedRev: 0), 1);
    await doc().update({
      'core.tagResult.generatorVersion': 'outdated',
      'core.showOnProfile': false,
      'core.showOnProfileChangedAt': Timestamp.fromDate(_t1),
    });
    final before = await server();

    // The answer was lost, so the queue sends the same edit on the same base.
    expect(await repository.updateAtRevision(edit, expectedRev: 0), 1);
    expect(await server(), before);

    // Another tagging is another content.
    await expectLater(
      repository.updateAtRevision(
        personal(content('Ny titel', tagResult: tagged(_t1))),
        expectedRev: 0,
      ),
      throwsA(isA<RecipeRevisionConflictException>()),
    );
  });

  test('update trusts the mark when the tag cannot be read, as offline '
      '(BUT-2690)', () async {
    await seedTagged(['a', 'b']);
    await repository.removePersonalTagFromRecipes('a');
    whenCalling(
          Invocation.method(#get, null),
        )
        .on(tagDoc('a'))
        .thenThrow(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        );

    await repository.update(holding(['a', 'b'], title: 'Ny titel'));

    await expectTags(['b']);
  });

  test('a send repeated after one of its tags was deleted counts as done '
      '(BUT-2690)', () async {
    await seedTagged(['a', 'b']);
    final edit = holding(['a', 'b'], title: 'Ny titel');
    expect(await repository.updateAtRevision(edit, expectedRev: 0), 1);
    await deleteTag('a');
    final before = await server();

    expect(await repository.updateAtRevision(edit, expectedRev: 0), 1);
    expect(await server(), before);
  });

  test('a create sent again after one of its tags was deleted counts as done '
      '(BUT-2690)', () async {
    final created = RecipeRevisionOperations.prepare(holding(['a', 'b']));
    await repository.createOnce(created);
    await deleteTag('a');

    expect(await repository.createOnce(created), 0);
    await expectTags(['b']);
  });

  test('update takes off a field the recipe no longer has', () async {
    await seed(content('Gryta', headings: const ['Sås']));
    expect((await core())['instructionSections'], ['Sås']);

    await repository.update(personal(content('Gryta')));

    expect((await core()).containsKey('instructionSections'), isFalse);
  });

  RecipeSocialData social(
    Map<String, ResourcePermission> members, {
    Map<String, List<String>>? grants,
    List<String>? groups,
  }) => RecipeSocialData(
    ownerId: _uid,
    ownerDisplayName: 'Olle',
    memberPermissions: {_uid: ResourcePermission.admin, ...members},
    grants: grants,
    categoryIds: groups,
  );

  Future<void> seedShared(RecipeSocialData data) => doc().set({
    ...Recipe(
      core: content('Gryta'),
      type: RecipeType.collaborative,
      socialData: data,
    ).toFirestore(),
    'rev': 4,
  });

  Future<Map<String, dynamic>> sharing() async =>
      (await server())['socialData'] as Map<String, dynamic>;

  test('a content save leaves the sharing as the server has it', () async {
    await seedShared(social({'anna': ResourcePermission.editor}));
    final before = await server();

    // The copy still has someone a block has taken off, and one that was
    // read before the recipe was shared.
    for (final copy in [
      Recipe(
        core: content('Ny titel'),
        type: RecipeType.collaborative,
        socialData: social({
          'anna': ResourcePermission.editor,
          'blocked': ResourcePermission.editor,
        }),
      ),
      personal(content('Ny titel')),
    ]) {
      await repository.update(copy);

      final after = await server();
      expect(after['core']['title'], 'Ny titel');
      expect(after['type'], before['type']);
      expect(after['socialData'], before['socialData']);
    }
  });

  group('changeMembers', () {
    const viewer = ResourcePermission.viewer;
    const editor = ResourcePermission.editor;
    const direct = [RecipeSocialData.directGrant];

    test('adds and removes on the server\'s list, brings nobody back and '
        'leaves the content and the revision', () async {
      // The server has lost 'blocked' and gained 'bo' since the copy.
      await seedShared(
        social(
          {'anna': viewer, 'bo': viewer},
          grants: {'anna': direct, 'bo': direct},
        ),
      );
      final from = social(
        {'anna': viewer, 'blocked': editor},
        grants: {'anna': direct, 'blocked': direct},
      );

      final written = await repository.changeMembers(
        'r1',
        from: from,
        to: social(
          {'blocked': editor, 'cia': editor},
          grants: {'blocked': direct, 'cia': direct},
        ),
      );

      final data = await server();
      expect(written.socialData?.memberPermissions, {
        _uid: ResourcePermission.admin,
        'bo': viewer,
        'cia': editor,
      });
      expect(written.socialData?.grants, {'bo': direct, 'cia': direct});
      expect(
        data['socialData']['memberPermissions'].keys,
        isNot(contains('blocked')),
      );
      expect(data['socialData']['memberPermissions']['cia'], editor.index);
      expect(data['core']['title'], 'Gryta');
      expect(data['rev'], 4);
    });

    test('changes a permission, but not of someone taken off', () async {
      await seedShared(social({'anna': viewer}));

      await repository.changeMembers(
        'r1',
        from: social({'anna': viewer, 'blocked': viewer}),
        to: social({'anna': editor, 'blocked': editor}),
      );

      expect((await sharing())['memberPermissions'], {
        _uid: ResourcePermission.admin.index,
        'anna': editor.index,
      });
    });

    test('adding someone another device made an editor does not take that '
        'away', () async {
      await seedShared(social({'anna': editor}));

      await repository.changeMembers(
        'r1',
        from: social({}),
        to: social({'anna': viewer}),
      );

      expect((await sharing())['memberPermissions']['anna'], editor.index);
    });

    test('taking a group off cuts the one a block left with only the '
        'group', () async {
      // The hold took the direct grant; the copy still has it.
      await seedShared(
        social(
          {'blocked': viewer, 'bo': viewer},
          grants: {
            'blocked': ['group:g1'],
            'bo': [...direct, 'group:g1'],
          },
          groups: ['g1', 'g2'],
        ),
      );
      final permissions = {'blocked': viewer, 'bo': viewer};
      const both = [...direct, 'group:g1'];

      final written = await repository.changeMembers(
        'r1',
        from: social(
          permissions,
          grants: {'blocked': both, 'bo': both},
          groups: ['g1'],
        ),
        to: social(
          permissions,
          grants: {'blocked': direct, 'bo': direct},
          groups: [],
        ),
      );

      expect(written.socialData?.memberPermissions?.keys, [_uid, 'bo']);
      expect(written.socialData?.grants, {'bo': direct});
      expect((await sharing())['categoryIds'], ['g2']);
    });

    test('taking a group off cuts someone who came through it after the copy '
        'was made, and keeps one with another reason', () async {
      const g1 = ['group:g1'];
      await seedShared(
        social(
          {'anna': viewer, 'late': viewer, 'both': viewer},
          grants: {
            'anna': g1,
            'late': g1,
            'both': [...direct, ...g1],
          },
          groups: ['g1'],
        ),
      );

      final written = await repository.changeMembers(
        'r1',
        from: social({'anna': viewer}, grants: {'anna': g1}, groups: ['g1']),
        to: social({}, grants: {}, groups: []),
      );

      expect(written.socialData?.memberPermissions?.keys, [_uid, 'both']);
      expect(written.socialData?.grants, {'both': direct});
      expect(written.socialData?.categoryIds, isEmpty);
    });

    test('shares a recipe not shared before, whose content waits for its own '
        'save', () async {
      await seed(content('Gryta'));

      await repository.changeMembers(
        'r1',
        from: null,
        to: social({'anna': viewer}, grants: {'anna': direct}),
      );

      final data = await server();
      expect(data['type'], RecipeType.collaborative.index);
      expect(data['socialData']['ownerId'], _uid);
      expect(data['socialData']['memberPermissions']['anna'], viewer.index);
      expect(data['core']['title'], 'Gryta');
    });

    test('a first share from a copy that does not know the recipe is shared '
        'keeps those the server has', () async {
      await seedShared(social({'anna': viewer}, grants: {'anna': direct}));

      final written = await repository.changeMembers(
        'r1',
        from: null,
        to: social({'bo': viewer}, grants: {'bo': direct}),
      );

      expect(written.socialData?.memberPermissions, {
        _uid: ResourcePermission.admin,
        'anna': viewer,
        'bo': viewer,
      });
      expect(written.socialData?.grants, {'anna': direct, 'bo': direct});
    });

    test('refuses a recipe no longer shared, someone else\'s, one that is '
        'gone and one over the cap', () async {
      final to = social({'anna': viewer});
      await seed(content('Gryta'));
      final before = await server();
      await expectLater(
        repository.changeMembers('r1', from: social({}), to: to),
        throwsStateError,
      );
      await expectLater(
        repository.changeMembers(
          'r1',
          from: null,
          to: social({
            for (var i = 0; i < Recipe.maxSharesPerRecipe; i++) 'm$i': viewer,
          }),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(await server(), before);

      await doc().update({'core.createdBy': 'someone-else'});
      await expectLater(
        repository.changeMembers('r1', from: null, to: to),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect((await server())['socialData'], isNull);

      await doc().delete();
      await expectLater(
        repository.changeMembers('r1', from: null, to: to),
        throwsA(isA<ResourceNotFoundException>()),
      );
    });
  });
}
