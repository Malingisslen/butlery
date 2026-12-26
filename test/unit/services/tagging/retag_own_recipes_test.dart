/// BUT-2704: what the retagging after a household answer and "Uppdatera alla
/// recept" share. A save replaces the whole recipe, so one edited or deleted
/// since the run read it must not be written back as it was.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/retag_own_recipes.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService;

void main() {
  late TaggingService tagging;
  late List<Recipe> own;
  late List<Recipe> saved;
  late bool sameAccount;
  late void Function() onSaved;
  late void Function() onNow;

  setUpAll(() async {
    tagging = TaggingService(
      lookupService: IngredientLookupService(
        ingredientRepository: await registrySnapshot(),
        userIngredientRepository: NoUserIngredients(),
      ),
      permissionService: FakePermissionService(),
    );
  });

  setUp(() {
    own = [];
    saved = [];
    sameAccount = true;
    onSaved = () {};
    onNow = () {};
  });

  void add(int count) => own = [
    for (var i = 0; i < count; i++)
      RecipeFactory.build(id: 'r$i', ingredients: ['1 dl mjölk']),
  ];

  Future<int> run({Future<bool> Function(Recipe)? editedIsDue}) =>
      retagOwnRecipes(
        tagging: tagging,
        userId: 'u1',
        isSameAccount: () => sameAccount,
        getRecipes: () async => [...own],
        now: (recipe) {
          final live = own.where((r) => r.id == recipe.id).firstOrNull;
          onNow();
          return live;
        },
        saveRecipe: (recipe) async {
          saved.add(recipe);
          onSaved();
          return true;
        },
        editedIsDue: editedIsDue,
      );

  /// Renames r10 and deletes r11 once the first batch of ten is saved.
  void editBetweenBatches() {
    add(12);
    onSaved = () {
      if (saved.length != 10) return;
      own = [
        for (final r in own)
          if (r.id == 'r10')
            r.copyWith(title: 'Nytt namn')
          else if (r.id != 'r11')
            r,
      ];
    };
  }

  test('between two batches: the edited recipe is saved as it is now, the '
      'deleted one not at all', () async {
    editBetweenBatches();

    expect(await run(), 11);

    expect(saved.map((r) => r.id), [for (var i = 0; i < 11; i++) 'r$i']);
    expect(saved.last.title, 'Nytt namn');
    expect(saved.every((r) => r.tagResult != null), isTrue);
  });

  test('an edited recipe the caller says is not due is left as it is, and '
      'only edited ones are asked about', () async {
    editBetweenBatches();
    final asked = <String>[];

    final count = await run(
      editedIsDue: (r) async {
        asked.add(r.id);
        return false;
      },
    );

    expect(count, 10);
    expect(asked, ['r10']);
    expect(saved.map((r) => r.id), isNot(contains('r10')));
  });

  test('a recipe deleted while its own batch is tagged is not saved', () async {
    add(3);
    var looks = 0;
    onNow = () {
      // The third look is the last before the batch is tagged.
      if (++looks == 3) own = own.where((r) => r.id != 'r1').toList();
    };

    expect(await run(), 2);
    expect(saved.map((r) => r.id), ['r0', 'r2']);
  });

  test('nothing is saved once another account is signed in', () async {
    add(12);
    onSaved = () {
      if (saved.length == 10) sameAccount = false;
    };

    expect(await run(), 10);
    expect(saved, hasLength(10));
  });
}
