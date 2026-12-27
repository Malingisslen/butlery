/// BUT-2607: "Samarbete" on and off again on one recipe, through the
/// repository. Every `RecipeCore` field must be the same afterwards, and what
/// is the owner's alone must not be on the recipe members read meanwhile.
///
/// fake_cloud_firestore runs a transaction's body straight through and
/// enforces no rules.
library;

import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/nutrition_info.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/heirloom_metadata.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';

import '../../infrastructure/helpers/correction_reader.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

const _uid = 'test-user-123';
const _photo = 'https://x.test/o/users%2Ftest-user-123%2Frecipes%2Fr1.jpg';
final _t0 = DateTime(2026, 10, 8, 12);

/// Fields that differ after on and off, each with its reason.
const _notTheSame = {
  // Each save moves it.
  'updatedAt',
};

/// Constructor fields the recipe document never holds.
const _notStored = {
  // In `users/{uid}/recipe_source_texts/{recipeId}`, by the recipe's id.
  'sourceText',
  // Beside the core, until the server has handled them (BUT-2640).
  'removedPhotoUrls',
  // Beside the core, and left alone by on and off
  // (recipe_origin_storage_test.dart).
  'origin',
  // Worked out on each read.
  'dataIntegrityStatus',
};

/// [_fullCore] for a recipe that says what it makes: never beside portions.
RecipeCore _makesCore() =>
    _fullCore().copyWith(portions: null, yieldText: '20 bullar');

/// Every stored field set to something other than its default, but for
/// `yieldText`, which is in [_makesCore].
RecipeCore _fullCore() => RecipeCore(
  id: 'r1',
  title: 'Farmors gryta',
  description: 'Som hemma',
  portions: 4,
  timeMinutes: 60,
  ingredients: const ['2 dl linser', '1 lök'],
  structuredIngredients: const [
    RecipeIngredient(raw: '2 dl linser', name: 'linser', amount: 2, unit: 'dl'),
    RecipeIngredient(raw: '1 lök', name: 'lök', amount: 1),
  ],
  instructions: const ['Hacka löken', 'Koka'],
  personalTagIds: const ['tag-1', 'tag-2'],
  personalTags: const [
    RecipePersonalTag(tagId: 'tag-2', name: 'Barnens', sources: ['ai']),
    RecipePersonalTag(tagId: 'tag-1', name: 'Hemlig', sources: ['manual']),
  ],
  rating: 4.5,
  mealType: 'Lunch',
  sourceUrl: 'https://example.com/original',
  sourceAuthor: 'Anna Källström',
  isOwnerCopy: true,
  ratingPoolKey: 'pool-1',
  relatedRecipeIds: const ['related-1', 'related-2'],
  sourceArtefact: SourceArtefact(
    type: SourceArtefactType.textPaste,
    payload: 'Inklistrad originaltext',
    fetchedAt: _t0,
  ),
  instructionSections: const ['Förberedelser', 'Tillagning'],
  embeddedParts: const [
    EmbeddedPart(
      heading: 'Sås',
      sourceTitle: 'Min sås',
      status: EmbeddedPartStatus.ready,
      sourceRecipeId: 'own-sauce',
      sourceIngredients: ['1 dl grädde'],
      sourceInstructions: ['Vispa'],
      sourceFingerprint: 'print',
    ),
    EmbeddedPart(
      heading: 'Bröd',
      sourceTitle: 'Bröd',
      status: EmbeddedPartStatus.missing,
    ),
  ],
  imageUrls: const [_photo],
  thumbnailUrl: '$_photo-thumb',
  createdAt: _t0,
  updatedAt: _t0,
  createdBy: _uid,
  isPublic: true,
  showOnProfile: true,
  showOnProfileChangedAt: _t0,
  lastCookedAt: _t0,
  cookCount: 7,
  ingredientsNormalized: const ['linser', 'lök'],
  ratingCount: 3,
  averageRating: 4.2,
  ratingDistribution: const {4: 2, 5: 1},
  familyAverage: 4.8,
  familyRatingCount: 2,
  familyLowest: 2,
  ownLatestStars: 3,
  nextWeekAt: _t0,
  lastRatedAt: _t0,
  dataChecksum: RecipeCore.computeChecksum(
    id: 'r1',
    title: 'Farmors gryta',
    ingredients: const ['2 dl linser', '1 lök'],
    instructions: const ['Hacka löken', 'Koka'],
  ),
  tagResult: TagResult(
    tags: const {'gryta'},
    allergenStatus: const {'nuts': TriState.free},
    dietaryStatus: const {'vegan': TriState.free},
    coverage: 1,
    generatedAt: _t0,
    generatorVersion: 'v',
  ),
  tagOverrides: TagOverrides(
    allergenOverrides: const {
      'nuts': TriState.contains,
      'gluten': TriState.free,
      'dairy': TriState.unknown,
    },
    dietaryOverrides: const {
      'vegan': TriState.contains,
      'vegetarian': TriState.free,
    },
    addedTags: const {'egen'},
    removedTags: const {'gryta'},
    allergenEditedAt: {'nuts': _t0, 'gluten': _t0, 'dairy': _t0},
    lastEditedAt: _t0,
    lastEditedBy: _uid,
  ),
  heirloom: HeirloomMetadata(
    sourceImageUrl: '$_photo-lapp',
    writerName: 'Farmor Elsa',
    year: 1950,
    note: 'Lappen',
    addedAt: _t0,
    addedByUserId: _uid,
  ),
  personalTagVersion: 12,
  isFavorite: true,
  prepTimeMinutes: 15,
  cookTimeMinutes: 45,
  cuisine: 'Svenskt',
  difficulty: 'Lätt',
  nutritionInfo: const NutritionInfo(calories: 400),
  schemaVersion: 2,
);

