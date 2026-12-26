/// BUT-2213, BUT-2682: what a recipe save writes, and when it is refused.
///
/// fake_cloud_firestore runs a transaction body straight through, so these
/// check what is decided and written, not how concurrent writes interleave.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/repositories/firebase/modules/recipe_revision_operations.dart';

import '../../../../test_support/base_unit_test.dart';

final _t0 = DateTime(2026, 10, 8, 12);
final _t1 = DateTime(2026, 10, 9, 12);

RecipeCore _core(
  String title, {
  bool shown = false,
  DateTime? shownAt,
  DateTime? taggedAt,
  List<String>? headings,
  int cookCount = 0,
  List<String>? removedPhotos,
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
  createdBy: 'owner',
  showOnProfile: shown,
  showOnProfileChangedAt: shownAt,
  cookCount: cookCount,
  removedPhotoUrls: removedPhotos,
  tagResult: taggedAt == null
      ? null
      : TagResult(
          tags: const {},
          allergenStatus: const {},
          dietaryStatus: const {},
          coverage: 1,
          unknownIngredients: const [],
          generatedAt: taggedAt,
          generatorVersion: 'current',
        ),
);

Recipe _recipe(RecipeCore core, {RecipeSocialData? social}) => Recipe(
  core: core,
  type: social == null ? RecipeType.personal : RecipeType.collaborative,
  socialData: social,
);

/// As the repository's serializer: the removed photos lie beside `core`.
Map<String, dynamic> _serialize(Recipe recipe) => {
  ...recipe.toFirestore(),
  if (recipe.core.removedPhotoUrls?.isNotEmpty ?? false)
    RecipeSerialization.removedPhotosKey: recipe.core.removedPhotoUrls,
};

void main() {
  late FakeFirebaseFirestore fake;
  late RecipeRevisionOperations operations;
  late int ownerChecks;
  Object? ownerRefusal;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    fake = FakeFirebaseFirestore();
    ownerChecks = 0;
    ownerRefusal = null;
    operations = RecipeRevisionOperations(
      firestore: fake,
      toFirestore: _serialize,
      checkOwner: (existing) async {
        ownerChecks++;
        final refusal = ownerRefusal;
        if (refusal != null) throw refusal;
      },
    );
  });

  DocumentReference<Map<String, dynamic>> ref() =>
      fake.collection('recipes').doc('r1');

  Future<Map<String, dynamic>> stored() async => (await ref().get()).data()!;

  Future<void> seed(RecipeCore core, {int rev = 3, RecipeSocialData? social}) =>
      ref().set({..._recipe(core, social: social).toFirestore(), 'rev': rev});

  group('contentPatch', () {
    Map<String, dynamic> patch(RecipeCore sent, RecipeCore existing) =>
        operations.contentPatch(_recipe(sent), _recipe(existing));

    test('names the content field by field and leaves the sharing and what '
        'others write unnamed', () {
      final result = patch(_core('Ny'), _core('Gryta', cookCount: 4));

      expect(result['core.title'], 'Ny');
      expect(result.containsKey('rev'), isTrue);
      for (final key in [
        'core',
        'type',
        'socialData',
        'core.cookCount',
        'core.lastCookedAt',
        'core.familyAverage',
        'core.ownLatestStars',
        'core.nextWeekAt',
      ]) {
        expect(result.containsKey(key), isFalse, reason: key);
      }
    });

    test('takes off a field the recipe no longer has', () {
      final result = patch(
        _core('Gryta'),
        _core('Gryta', headings: const ['Sås']),
      );

      expect(result['core.instructionSections'], isA<FieldValue>());
      expect(result['core.title'], 'Gryta');
    });

    test('leaves the result of the same tagging, writes a new one', () {
      final same = patch(
        _core('Gryta', taggedAt: _t0),
        _core('Gryta', taggedAt: _t0),
      );
      final newer = patch(
        _core('Gryta', taggedAt: _t1),
        _core('Gryta', taggedAt: _t0),
      );

      expect(same.containsKey('core.tagResult'), isFalse);
      expect(newer['core.tagResult']['generatedAt'], Timestamp.fromDate(_t1));
    });

    const shownKey = 'core.showOnProfile';
    const atKey = 'core.showOnProfileChangedAt';

    test('writes a newer choice about the profile', () {
      for (final existing in [
        _core('Gryta', shownAt: _t0),
        _core('Gryta'),
      ]) {
        final result = patch(
          _core('Gryta', shown: true, shownAt: _t1),
          existing,
        );

        expect(result[shownKey], isTrue);
        expect(result[atKey], Timestamp.fromDate(_t1));
      }
    });

    test('an older choice that hides still hides, but keeps the later '
        'time', () {
      final result = patch(
        _core('Gryta', shownAt: _t0),
        _core('Gryta', shown: true, shownAt: _t1),
      );

      expect(result[shownKey], isFalse);
      expect(result.containsKey(atKey), isFalse);
    });

    test('leaves the choice alone when the copy has nothing newer to say', () {
      final cases = <String, (RecipeCore, RecipeCore)>{
        'older copy that shows': (
          _core('Gryta', shown: true, shownAt: _t0),
          _core('Gryta', shownAt: _t1),
        ),
        'older hide of a hidden one': (
          _core('Gryta', shownAt: _t0),
          _core('Gryta', shownAt: _t1),
        ),
        'older copy of a shown one': (
          _core('Gryta', shown: true, shownAt: _t0),
          _core('Gryta', shown: true, shownAt: _t1),
        ),
        'same time, other value': (
          _core('Gryta', shownAt: _t1),
          _core('Gryta', shown: true, shownAt: _t1),
        ),
        'never chosen': (
          _core('Gryta'),
          _core('Gryta', shown: true, shownAt: _t1),
        ),
      };

      for (final MapEntry(:key, value: (sent, existing)) in cases.entries) {
        final result = patch(sent, existing);

        expect(result.containsKey(shownKey), isFalse, reason: key);
        expect(result.containsKey(atKey), isFalse, reason: key);
      }
    });
  });

  group('writeAtRevision', () {
    test('writes on the expected revision, keeping the sharing and what '
        'others wrote', () async {
      const social = RecipeSocialData(
        ownerId: 'owner',
        memberPermissions: {'anna': ResourcePermission.viewer},
      );
      await seed(_core('Gryta', cookCount: 4), social: social);
      final before = await stored();

      final rev = await operations.writeAtRevision(
        ref(),
        _recipe(_core('Ny')),
        expectedRev: 3,
      );

      final after = await stored();
      expect(rev, 4);
      expect(after['rev'], 4);
      expect(after['core']['title'], 'Ny');
      expect(after['core']['cookCount'], 4);
      expect(after['type'], before['type']);
      expect(after['socialData'], before['socialData']);
      expect(ownerChecks, 1);
    });

    test('writes without comparing when no revision is expected', () async {
      await seed(_core('Gryta'), rev: 7);

      final rev = await operations.writeAtRevision(ref(), _recipe(_core('Ny')));

      expect(rev, 8);
      expect((await stored())['core']['title'], 'Ny');
    });

    test('refuses a stale save and hands back the server\'s recipe', () async {
      await seed(_core('Deras'), rev: 5);
      final before = await stored();

      await expectLater(
        operations.writeAtRevision(
          ref(),
          _recipe(_core('Min')),
          expectedRev: 3,
        ),
        throwsA(
          isA<RecipeRevisionConflictException>().having(
            (e) => e.remote.title,
            'remote title',
            'Deras',
          ),
        ),
      );
      expect(await stored(), before);
    });

    test('a repeated send of what the server holds counts as done', () async {
      await seed(_core('Gryta', cookCount: 4), rev: 5);
      final before = await stored();

      final rev = await operations.writeAtRevision(
        ref(),
        _recipe(_core('Gryta', removedPhotos: const ['https://x/a.jpg'])),
        expectedRev: 4,
      );

      expect(rev, 5);
      expect(await stored(), before);
    });

    test('writes nothing when the owner check refuses', () async {
      await seed(_core('Gryta'));
      final before = await stored();
      ownerRefusal = const FormatException('not the owner');

      await expectLater(
        operations.writeAtRevision(ref(), _recipe(_core('Ny'))),
        throwsFormatException,
      );
      expect(await stored(), before);
    });

    test('does not recreate a recipe that is gone', () async {
      await expectLater(
        operations.writeAtRevision(ref(), _recipe(_core('Ny'))),
        throwsA(isA<ResourceNotFoundException>()),
      );
      expect((await ref().get()).exists, isFalse);
    });
  });

  group('createOnce', () {
    test('writes a new recipe with where it came from', () async {
      final recipe = _recipe(
        _core('Gryta')..origin = RecipeOrigin.copyFrom('friend'),
      );

      expect(await operations.createOnce(ref(), recipe), 0);

      final after = await stored();
      expect(after['core']['title'], 'Gryta');
      expect(after[RecipeOrigin.copiedFromUserIdKey], 'friend');
    });

    test('a create sent again writes nothing', () async {
      await operations.createOnce(ref(), _recipe(_core('Gryta')));
      await ref().update({'core.cookCount': 2});
      final before = await stored();

      expect(await operations.createOnce(ref(), _recipe(_core('Gryta'))), 0);
      expect(await stored(), before);
      expect(ownerChecks, 1);
    });

    test('is a conflict once the recipe has been saved since or holds other '
        'content', () async {
      final cases = <String, (String, int)>{
        'saved since': ('Gryta', 1),
        'other content': ('Deras', 0),
      };

      for (final MapEntry(:key, value: (title, rev)) in cases.entries) {
        await seed(_core(title), rev: rev);
        final before = await stored();

        await expectLater(
          operations.createOnce(ref(), _recipe(_core('Gryta'))),
          throwsA(isA<RecipeRevisionConflictException>()),
          reason: key,
        );
        expect(await stored(), before, reason: key);
      }
    });

    test('does not answer for someone else\'s recipe', () async {
      await seed(_core('Gryta'), rev: 0);
      ownerRefusal = const FormatException('not the owner');

      await expectLater(
        operations.createOnce(ref(), _recipe(_core('Gryta'))),
        throwsFormatException,
      );
    });
  });

  group('prepare', () {
    test('normalizes the ingredients without moving the update time', () {
      final result = RecipeRevisionOperations.prepare(_recipe(_core('Gryta')));

      expect(result.core.ingredientsNormalized, isNotEmpty);
      expect(result.core.updatedAt, _t0);
    });
  });
}
