/// BUT-2519: a baked-in part with status `missing` must survive every copy and
/// serialize path, because a dish with a missing part is read as "ej
/// kontrollerat" by allergen checks. Each test drives the real reader/writer
/// of one path.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/realtime/recipe_serialization.dart' as realtime;
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/services/offline/queued_recipe_copy.dart';

import '../../../infrastructure/factories/recipe_factory.dart' as fixtures;

const _ready = EmbeddedPart(
  heading: 'Pot au feu',
  sourceTitle: 'Pot au feu (original)',
  status: EmbeddedPartStatus.ready,
  sourceRecipeId: 'r-pot',
  scale: 0.5,
  sourceIngredients: ['2 dl buljong'],
  sourceInstructions: ['Koka'],
  sourceFingerprint: 'fp-1',
);

const _missing = EmbeddedPart(
  heading: 'Dillsås',
  sourceTitle: 'Dillsås',
  status: EmbeddedPartStatus.missing,
);

Recipe _dish({String createdBy = 'owner'}) => Recipe(
  core: RecipeCore(
    id: 'dish',
    title: 'Dillkött',
    description: '',
    ingredients: const ['500 g kött', '2 dl buljong', '1 dl dill'],
    instructions: const ['Koka köttet', 'Koka buljongen', 'Rör ihop sås'],
    instructionSections: const ['', 'Pot au feu', 'Dillsås'],
    embeddedParts: const [_ready, _missing],
    mealType: 'Middag',
    createdBy: createdBy,
  ),
  type: RecipeType.personal,
);

void _expectKept(RecipeCore core) {
  expect(core.instructionSections, ['', 'Pot au feu', 'Dillsås']);
  expect(core.embeddedParts!.map((p) => p.heading), [
    'Pot au feu',
    'Dillsås',
  ]);
  expect(core.embeddedParts!.map((p) => p.status), [
    EmbeddedPartStatus.ready,
    EmbeddedPartStatus.missing,
  ]);
  expect(core.hasMissingParts, isTrue);
}

