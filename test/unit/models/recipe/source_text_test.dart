/// `RecipeCore.sourceText` is the page text a link import read. It lives in
/// memory after an import and in the owner's own document
/// (`users/{uid}/recipe_source_texts`), never on the recipe document: no
/// serializer writes it and no reader takes it from a recipe map. Only the
/// offline queue's device row keeps it (`toDeviceJson`). Each test drives the
/// real writer of one path, with a recipe that holds the text in memory.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/realtime/recipe_serialization.dart' as realtime;
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/services/offline/queued_recipe_copy.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';

import '../../../infrastructure/di/test_service_locator.dart';

const _url = 'https://matbloggen.se/recept/laxpudding';
const _page = 'Laxpudding\n600 g potatis\nSkiva potatisen.';

RecipeCore _core({
  String? sourceUrl = _url,
  String? sourceText = _page,
  String? createdBy,
  SourceArtefact? artefact,
}) => RecipeCore(
  id: 'r1',
  title: 'Laxpudding',
  description: '',
  ingredients: const ['600 g potatis'],
  instructions: const ['Skiva potatisen.'],
  mealType: 'Middag',
  sourceUrl: sourceUrl,
  sourceText: sourceText,
  createdBy: createdBy,
  sourceArtefact: artefact,
);

Recipe _recipe({String? sourceText = _page, String? createdBy, String? url}) =>
    Recipe(
      core: _core(
        sourceText: sourceText,
        createdBy: createdBy,
        sourceUrl: url ?? _url,
      ),
      type: RecipeType.personal,
    );