const _social = RecipeSocialData(
  ownerId: _uid,
  ownerDisplayName: 'Ägaren',
  memberPermissions: {
    _uid: ResourcePermission.admin,
    'friend': ResourcePermission.editor,
  },
);

void main() {
  late FakeFirebaseFirestore fake;
  late FirebaseRecipeRepository repository;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    fake = FakeFirebaseFirestore();
    repository = FirebaseRecipeRepository(
      firestore: fake,
      auditRepository: FirebaseAuditRepository(fake),
      authRepository: FakeAuthRepository()
        ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true),
    );
  });

  DocumentReference<Map<String, dynamic>> own(String collection, String id) =>
      fake.collection('users').doc(_uid).collection(collection).doc(id);
  DocumentReference<Map<String, dynamic>> recipeDoc() => own('recipes', 'r1');
  DocumentReference<Map<String, dynamic>> keptDoc() =>
      own('settings', 'shared_recipe_r1');

  Future<Map<String, dynamic>> storedCore() async =>
      (await recipeDoc().get()).data()!['core'] as Map<String, dynamic>;

  Future<void> seed(RecipeCore core) => recipeDoc().set({
    ...Recipe(core: core, type: RecipeType.personal).toFirestore(),
    'rev': 3,
  });

  Future<T> later<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(_t0.add(const Duration(hours: 1))), body);

  /// The fake merges the maps inside `core` on `update`, where Firestore
  /// replaces `core` whole, so corrections taken off would stay on the recipe.
  Future<Recipe> replacingOverrides(Future<Recipe> change) async {
    final written = await change;
    await recipeDoc().update({'core.tagOverrides': null});
    await recipeDoc().update({
      'core.tagOverrides': written.tagOverrides?.toJson(),
    });
    return written;
  }

  Future<Recipe> turnOn() => replacingOverrides(
    later(() => repository.startSharing('r1', _social)),
  );
  Future<Recipe> turnOff() =>
      replacingOverrides(later(() => repository.stopSharing('r1')));

  group('every field', () {
    // The field names come from the source, so a new field without a value
    // here fails this test before the comparison below can miss it.
    test('of RecipeCore has a value in the fixture', () {
      final source = File('lib/models/recipe_unified.dart').readAsStringSync();
      final start = source.indexOf('\n  RecipeCore({');
      final names = RegExp(r'(?:this\.|\? )(\w+)\s*(?:=[^,]*)?,')
          .allMatches(source.substring(start, source.indexOf('})', start)))
          .map((m) => m.group(1)!)
          .toSet();
      expect(names, containsAll(['id', 'title', 'imageUrls', 'heirloom']));

      final stored = {
        ..._fullCore().toFirestore(),
        'yieldText': _makesCore().toFirestore()['yieldText'],
      };
      for (final name in names.difference(_notStored)) {
        final value = stored[name];
        expect(
          value == null ||
              value == false ||
              (value is Iterable && value.isEmpty) ||
              (value is Map && value.isEmpty),
          isFalse,
          reason:
              '$name has no value in _fullCore, so on and off is not tested '
              'for it. Give it one, and decide in RecipeOwnerFields whether '
              'members of a shared recipe may read it.',
        );
      }
    });

    for (final (name, core) in [
      ('portions', _fullCore),
      ('what it makes', _makesCore),
    ]) {
      test('is the same after on and then off, with $name', () async {
        await seed(core());
        await own('recipe_source_texts', 'r1').set({'text': 'Sidans text'});
        final before = await storedCore();

        await turnOn();
        await turnOff();

        final after = await storedCore();
        expect(after.keys.toSet(), before.keys.toSet());
        for (final key in before.keys.toSet().difference(_notTheSame)) {
          expect(after[key], before[key], reason: key);
        }

        final data = (await recipeDoc().get()).data()!;
        expect(data['type'], RecipeType.personal.index);
        expect(data['socialData'], isNull);
        expect(data['rev'], 5);
        expect((await own('recipe_source_texts', 'r1').get()).exists, isTrue);
      });
    }
  });

  test('on: the recipe keeps its id and photos, and nothing is copied or '
      'trashed', () async {
    await seed(_fullCore());

    final shared = await turnOn();

    expect(shared.id, 'r1');
    expect(shared.isCollaborative, isTrue);
    expect(shared.socialData!.memberPermissions, _social.memberPermissions);
    expect(shared.imageUrls, [_photo]);
    final user = fake.collection('users').doc(_uid);
    expect((await user.collection('recipes').get()).docs, hasLength(1));
    expect((await user.collection('trash').get()).docs, isEmpty);
  });

  test('on: members cannot read what is the owner\'s alone', () async {
    await seed(_fullCore());

    await turnOn();

    final core = await storedCore();
    for (final key in [
      'rating',
      'familyAverage',
      'familyRatingCount',
      'familyLowest',
      'ownLatestStars',
      'nextWeekAt',
      'personalTags',
      'relatedRecipeIds',
      'sourceArtefact',
      'heirloom',
    ]) {
      expect(core[key], isNull, reason: key);
    }
    final readable = jsonEncode(
      (await recipeDoc().get()).data(),
      toEncodable: (value) => '$value',
    );
    for (final secret in [
      'Farmor Elsa',
      '-lapp',
      'Hemlig',
      'Inklistrad',
      'related-1',
      'own-sauce',
      '1 dl grädde',
    ]) {
      expect(readable, isNot(contains(secret)));
    }
    // BUT-2519: a missing part stays missing for them.
    expect((core['embeddedParts'] as List).last['status'], 'missing');
  });

  test('a change made while shared is kept when it is turned off', () async {
    await seed(_fullCore());
    await turnOn();
    await recipeDoc().update({
      'core.title': 'Ny titel',
      'core.rating': 2.0,
      'core.personalTagIds': ['tag-2'],
      'core.relatedRecipeIds': ['related-3'],
    });

    final off = await turnOff();

    expect(off.title, 'Ny titel');
    expect(off.rating, 2.0);
    expect(off.core.personalTags!.map((t) => t.name), ['Barnens']);
    expect(off.core.relatedRecipeIds, ['related-1', 'related-2', 'related-3']);
    expect(off.core.heirloom!.writerName, 'Farmor Elsa');
  });

  test('off leaves no owner document behind', () async {
    await seed(_fullCore());
    await turnOn();
    expect((await keptDoc().get()).exists, isTrue);

    await turnOff();

    expect((await keptDoc().get()).exists, isFalse);
  });

  test('what was added or renamed while shared is newer than what was '
      'kept', () async {
    await seed(_fullCore());
    final shared = await turnOn();
    final parts = shared.core.embeddedParts!;
    await recipeDoc().update({
      'core.personalTagIds': ['tag-1', 'tag-2', 'tag-3'],
      'core.personalTags': [
        for (final (id, name) in [
          ('tag-1', 'Omdöpt'),
          ('tag-2', 'tag-2'),
          ('tag-3', 'tag-3'),
        ])
          RecipePersonalTag(
            tagId: id,
            name: name,
            sources: const ['manual'],
          ).toMap(),
      ],
      'core.embeddedParts': [
        parts.first.copyWith(scale: 2).toMap(),
        parts.last.toMap(),
        const EmbeddedPart(
          heading: 'Ny del',
          sourceTitle: 'Ny',
          status: EmbeddedPartStatus.ready,
        ).toMap(),
      ],
    });

    final off = await turnOff();

    expect(
      {for (final t in off.core.personalTags!) t.tagId: t.name},
      {'tag-1': 'Omdöpt', 'tag-2': 'Barnens', 'tag-3': 'tag-3'},
    );
    final restored = off.core.embeddedParts!;
    expect(restored.map((p) => p.heading), ['Sås', 'Bröd', 'Ny del']);
    expect(restored.first.sourceRecipeId, 'own-sauce');
    expect(restored.first.scale, 2);
    expect(restored.last.sourceRecipeId, isNull);
  });

  test('on again for a shared recipe is refused and what was kept '
      'stays', () async {
    await seed(_fullCore());
    await turnOn();
    final recipe = (await recipeDoc().get()).data();
    final kept = (await keptDoc().get()).data();

    await expectLater(turnOn(), throwsStateError);

    expect((await recipeDoc().get()).data(), recipe);
    expect((await keptDoc().get()).data(), kept);
  });

  test('on keeps what an earlier owner document still holds', () async {
    await seed(_fullCore().copyWith(heirloom: null));
    await keptDoc().set({
      'recipeId': 'r1',
      'core': {'heirloom': _fullCore().toFirestore()['heirloom']},
    });

    await turnOn();

    expect((await turnOff()).core.heirloom!.writerName, 'Farmor Elsa');
  });

  test('on is refused above the share cap', () async {
    await seed(_fullCore());
    final tooMany = RecipeSocialData(
      ownerId: _uid,
      ownerDisplayName: 'Ägaren',
      memberPermissions: {
        for (var i = 0; i < Recipe.maxSharesPerRecipe; i++)
          'friend$i': ResourcePermission.editor,
      },
    );

    await expectLater(
      repository.startSharing('r1', tooMany),
      throwsA(isA<ValidationException>()),
    );
    expect(
      (await recipeDoc().get()).data()!['type'],
      RecipeType.personal.index,
    );
    expect((await keptDoc().get()).exists, isFalse);
  });

  group('allergen corrections', () {
    Future<Recipe> onWith(TagOverrides overrides) async {
      await seed(_fullCore().copyWith(tagOverrides: overrides));
      return turnOn();
    }

    test('on: every allergen correction stays where members read it', () async {
      await seed(_fullCore());

      final shared = await turnOn();

      final overrides = shared.tagOverrides!;
      expect(overrides.allergenOverrides, {
        'nuts': TriState.contains,
        'gluten': TriState.free,
        'dairy': TriState.unknown,
      });
      expect((await storedCore())['tagOverrides']['allergenOverrides'], {
        'nuts': 'contains',
        'gluten': 'free',
        'dairy': 'unknown',
      });
      expect(overrides.dietaryOverrides, {'vegan': TriState.contains});
      expect(overrides.addedTags, isEmpty);
      expect(overrides.removedTags, isEmpty);
      expect(
        AllergenVerdict.forAllergen(shared, 'nuts').effective,
        TriState.contains,
      );
      // The fixture's missing part would hold any FREE at UNKNOWN.
      final whole = shared.copyWith(embeddedParts: const []);
      final member = readRecipesAs('member');
      expect(
        AllergenVerdict.forAllergen(whole, 'gluten').effective,
        TriState.unknown,
      );
      member.confirm(whole, 'gluten');
      expect(
        AllergenVerdict.forAllergen(whole, 'gluten').effective,
        TriState.free,
      );
    });

    test('on: a lone "free from" is shared and stays after off', () async {
      const free = {'gluten': TriState.free};
      final shared = await onWith(const TagOverrides(allergenOverrides: free));

      expect(shared.tagOverrides!.allergenOverrides, free);
      expect((await turnOff()).tagOverrides!.allergenOverrides, free);
    });

    test('on: a recipe with only tag and diet corrections shows members '
        'none', () async {
      const own = TagOverrides(
        dietaryOverrides: {'vegan': TriState.free},
        addedTags: {'egen'},
      );
      final shared = await onWith(own);

      expect(shared.tagOverrides, isNull);
      expect((await turnOff()).tagOverrides, own);
    });

    test('off: a value set while shared wins, the rest comes back', () async {
      await onWith(
        const TagOverrides(
          allergenOverrides: {'gluten': TriState.free},
          dietaryOverrides: {
            'vegan': TriState.free,
            'vegetarian': TriState.free,
          },
          addedTags: {'egen', 'gammal'},
          removedTags: {'gryta'},
        ),
      );
      await recipeDoc().update({
        'core.tagOverrides': const TagOverrides(
          allergenOverrides: {'gluten': TriState.contains},
          dietaryOverrides: {'vegan': TriState.contains},
          addedTags: {'gryta'},
          removedTags: {'gammal'},
        ).toJson(),
      });

      final overrides = (await turnOff()).tagOverrides!;

      expect(overrides.allergenOverrides, {'gluten': TriState.contains});
      expect(overrides.dietaryOverrides, {
        'vegan': TriState.contains,
        'vegetarian': TriState.free,
      });
      expect(overrides.addedTags, {'egen', 'gryta'});
      expect(overrides.removedTags, {'gammal'});
    });

    test('off: an allergen correction taken off while shared stays '
        'off', () async {
      await onWith(
        const TagOverrides(
          allergenOverrides: {
            'nuts': TriState.contains,
            'gluten': TriState.free,
          },
          addedTags: {'egen'},
        ),
      );
      await recipeDoc().update({'core.tagOverrides': null});

      final overrides = (await turnOff()).tagOverrides!;
      expect(overrides.allergenOverrides, isEmpty);
      expect(overrides.addedTags, {'egen'});
    });
  });

  test('corrections already on a shared recipe stay on it when it is turned '
      'off', () async {
    await seed(_fullCore());
    await recipeDoc().update({
      'type': RecipeType.collaborative.index,
      'socialData': _social.toJson(),
    });

    final off = await turnOff();

    expect(off.tagOverrides, _fullCore().tagOverrides);
  });

  test('someone else\'s recipe is refused and left as it was', () async {
    await seed(_fullCore().copyWith(createdBy: 'someone-else'));
    final before = (await recipeDoc().get()).data();

    await expectLater(turnOn(), throwsA(isA<PermissionDeniedException>()));
    await expectLater(turnOff(), throwsA(isA<PermissionDeniedException>()));

    expect((await recipeDoc().get()).data(), before);
    expect((await keptDoc().get()).exists, isFalse);
  });

  test('each change and each refusal leaves one audit row', () async {
    Future<List<Object?>> rows() async {
      await pumpEventQueue();
      final snap = await fake.collection('audit_logs').get();
      return [
        for (final doc in snap.docs)
          [
            doc['userId'],
            doc['resourceId'],
            doc['operation'],
            doc['granted'],
          ],
      ];
    }

    await seed(_fullCore());
    await turnOn();
    await turnOff();
    expect(await rows(), [
      [_uid, 'r1', 'startSharing', true],
      [_uid, 'r1', 'stopSharing', true],
    ]);

    await seed(_fullCore().copyWith(createdBy: 'someone-else'));
    await expectLater(turnOn(), throwsA(isA<PermissionDeniedException>()));
    await expectLater(turnOff(), throwsA(isA<PermissionDeniedException>()));
    expect((await rows()).skip(2), [
      [_uid, 'r1', 'startSharing', false],
      [_uid, 'r1', 'stopSharing', false],
    ]);
  });

  test('a recipe the server does not have is refused', () async {
    await expectLater(turnOn(), throwsA(isA<ResourceNotFoundException>()));
    expect((await keptDoc().get()).exists, isFalse);
  });
}
