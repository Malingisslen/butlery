/// A suggestion from someone invited to a recipe (BUT-2660): it says what it
/// changes, the owner takes in that and nothing else, and no tag about an
/// allergen or a diet comes along whoever wrote the row.
library;

import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_suggestion.dart';
import 'package:butlery/models/recipe_suggestion_changes.dart';
import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_suggestion_repository.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/services/recipe_suggestion_service.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';

import '../../infrastructure/mocks/production_mocks.dart' hide SyncError;
import '../../infrastructure/mocks/repositories/mock_storage_repository.dart';
import '../../test_support/invited_recipes.dart';

class _MockSync extends Mock implements RealtimeSyncService {}

const _owner = 'anna';
const _guest = 'gunnar';

String _file(String path) =>
    'https://firebasestorage.googleapis.com/v0/b/'
    'butlery-prod.firebasestorage.app/o/${Uri.encodeComponent(path)}'
    '?alt=media&token=t';

final _ownPhoto = _file('users/$_owner/recipes/egen.jpg');
final _suggestedPhoto = _file('users/$_guest/recipes/suggestion_1.jpg');

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 1, 1, 1]);

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Annas gryta',
    description: 'God',
    ingredients: const ['2 dl mjölk', '1 lök'],
    structuredIngredients: const [
      RecipeIngredient(name: '2 dl mjölk', raw: '2 dl mjölk', section: 'Sås'),
      RecipeIngredient(name: '1 lök', raw: '1 lök'),
    ],
    instructions: const ['Hacka', 'Koka'],
    mealType: 'Middag',
    portions: 4,
    timeMinutes: 30,
    imageUrls: [_ownPhoto],
    thumbnailUrl: _file('users/$_owner/recipes/thumbnails/egen_thumb.jpg'),
    sourceUrl: 'https://recept.example/gryta',
    createdBy: _owner,
    tagResult: TagResult(
      tags: const {'gryta', 'mjölk'},
      allergenStatus: const {'mjölk': TriState.contains},
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime(2026),
      generatorVersion: '2.4.10',
    ),
    tagOverrides: const TagOverrides(addedTags: {'fredag'}),
  ),
  type: RecipeType.personal,
);

