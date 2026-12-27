/// BUT-2213: the recipe's revision (`rev`) on the repository.
///
/// fake_cloud_firestore runs a transaction's body straight through, so these
/// tests check what is compared and what is written, not how concurrent
/// transactions interleave.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

const _uid = 'test-user-123';
final _t0 = DateTime(2026, 10, 8, 12);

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

  Recipe recipe(String title, {int? rev, String createdBy = _uid}) {
    final built = RecipeFactory.build(
      id: 'r1',
      title: title,
      createdBy: createdBy,
      createdAt: _t0,
      updatedAt: _t0,
    );
    return Recipe(core: built.core, type: built.type, rev: rev);
  }

  /// The server's recipe, saved with [rev] (or no `rev` field at all).
  Future<void> seed(String title, {int? rev, String createdBy = _uid}) =>
      doc().set({
        ...recipe(title, createdBy: createdBy).toFirestore(),
        'rev': ?rev,
      });

  Future<Map<String, dynamic>> server() async => (await doc().get()).data()!;

  Future<T> at<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_t0), body);

  test('a save on the server\'s revision is written and raises it by '
      'one', () async {
    await seed('Linsgryta', rev: 3);

    final rev = await at(
      () => repository.updateAtRevision(
        recipe('Linsgryta med spenat'),
        expectedRev: 3,
      ),
    );

    expect(rev, 4);
    final data = await server();
    expect(data['rev'], 4);
    expect(data['core']['title'], 'Linsgryta med spenat');
  });

  test('a save on an older revision is not written, and the conflict '
      'carries the server\'s recipe', () async {
    await seed('Från min andra enhet', rev: 4);

    await expectLater(
      at(
        () => repository.updateAtRevision(
          recipe('Linsgryta med spenat'),
          expectedRev: 3,
        ),
      ),
      throwsA(
        isA<RecipeRevisionConflictException>()
            .having(
              (e) => e.remote.title,
              'remote title',
              'Från min andra enhet',
            )
            .having((e) => e.remote.rev, 'remote rev', 4),
      ),
    );
    final data = await server();
    expect(data['rev'], 4);
    expect(data['core']['title'], 'Från min andra enhet');
  });

  test('a repeated send of what the server already holds counts as done '
      'and writes nothing', () async {
    await seed('Linsgryta', rev: 0);
    final edit = recipe('Linsgryta med spenat');
    await at(() => repository.updateAtRevision(edit, expectedRev: 0));

    // The answer was lost, so the queue sends the same edit on the same base.
    final rev = await at(
      () => repository.updateAtRevision(edit, expectedRev: 0),
    );

    expect(rev, 1);
    expect((await server())['rev'], 1, reason: 'a second write would make 2');
  });

  test('a save whose base is not known is written without comparing', () async {
    await seed('Linsgryta', rev: 5);

    final rev = await at(
      () => repository.updateAtRevision(recipe('Ny titel')),
    );

    expect(rev, 6);
    expect((await server())['core']['title'], 'Ny titel');
  });

  test('a recipe saved before revisions existed is revision 0', () async {
    await seed('Linsgryta');

    expect(
      await at(
        () => repository.updateAtRevision(recipe('Ny titel'), expectedRev: 0),
      ),
      1,
    );
    expect((await server())['rev'], 1);
    expect(Recipe.fromMap('r1', {'core': <String, dynamic>{}}).rev, 0);
  });

  test('another whole save raises the revision without reading it', () async {
    await seed('Linsgryta');

    await at(() => repository.update(recipe('Första')));
    expect((await server())['rev'], 1);
    await at(() => repository.update(recipe('Andra')));
    expect((await server())['rev'], 2);
  });

  test(
    'a recipe that is gone is "not found", and nothing is created',
    () async {
      await expectLater(
        at(() => repository.updateAtRevision(recipe('X'), expectedRev: 0)),
        throwsA(isA<ResourceNotFoundException>()),
      );
      expect((await doc().get()).exists, isFalse);
    },
  );

  test('the server\'s owner is checked, not the one the save claims', () async {
    await seed('Någon annans', rev: 1, createdBy: 'someone-else');

    await expectLater(
      at(() => repository.updateAtRevision(recipe('Min'), expectedRev: 1)),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect((await server())['core']['title'], 'Någon annans');
  });

  group('what a content save leaves to others (BUT-2654)', () {
    Recipe shared(String title, List<String> members, {int? rev}) {
      final base = recipe(title, rev: rev);
      return Recipe(
        core: base.core,
        type: RecipeType.collaborative,
        socialData: RecipeSocialData(
          ownerId: _uid,
          ownerDisplayName: 'Olle',
          memberPermissions: {
            for (final id in members) id: ResourcePermission.editor,
          },
        ),
        rev: rev,
      );
    }

    Future<void> seedShared(String title, List<String> members) => doc().set({
      ...shared(title, members).toFirestore(),
      'rev': 2,
    });

    List<String> membersOf(Map<String, dynamic> data) =>
        ((data['socialData'] as Map)['memberPermissions'] as Map).keys
            .cast<String>()
            .toList();

    test(
      'a save from a copy without sharing leaves type and members',
      () async {
        await seedShared('Gryta', ['friend']);
        final before = await server();

        await at(
          () => repository.updateAtRevision(recipe('Ny titel'), expectedRev: 2),
        );

        final data = await server();
        expect(data['core']['title'], 'Ny titel');
        expect(data['type'], RecipeType.collaborative.index);
        expect(data['socialData'], before['socialData']);
        expect(membersOf(data), ['friend']);
      },
    );

    test('an older copy does not bring a removed member back', () async {
      await seedShared('Gryta', ['friend']);

      await at(
        () => repository.updateAtRevision(
          shared('Ny titel', ['friend', 'removed']),
          expectedRev: 2,
        ),
      );

      final data = await server();
      expect(data['core']['title'], 'Ny titel');
      expect(membersOf(data), ['friend']);
    });

    test('cooking and ratings are the server\'s, and a key it lacks is not '
        'written; the edit is', () async {
      final theirs = <String, Object>{
        'cookCount': 7,
        'lastCookedAt': Timestamp.fromDate(DateTime(2026, 10, 1)),
        'undoneCookEventId': 'event-1',
        'ratingCount': 3,
        'averageRating': 4.0,
        'ratingDistribution': {'4': 3},
        'lastRatedAt': Timestamp.fromDate(DateTime(2026, 10, 2)),
        'familyAverage': 3.5,
        'familyRatingCount': 2,
        'familyLowest': 3,
        'ownLatestStars': 2,
      };
      final stored = recipe('Gryta').toFirestore();
      await doc().set({
        ...stored,
        'core': {...stored['core'] as Map<String, dynamic>, ...theirs},
        'rev': 2,
      });
      final mine = recipe('Ny titel').copyWith(
        rating: 2.0,
        cookCount: 1,
        lastCookedAt: DateTime(2026, 1, 1),
        familyAverage: 1.0,
        familyRatingCount: 9,
        familyLowest: 5,
        ownLatestStars: 5,
        updatedAt: _t0,
      );
      mine.core
        ..ratingCount = 99
        ..averageRating = 1.0
        ..ratingDistribution = {1: 99}
        ..lastRatedAt = DateTime(2026, 1, 2);

      await at(() => repository.updateAtRevision(mine, expectedRev: 2));

      var core = (await server())['core'] as Map<String, dynamic>;
      for (final MapEntry(:key, :value) in theirs.entries) {
        expect(core[key], value, reason: key);
      }
      expect(core['title'], 'Ny titel');
      expect(core['rating'], 2);

      // A server document without any of them.
      await doc().set({
        ...stored,
        'core': {...stored['core'] as Map<String, dynamic>}
          ..removeWhere((key, _) => theirs.containsKey(key)),
        'rev': 2,
      });

      await at(() => repository.updateAtRevision(mine, expectedRev: 2));

      core = (await server())['core'] as Map<String, dynamic>;
      for (final key in theirs.keys) {
        expect(core.containsKey(key), isFalse, reason: key);
      }
    });

    test('a repeated send that differs only in sharing and cook count counts '
        'as done', () async {
      await seed('Linsgryta', rev: 0);
      final edit = recipe('Gryta');
      await at(() => repository.updateAtRevision(edit, expectedRev: 0));
      // Shared and cooked between the write and the repeated send.
      final theirs = shared('Gryta', ['friend']).toFirestore();
      await doc().update({
        'type': theirs['type'],
        'socialData': theirs['socialData'],
        'core.cookCount': 4,
        'marker': 'kept',
      });
      final before = await server();

      final rev = await at(
        () => repository.updateAtRevision(edit, expectedRev: 0),
      );

      expect(rev, 1);
      expect(await server(), before);
    });
  });

  group('the queue\'s create', () {
    test('writes a new recipe at revision 0', () async {
      expect(await at(() => repository.createOnce(recipe('Linsgryta'))), 0);

      final data = await server();
      expect(data['core']['title'], 'Linsgryta');
      expect(data.containsKey('rev'), isFalse, reason: 'missing reads as 0');
    });

    test('sent again with what the server already holds counts as done and '
        'writes nothing', () async {
      await at(() => repository.createOnce(recipe('Linsgryta')));
      await doc().update({'marker': 'kept'});

      expect(await at(() => repository.createOnce(recipe('Linsgryta'))), 0);
      expect((await server())['marker'], 'kept');
    });

    test('sent again later without normalized ingredients still counts as '
        'done (BUT-2715)', () async {
      final created = Recipe(
        core: recipe('Linsgryta').core.copyWith(
          ingredientsNormalized: null,
          updatedAt: _t0,
        ),
        type: RecipeType.personal,
      );
      expect(created.core.ingredientsNormalized, isNull, reason: 'premise');

      await at(() => repository.createOnce(created));
      final later = Clock.fixed(_t0.add(const Duration(hours: 1)));
      expect(
        await withClock(later, () => repository.createOnce(created)),
        0,
      );
      expect(
        (await server())['core']['updatedAt'],
        Timestamp.fromDate(_t0),
      );
    });

    test('sent again after another device saved neither replaces that save '
        'nor resets its revision', () async {
      await seed('Från min andra enhet', rev: 1);

      await expectLater(
        at(() => repository.createOnce(recipe('Linsgryta'))),
        throwsA(
          isA<RecipeRevisionConflictException>().having(
            (e) => e.remote.title,
            'remote title',
            'Från min andra enhet',
          ),
        ),
      );
      final data = await server();
      expect(data['rev'], 1);
      expect(data['core']['title'], 'Från min andra enhet');
    });

    test('sent again over other content at revision 0 is a conflict too, '
        'since field writers do not raise the revision', () async {
      await seed('Annat innehåll');

      await expectLater(
        at(() => repository.createOnce(recipe('Linsgryta'))),
        throwsA(isA<RecipeRevisionConflictException>()),
      );
      expect((await server())['core']['title'], 'Annat innehåll');
    });

    test('over someone else\'s recipe is refused', () async {
      await seed('Någon annans', createdBy: 'someone-else');

      await expectLater(
        at(() => repository.createOnce(recipe('Min'))),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect((await server())['core']['title'], 'Någon annans');
    });
  });

  group('the photos the user removed (BUT-2640)', () {
    const a = 'https://example.com/a.jpg';
    const b = 'https://example.com/b.jpg';

    Recipe removing(String title, List<String> photos) {
      final base = recipe(title);
      return Recipe(
        core: base.core.copyWith(removedPhotoUrls: photos, updatedAt: _t0),
        type: base.type,
      );
    }

    test('are written beside the core by every whole save', () async {
      for (final (name, save) in [
        ('create', () => repository.create(removing('T', [a]))),
        ('createOnce', () => repository.createOnce(removing('T', [a]))),
        ('update', () => repository.update(removing('T', [a]))),
        (
          'updateAtRevision',
          () async {
            await repository.updateAtRevision(
              removing('T', [a]),
              expectedRev: 0,
            );
          },
        ),
      ]) {
        await doc().delete();
        if (name.startsWith('update')) await seed('T', rev: 0);

        await at(save);

        final data = await server();
        expect(data['removedPhotoUrls'], [a], reason: name);
        expect(
          (data['core'] as Map).containsKey('removedPhotoUrls'),
          isFalse,
          reason: name,
        );
      }
    });

    test('are added to those the server has not handled yet', () async {
      await seed('T', rev: 0);
      await doc().update({
        'removedPhotoUrls': [a],
      });

      await at(() => repository.update(removing('T', [b])));

      expect((await server())['removedPhotoUrls'], [a, b]);
    });

    test('a save that removes none leaves the field alone', () async {
      await seed('T', rev: 0);
      await at(() => repository.update(recipe('Utan')));
      expect((await server()).containsKey('removedPhotoUrls'), isFalse);

      await doc().update({
        'removedPhotoUrls': [a],
      });
      await at(() => repository.update(recipe('Nytt namn')));
      expect((await server())['removedPhotoUrls'], [a]);
    });

    test('do not make a repeated send a conflict', () async {
      await seed('T', rev: 0);
      final edit = removing('Utan foto', [a]);
      await at(() => repository.updateAtRevision(edit, expectedRev: 0));

      expect(
        await at(() => repository.updateAtRevision(edit, expectedRev: 0)),
        1,
      );
    });

    test('follow no copy built from the recipe, and are not read back', () {
      final r = removing('T', [a]);
      expect(r.toJson().toString(), isNot(contains(a)));
      expect(r.toFirestore().toString(), isNot(contains(a)));
      expect(
        RecipeSerialization.toMenuDish(r).toString(),
        isNot(contains(a)),
      );
      final stored = {
        ...r.toFirestore(),
        'removedPhotoUrls': [a],
      };
      expect(Recipe.fromMap('r1', stored).core.removedPhotoUrls, isNull);
    });
  });

  test('the revision is the repository\'s: a device copy keeps it, the '
      'recipe\'s own serializer never writes it', () {
    final withRev = recipe('Linsgryta', rev: 7);
    expect(withRev.toFirestore().containsKey('rev'), isFalse);
    expect(Recipe.fromJson(withRev.toJson()).rev, 7);
    expect(Recipe.fromJson(recipe('Linsgryta').toJson()).rev, isNull);
    expect(withRev.copyWith(title: 'X').rev, 7);
  });
}