void _expectLinkStripped(RecipeCore core) {
  _expectKept(core);
  for (final p in core.embeddedParts!) {
    expect(p.sourceRecipeId, isNull);
    expect(p.sourceIngredients, isEmpty);
    expect(p.sourceInstructions, isEmpty);
    expect(p.sourceFingerprint, isNull);
  }
  // What the dish needs stays.
  expect(core.embeddedParts!.first.scale, 0.5);
  expect(core.embeddedParts!.first.sourceTitle, 'Pot au feu (original)');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the status is read back as written, and one this version does not '
      'know still holds back "fri från"', () {
    for (final status in EmbeddedPartStatus.values) {
      final part = EmbeddedPart(
        heading: 'x',
        sourceTitle: 'x',
        status: status,
      );
      expect(EmbeddedPart.fromRaw(part.toMap()).status, status);
    }
    final unknown = EmbeddedPart.fromRaw({
      ...EmbeddedPart.unreadFood.toMap(),
      'status': 'nytt',
    });
    expect(unknown.withholdsFree, isTrue);
    expect(EmbeddedPart.unreadFood.isMissing, isFalse);
  });

  group('both fields survive', () {
    test('a shared recipe V1 snapshot', () {
      final shared = SharedRecipe.fromMap('s1', {
        'recipeSnapshot': _dish().core.toJson(),
      });

      _expectKept(shared.recipe!.core);
    });

    test('a shared menu snapshot', () {
      final menu = SharedMenu.fromMap('m1', {
        'menuSnapshot': {
          'Måndag': [_dish().core.toJson()],
        },
      });

      _expectKept(menu.menuSnapshot.values.single.single.core);
    });

    test('a simple import', () {
      final core = _dish().core;
      final imported = RecipeSerialization.fromSimpleImport({
        'title': core.title,
        'ingredients': core.ingredients,
        'instructions': core.instructions,
        'instructionSections': core.instructionSections,
        'embeddedParts': [for (final p in core.embeddedParts!) p.toMap()],
      });

      _expectKept(imported.core);
    });

    test('the compressed form', () {
      final back = RecipeSerialization.fromCompressed(
        RecipeSerialization.toCompressed(_dish()),
      );

      _expectKept(back.core);
    });

    test('the compressed form of a plain recipe adds neither key', () {
      final plain = fixtures.RecipeFactory.build(title: 'Pannkakor');
      final compressed = RecipeSerialization.toCompressed(plain);

      expect(compressed.containsKey('is'), isFalse);
      expect(compressed.containsKey('ep'), isFalse);
    });

    test('the realtime deserializer', () {
      final back = realtime.RecipeSerialization.deserializeRecipe(
        realtime.RecipeSerialization.serializeRecipe(_dish()),
        'fallback',
      );

      _expectKept(back.core);
    });

    test('an unreadable embeddedParts in a snapshot still reads missing', () {
      final data = _dish().core.toJson()..['embeddedParts'] = 'garbage';

      expect(
        SharedRecipe.fromMap('s1', {
          'recipeSnapshot': data,
        }).recipe!.hasMissingParts,
        isTrue,
      );
      expect(
        realtime.RecipeSerialization.deserializeRecipe(
          data,
          'x',
        ).hasMissingParts,
        isTrue,
      );
    });
  });

  group('a copy for another owner keeps status, not the source link', () {
    test('RealtimeRecipe.createPersonalCopy', () {
      final live = RealtimeRecipe(
        id: 'rt1',
        ownerId: 'owner',
        ownerDisplayName: 'Anna',
        participants: const {},
        lastEditedBy: 'owner',
        lastEditedByDisplayName: 'Anna',
        recipe: _dish(),
      );

      _expectLinkStripped(live.createPersonalCopy(newOwnerId: 'other').core);
    });

    test('RecipeFactory.createPersonalCopy', () {
      final copy = RecipeFactory.createPersonalCopy(
        _dish(),
        newOwnerId: 'other',
      );

      _expectLinkStripped(copy.core);
    });

    test('SharedRecipe.createImportRecipe from a V1 snapshot', () {
      final shared = SharedRecipe.fromMap('s1', {
        'recipeSnapshot': _dish().core.toJson(),
      });

      _expectLinkStripped(
        shared.createImportRecipe(newOwnerId: 'other')!.core,
      );
    });
  });

  group('toMenuDish', () {
    test('keeps parts and status, drops the link and the row copy', () {
      final dish = RecipeSerialization.toMenuDish(_dish());

      final parts = (dish['embeddedParts'] as List).cast<Map>();
      expect(parts.map((p) => p['status']), ['ready', 'missing']);
      expect(dish['instructionSections'], ['', 'Pot au feu', 'Dillsås']);
      for (final p in parts) {
        expect(p.containsKey('sourceRecipeId'), isFalse);
        expect(p.containsKey('sourceIngredients'), isFalse);
        expect(p.containsKey('sourceInstructions'), isFalse);
        expect(p.containsKey('sourceFingerprint'), isFalse);
      }
    });

    test('a dish without parts gets no embeddedParts key', () {
      final dish = RecipeSerialization.toMenuDish(
        fixtures.RecipeFactory.build(title: 'Pannkakor'),
      );

      expect(dish.containsKey('embeddedParts'), isFalse);
    });
  });

  group('ownCopyOfRecipeJson', () {
    test("someone else's dish loses the source link, keeps status", () {
      final copy = Recipe.fromJson(
        ownCopyOfRecipeJson(
          _dish(createdBy: 'someone-else').toJson(),
          id: 'new-id',
          userId: 'me',
        ),
      );

      _expectLinkStripped(copy.core);
    });

    test("one's own dish keeps the link to one's own recipe", () {
      final copy = Recipe.fromJson(
        ownCopyOfRecipeJson(
          _dish(createdBy: 'me').toJson(),
          id: 'new-id',
          userId: 'me',
        ),
      );

      _expectKept(copy.core);
      expect(copy.core.embeddedParts!.first.sourceRecipeId, 'r-pot');
    });
  });
}