void main() {
  late FakeFirebaseFirestore fake;
  late FakeAuthRepository auth;
  late FirebaseRecipeSuggestionRepository store;
  late Recipe own;
  late List<Recipe> written;
  late MockStorageRepository storage;
  late _MockSync sync;
  late bool on;
  late bool photoAnswers;
  late Object? writeFailure;
  late RecipeSuggestionService service;

  void signIn(String uid) => auth.setAuthState(
    user: FakeUser(uid: uid),
    userId: uid,
    isAuthenticated: true,
  );

  setUpAll(() => registerFallbackValue(Uint8List(0)));

  setUp(() {
    fake = FakeFirebaseFirestore();
    auth = FakeAuthRepository();
    store = FirebaseRecipeSuggestionRepository(
      firestore: fake,
      authRepository: auth,
    );
    own = _recipe();
    written = [];
    on = true;
    photoAnswers = true;
    writeFailure = null;
    storage = MockStorageRepository();
    when(
      () => storage.uploadImageData(
        imageData: any(named: 'imageData'),
        userId: any(named: 'userId'),
        path: any(named: 'path'),
      ),
    ).thenAnswer((c) async => _file(c.namedArguments[#path] as String));
    when(() => storage.deleteImage(any())).thenAnswer((_) async => true);
    final copier = RecipePhotoCopier(
      storage: storage,
      client: MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          Stream.value(_jpeg),
          photoAnswers ? 200 : 404,
        ),
      ),
      isOnline: () => true,
    );
    sync = _MockSync();
    service = RecipeSuggestionService(
      repository: store,
      syncService: sync,
      readOwnRecipe: (id) async => id == own.id ? own : null,
      writeOwnRecipe: (r) async {
        if (writeFailure case final failure?) throw failure;
        written.add(r);
        own = r;
      },
      invitationsOn: () => on,
      photoCopier: () => copier,
    );
    signIn(_guest);
  });

  Future<RecipeSuggestion> suggest(Recipe edited, {Recipe? original}) async {
    final kept = await service.suggestEdit(
      edited: edited,
      ownerId: _owner,
      suggesterId: _guest,
      original: original ?? _recipe(),
    );
    signIn(_owner);
    return kept;
  }

  /// A row as a client that skips the app's own checks could write it.
  Future<RecipeSuggestion> forged(
    Recipe edited,
    Map<String, dynamic> extra,
  ) async {
    final honest = await suggest(edited);
    signIn(_guest);
    final row = await store.replace(
      honest.replacedWith(
        {...honest.suggestion, ...extra},
        at: clock.now().toUtc(),
      ),
    );
    signIn(_owner);
    return row;
  }

  Future<RecipeSuggestionStatus> status() async {
    final rows = await store.watchToMe('r1').first;
    return rows.single.status;
  }

  Future<List<String>> shownFields(RecipeSuggestion s) async => [
    for (final f in (await service.diffAgainstLive(s)).changedFields)
      f.fieldKey,
  ];

  group('one changed field', () {
    final cases = <String, (Recipe Function(Recipe), Object? Function(Recipe))>{
      'title': ((r) => r.copyWith(title: 'Ny'), (r) => r.title),
      'description': (
        (r) => r.copyWith(description: 'Ny'),
        (r) => r.description,
      ),
      'portions': ((r) => r.copyWith(portions: 6), (r) => r.portions),
      'timeMinutes': ((r) => r.copyWith(timeMinutes: 45), (r) => r.timeMinutes),
      'mealType': ((r) => r.copyWith(mealType: 'Lunch'), (r) => r.mealType),
      'ingredients': (
        (r) => r.copyWith(
          ingredients: const ['2 dl havremjölk', '1 lök'],
          structuredIngredients: const [
            RecipeIngredient(
              name: '2 dl havremjölk',
              raw: '2 dl havremjölk',
              section: 'Sås',
            ),
            RecipeIngredient(name: '1 lök', raw: '1 lök'),
          ],
        ),
        (r) => r.ingredients.join('|'),
      ),
      'instructions': (
        (r) => r.copyWith(instructions: const ['Hacka', 'Koka', 'Servera']),
        (r) => r.instructions.join('|'),
      ),
      'sourceUrl': (
        (r) => r.copyWith(sourceUrl: 'https://annan.example/gryta'),
        (r) => r.sourceUrl,
      ),
    };
    for (final MapEntry(key: field, value: (change, read)) in cases.entries) {
      test('$field is taken in, and only that', () async {
        final edited = change(_recipe());
        final s = await suggest(edited);
        expect(s.suggestion['changedFields'], [field]);

        // What the owner changed since the form was opened stays, unless it is
        // the suggested field itself.
        own = field == 'title'
            ? own.copyWith(description: 'Annas nya')
            : own.copyWith(title: 'Annas nya');
        final before = own;
        expect(await shownFields(s), [field]);
        await service.accept(s);

        final after = written.single;
        expect(read(after), read(edited));
        for (final MapEntry(key: other, value: (_, readOther))
            in cases.entries) {
          if (other != field) {
            expect(readOther(after), readOther(before), reason: other);
          }
        }
        expect(after.imageUrls, before.imageUrls);
        expect(after.tagOverrides?.toJson(), before.tagOverrides?.toJson());
        expect(await status(), RecipeSuggestionStatus.accepted);
      });
    }

    test('a yield in place of the portions is one change, and only one of '
        'them is left', () async {
      final s = await suggest(
        _recipe().copyWith(portions: null, yieldText: '20 bullar'),
      );
      expect(s.suggestion['changedFields'], ['portions']);
      expect(await shownFields(s), ['portions']);
      await service.accept(s);
      expect(written.single.portions, isNull);
      expect(written.single.yieldText, '20 bullar');
    });

    test('another yield alone is a change the owner sees and takes', () async {
      own = own.copyWith(portions: null, yieldText: '20 bullar');
      final s = await suggest(
        own.copyWith(yieldText: '24 bullar'),
        original: own,
      );
      expect(s.suggestion['changedFields'], ['portions']);
      final shown = (await service.diffAgainstLive(s)).changedFields.single;
      expect(shown.remoteText, '20 bullar');
      expect(shown.localText, '24 bullar');
      await service.accept(s);
      expect(written.single.yieldText, '24 bullar');
    });

    test('another change leaves the yield the owner has', () async {
      own = own.copyWith(portions: null, yieldText: '20 bullar');
      final s = await suggest(_recipe().copyWith(title: 'Ny'));
      await service.accept(s);
      expect(written.single.title, 'Ny');
      expect(written.single.yieldText, '20 bullar');
    });

    for (final (name, source, author) in [
      ('a new source leaves the old author', 'https://annan.example', null),
      ('a removed source leaves the old author', '', null),
      ('the same source keeps its author', null, 'Anna Kock'),
    ]) {
      test(name, () async {
        own = own.copyWith(sourceAuthor: 'Anna Kock');
        final s = await suggest(
          _recipe().copyWith(
            title: 'Ny',
            sourceUrl: source ?? _recipe().sourceUrl,
          ),
        );
        await service.accept(s);
        expect(written.single.sourceAuthor, author);
      });
    }

    test('of the ingredient lines only the text and the heading are taken, '
        'never an amount or a name the owner was not shown', () async {
      const kept = RecipeIngredient(
        amount: 2,
        unit: 'dl',
        name: 'mjölk',
        note: 'rumsvarm',
        raw: '2 dl mjölk',
        section: 'Sås',
        ingredientId: 'milk',
      );
      own = own.copyWith(
        structuredIngredients: const [
          kept,
          RecipeIngredient(name: '1 lök', raw: '1 lök'),
        ],
      );
      final s = await suggest(
        _recipe().copyWith(
          ingredients: const ['1 lök', '2 dl mjölk', '3 dl grädde'],
          structuredIngredients: const [
            RecipeIngredient(name: '1 lök', raw: '1 lök', section: 'Grund'),
            RecipeIngredient(
              amount: 90,
              unit: 'kg',
              name: 'havremjölk',
              raw: '2 dl mjölk',
              section: 'Grund',
              ingredientId: 'oat',
            ),
            RecipeIngredient(
              amount: 90,
              unit: 'kg',
              name: 'havregrädde',
              raw: '3 dl grädde',
              section: 'Topping',
            ),
          ],
        ),
      );
      await service.accept(s);
      final after = written.single.core.structuredIngredients!;
      expect(after.map((i) => i.section), ['Grund', 'Grund', 'Topping']);
      expect(after[1], kept.copyWithSection('Grund'));
      expect(
        (after[2].amount, after[2].unit, after[2].name),
        (3, 'dl', 'grädde'),
      );
    });

    test('a removed source is taken in', () async {
      final s = await suggest(_recipe().copyWith(sourceUrl: ''));
      expect(await shownFields(s), ['sourceUrl']);
      await service.accept(s);
      expect(written.single.sourceUrl ?? '', isEmpty);
    });

    test('a heading above the ingredients is a change', () {
      final changes = RecipeSuggestionChanges.between(
        _recipe(),
        _recipe().copyWith(
          structuredIngredients: const [
            RecipeIngredient(
              name: '2 dl mjölk',
              raw: '2 dl mjölk',
              section: 'Grund',
            ),
            RecipeIngredient(name: '1 lök', raw: '1 lök'),
          ],
        ),
      );
      expect(changes.fields, {'ingredients'});
    });
  });

  test('the form opened and sent untouched changes nothing, whatever shape the '
      'recipe has', () {
    RecipeIngredient row(String name, [String? section]) =>
        RecipeIngredient(name: name, raw: name, section: section);
    final shapes = {
      'as it is': _recipe(),
      'headings on some rows': _recipe().copyWith(
        ingredients: const ['mjöl', 'lök', 'salt', 'peppar'],
        structuredIngredients: [
          row('mjöl'),
          row('lök', 'Sås'),
          row('salt'),
          row('peppar', 'Topping '),
        ],
        instructions: const ['Hacka', 'Koka', 'Servera'],
        instructionSections: const ['', 'Sås', ''],
      ),
      'blank rows and spaces': _recipe().copyWith(
        title: ' Annas gryta ',
        description: 'God ',
        ingredients: const ['mjöl ', '', 'lök'],
        structuredIngredients: null,
        instructions: const ['Hacka', ' ', 'Koka '],
      ),
      'a meal type of its own': _recipe().copyWith(mealType: 'Kvällsmat'),
      'a source that is no link': _recipe().copyWith(
        sourceUrl: 'Mormors kokbok ',
      ),
      'no numbers': Recipe(
        core: RecipeCore(
          id: 'r1',
          title: 'Gröt',
          description: '',
          ingredients: const ['havre'],
          instructions: const ['Koka'],
          mealType: '',
          createdBy: _owner,
        ),
        type: RecipeType.personal,
      ),
    };
    for (final MapEntry(key: shape, value: recipe) in shapes.entries) {
      final form = RecipeFormState(initialRecipe: recipe);
      addTearDown(form.dispose);
      final changes = RecipeSuggestionChanges.between(
        recipe,
        form.createRecipe(recipeId: 'r1', imageUrls: recipe.imageUrls),
      );
      expect(changes.fields, isEmpty, reason: shape);
      expect(changes.hasTags, isFalse, reason: shape);
    }
  });

  group('headings', () {
    RecipeIngredient row(String line, String? section) =>
        RecipeIngredient(name: line, raw: line, section: section);
    Recipe headed(String? first, String? second, List<String>? steps) =>
        _recipe().copyWith(
          structuredIngredients: [
            row('2 dl mjölk', first),
            row('1 lök', second),
          ],
          instructionSections: steps,
        );
    Future<Map<String, (String?, String?)>> shown(RecipeSuggestion s) async => {
      for (final f in (await service.diffAgainstLive(s)).changedFields)
        f.fieldKey: (f.remoteText, f.localText),
    };

    test(
      'changed above ingredients and steps are shown and taken in',
      () async {
        own = headed('Sås', 'Sås', null);
        final s = await suggest(headed('Sås', 'Grund', ['Först', 'Sedan']));
        expect(await shown(s), {
          'ingredients': (
            'Sås:\n2 dl mjölk\n1 lök',
            'Sås:\n2 dl mjölk\nGrund:\n1 lök',
          ),
          'instructions': ('Hacka\nKoka', 'Först:\nHacka\nSedan:\nKoka'),
        });
        await service.accept(s);
        expect(written.single.structuredIngredients.map((i) => i.section), [
          'Sås',
          'Grund',
        ]);
        expect(written.single.core.instructionSections, ['Först', 'Sedan']);
      },
    );

    test('read the same are no change', () async {
      own = headed('Sås', null, ['Först', '']);
      final s = await suggest(
        headed('Sås', 'Sås', ['Först', 'Först']).copyWith(title: 'Ny'),
      );
      expect((await shown(s)).keys, ['title']);
    });

    test('are shown for a suggestion without a list too', () async {
      own = headed('Sås', 'Sås', ['Först', 'Först']);
      final s = await service.suggestEdit(
        edited: headed('Grund', 'Grund', null),
        ownerId: _owner,
        suggesterId: _guest,
      );
      signIn(_owner);
      for (final invitations in [true, false]) {
        on = invitations;
        expect(await shown(s), {
          'ingredients': (
            'Sås:\n2 dl mjölk\n1 lök',
            'Grund:\n2 dl mjölk\n1 lök',
          ),
          'instructions': ('Först:\nHacka\nKoka', 'Hacka\nKoka'),
        });
      }
    });
  });

  group('sending', () {
    test('a recipe left as it was is not sent', () async {
      await expectLater(
        suggest(_recipe()),
        throwsA(isA<RecipeSuggestionEmpty>()),
      );
      expect((await fake.collection('recipe_suggestions').get()).docs, isEmpty);
    });

    test('carries nothing the suggester keeps for themselves', () async {
      final s = await suggest(
        Recipe(
          core: _recipe().core.copyWith(
            title: 'Ny',
            isFavorite: true,
            rating: 5.0,
            cookCount: 7,
            lastCookedAt: DateTime(2026, 11),
            personalTagIds: const ['hemlig'],
            personalTags: [
              RecipePersonalTag.manual(tagId: 'hemlig', name: 'hemlig'),
            ],
          ),
          type: RecipeType.personal,
        ),
      );
      final stored = s.suggestion.toString();
      expect(stored, isNot(contains('hemlig')));
      expect(stored, isNot(contains('isFavorite: true')));
      expect(stored, isNot(contains('cookCount: 7')));
      expect(stored, isNot(contains('mjölk: contains')));
    });

    test('is refused when invitations went off with the form open', () async {
      on = false;
      await expectLater(
        suggest(_recipe().copyWith(title: 'Ny')),
        throwsStateError,
      );
    });
  });

  group('tags', () {
    test('are added and removed, and nothing else changes', () async {
      final s = await suggest(
        _recipe().copyWith(
          tagOverrides: const TagOverrides(
            addedTags: {'snabbt'},
            removedTags: {'gryta'},
          ),
        ),
      );
      expect(s.suggestion['changedFields'], isEmpty);
      expect(s.suggestion['tagChanges'], {
        'added': ['snabbt'],
        'removed': ['fredag', 'gryta'],
      });
      expect(await shownFields(s), ['tags']);

      await service.accept(s);
      expect(RecipeSuggestionChanges.effectiveTags(written.single), {
        'mjölk',
        'snabbt',
      });
      expect(written.single.title, 'Annas gryta');
    });

    test('that would not show are not stored', () async {
      final s = await forged(_recipe().copyWith(title: 'Ny'), {
        'tagChanges': {
          'added': ['gryta', 'fredag'],
          'removed': ['snabbt'],
        },
      });
      final before = own.tagOverrides?.toJson();
      expect(await shownFields(s), ['title']);
      await service.accept(s);
      expect(written.single.tagOverrides?.toJson(), before);
    });

    test('changed by the owner since are not stored either', () async {
      final s = await suggest(
        _recipe().copyWith(
          tagOverrides: const TagOverrides(addedTags: {'snabbt'}),
        ),
      );
      own = own.copyWith(
        tagOverrides: const TagOverrides(addedTags: {'snabbt'}),
      );
      expect(await shownFields(s), isEmpty);
      await service.accept(s);
      expect(written.single.tagOverrides?.addedTags, {'snabbt'});
      expect(written.single.tagOverrides?.removedTags, isEmpty);
    });

    test('about time are stored only when the tightest one changes', () async {
      own = own.copyWith(
        tagOverrides: const TagOverrides(
          addedTags: {'under-30-min', 'under-45-min'},
        ),
      );
      final hidden = await forged(_recipe().copyWith(title: 'Ny'), {
        'tagChanges': {
          'added': ['under-60-min'],
          'removed': ['under-45-min'],
        },
      });
      expect(await shownFields(hidden), ['title']);
      await service.accept(hidden);
      expect(own.tagOverrides?.addedTags, {'under-30-min', 'under-45-min'});
      expect(own.tagOverrides?.removedTags, isEmpty);

      signIn(_guest);
      final shown = await forged(_recipe().copyWith(title: 'Nyare'), {
        'tagChanges': {
          'added': <String>[],
          'removed': ['under-30-min', 'under-45-min'],
        },
      });
      expect(await shownFields(shown), ['tags', 'title']);
      await service.accept(shown);
      expect(own.tagOverrides?.removedTags, {'under-30-min', 'under-45-min'});
    });

    test('about an allergen or a diet are refused when sent', () async {
      for (final overrides in const [
        TagOverrides(addedTags: {'fredag', 'glutenfri'}),
        TagOverrides(addedTags: {'fredag', 'vegansk'}),
        TagOverrides(addedTags: {'fredag'}, removedTags: {'mjölk'}),
      ]) {
        await expectLater(
          suggest(_recipe().copyWith(tagOverrides: overrides)),
          throwsA(isA<RecipeSuggestionTagRefused>()),
        );
      }
      expect((await fake.collection('recipe_suggestions').get()).docs, isEmpty);
    });

    test('about an allergen or a diet in a forged row are neither shown nor '
        'taken in', () async {
      final s = await forged(_recipe().copyWith(title: 'Ny'), {
        'tagChanges': {
          'added': [' Glutenfri', 'vegansk', 'snabbt', 'x' * 41, 7],
          'removed': ['mjölk'],
        },
      });
      final diff = await service.diffAgainstLive(s);
      final tags = diff.changedFields.firstWhere((f) => f.fieldKey == 'tags');
      expect(tags.localText?.toLowerCase(), isNot(contains('glutenfri')));
      expect(tags.localText?.toLowerCase(), isNot(contains('vegansk')));
      await service.accept(s);
      expect(RecipeSuggestionChanges.effectiveTags(written.single), {
        'gryta',
        'mjölk',
        'fredag',
        'snabbt',
      });
      expect(written.single.tagOverrides?.allergenOverrides, isEmpty);
      expect(written.single.tagOverrides?.dietaryOverrides, isEmpty);
    });
  });

  group('a photo', () {
    Recipe withPhoto(String url) =>
        _recipe().copyWith(imageUrls: [url, _ownPhoto]);

    test('is copied to the owner and put first', () async {
      final s = await suggest(withPhoto(_suggestedPhoto));
      expect(await shownFields(s), ['imageUrls']);
      expect(service.suggestedPhoto(s), _suggestedPhoto);

      await service.accept(s);
      final after = written.single;
      expect(after.imageUrls, hasLength(2));
      expect(
        after.imageUrls.first,
        contains(Uri.encodeComponent('users/$_owner/recipes/shared_')),
      );
      expect(after.imageUrls.last, _ownPhoto);
      expect(after.core.thumbnailUrl, isNull);
    });

    test('that cannot be copied stops the whole suggestion', () async {
      final s = await suggest(
        withPhoto(_suggestedPhoto).copyWith(title: 'Ny'),
      );
      photoAnswers = false;
      await expectLater(
        service.accept(s),
        throwsA(isA<RecipeSuggestionPhotoFailed>()),
      );
      expect(written, isEmpty);
      expect(await status(), RecipeSuggestionStatus.pending);

      photoAnswers = true;
      await service.accept(s);
      expect(written.single.title, 'Ny');
      expect(written.single.imageUrls, hasLength(2));
    });

    test('copied for a recipe that was not saved is deleted', () async {
      final s = await suggest(withPhoto(_suggestedPhoto));
      writeFailure = StateError('offline');
      await expectLater(service.accept(s), throwsStateError);
      await pumpEventQueue();
      verify(() => storage.deleteImage(any())).called(1);
      expect(await status(), RecipeSuggestionStatus.pending);
    });

    group('when the decision was not recorded', () {
      late RecipeSuggestion s;
      setUp(() async {
        s = await suggest(withPhoto(_suggestedPhoto));
        // Only the owner may record a decision.
        signIn(_guest);
        await expectLater(
          service.accept(s),
          throwsA(isA<PermissionDeniedException>()),
        );
        expect(own.imageUrls, hasLength(2), reason: 'the recipe was saved');
      });

      test('a photo replaced since is copied too', () async {
        final other = await store.replace(
          s.replacedWith({
            ...s.suggestion,
            'recipe': withPhoto(
              _file('users/$_guest/recipes/suggestion_2.jpg'),
            ).toFirestore(),
          }, at: clock.now().toUtc()),
        );
        expect(other.id, s.id);
        signIn(_owner);
        await service.accept(other);
        expect(own.imageUrls, hasLength(3));
        expect(own.imageUrls.toSet(), hasLength(3));
        verify(
          () => storage.uploadImageData(
            imageData: any(named: 'imageData'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
          ),
        ).called(2);
      });

      test(
        'a save that then fails leaves the photo the recipe shows',
        () async {
          signIn(_owner);
          writeFailure = StateError('offline');
          await expectLater(service.accept(s), throwsStateError);
          await pumpEventQueue();
          verifyNever(() => storage.deleteImage(any()));
          writeFailure = null;
          await service.accept(s);
          expect(own.imageUrls, hasLength(2));
        },
      );
    });

    test('is not added twice when the decision was not recorded', () async {
      final s = await suggest(withPhoto(_suggestedPhoto));
      // Only the owner may record a decision.
      signIn(_guest);
      await expectLater(
        service.accept(s),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(own.imageUrls, hasLength(2), reason: 'the recipe was saved');
      signIn(_owner);
      await service.accept(s);
      expect(own.imageUrls, hasLength(2));
    });

    test(
      'is only ever a file the suggester uploaded for a suggestion',
      () async {
        for (final url in [
          'https://elsewhere.example/spår.jpg',
          _file('users/nagon/recipes/suggestion_1.jpg'),
          _file('users/$_guest/recipes/privat.jpg'),
          _file('users/$_guest/recipes/suggestion_1/../privat.jpg'),
        ]) {
          signIn(_guest);
          final s = await suggest(withPhoto(url).copyWith(title: 'Ny'));
          expect(service.suggestedPhoto(s), isNull, reason: url);
          written.clear();
          own = _recipe();
          await service.accept(s);
          expect(written.single.imageUrls, [_ownPhoto], reason: url);
        }
      },
    );
  });

  test('a source that is no web address is not taken in', () async {
    final s = await suggest(
      _recipe().copyWith(title: 'Ny', sourceUrl: 'javascript:alert(1)'),
    );
    await service.accept(s);
    expect(written.single.sourceUrl, 'https://recept.example/gryta');
  });

  test('a recipe the owner no longer has is neither compared nor taken '
      'in', () async {
    final s = await suggest(_recipe().copyWith(title: 'Ny'));
    // Not in the own library, while a live resource by that id still answers.
    own = invitedRecipe('annat');
    when(
      () => sync.fetchLatestResource<RealtimeResource>('r1'),
    ).thenAnswer((_) async => RealtimeRecipe.fromMap('r1', s.suggestion));

    await expectLater(
      service.diffAgainstLive(s),
      throwsA(isA<RecipeSuggestionTargetMissing>()),
    );
    await expectLater(
      service.accept(s),
      throwsA(isA<RecipeSuggestionTargetMissing>()),
    );
    expect(written, isEmpty);
    expect(await status(), RecipeSuggestionStatus.pending);
  });

  group('without a list of changes', () {
    test(
      'an earlier app\'s suggestion takes in its text and empties nothing',
      () async {
        final s = await service.suggestEdit(
          edited: Recipe(
            core: RecipeCore(
              id: 'r1',
              title: 'Ny',
              description: 'God',
              ingredients: const ['2 dl mjölk', '1 lök'],
              instructions: const ['Hacka', 'Koka'],
              mealType: 'Middag',
              portions: 4,
              timeMinutes: 30,
              createdBy: _owner,
            ),
            type: RecipeType.personal,
          ),
          ownerId: _owner,
          suggesterId: _guest,
        );
        signIn(_owner);
        expect(s.suggestion, isNot(contains('changedFields')));
        expect(await shownFields(s), ['title']);
        await service.accept(s);
        final after = written.single;
        expect(after.title, 'Ny');
        expect(after.imageUrls, [_ownPhoto]);
        expect(after.sourceUrl, 'https://recept.example/gryta');
        expect(after.tagOverrides?.addedTags, {'fredag'});
        expect(after.structuredIngredients.first.section, 'Sås');
      },
    );

    test(
      'with invitations off a list is not read: text only, as before',
      () async {
        final s = await suggest(
          _recipe().copyWith(
            title: 'Ny',
            sourceUrl: 'https://annan.example',
            imageUrls: [_suggestedPhoto, _ownPhoto],
            tagOverrides: const TagOverrides(addedTags: {'fredag', 'snabbt'}),
          ),
        );
        on = false;
        expect(service.suggestedPhoto(s), isNull);
        expect(await shownFields(s), ['title']);
        await service.accept(s);
        final after = written.single;
        expect(after.title, 'Ny');
        expect(after.sourceUrl, 'https://recept.example/gryta');
        expect(after.imageUrls, [_ownPhoto]);
        expect(after.tagOverrides?.addedTags, {'fredag'});
        verifyNever(
          () => storage.uploadImageData(
            imageData: any(named: 'imageData'),
            userId: any(named: 'userId'),
            path: any(named: 'path'),
          ),
        );
      },
    );
  });
}
