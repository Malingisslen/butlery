/// [SubstitutionSafetyFilter] keeps a substitute only when the lexicon can
/// vouch for it against every household allergen key, and reads a recipe line
/// as contains / clear / unknown, never folding unknown into either.
///
/// The lookup is the REAL [IngredientLookupService] over stubbed repositories
/// holding real [IngredientData] rows, so parsing, the BUT-2234 dish-compound
/// path and the user-row override run as in production.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

class _MockIngredientRepository extends Mock implements IngredientRepository {}

class _MockUserIngredientRepository extends Mock
    implements UserIngredientRepository {}

class _MockLookupService extends Mock implements IngredientLookupService {}

IngredientData _row(String id, String swedish, Set<String> properties) =>
    IngredientData(
      id: id,
      swedish: swedish,
      english: id,
      group: 'test',
      properties: properties,
    );

// Keyed by the cleaned name the lookup asks for (å/ä/ö folded to a/a/o).
final Map<String, IngredientData> _lexicon = {
  'gradde': _row('cream', 'grädde', {'dairy', 'contains-lactose'}),
  'havregradde': _row('oat-cream', 'havregrädde', {'plant-based'}),
  'mjolk': _row('milk', 'mjölk', {'dairy', 'contains-lactose'}),
  'laktosfri mjolk': _row('lactose-free-milk', 'laktosfri mjölk', {'dairy'}),
  'mandelmjolk': _row('almond-milk', 'mandelmjölk', {'tree-nut'}),
  'smor': _row('butter', 'smör', {'dairy', 'contains-lactose'}),
  'raka': _row('shrimp', 'räka', {'crustacean', 'shellfish', 'seafood'}),
  'skaldjursfond': _row('seafood-stock', 'skaldjursfond', {'seafood'}),
  'margarin': _row('margarine', 'margarin', {'plant-based'}),
};

IngredientSubstitution _sub(String name) =>
    IngredientSubstitution(name: name, ratio: 1.0);

