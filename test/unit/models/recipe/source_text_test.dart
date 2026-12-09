/// `RecipeCore.sourceText` is the page text a link import read. It stays
/// with the owner's own recipe and never travels to a copy, a menu or a
/// suggestion someone else reads. Each test drives the real writer of one path.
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

/// True when [value] holds the key `sourceText` at any depth.
bool _hasSourceTextKey(Object? value) {
  if (value is Map) {
    return value.containsKey('sourceText') ||
        value.values.any(_hasSourceTextKey);
  }
  if (value is List) return value.any(_hasSourceTextKey);
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => TestServiceLocator.initialize());

  group('RecipeCore.sourceText', () {
    test('is null on recipes saved before the field existed', () {
      final json = _core().toJson()..remove('sourceText');
      expect(RecipeCore.fromJson(json).sourceText, isNull);
      final map = _core().toFirestore()..remove('sourceText');
      expect(RecipeCore.fromMap('r1', map).sourceText, isNull);
    });

    test('copyWith keeps it unless set, and an explicit null clears it', () {
      final core = _core();
      expect(core.copyWith(title: 'Ny titel').sourceText, _page);
      expect(core.copyWith(sourceText: null).sourceText, isNull);
      expect(_recipe().copyWith(title: 'Ny').sourceText, _page);
      expect(_recipe().copyWith(sourceText: null).sourceText, isNull);
    });

    test('survives toJson/fromJson and toFirestore/fromMap', () {
      final core = _core();
      expect(RecipeCore.fromJson(core.toJson()).sourceText, _page);
      expect(RecipeCore.fromMap('r1', core.toFirestore()).sourceText, _page);
      expect(Recipe.fromJson(_recipe().toJson()).sourceText, _page);
    });

    test('a value that is not a string reads as null', () {
      final json = _core().toJson()..['sourceText'] = 42;
      expect(RecipeCore.fromJson(json).sourceText, isNull);
      final map = _core().toFirestore()..['sourceText'] = ['x'];
      expect(RecipeCore.fromMap('r1', map).sourceText, isNull);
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

  group('paths that hand the recipe to someone else drop it', () {
    test('a menu dish has no sourceText key', () {
      final dish = RecipeSerialization.toMenuDish(_recipe());
      expect(dish.containsKey('sourceText'), isFalse);
      expect(dish['title'], 'Laxpudding');
    });

    test('the shared JSON has no sourceText and otherwise equals toJson', () {
      final recipe = _recipe();
      final shared = RecipeSerialization.toSharedJson(recipe);
      final own = recipe.toJson();
      expect(_hasSourceTextKey(own), isTrue);
      expect(_hasSourceTextKey(shared), isFalse);
      expect(
        jsonEncode(shared),
        jsonEncode(RecipeCore.withoutOwnerOnly(own)),
      );
      final ownCore = Map<String, dynamic>.from(own['core'] as Map)
        ..remove('sourceText');
      expect(jsonEncode(shared['core']), jsonEncode(ownCore));
      expect(shared['type'], own['type']);
    });

    test('a live recipe and an edit suggestion carry no sourceText', () {
      final recipe = _recipe();
      expect(
        _hasSourceTextKey(realtime.RecipeSerialization.serializeRecipe(recipe)),
        isFalse,
      );
      final suggestion = RealtimeRecipe.fromRecipe(
        recipe: recipe,
        ownerId: 'owner',
        ownerDisplayName: '',
      ).toFirestore();
      expect(_hasSourceTextKey(suggestion), isFalse);
      expect(_hasSourceTextKey(recipe.toFirestore()), isTrue);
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
      expect(shared.recipeSnapshot!.sourceText, _page);
      expect(shared.createImportRecipe(newOwnerId: 'bob')!.sourceText, isNull);
    });

    test(
      'a new personal recipe keeps its own text and drops a foreign one',
      () {
        final own = _recipe(createdBy: 'u1');
        expect(
          RecipeFactory.newPersonalFrom(own, ownerId: 'u1').sourceText,
          _page,
        );
        expect(
          RecipeFactory.newPersonalFrom(own, ownerId: 'u2', id: 'x').sourceText,
          isNull,
        );
      },
    );

    test('an offline copy keeps its own text and drops a foreign one', () {
      Recipe copyFor(String createdBy) => Recipe.fromJson(
        ownCopyOfRecipeJson(
          _recipe(createdBy: createdBy).toJson(),
          id: 'new-id',
          userId: 'me',
        ),
      );
      expect(copyFor('me').sourceText, _page);
      expect(copyFor('someone-else').sourceText, isNull);
    });

    test('the simple export and the compressed form do not carry it', () {
      final recipe = _recipe();
      expect(
        _hasSourceTextKey(RecipeSerialization.toSimpleExport(recipe)),
        isFalse,
      );
      expect(
        RecipeSerialization.toCompressed(recipe).values,
        isNot(contains(_page)),
      );
    });
  });

  group('the recipe form', () {
    test('an imported recipe saved from the form keeps the text', () {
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

  group('a duplicate import', () {
    final incoming = Recipe(
      core: _core(sourceUrl: 'https://annan.se/recept', sourceText: 'Ny text'),
      type: RecipeType.personal,
    );

    test('replace takes the new text', () {
      final replaced = DuplicateMergeResult(
        choice: DuplicateMergeChoice.replaceWithNew,
        existingRecipe: _recipe(),
        newRecipe: incoming,
        similarityScore: 0.9,
      ).buildReplacedRecipe();
      expect(replaced.sourceText, 'Ny text');
    });

    test('merge takes the text of the source that won', () {
      final merged = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: _recipe(),
        newRecipe: incoming,
        similarityScore: 0.9,
      ).buildMergedRecipe();
      expect(merged.sourceText, 'Ny text');

      final keptOld = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: _recipe(),
        newRecipe: Recipe(
          core: _core(sourceUrl: null, sourceText: null),
          type: RecipeType.personal,
        ),
        similarityScore: 0.9,
      ).buildMergedRecipe();
      expect(keptOld.sourceText, _page);
    });
  });
}