/// True when [value] holds the key `sourceText`, or the page text itself as
/// a value, at any depth.
bool _carriesText(Object? value) {
  if (value is Map) {
    return value.containsKey('sourceText') || value.values.any(_carriesText);
  }
  if (value is List) return value.any(_carriesText);
  return value == _page;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => TestServiceLocator.initialize());

  test('the fixture holds the text in memory', () {
    expect(_recipe().sourceText, _page);
    expect(_carriesText({'x': _page}), isTrue);
  });

  group('no serializer writes it', () {
    final serializers = <String, Object? Function(Recipe)>{
      'RecipeCore.toJson': (r) => r.core.toJson(),
      'RecipeCore.toFirestore': (r) => r.core.toFirestore(),
      'Recipe.toJson (backup, shared menus, own copies)': (r) => r.toJson(),
      'Recipe.toFirestore (the recipe document)': (r) => r.toFirestore(),
      'toMenuDish (menus)': RecipeSerialization.toMenuDish,
      'realtime serializeRecipe (live recipes)':
          realtime.RecipeSerialization.serializeRecipe,
      'RealtimeRecipe (edit suggestions)': (r) => RealtimeRecipe.fromRecipe(
        recipe: r,
        ownerId: 'owner',
        ownerDisplayName: '',
      ).toFirestore(),
      'SharedRecipe.toJson (one-off share, recipeSnapshot)': (r) =>
          SharedRecipe(
            id: 's1',
            sharedByUserId: 'alice',
            sharedByDisplayName: 'Alice',
            originalRecipeId: 'r1',
            recipeTitle: 'Laxpudding',
            recipeSnapshot: r,
          ).toJson(),
      'SharedRecipe.toFirestore': (r) => SharedRecipe(
        id: 's1',
        sharedByUserId: 'alice',
        sharedByDisplayName: 'Alice',
        originalRecipeId: 'r1',
        recipeTitle: 'Laxpudding',
        recipeSnapshot: r,
      ).toFirestore(),
      'toSimpleExport': RecipeSerialization.toSimpleExport,
      'toCompressed': RecipeSerialization.toCompressed,
      'ownCopyOfRecipeJson (offline copy, own recipe)': (r) =>
          ownCopyOfRecipeJson(r.toDeviceJson(), id: 'new-id', userId: 'me'),
    };
    for (final entry in serializers.entries) {
      test(entry.key, () {
        expect(_carriesText(entry.value(_recipe(createdBy: 'me'))), isFalse);
      });
    }
  });

  group('no reader takes it from a recipe map', () {
    test('fromJson and fromMap ignore a planted key', () {
      final json = _core().toJson()..['sourceText'] = _page;
      expect(RecipeCore.fromJson(json).sourceText, isNull);
      final map = _core().toFirestore()..['sourceText'] = _page;
      expect(RecipeCore.fromMap('r1', map).sourceText, isNull);
      expect(
        Recipe.fromMap('r1', {'core': map, 'type': 0}).sourceText,
        isNull,
      );
    });

    test('the device JSON read through fromJson carries none', () {
      expect(Recipe.fromJson(_recipe().toDeviceJson()).sourceText, isNull);
    });
  });

  group('the paths that build a new recipe from one drop it', () {
    test(
      'newPersonalFrom keeps the page text of the owner\'s own fresh import',
      () {
        final own = _recipe(createdBy: 'u1');
        expect(
          RecipeFactory.newPersonalFrom(own, ownerId: 'u1', id: 'c').sourceText,
          _page,
        );
      },
    );

    test('newPersonalFrom drops it for a recipe made by someone else', () {
      final other = _recipe(createdBy: 'u1');
      expect(
        RecipeFactory.newPersonalFrom(other, ownerId: 'u2', id: 'x').sourceText,
        isNull,
      );
    });

    test("the recipient's copy of a shared recipe has none", () {
      final shared = SharedRecipe(
        id: 's1',
        sharedByUserId: 'alice',
        sharedByDisplayName: 'Alice',
        originalRecipeId: 'r1',
        recipeTitle: 'Laxpudding',
        recipeSnapshot: _recipe(),
      );
      expect(shared.createImportRecipe(newOwnerId: 'bob')!.sourceText, isNull);
      final roundTrip = SharedRecipe.fromJson(shared.toJson());
      expect(roundTrip.recipeSnapshot!.sourceText, isNull);
    });

    test('an offline copy has none, own recipe or not', () {
      Recipe copyFor(String createdBy) => Recipe.fromJson(
        ownCopyOfRecipeJson(
          _recipe(createdBy: createdBy).toDeviceJson(),
          id: 'new-id',
          userId: 'me',
        ),
      );
      expect(copyFor('me').sourceText, isNull);
      expect(copyFor('someone-else').sourceText, isNull);
    });
  });

  group('copyWith keeps it in memory', () {
    test('unless set, and an explicit null clears it', () {
      final core = _core();
      expect(core.copyWith(title: 'Ny titel').sourceText, _page);
      expect(core.copyWith(sourceText: null).sourceText, isNull);
      expect(_recipe().copyWith(title: 'Ny').sourceText, _page);
      expect(_recipe().copyWith(sourceText: null).sourceText, isNull);
    });
  });

  group('the device JSON (offline queue row)', () {
    test('keeps the text through toDeviceJson and fromDeviceJson', () {
      final recipe = _recipe().copyWith(updatedAt: DateTime.utc(2026, 12, 1));
      final back = Recipe.fromDeviceJson(
        jsonDecode(jsonEncode(recipe.toDeviceJson())) as Map<String, dynamic>,
      );
      expect(back.sourceText, _page);
      expect(back.core.updatedAt, DateTime.utc(2026, 12, 1));
      expect(back.title, 'Laxpudding');
    });

    test('is toJson plus the one key', () {
      final recipe = _recipe();
      final device = recipe.toDeviceJson();
      expect(device[RecipeSerialization.deviceSourceTextKey], _page);
      device.remove(RecipeSerialization.deviceSourceTextKey);
      expect(jsonEncode(device), jsonEncode(recipe.toJson()));
    });

    test('a recipe without text adds no key and reads back without one', () {
      final device = _recipe(sourceText: null).toDeviceJson();
      expect(
        device.containsKey(RecipeSerialization.deviceSourceTextKey),
        isFalse,
      );
      expect(Recipe.fromDeviceJson(device).sourceText, isNull);
    });

    test('keeps the revision', () {
      final recipe = Recipe(core: _core(), type: RecipeType.personal, rev: 4);
      expect(Recipe.fromDeviceJson(recipe.toDeviceJson()).rev, 4);
    });
  });

  group('originalSourceText', () {
    final fetched = DateTime.utc(2026, 12, 9);

    test('the page text wins', () {
      final core = _core(
        artefact: SourceArtefact(
          type: SourceArtefactType.textPaste,
          payload: 'inklistrat',
          fetchedAt: fetched,
        ),
      );
      expect(core.originalSourceText, _page);
    });

    test('a pasted text artefact gives its payload', () {
      final core = _core(
        sourceText: null,
        artefact: SourceArtefact(
          type: SourceArtefactType.textPaste,
          payload: 'inklistrat',
          fetchedAt: fetched,
        ),
      );
      expect(core.originalSourceText, 'inklistrat');
      expect(
        Recipe(core: core, type: RecipeType.personal).originalSourceText,
        'inklistrat',
      );
    });

    test('a link artefact without page text gives null, not the address', () {
      final core = _core(
        sourceText: null,
        artefact: SourceArtefact(
          type: SourceArtefactType.url,
          payload: _url,
          fetchedAt: fetched,
        ),
      );
      expect(core.originalSourceText, isNull);
    });
  });

  group('the recipe form', () {
    test('an imported recipe saved from the form keeps the text in memory', () {
      final state = RecipeFormState(initialRecipe: _recipe())
        ..setTitle('Laxpudding med dill');
      addTearDown(state.dispose);
      expect(state.sourceText, _page);
      expect(state.originalSourceText, _page);
      expect(state.createRecipe().sourceText, _page);
    });

    test('a new source address keeps the text', () {
      final state = RecipeFormState(initialRecipe: _recipe())
        ..setSourceUrl('https://annan.se/recept');
      addTearDown(state.dispose);
      expect(state.createRecipe().sourceText, _page);
    });

    test('reset clears it', () {
      final state = RecipeFormState(initialRecipe: _recipe())..resetForm();
      addTearDown(state.dispose);
      expect(state.sourceText, isNull);
      expect(state.createRecipe().sourceText, isNull);
    });

    test('a saved and restored draft keeps it', () async {
      final first = RecipeFormState(initialRecipe: _recipe());
      final data = first.serializeFormData();
      first.dispose();

      SharedPreferences.setMockInitialValues({
        'recipe_draft_st1': jsonEncode(data),
      });
      final restored = RecipeFormState();
      addTearDown(restored.dispose);
      expect(await restored.loadFromDraft('st1'), isTrue);
      expect(restored.createRecipe().sourceText, _page);
    });

    test('a draft without the key keeps the loaded recipe text', () async {
      final first = RecipeFormState(initialRecipe: _recipe());
      final data = first.serializeFormData()..remove('sourceText');
      first.dispose();
      SharedPreferences.setMockInitialValues({
        'recipe_draft_st2': jsonEncode(data),
      });
      final restored = RecipeFormState(initialRecipe: _recipe());
      addTearDown(restored.dispose);
      expect(await restored.loadFromDraft('st2'), isTrue);
      expect(restored.createRecipe().sourceText, _page);
    });
  });

  group('attachStoredSourceText', () {
    const stored = 'Lagrad sidtext';

    test('shows the stored text as the original and saves none', () {
      final state = RecipeFormState(
        initialRecipe: _recipe(sourceText: null),
      );
      addTearDown(state.dispose);
      var notified = 0;
      state.addListener(() => notified++);

      state.attachStoredSourceText(stored);

      expect(notified, 1);
      expect(state.originalSourceText, stored);
      expect(state.sourceText, isNull);
      expect(state.createRecipe().sourceText, isNull);
      expect(state.serializeFormData()['sourceText'], isNull);
      expect(jsonEncode(state.serializeFormData()), isNot(contains(stored)));
    });

    test('the form\'s own page text wins over a stored one', () {
      final state = RecipeFormState(initialRecipe: _recipe());
      addTearDown(state.dispose);
      state.attachStoredSourceText(stored);
      expect(state.originalSourceText, _page);
      expect(state.createRecipe().sourceText, _page);
    });

    test('null or empty takes it away again', () {
      final state = RecipeFormState(initialRecipe: _recipe(sourceText: null));
      addTearDown(state.dispose);
      state.attachStoredSourceText(stored);
      state.attachStoredSourceText('');
      expect(state.originalSourceText, isNull);
      state.attachStoredSourceText(stored);
      state.attachStoredSourceText(null);
      expect(state.originalSourceText, isNull);
    });

    test('reset forgets it', () {
      final state = RecipeFormState(initialRecipe: _recipe(sourceText: null))
        ..attachStoredSourceText(stored)
        ..resetForm();
      addTearDown(state.dispose);
      expect(state.originalSourceText, isNull);
    });
  });

  group('a duplicate import', () {
    final incoming = Recipe(
      core: _core(sourceUrl: 'https://annan.se/recept', sourceText: 'Ny text'),
      type: RecipeType.personal,
    );
    // As the app holds an existing recipe: read from the server, no text.
    final existing = _recipe(sourceText: null);

    test('replace takes the new text, which the save then writes', () {
      final replaced = DuplicateMergeResult(
        choice: DuplicateMergeChoice.replaceWithNew,
        existingRecipe: existing,
        newRecipe: incoming,
        similarityScore: 0.9,
      ).buildReplacedRecipe();
      expect(replaced.sourceText, 'Ny text');
    });

    // "Ersätt" with an import that kept no page text: the saved recipe
    // carries none, so the save leaves the earlier stored text as it is
    // (pinned on the repository in firebase_recipe_repository_source_text_test).
    test('replace with an import without text carries none', () {
      final replaced = DuplicateMergeResult(
        choice: DuplicateMergeChoice.replaceWithNew,
        existingRecipe: existing,
        newRecipe: Recipe(
          core: _core(sourceUrl: 'https://annan.se/recept', sourceText: null),
          type: RecipeType.personal,
        ),
        similarityScore: 0.9,
      ).buildReplacedRecipe();
      expect(replaced.sourceText, isNull);
    });

    test('merge takes the text of the source that won', () {
      final merged = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: incoming,
        similarityScore: 0.9,
      ).buildMergedRecipe();
      expect(merged.sourceText, 'Ny text');

      final keptOld = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: Recipe(
          core: _core(sourceUrl: null, sourceText: null),
          type: RecipeType.personal,
        ),
        similarityScore: 0.9,
      ).buildMergedRecipe();
      expect(keptOld.sourceText, isNull);
    });
  });
}