void main() {
  late _MockIngredientRepository repo;
  late _MockUserIngredientRepository userRepo;
  late IngredientLookupService lookup;
  late List<String> asked;

  SubstitutionSafetyFilter filter({String? uid}) => SubstitutionSafetyFilter(
    lookupService: lookup,
    currentUserId: () => uid,
  );

  setUp(() {
    asked = [];
    repo = _MockIngredientRepository();
    userRepo = _MockUserIngredientRepository();
    when(() => repo.findByName(any())).thenAnswer((inv) async {
      final name = inv.positionalArguments.first as String;
      asked.add(name);
      return _lexicon[name];
    });
    when(() => repo.findByAlias(any())).thenAnswer((_) async => []);
    when(() => repo.idsForKey(any())).thenAnswer((_) async => {});
    when(() => repo.idsNear(any())).thenAnswer((_) async => {});
    when(
      () => userRepo.findByName(any(), any()),
    ).thenAnswer((_) async => null);
    lookup = IngredientLookupService(
      ingredientRepository: repo,
      userIngredientRepository: userRepo,
    );
  });

  group('allowedFor', () {
    test('with a diet and no allergen, a compound read as its base '
        'ingredient is left out', () async {
      when(() => repo.findByName('blomkal')).thenAnswer(
        (_) async => _row('cauliflower', 'blomkål', {'plant-based'}),
      );
      final kept = await filter().allowedFor(
        candidates: [_sub('blomkålsgrädde'), _sub('blomkål')],
        allergenKeys: const {},
        dietKeys: {'vegansk'},
      );
      expect(kept.map((s) => s.name), ['blomkål']);
    });

    test('keeps only what every diet reads free of', () async {
      final kept = await filter().allowedFor(
        candidates: [_sub('smör'), _sub('havregrädde'), _sub('okänd sak')],
        allergenKeys: const {},
        dietKeys: {'vegansk'},
      );
      expect(kept.map((s) => s.name), ['havregrädde']);
    });

    test('an allergen rules a substitute out whatever the diet says', () async {
      final kept = await filter().allowedFor(
        candidates: [_sub('mandelmjölk'), _sub('margarin')],
        allergenKeys: {'nötter'},
        dietKeys: {'vegetarisk'},
      );
      expect(kept.map((s) => s.name), ['margarin']);
    });
  });

  group('safeFor', () {
    test('keeps a known substitute with no trigger property', () async {
      final kept = await filter().safeFor(
        candidates: [_sub('havregrädde')],
        allergenKeys: {'mjölk'},
      );

      expect(kept.map((s) => s.name), ['havregrädde']);
      expect(asked, contains('havregradde'));
    });

    test(
      'removes a substitute carrying a trigger property, order kept',
      () async {
        final kept = await filter().safeFor(
          candidates: [_sub('grädde'), _sub('havregrädde'), _sub('smör')],
          allergenKeys: {'mjölk'},
        );

        expect(kept.map((s) => s.name), ['havregrädde']);
      },
    );

    test('excludes a substitute the lexicon does not know', () async {
      final kept = await filter().safeFor(
        candidates: [_sub('blomkålsgrädde'), _sub('havregrädde')],
        allergenKeys: {'mjölk'},
      );

      expect(kept.map((s) => s.name), ['havregrädde']);
      // The lookup ran for it and every name it asked for missed.
      expect(asked.where(_lexicon.containsKey), ['havregradde']);
      expect(asked.length, greaterThan(1));
    });

    test('excludes every substitute when the lookup throws', () async {
      when(
        () => repo.findByName(any()),
      ).thenThrow(StateError('unavailable'));

      final kept = await filter().safeFor(
        candidates: [_sub('havregrädde')],
        allergenKeys: {'mjölk'},
      );

      expect(kept, isEmpty);
      verify(() => repo.findByName(any())).called(greaterThan(0));
    });

    test('a dish compound read through its base row is not known', () async {
      // "räksallad" is unmatched; BUT-2234 adds the räka row to `matched`.
      // Räka has no fish property, so only the unknown line can exclude it.
      final kept = await filter().safeFor(
        candidates: [_sub('räksallad'), _sub('havregrädde')],
        allergenKeys: {'fisk'},
      );

      expect(kept.map((s) => s.name), ['havregrädde']);
      expect(asked, contains('raka'));
    });

    test('a compound read as its base ingredient is excluded', () async {
      // The parser looks "blomkålsgrädde" up as "blomkål", a clear row.
      when(() => repo.findByName('blomkal')).thenAnswer(
        (_) async => _row('cauliflower', 'blomkål', {'plant-based'}),
      );

      final kept = await filter().safeFor(
        candidates: [_sub('blomkålsgrädde'), _sub('havregrädde')],
        allergenKeys: {'mjölk'},
      );
      final rowReading = await filter().containedKeys(
        ingredientName: 'blomkålsgrädde',
        allergenKeys: {'mjölk'},
      );

      expect(kept.map((s) => s.name), ['havregrädde']);
      expect(rowReading, isA<IngredientAllergenUnknown>());
    });

    test(
      'a name the lookup shortens is excluded though its row is clear',
      () async {
        when(() => repo.findByName('blomkal')).thenAnswer(
          (_) async => _row('cauliflower', 'blomkål', {'plant-based'}),
        );

        final kept = await filter().safeFor(
          candidates: [_sub('hackad blomkål'), _sub('havregrädde')],
          allergenKeys: {'mjölk'},
        );
        final rowReading = await filter().containedKeys(
          ingredientName: 'hackad blomkål',
          allergenKeys: {'mjölk'},
        );

        expect(kept.map((s) => s.name), ['havregrädde']);
        // Premise: as a row the name reads clear.
        expect(rowReading, isA<IngredientAllergenClear>());
      },
    );

    test('a substitute offering alternatives is excluded', () async {
      final kept = await filter().safeFor(
        candidates: [_sub('havregrädde eller mandelmjölk')],
        allergenKeys: {'ägg'},
      );
      final rowReading = await filter().containedKeys(
        ingredientName: 'havregrädde eller mandelmjölk',
        allergenKeys: {'ägg'},
      );

      expect(kept, isEmpty);
      // Premise: both alternatives are known and clear of ägg.
      expect(rowReading, isA<IngredientAllergenClear>());
    });

    test('a substitute must be clear of every key', () async {
      final kept = await filter().safeFor(
        candidates: [
          _sub('mandelmjölk'),
          _sub('havregrädde'),
          _sub('grädde'),
        ],
        allergenKeys: {'mjölk', 'nötter'},
      );

      expect(kept.map((s) => s.name), ['havregrädde']);
    });

    test('with no keys the candidates come back unchanged, unread', () async {
      final candidates = [_sub('grädde'), _sub('blomkålsgrädde')];

      final kept = await filter().safeFor(
        candidates: candidates,
        allergenKeys: const {},
      );

      expect(kept.map((s) => s.name), ['grädde', 'blomkålsgrädde']);
      verifyNever(() => repo.findByName(any()));
    });

    test('lactose: lactose-free milk passes laktos but not mjölk', () async {
      final forLaktos = await filter().safeFor(
        candidates: [_sub('laktosfri mjölk'), _sub('mjölk')],
        allergenKeys: {'laktos'},
      );
      final forMjolk = await filter().safeFor(
        candidates: [_sub('laktosfri mjölk')],
        allergenKeys: {'mjölk'},
      );

      expect(forLaktos.map((s) => s.name), ['laktosfri mjölk']);
      expect(forMjolk, isEmpty);
    });

    test('a generic seafood row is withheld on the marine keys only', () async {
      final marine = await filter().safeFor(
        candidates: [_sub('skaldjursfond')],
        allergenKeys: {'skaldjur'},
      );
      final other = await filter().safeFor(
        candidates: [_sub('skaldjursfond')],
        allergenKeys: {'ägg'},
      );

      expect(marine, isEmpty);
      expect(other.map((s) => s.name), ['skaldjursfond']);
    });

    test('a food makers vary is withheld on what they may add only', () async {
      Future<List<String>> kept(String key) async => [
        for (final sub in await filter().safeFor(
          candidates: [_sub('margarin'), _sub('havregrädde')],
          allergenKeys: {key},
        ))
          sub.name,
      ];

      expect(await kept('mjölk'), ['havregrädde']);
      expect(await kept('ägg'), ['margarin', 'havregrädde']);
    });

    test('a key with no allergen config excludes every substitute', () async {
      final kept = await filter().safeFor(
        candidates: [_sub('havregrädde')],
        allergenKeys: {'mjölk', 'påhittad'},
      );

      expect(kept, isEmpty);
    });

    test("the user's own ingredient row is consulted", () async {
      when(
        () => userRepo.findByName('u1', 'havregradde'),
      ).thenAnswer((_) async => _row('own', 'havregrädde', {'dairy'}));

      final withUser = await filter(uid: 'u1').safeFor(
        candidates: [_sub('havregrädde')],
        allergenKeys: {'mjölk'},
      );

      expect(withUser, isEmpty);
      verify(() => userRepo.findByName('u1', 'havregradde')).called(1);
    });
  });

  group('containedKeys', () {
    test('names every key the line triggers, in the order given', () async {
      final reading = await filter().containedKeys(
        ingredientName: '50 g smör',
        allergenKeys: {'ägg', 'laktos', 'mjölk'},
      );

      expect(reading, isA<IngredientAllergenContains>());
      final contains = reading as IngredientAllergenContains;
      expect(contains.keys.toList(), ['laktos', 'mjölk']);
      expect(contains.lineIdentified, isTrue);
    });

    test('lactose key on milk reads contains', () async {
      final reading = await filter().containedKeys(
        ingredientName: '2 dl mjölk',
        allergenKeys: {'laktos'},
      );

      expect(reading, isA<IngredientAllergenContains>());
      expect((reading as IngredientAllergenContains).keys, {'laktos'});
    });

    test('a known line with no trigger reads clear', () async {
      final reading = await filter().containedKeys(
        ingredientName: '2 dl havregrädde',
        allergenKeys: {'mjölk', 'nötter'},
      );

      expect(reading, isA<IngredientAllergenClear>());
    });

    test('an unmatched line reads unknown', () async {
      final reading = await filter().containedKeys(
        ingredientName: '2 dl blomkålsgrädde',
        allergenKeys: {'mjölk'},
      );

      expect(reading, isA<IngredientAllergenUnknown>());
      expect(asked, isNotEmpty);
      expect(asked.where(_lexicon.containsKey), isEmpty);
    });

    test('a throwing lookup reads unknown', () async {
      when(
        () => repo.findByName(any()),
      ).thenThrow(StateError('unavailable'));

      final reading = await filter().containedKeys(
        ingredientName: '2 dl havregrädde',
        allergenKeys: {'mjölk'},
      );

      expect(reading, isA<IngredientAllergenUnknown>());
      verify(() => repo.findByName(any())).called(greaterThan(0));
    });

    test('a dish compound contains its base allergen, unidentified', () async {
      final reading = await filter().containedKeys(
        ingredientName: 'räksallad',
        allergenKeys: {'kräftdjur'},
      );

      expect(reading, isA<IngredientAllergenContains>());
      final contains = reading as IngredientAllergenContains;
      expect(contains.keys, {'kräftdjur'});
      expect(contains.lineIdentified, isFalse);
    });

    test('a dish compound with no trigger reads unknown, not clear', () async {
      final reading = await filter().containedKeys(
        ingredientName: 'räksallad',
        allergenKeys: {'fisk'},
      );

      expect(reading, isA<IngredientAllergenUnknown>());
    });

    test('a generic seafood row reads unknown on a marine key', () async {
      final reading = await filter().containedKeys(
        ingredientName: '1 dl skaldjursfond',
        allergenKeys: {'skaldjur'},
      );

      expect(reading, isA<IngredientAllergenUnknown>());
    });

    test('a key with no allergen config reads unknown', () async {
      final reading = await filter().containedKeys(
        ingredientName: '2 dl havregrädde',
        allergenKeys: {'påhittad'},
      );

      expect(reading, isA<IngredientAllergenUnknown>());
    });

    test('a lookup that returns no lines reads unknown', () async {
      // `every` over no lines is true; an empty answer must not read clear.
      final emptyLookup = _MockLookupService();
      when(
        () => emptyLookup.lookupFromRaw(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async => IngredientLookupResult.empty());
      final emptyFilter = SubstitutionSafetyFilter(lookupService: emptyLookup);

      final reading = await emptyFilter.containedKeys(
        ingredientName: 'havregrädde',
        allergenKeys: {'mjölk'},
      );

      expect(reading, isA<IngredientAllergenUnknown>());
      verify(
        () => emptyLookup.lookupFromRaw(['havregrädde'], userId: null),
      ).called(1);
    });

    test('with no keys the line reads clear, unread', () async {
      final reading = await filter().containedKeys(
        ingredientName: '2 dl grädde',
        allergenKeys: const {},
      );

      expect(reading, isA<IngredientAllergenClear>());
      verifyNever(() => repo.findByName(any()));
    });
  });
}
