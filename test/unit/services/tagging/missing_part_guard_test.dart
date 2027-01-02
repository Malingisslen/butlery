// A dish with a missing baked-in part can never read FREE; the guard only ever
// turns FREE into UNKNOWN.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

const _missing = EmbeddedPart(
  heading: 'Sås',
  sourceTitle: 'Sås',
  status: EmbeddedPartStatus.missing,
);
const _ready = EmbeddedPart(
  heading: 'Pot au feu',
  sourceTitle: 'Pot au feu',
  status: EmbeddedPartStatus.ready,
);

Recipe _recipe([List<EmbeddedPart>? parts]) =>
    RecipeFactory.build(id: 'r1').copyWith(embeddedParts: parts);

TagResult _result() => TagResult(
  tags: const {'a'},
  allergenStatus: const {
    'gluten': TriState.free,
    'dairy': TriState.contains,
    'nuts': TriState.unknown,
  },
  dietaryStatus: const {
    'vegetarisk': TriState.free,
    'vegansk': TriState.contains,
    'laktosfri': TriState.unknown,
  },
  coverage: 1.0,
  generatedAt: DateTime(2026),
  generatorVersion: '9.9.9',
);

void main() {
  group('MissingPartGuard.cap', () {
    test('FREE becomes UNKNOWN while a part is missing', () {
      expect(
        MissingPartGuard.cap(_recipe([_ready, _missing]), TriState.free),
        TriState.unknown,
      );
    });

    test('FREE becomes UNKNOWN when the import may have left a food '
        'unread', () {
      expect(
        MissingPartGuard.cap(
          _recipe([_ready, EmbeddedPart.unreadFood]),
          TriState.free,
        ),
        TriState.unknown,
      );
    });

    test('CONTAINS and UNKNOWN stand while a part is missing', () {
      final recipe = _recipe([_missing]);
      expect(
        MissingPartGuard.cap(recipe, TriState.contains),
        TriState.contains,
      );
      expect(MissingPartGuard.cap(recipe, TriState.unknown), TriState.unknown);
    });

    test('FREE stands with no parts, no list, or only ready parts', () {
      for (final recipe in [
        _recipe(),
        _recipe([]),
        _recipe([_ready]),
      ]) {
        expect(MissingPartGuard.cap(recipe, TriState.free), TriState.free);
      }
    });
  });

  group('MissingPartGuard.capOwn', () {
    test("a person's FREE falls only when a whole part is gone", () {
      for (final (parts, shown) in [
        ([EmbeddedPart.unreadFood], TriState.free),
        ([_missing], TriState.unknown),
        ([EmbeddedPart.unreadFood, _missing], TriState.unknown),
      ]) {
        expect(MissingPartGuard.capOwn(_recipe(parts), TriState.free), shown);
      }
    });
  });

  group('MissingPartGuard.capResult', () {
    test('every FREE allergen and diet becomes UNKNOWN, the rest is kept', () {
      final capped = MissingPartGuard.capResult(_recipe([_missing]), _result());

      expect(capped.allergenStatus, {
        'gluten': TriState.unknown,
        'dairy': TriState.contains,
        'nuts': TriState.unknown,
      });
      expect(capped.dietaryStatus, {
        'vegetarisk': TriState.unknown,
        'vegansk': TriState.contains,
        'laktosfri': TriState.unknown,
      });
      expect(capped.tags, {'a'});
      expect(capped.generatorVersion, '9.9.9');
    });

    test('without a missing part the very same result comes back', () {
      final result = _result();
      expect(MissingPartGuard.capResult(_recipe(), result), same(result));
      expect(
        MissingPartGuard.capResult(_recipe([_ready]), result),
        same(result),
      );
    });
  });
}
