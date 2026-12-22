/// BUT-2607 (Malin 2026-12-22, "Först när de bekräftat"): someone else's
/// "free from" is shown but does not count for the reader until they say yes.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/realtime/realtime_recipe.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_factory.dart' as production;
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/offline/queued_recipe_copy.dart';
import 'package:butlery/services/tagging/allergen_correction.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

const _owner = 'owner';
const _member = 'member';

/// [_owner]'s recipe, shared with [_member] and corrected by its owner.
Recipe _shared({
  TriState auto = TriState.contains,
  TriState correction = TriState.free,
  List<String>? ingredients,
  String version = kTagGeneratorVersion,
  String? ownerName = 'Anna',
}) {
  final base = RecipeFactory.build(
    id: 'r1',
    title: 'Pannkakor',
    ingredients: ingredients ?? ['2 dl mjöl', '4 dl mjölk'],
  );
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: {'gluten': auto},
        dietaryStatus: const {'vegetarisk': TriState.contains},
        coverage: 1,
        generatedAt: DateTime(2026),
        generatorVersion: version,
      ),
      tagOverrides: TagOverrides(allergenOverrides: {'gluten': correction}),
    ),
    type: RecipeType.collaborative,
    socialData: RecipeSocialData(
      ownerId: _owner,
      ownerDisplayName: ownerName,
      memberPermissions: const {
        _owner: ResourcePermission.admin,
        _member: ResourcePermission.editor,
      },
    ),
  ).correctedBy(_owner);
}

TriState _gluten(Recipe recipe) =>
    AllergenVerdict.forAllergen(recipe, 'gluten').effective;

AllergenCorrection _line(Recipe recipe) => AllergenCorrection.of(recipe).single;

