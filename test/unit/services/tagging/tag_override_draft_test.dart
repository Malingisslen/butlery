// "Hantera taggar" before it is saved (BUT-2483): what each choice shows, what
// has to be confirmed first, and which corrections become the person's own.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tag_override_draft.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

const _allergen = ChoiceKeyKind.allergen;
const _diet = ChoiceKeyKind.diet;
final _now = DateTime.utc(2026, 12, 24, 12);

Recipe _recipe({
  Map<String, TriState> allergens = const {},
  Map<String, TriState> diets = const {},
  Set<String> tags = const {},
  TagOverrides? overrides,
  double coverage = 1,
}) => RecipeFactory.build(id: 'r1', title: 'Gryta').copyWith(
  tagResult: TagResult(
    tags: tags,
    allergenStatus: allergens,
    dietaryStatus: diets,
    coverage: coverage,
    generatedAt: DateTime(2026),
    generatorVersion: kTagGeneratorVersion,
  ),
  tagOverrides: overrides,
);

TagOverrideDraft _draft(
  Recipe recipe, {
  Set<String> allergens = const {},
  Set<String> diets = const {},
}) => TagOverrideDraft(
  recipe,
  trackedAllergens: allergens,
  trackedDiets: diets,
);

void main() {
  setUp(() => readRecipesAs(kViewerId));

  group('the rows', () {
    test('are what the app found, what is corrected and what is tracked', () {
      final draft = _draft(
        _recipe(
          allergens: {'soja': TriState.contains, 'fisk': TriState.free},
          overrides: const TagOverrides(
            allergenOverrides: {'ägg': TriState.contains},
          ),
        ),
        allergens: {'mjölk'},
      );
      expect(draft.allergens, ['mjölk', 'soja', 'ägg']);
    });

    test('a diet hidden from users has none, and its correction is kept', () {
      final draft = _draft(
        _recipe(
          overrides: const TagOverrides(
            dietaryOverrides: {
              'aip-vänlig': TriState.contains,
              'vegansk': TriState.contains,
            },
          ),
        ),
        diets: {'barnvänlig', 'aip-vänlig'},
      );
      expect(draft.diets, ['barnvänlig', 'vegansk']);

      draft.choose(_diet, 'vegansk', StatusChoice.app);
      expect(draft.toOverrides(_now).dietaryOverrides, {
        'aip-vänlig': TriState.contains,
      });
    });
  });

  group('a removed warning', () {
    test('is one the app found and the person takes away', () {
      final draft = _draft(
        _recipe(
          allergens: {
            'gluten': TriState.contains,
            'mjölk': TriState.unknown,
          },
        ),
        allergens: {'mjölk'},
      );
      draft
        ..choose(_allergen, 'gluten', StatusChoice.free)
        ..choose(_allergen, 'mjölk', StatusChoice.free);
      expect(draft.removedWarnings, ['gluten']);
      expect(draft.uncheckedCleared, ['mjölk']);
    });

    test('is one the person set and hands back to an app that is unsure', () {
      final draft = _draft(
        _recipe(
          allergens: {'mjölk': TriState.unknown},
          overrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.contains},
          ),
        ).correctedBy(),
      );
      expect(draft.choice(_allergen, 'mjölk'), StatusChoice.contains);

      draft.choose(_allergen, 'mjölk', StatusChoice.app);
      expect(draft.status(_allergen, 'mjölk'), TriState.unknown);
      expect(draft.removedWarnings, ['mjölk']);
    });

    test('is not asked about when the app goes on warning', () {
      final draft = _draft(
        _recipe(
          allergens: {'gluten': TriState.contains},
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.contains},
          ),
        ).correctedBy(),
      );
      draft.choose(_allergen, 'gluten', StatusChoice.app);
      expect(draft.removedWarnings, isEmpty);
    });

    test('is not asked about again when nothing was changed', () {
      final draft = _draft(
        _recipe(
          allergens: {'gluten': TriState.contains},
          overrides: const TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
          ),
        ).correctedBy(),
      );
      draft
        ..choose(_allergen, 'gluten', StatusChoice.contains)
        ..choose(_allergen, 'gluten', StatusChoice.free);
      expect(draft.removedWarnings, isEmpty);
      expect(draft.allergenCorrections, isEmpty);
    });
  });

  test('a confirmed "free from" taken over still needs a yes', () {
    final recipe = _recipe(
      allergens: {'gluten': TriState.contains},
      overrides: const TagOverrides(
        allergenOverrides: {'gluten': TriState.free},
      ),
    ).copyWith(createdBy: kViewerId);
    readRecipesAs(kViewerId).confirm(recipe, 'gluten');
    final draft = _draft(recipe);
    expect(draft.status(_allergen, 'gluten'), TriState.free);

    // Away and back, so that "free" is a choice made here.
    draft
      ..choose(_allergen, 'gluten', StatusChoice.contains)
      ..choose(_allergen, 'gluten', StatusChoice.free);
    expect(draft.removedWarnings, ['gluten']);
  });

  group('the person\'s own choice', () {
    test('is one made here, until it is handed back to the app', () {
      final draft = _draft(
        _recipe(allergens: {'gluten': TriState.contains}),
      )..choose(_allergen, 'gluten', StatusChoice.free);
      expect(draft.isOwn(_allergen, 'gluten'), isTrue);

      draft.choose(_allergen, 'gluten', StatusChoice.app);
      expect(draft.isOwn(_allergen, 'gluten'), isFalse);
    });

    test('is otherwise a stored correction, never the app\'s own answer', () {
      final draft = _draft(
        _recipe(
          diets: {'vegetarisk': TriState.free, 'vegansk': TriState.free},
          overrides: const TagOverrides(
            dietaryOverrides: {'vegansk': TriState.contains},
          ),
        ),
        diets: {'vegetarisk', 'vegansk'},
      );
      expect(draft.isOwn(_diet, 'vegansk'), isTrue);
      expect(draft.isOwn(_diet, 'vegetarisk'), isFalse);
    });
  });

  group('an allergen the app has not checked', () {
    test('needs a yes only when it is called free', () {
      final draft = _draft(
        _recipe(
          allergens: {'mjölk': TriState.unknown, 'soja': TriState.free},
        ),
        allergens: {'mjölk', 'soja', 'ägg'},
      )..choose(_allergen, 'mjölk', StatusChoice.contains);
      expect(draft.uncheckedCleared, isEmpty);

      draft
        ..choose(_allergen, 'mjölk', StatusChoice.free)
        ..choose(_allergen, 'soja', StatusChoice.free)
        // Not in the app's answer at all, which the page also calls unchecked.
        ..choose(_allergen, 'ägg', StatusChoice.free);
      expect(draft.uncheckedCleared, ['mjölk', 'ägg']);
      expect(draft.removedWarnings, isEmpty);
    });

    test('is a removed warning when the person had set it themselves', () {
      final draft = _draft(
        _recipe(
          allergens: {'mjölk': TriState.unknown},
          overrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.contains},
          ),
        ).correctedBy(),
      )..choose(_allergen, 'mjölk', StatusChoice.free);
      expect(draft.removedWarnings, ['mjölk']);
      expect(draft.uncheckedCleared, isEmpty);
    });

    test('that someone else called free is asked about too', () {
      final draft = _draft(
        _recipe(
          allergens: {'mjölk': TriState.unknown},
          overrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.free},
          ),
        ).copyWith(createdBy: kViewerId),
      )..choose(_allergen, 'mjölk', StatusChoice.free);
      expect(draft.uncheckedCleared, ['mjölk']);
    });
  });

  group('someone else\'s "free from"', () {
    final recipe = _recipe(
      allergens: {'gluten': TriState.contains},
      overrides: const TagOverrides(
        allergenOverrides: {'gluten': TriState.free},
      ),
    ).copyWith(createdBy: kViewerId);

    test('is told but is nobody\'s choice, and the warning stays', () {
      final draft = _draft(recipe);
      expect(draft.choice(_allergen, 'gluten'), isNull);
      expect(draft.status(_allergen, 'gluten'), TriState.contains);
      expect(draft.othersAnswer('gluten'), TriState.free);
      expect(draft.isOwn(_allergen, 'gluten'), isFalse);
      expect(draft.toOverrides(_now).allergenEditedAt, isEmpty);
    });

    test('becomes the person\'s own only when chosen, and is confirmed', () {
      final draft = _draft(recipe)
        ..choose(_allergen, 'gluten', StatusChoice.free);
      expect(draft.removedWarnings, ['gluten']);
      expect(draft.othersAnswer('gluten'), isNull);
      expect(draft.allergenCorrections, {'gluten': TriState.free});
      expect(draft.toOverrides(_now).allergenEditedAt, {'gluten': _now});
    });
  });

  group('a diet', () {
    test('called suitable is unproven unless the app says so too', () {
      final draft = _draft(
        _recipe(
          diets: {
            'vegetarisk': TriState.free,
            'vegansk': TriState.contains,
            'barnvänlig': TriState.unknown,
          },
        ),
        diets: {'vegetarisk', 'vegansk', 'barnvänlig'},
      );
      for (final diet in draft.diets) {
        draft.choose(_diet, diet, StatusChoice.free);
      }
      expect(draft.unprovenDiets, ['vegansk', 'barnvänlig']);
      expect(draft.allergenCorrections, isEmpty);
    });

    test('called unsuitable needs no yes', () {
      final draft = _draft(
        _recipe(diets: {'vegetarisk': TriState.free}),
        diets: {'vegetarisk'},
      )..choose(_diet, 'vegetarisk', StatusChoice.contains);
      expect(draft.unprovenDiets, isEmpty);
      expect(draft.status(_diet, 'vegetarisk'), TriState.contains);
      expect(draft.toOverrides(_now).dietaryOverrides, {
        'vegetarisk': TriState.contains,
      });
    });
  });

  test('with a part missing no choice makes an allergen free', () {
    final recipe = _recipe(allergens: {'gluten': TriState.contains});
    recipe.core.embeddedParts = const [
      EmbeddedPart(
        heading: 'Pajdeg',
        sourceTitle: 'Pajdeg',
        status: EmbeddedPartStatus.missing,
      ),
    ];
    final draft = _draft(recipe)
      ..choose(_allergen, 'gluten', StatusChoice.free);
    expect(draft.status(_allergen, 'gluten'), TriState.unknown);
    expect(draft.removedWarnings, ['gluten']);
  });

  test('where a food may be unread the own choice shows, the app stays '
      'unsure', () {
    final recipe = _recipe(allergens: {'gluten': TriState.free});
    recipe.core.embeddedParts = const [EmbeddedPart.unreadFood];
    final draft = _draft(recipe);
    expect(draft.status(_allergen, 'gluten'), TriState.unknown);
    draft.choose(_allergen, 'gluten', StatusChoice.free);
    expect(draft.status(_allergen, 'gluten'), TriState.free);
    draft.choose(_allergen, 'gluten', StatusChoice.app);
    expect(draft.status(_allergen, 'gluten'), TriState.unknown);
  });

  group('tags', () {
    test('an app tag taken away is remembered and can be put back', () {
      final draft = _draft(_recipe(tags: {'kyckling', 'medel'}))
        ..removeTag('kyckling');
      expect(draft.tags, ['medel']);
      expect(draft.toOverrides(_now).removedTags, {'kyckling'});

      draft.restoreTag('kyckling');
      expect(draft.tags, ['kyckling', 'medel']);
      expect(draft.toOverrides(_now).removedTags, isEmpty);
    });

    test('an own tag taken away is gone', () {
      final draft = _draft(_recipe(tags: {'medel'}));
      expect(draft.addTag('ugnsrätt'), isTrue);
      expect(draft.addTag('ugnsrätt'), isFalse);
      expect(draft.toOverrides(_now).addedTags, {'ugnsrätt'});

      draft.removeTag('ugnsrätt');
      expect(draft.tags, ['medel']);
      expect(draft.removed, isEmpty);
    });

    test('writing a removed app tag puts the app\'s tag back', () {
      final draft = _draft(_recipe(tags: {'medel'}))..removeTag('medel');
      expect(draft.addTag('medel'), isTrue);
      expect(draft.tags, ['medel']);
      expect(draft.added, isEmpty);
    });

    test('writing back a removed tag the app no longer gives adds it', () {
      final draft = _draft(
        _recipe(
          tags: {'medel'},
          overrides: const TagOverrides(removedTags: {'ugnsrätt'}),
        ),
      );
      expect(draft.addTag('ugnsrätt'), isTrue);
      expect(draft.tags, ['medel', 'ugnsrätt']);
      expect(draft.toOverrides(_now).addedTags, {'ugnsrätt'});
    });
  });
}
