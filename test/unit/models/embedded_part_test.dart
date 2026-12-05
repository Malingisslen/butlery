// A baked-in part that cannot be read must read as MISSING, never as absent or
// ready: a dropped part would let the dish read allergen-free.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';

import '../../infrastructure/factories/recipe_factory.dart';

const _ready = EmbeddedPart(
  heading: 'Pot au feu',
  sourceTitle: 'Pot au feu (original)',
  status: EmbeddedPartStatus.ready,
  sourceRecipeId: 'r-pot',
  scale: 0.5,
  sourceIngredients: ['2 dl buljong', '1 lök'],
  sourceInstructions: ['Koka', 'Servera'],
  sourceFingerprint: 'fp-1',
);

const _missing = EmbeddedPart(
  heading: 'Dillsås',
  sourceTitle: 'Dillsås',
  status: EmbeddedPartStatus.missing,
);

RecipeCore _core() => RecipeFactory.build(
  id: 'dish',
  title: 'Dillkött',
  instructions: ['Koka köttet', 'Rör ihop sås'],
).core;

void main() {
  group('EmbeddedPart', () {
    test('toMap then fromRaw gives back every field', () {
      final back = EmbeddedPart.fromRaw(_ready.toMap());

      expect(back.heading, 'Pot au feu');
      expect(back.sourceTitle, 'Pot au feu (original)');
      expect(back.status, EmbeddedPartStatus.ready);
      expect(back.sourceRecipeId, 'r-pot');
      expect(back.scale, 0.5);
      expect(back.sourceIngredients, ['2 dl buljong', '1 lök']);
      expect(back.sourceInstructions, ['Koka', 'Servera']);
      expect(back.sourceFingerprint, 'fp-1');
    });

    test('a bare part leaves its optional keys out of the stored map', () {
      expect(_missing.toMap().keys.toSet(), {
        'heading',
        'sourceTitle',
        'status',
        'scale',
      });
    });

    test('anything that is not a map reads as one missing part', () {
      for (final raw in <Object?>[
        null,
        'x',
        7,
        ['a'],
      ]) {
        final part = EmbeddedPart.fromRaw(raw);
        expect(part.status, EmbeddedPartStatus.missing, reason: '$raw');
        expect(part.isMissing, isTrue);
      }
    });

    test('an unknown or absent status reads as missing, never ready', () {
      for (final status in <Object?>['done', null, 5, 'READY', '']) {
        final part = EmbeddedPart.fromRaw({
          'heading': 'h',
          'sourceTitle': 't',
          'status': status,
        });
        expect(part.status, EmbeddedPartStatus.missing, reason: '$status');
      }
      expect(
        EmbeddedPart.fromRaw({'status': 'ready'}).status,
        EmbeddedPartStatus.ready,
      );
    });

    test('a non-positive or non-numeric scale falls back to 1', () {
      for (final scale in <Object?>[0, -2, 'two', null]) {
        expect(EmbeddedPart.fromRaw({'scale': scale}).scale, 1);
      }
      expect(EmbeddedPart.fromRaw({'scale': 2}).scale, 2.0);
    });

    test('listFromRaw: absent is no parts, a non-list is one missing part', () {
      expect(EmbeddedPart.listFromRaw(null), isNull);

      final garbage = EmbeddedPart.listFromRaw('garbage')!;
      expect(garbage, hasLength(1));
      expect(garbage.single.isMissing, isTrue);
    });

    test(
      'listFromRaw keeps position: a null entry is missing, not dropped',
      () {
        final parts = EmbeddedPart.listFromRaw([null, _ready.toMap()])!;

        expect(parts.map((p) => p.status), [
          EmbeddedPartStatus.missing,
          EmbeddedPartStatus.ready,
        ]);
      },
    );

    test(
      'withoutSourceLink drops the link to the original and keeps the rest',
      () {
        final stripped = _ready.withoutSourceLink();

        expect(stripped.sourceRecipeId, isNull);
        expect(stripped.sourceIngredients, isEmpty);
        expect(stripped.sourceInstructions, isEmpty);
        expect(stripped.sourceFingerprint, isNull);
        expect(stripped.heading, 'Pot au feu');
        expect(stripped.sourceTitle, 'Pot au feu (original)');
        expect(stripped.status, EmbeddedPartStatus.ready);
        expect(stripped.scale, 0.5);
      },
    );

    test('withoutSourceLink keeps a missing part missing', () {
      expect(_missing.withoutSourceLink().isMissing, isTrue);
    });
  });

  group('RecipeCore embeddedParts and instructionSections', () {
    RecipeCore withBoth() => _core().copyWith(
      instructionSections: ['Pot au feu', 'Dillsås'],
      embeddedParts: [_ready, _missing],
    );

    void expectBoth(RecipeCore core) {
      expect(core.instructionSections, ['Pot au feu', 'Dillsås']);
      expect(core.embeddedParts, hasLength(2));
      expect(core.embeddedParts![0].status, EmbeddedPartStatus.ready);
      expect(core.embeddedParts![0].sourceRecipeId, 'r-pot');
      expect(core.embeddedParts![1].status, EmbeddedPartStatus.missing);
    }

    test('both fields survive toFirestore then fromMap', () {
      final core = withBoth();
      expectBoth(RecipeCore.fromMap(core.id, core.toFirestore()));
    });

    test(
      'both fields survive the local cache (toJson, JSON text, fromJson)',
      () {
        final core = withBoth();
        final text = jsonEncode(core.toJson());
        expectBoth(
          RecipeCore.fromJson(jsonDecode(text) as Map<String, dynamic>),
        );
      },
    );

    test('a recipe without them stores neither key', () {
      expect(_core().toFirestore().containsKey('embeddedParts'), isFalse);
      expect(_core().toFirestore().containsKey('instructionSections'), isFalse);
      expect(_core().toJson().containsKey('embeddedParts'), isFalse);
      expect(_core().toJson().containsKey('instructionSections'), isFalse);
    });

    test(
      'copyWith keeps them when omitted and clears them on explicit null',
      () {
        final core = withBoth();

        expectBoth(core.copyWith(title: 'Annan'));

        final cleared = core.copyWith(
          instructionSections: null,
          embeddedParts: null,
        );
        expect(cleared.instructionSections, isNull);
        expect(cleared.embeddedParts, isNull);
      },
    );

    test('Recipe.copyWith carries them through to the core', () {
      final recipe = Recipe(core: withBoth(), type: RecipeType.personal);
      expectBoth(recipe.copyWith(title: 'x').core);
      expect(recipe.copyWith(embeddedParts: null).hasMissingParts, isFalse);
    });

    test('alignedInstructionSections is null when the lengths differ', () {
      final matching = _core().copyWith(instructionSections: ['a', 'b']);
      final short = _core().copyWith(instructionSections: ['a']);

      expect(matching.alignedInstructionSections, ['a', 'b']);
      expect(short.alignedInstructionSections, isNull);
      expect(_core().alignedInstructionSections, isNull);
    });

    test('hasMissingParts is true only while a part is missing', () {
      expect(_core().hasMissingParts, isFalse);
      expect(
        _core().copyWith(embeddedParts: <EmbeddedPart>[]).hasMissingParts,
        isFalse,
      );
      expect(
        _core().copyWith(embeddedParts: [_ready]).hasMissingParts,
        isFalse,
      );
      expect(
        _core().copyWith(embeddedParts: [_ready, _missing]).hasMissingParts,
        isTrue,
      );
      expect(
        Recipe(
          core: _core().copyWith(embeddedParts: [_missing]),
          type: RecipeType.personal,
        ).hasMissingParts,
        isTrue,
      );
    });

    test('a malformed stored embeddedParts reads as a missing part', () {
      final stored = _core().toFirestore()..['embeddedParts'] = 'garbage';
      expect(RecipeCore.fromMap('dish', stored).hasMissingParts, isTrue);

      final json = _core().toJson()..['embeddedParts'] = {'oops': 1};
      expect(RecipeCore.fromJson(json).hasMissingParts, isTrue);
    });

    test('non-string section headings read as empty, keeping alignment', () {
      final stored = _core().toFirestore()
        ..['instructionSections'] = ['Sås', 3];
      final core = RecipeCore.fromMap('dish', stored);

      expect(core.alignedInstructionSections, ['Sås', '']);
    });
  });

  group('RecipeCore join helpers and part lookup', () {
    RecipeCore core(List<String> steps, {List<String>? sections}) =>
        RecipeFactory.build(
          title: 'x',
          instructions: steps,
        ).core.copyWith(instructionSections: sections);

    test(
      'joinInstructionSections pads a core without headings with blanks',
      () {
        final joined = RecipeCore.joinInstructionSections([
          core(['a', 'b']),
          core(['c', 'd'], sections: ['', 'Sås']),
        ]);

        expect(joined, ['', '', '', 'Sås']);
      },
    );

    test('joinInstructionSections is null when no step has a heading', () {
      expect(
        RecipeCore.joinInstructionSections([
          core(['a']),
          core(['b', 'c'], sections: ['', '']),
        ]),
        isNull,
      );
    });

    test('a heading list of the wrong length counts as none', () {
      final joined = RecipeCore.joinInstructionSections([
        core(['a', 'b'], sections: ['Sås']),
        core(['c'], sections: ['Gratäng']),
      ]);

      expect(joined, ['', '', 'Gratäng']);
    });

    test('joinEmbeddedParts keeps a missing part from a later core', () {
      final joined = RecipeCore.joinEmbeddedParts([
        core(['a']).copyWith(embeddedParts: [_ready]),
        core(['b']).copyWith(embeddedParts: [_missing]),
      ]);

      expect(joined!.map((p) => p.status), [
        EmbeddedPartStatus.ready,
        EmbeddedPartStatus.missing,
      ]);
    });

    test('joinEmbeddedParts is null when no core has parts', () {
      expect(
        RecipeCore.joinEmbeddedParts([
          core(['a']),
          core(['b']),
        ]),
        isNull,
      );
    });

    test('instructionSectionsFromRaw: non-strings become blank, a non-list '
        'is none', () {
      expect(RecipeCore.instructionSectionsFromRaw(['Sås', 3, null]), [
        'Sås',
        '',
        '',
      ]);
      expect(RecipeCore.instructionSectionsFromRaw('Sås'), isNull);
      expect(RecipeCore.instructionSectionsFromRaw(null), isNull);
    });

    test('embeddedPartFor matches heading ignoring case and padding', () {
      final c = core(['a']).copyWith(embeddedParts: [_ready, _missing]);

      expect(c.embeddedPartFor('  pot AU feu ')!.sourceRecipeId, 'r-pot');
      expect(c.embeddedPartFor('dillsås')!.isMissing, isTrue);
      expect(c.embeddedPartFor('Sås'), isNull);
      expect(c.embeddedPartFor('  '), isNull);
      expect(core(['a']).embeddedPartFor('Pot au feu'), isNull);
    });

    test('copyWith keeps every field it is not given', () {
      expect(
        _ready.copyWith(heading: 'Buljong').toMap(),
        {..._ready.toMap(), 'heading': 'Buljong'},
      );
    });

    test('copyWith keeps a missing part missing', () {
      final moved = _missing.copyWith(heading: 'Sås', scale: 2);
      expect(moved.isMissing, isTrue);
      expect(moved.sourceTitle, 'Dillsås');
    });
  });
}