void main() {
  group("the owner's free from", () {
    test('counts for the owner', () {
      readRecipesAs(_owner);

      expect(_gluten(_shared()), TriState.free);
      expect(_gluten(_shared(auto: TriState.unknown)), TriState.free);
    });

    test('leaves the app\'s own answer for a member', () {
      readRecipesAs(_member);

      final verdict = AllergenVerdict.forAllergen(_shared(), 'gluten');
      expect(verdict.effective, TriState.contains);
      expect(verdict.overridden, isFalse);
      expect(verdict.overrideHidesContains, isFalse);
      expect(_gluten(_shared(auto: TriState.unknown)), TriState.unknown);
      expect(_gluten(_shared(version: '1.0.0')), TriState.contains);
    });

    test('counts for a member once they have confirmed it, and for nobody '
        'else', () {
      final recipe = _shared();
      final member = readRecipesAs(_member)..confirm(recipe, 'gluten');
      expect(_gluten(recipe), TriState.free);

      readRecipesAs('another-member');
      expect(_gluten(recipe), TriState.contains);

      CorrectionTrust.readAs(member);
      expect(_gluten(recipe), TriState.free);
    });

    test('counts for nobody while nobody is known to be reading', () {
      expect(CorrectionTrust.viewerId, isNull);
      expect(_gluten(_shared()), TriState.contains);

      readRecipesAs(null);
      expect(_gluten(_shared()), TriState.contains);
    });

    test('a confirmed one still gives way to a missing part', () {
      final recipe = _shared().copyWith(
        embeddedParts: const [
          EmbeddedPart(
            heading: 'Sås',
            sourceTitle: 'Sås',
            status: EmbeddedPartStatus.missing,
          ),
        ],
      );
      readRecipesAs(_member).confirm(recipe, 'gluten');

      expect(_gluten(recipe), TriState.unknown);
    });
  });

  group('a confirmation lapses when', () {
    final confirmed = _shared();
    final changed = <String, Recipe>{
      'the ingredients change': confirmed.copyWith(
        ingredients: ['2 dl vetemjöl', '4 dl mjölk'],
      ),
      'the owner makes the correction again': confirmed.copyWith(
        tagOverrides: confirmed.tagOverrides!.copyWith(
          allergenEditedAt: {'gluten': DateTime.utc(2026, 12, 20)},
        ),
      ),
    };
    for (final MapEntry(key: what, value: recipe) in changed.entries) {
      test(what, () {
        readRecipesAs(_member).confirm(confirmed, 'gluten');
        expect(_gluten(confirmed), TriState.free);

        expect(_gluten(recipe), TriState.contains);
        expect(_line(recipe).canConfirm, isTrue);
      });
    }

    test('the app starts finding the allergen', () {
      final unknown = _shared(auto: TriState.unknown);
      readRecipesAs(_member).confirm(unknown, 'gluten');
      expect(_gluten(unknown), TriState.free);

      expect(_gluten(_shared()), TriState.contains);
    });

    test('but not with a new app version: stored answers keep their form', () {
      expect(
        CorrectionTrust.fingerprint(confirmed, 'gluten'),
        '52c041bb2d001ccbcb448099b3ba00f1',
      );
    });

    test('but not when something else on the recipe changes', () {
      readRecipesAs(_member).confirm(confirmed, 'gluten');

      expect(
        _gluten(confirmed.copyWith(title: 'Tunna pannkakor', rating: 5.0)),
        TriState.free,
      );
    });

    test('and it holds for its own allergen on its own recipe only', () {
      readRecipesAs(_member).confirm(confirmed, 'gluten');
      final other = confirmed.copyWith(
        tagOverrides: TagOverrides(
          allergenOverrides: const {
            'gluten': TriState.free,
            'mjölk': TriState.free,
          },
          allergenEditedAt: {
            ...confirmed.tagOverrides!.allergenEditedAt,
            'mjölk': DateTime.utc(2026, 12, 1),
          },
        ),
      );

      expect(_gluten(other), TriState.free);
      expect(
        AllergenVerdict.forAllergen(other, 'mjölk').effective,
        TriState.unknown,
      );
      final anotherRecipe = Recipe(
        core: RecipeCore.fromMap('r2', confirmed.core.toFirestore()),
        type: confirmed.type,
        socialData: confirmed.socialData,
      );
      expect(_gluten(anotherRecipe), TriState.contains);
    });
  });

  group("someone else's correction can only make a verdict more cautious", () {
    setUp(() => readRecipesAs(_member));

    test('contains counts for everyone', () {
      for (final auto in TriState.values) {
        expect(
          _gluten(_shared(auto: auto, correction: TriState.contains)),
          TriState.contains,
        );
      }
      CorrectionTrust.readAs(null);
      expect(
        _gluten(_shared(auto: TriState.free, correction: TriState.contains)),
        TriState.contains,
      );
    });

    test('unknown takes away a free, never a contains', () {
      expect(
        _gluten(_shared(auto: TriState.free, correction: TriState.unknown)),
        TriState.unknown,
      );
      expect(
        _gluten(_shared(correction: TriState.unknown)),
        TriState.contains,
      );
    });
  });

  test('a diet marked by the owner counts for the owner alone', () {
    final recipe = _shared().copyWith(
      tagOverrides: const TagOverrides(
        dietaryOverrides: {'vegetarisk': TriState.free},
      ),
    );

    readRecipesAs(_owner);
    expect(
      AllergenVerdict.forDietary(recipe, 'vegetarisk').effective,
      TriState.free,
    );
    readRecipesAs(_member);
    expect(
      AllergenVerdict.forDietary(recipe, 'vegetarisk').effective,
      TriState.contains,
    );
  });

  group('a recipe is the reader\'s own only when', () {
    test('both names on it agree', () {
      readRecipesAs(_member);
      final claimed = _shared().copyWith(createdBy: _member);

      expect(claimed.ownerUid, _owner);
      expect(_gluten(claimed), TriState.contains);
    });

    test('the correction carries the time they made it', () {
      readRecipesAs(kViewerId);
      final mine = _shared().copyWith(socialData: null).correctedBy();
      expect(_gluten(mine), TriState.free);

      final undated = mine.copyWith(
        tagOverrides: mine.tagOverrides!.copyWith(allergenEditedAt: const {}),
      );
      expect(_gluten(undated), TriState.contains);
    });
  });

  group("a copy of someone else's recipe", () {
    final copies = <String, Recipe Function(Recipe, String)>{
      'newPersonalFrom': (r, uid) =>
          production.RecipeFactory.newPersonalFrom(r, ownerId: uid),
      'createPersonalCopy': (r, uid) =>
          production.RecipeFactory.createPersonalCopy(
            r,
            newOwnerId: uid,
          ),
      'RealtimeRecipe.createPersonalCopy': (r, uid) =>
          RealtimeRecipe.fromRecipe(
            recipe: r,
            ownerId: _owner,
            ownerDisplayName: 'Anna',
          ).createPersonalCopy(newOwnerId: uid),
      'ownCopyOfRecipeJson': (r, uid) => Recipe.fromJson(
        ownCopyOfRecipeJson(r.toJson(), id: 'copy', userId: uid),
      ),
    };
    for (final MapEntry(key: name, value: copy) in copies.entries) {
      test('waits for the copier\'s yes ($name)', () {
        final reader = readRecipesAs(_member);
        final mine = copy(_shared(), _member);

        expect(CorrectionTrust.viewerOwns(mine), isTrue);
        expect(mine.tagOverrides!.allergenOverrides, {'gluten': TriState.free});
        expect(_gluten(mine), TriState.contains);
        final line = _line(mine);
        expect(line.sender, CorrectionSender.giver);
        expect(line.canConfirm, isTrue);

        reader.confirm(mine, 'gluten');
        expect(_gluten(mine), TriState.free);
      });

      test('a duplicate of one\'s own keeps one\'s own answer ($name)', () {
        readRecipesAs(_owner);

        expect(_gluten(copy(_shared(), _owner)), TriState.free);
      });
    }

    test('the copier\'s own answer replaces the giver\'s', () {
      readRecipesAs(_member);
      final mine = production.RecipeFactory.newPersonalFrom(
        _shared(),
        ownerId: _member,
      );
      final answered = mine.copyWith(
        tagOverrides: mine.tagOverrides!.withAllergenOverride(
          'gluten',
          TriState.free,
          editedBy: _member,
        ),
      );

      expect(_gluten(answered), TriState.free);
      expect(_line(answered).sender, CorrectionSender.viewer);
    });
  });

  group('AllergenCorrection.of', () {
    test('names the owner to a member, who can confirm but not reset', () {
      readRecipesAs(_member);
      final line = _line(_shared());

      expect(line.sender, CorrectionSender.owner);
      expect(line.ownerName, 'Anna');
      expect(line.foundByApp, isTrue);
      expect(line.canConfirm, isTrue);
      expect(line.confirmed, isFalse);
      expect(line.canReset, isFalse);
    });

    test('shows a member the owner\'s contains with nothing to press', () {
      readRecipesAs(_member);
      final line = _line(
        _shared(auto: TriState.free, correction: TriState.contains),
      );

      expect(line.status, TriState.contains);
      expect(line.sender, CorrectionSender.owner);
      expect(line.canConfirm, isFalse);
      expect(line.canReset, isFalse);
    });

    test('a confirmed one can be taken back, not confirmed again', () {
      final recipe = _shared();
      readRecipesAs(_member).confirm(recipe, 'gluten');
      final line = _line(recipe);

      expect(line.confirmed, isTrue);
      expect(line.canConfirm, isFalse);
      expect(line.canReset, isFalse);
    });

    test('the owner sees their own and can reset it', () {
      readRecipesAs(_owner);
      final line = _line(_shared());

      expect(line.sender, CorrectionSender.viewer);
      expect(line.canConfirm, isFalse);
      expect(line.canReset, isTrue);
    });

    test('says nothing when the app gives the same answer', () {
      for (final uid in [_owner, _member]) {
        readRecipesAs(uid);
        expect(
          AllergenCorrection.of(_shared(auto: TriState.free)),
          isEmpty,
        );
        expect(
          AllergenCorrection.of(_shared(correction: TriState.contains)),
          isEmpty,
        );
      }
    });

    test('a blank owner name is no name', () {
      readRecipesAs(_member);
      expect(_line(_shared(ownerName: ' ')).ownerName, isNull);
    });

    test('offers no yes while a part is missing', () {
      readRecipesAs(_member);
      final recipe = _shared().copyWith(
        embeddedParts: const [
          EmbeddedPart(
            heading: 'Sås',
            sourceTitle: 'Sås',
            status: EmbeddedPartStatus.missing,
          ),
        ],
      );

      expect(_line(recipe).canConfirm, isFalse);
    });
  });
}
