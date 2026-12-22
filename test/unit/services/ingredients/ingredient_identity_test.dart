import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IngredientIdentity.same', () {
    const same = [
      ('hackad lök', 'lök'),
      ('tomater', 'tomat'),
      ('Lök', 'lok'),
      ('gul lök (ca 1 st)', 'gul lök'),
      ('finhackad persilja', 'persilja'),
      ('stora potatisar', 'potatis'),
      ('Arla mellanmjölk', 'mellanmjölk'),
      ('krossade tomater Mutti', 'krossade tomater'),
      ('ICA Basic gul lök', 'lök'),
      ('Zeta kapris', 'kapris'),
      ('röd lök', 'rödlök'),
      ('röda lökar', 'rödlök'),
      ('gullök', 'lök'),
      ('gula lökar', 'lök'),
      ('matlök', 'lök'),
      ('svarta bönor', 'svart böna'),
      ('gul stor lök', 'lök'),
      ('svart peppar', 'peppar'),
      ('mjölk (laktosfri)', 'laktosfri mjölk'),
      ('mjölk, laktosfri', 'laktosfri mjölk'),
      ('mjölk utan laktos', 'laktosfri mjölk'),
      ('Mjölk (minus L)', 'laktosfri mjölk'),
      ('Valio laktosfri mjölk', 'laktosfri mjölk'),
      ('glutenfritt mjöl', 'mjöl (gluten-fri)'),
      ('flour (gluten free)', 'gluten-free flour'),
      ('yoghurt (Alpro)', 'Alpro yoghurt'),
      ('Alpro sojayoghurt', 'sojayoghurt'),
      ('ost (veganskt)', 'vegansk ost'),
      ('vatten (till riset)', 'vatten'),
      ('citron (till fisk)', 'citron'),
      ('lök (ärtstora bitar)', 'lök'),
      ('salt (till mandelmassan)', 'salt'),
      ('grädde (valfri sort)', 'grädde'),
      ('mjölk (Arla)', 'mjölk'),
    ];
    for (final (a, b) in same) {
      test('"$a" is "$b"', () => expect(IngredientIdentity.same(a, b), isTrue));
    }

    const different = [
      ('mjölk', 'mjöl'),
      ('ägg', 'äggula'),
      ('socker', 'sock'),
      ('rökt lax', 'lax'),
      ('soltorkade tomater', 'tomater'),
      ('torkade tomater', 'tomater'),
      ('krossade tomater', 'tomat'),
      ('Felix ketchup', 'Felix'),
      ('röd lök', 'lök'),
      ('rödlök', 'lök'),
      ('rödlök', 'gul lök'),
      ('svarta bönor', 'vita bönor'),
      ('röd paprika', 'grön paprika'),
      ('mörk choklad', 'ljus choklad'),
      ('vit lök', 'vitlök'),
      ('vitpeppar', 'peppar'),
      ('mjölk (laktosfri)', 'mjölk'),
      ('mjölk (gärna laktosfri)', 'mjölk'),
      ('mjölk (laktosfri', 'mjölk'),
      ('mjölk (fri från laktos)', 'mjölk'),
      ('mjölk (mjölkfri)', 'laktosfri mjölk'),
      ('mjölk (havre)', 'mjölk'),
      ('mjölk (havredryck)', 'mjölk'),
      ('mjölk (Oatly)', 'mjölk'),
      ('grädde (soja)', 'grädde'),
      ('grädde (soja, till såsen)', 'grädde'),
      ('grädde (växtbaserad)', 'grädde'),
      ('grädde (växtbaserad)', 'laktosfri grädde'),
      ('Alpro yoghurt', 'yoghurt'),
      ('yoghurt (Alpro)', 'yoghurt'),
      ('Valio yoghurt', 'yoghurt'),
      ('pasta (glutenfri)', 'pasta'),
      ('pasta (utan gluten)', 'pasta'),
      ('majonnäs (äggfri)', 'majonnäs'),
      ('milk (dairy-free)', 'milk'),
      ('glass (mjölk- och äggfri)', 'glass (äggfri)'),
      ('kaka (nöt- och glutenfri)', 'kaka (glutenfri)'),
      ('glass (utan mjölk och ägg)', 'glass (mjölkfri)'),
      ('glass (fri från mjölk och ägg)', 'glass (mjölkfri)'),
      ('kaka (utan gluten, ägg)', 'kaka (glutenfri)'),
      ('mjölk (ej laktosfri)', 'laktosfri mjölk'),
      ('färs (vegofärs)', 'färs'),
      ('färs (quorn)', 'färs'),
      ('mjölk (ärtdryck)', 'mjölk'),
      ('grädde (risgrädde)', 'grädde'),
      ('grädde (Planti)', 'grädde'),
    ];
    for (final (a, b) in different) {
      test(
        '"$a" is not "$b"',
        () => expect(IngredientIdentity.same(a, b), isFalse),
      );
    }
  });

  group('IngredientIdentity.sameItem', () {
    test('the same id is one item although the names differ', () {
      // "rödlök" and "lök" have different name keys; only the id joins them.
      expect(IngredientIdentity.same('rödlök', 'lök'), isFalse);
      expect(
        IngredientIdentity.sameItem('rödlök', 'onion', 'lök', 'onion'),
        isTrue,
      );
    });

    test('without ids the names decide, as before rows carried an id', () {
      expect(IngredientIdentity.sameItem('gul lök', null, 'lök', null), isTrue);
      expect(IngredientIdentity.sameItem('rödlök', null, 'lök', null), isFalse);
      expect(
        IngredientIdentity.sameItem('rödlök', 'onion', 'lök', null),
        isFalse,
      );
      expect(
        IngredientIdentity.sameItem('rödlök', null, 'lök', 'onion'),
        isFalse,
      );
    });

    test('a shared id does not join an ordinary and a free-from product', () {
      expect(
        IngredientIdentity.sameItem('mjölk (laktosfri)', 'm', 'mjölk', 'm'),
        isFalse,
      );
      expect(
        IngredientIdentity.sameItem('Alpro yoghurt', 'y', 'yoghurt', 'y'),
        isFalse,
      );
      for (final joined in ['veganmajonnäs', 'gf-majonnäs', 'äggfrimajonnäs']) {
        expect(
          IngredientIdentity.sameItem(joined, 'm', 'majonnäs', 'm'),
          isFalse,
          reason: joined,
        );
      }
    });

    test('a plant brand or low lactose counts outside a parenthesis too', () {
      for (final (special, ordinary) in [
        ('Planti yoghurt', 'yoghurt'),
        ('Violife ost', 'ost'),
        ('Naturli smör', 'smör'),
        ('Oatly grädde', 'grädde'),
        ('laktosreducerad mjölk', 'mjölk'),
        ('låglaktos mjölk', 'mjölk'),
        ('laktosbefriad grädde', 'grädde'),
        ('laktosreducerad mjölk', 'laktosfri mjölk'),
      ]) {
        expect(
          IngredientIdentity.sameItem(special, 'x', ordinary, 'x'),
          isFalse,
          reason: '$special / $ordinary',
        );
      }
      expect(
        IngredientIdentity.same('laktosbefriad grädde', 'grädde (laktosfri)'),
        isTrue,
      );
      expect(IngredientIdentity.same('Oatly havredryck', 'havredryck'), isTrue);
    });

    test('different ids do not keep two rows of one name apart', () {
      expect(
        IngredientIdentity.sameItem(
          'bringa',
          'beef-brisket',
          'bringa',
          'lamb-brisket',
        ),
        isTrue,
      );
    });
  });

  group('IngredientIdentity.nameKey', () {
    test('folds diacritics last', () {
      expect(IngredientIdentity.nameKey('Lök'), 'lok');
    });

    test('keeps words that singularising would otherwise cut', () {
      expect(IngredientIdentity.nameKey('peppar'), 'peppar');
      expect(IngredientIdentity.nameKey('socker'), 'socker');
      expect(IngredientIdentity.nameKey('bakpulver'), 'bakpulver');
    });

    test('an empty name has an empty key', () {
      expect(IngredientIdentity.nameKey('  '), '');
    });
  });
}
