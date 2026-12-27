/// BUT-2660: where a kept or saved copy came from is held beside the recipe's
/// core. The device and the trash carry it; everything made for other people,
/// a backup and a version set aside in a conflict do not.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/realtime/overwritten_version.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/models/recipe/recipe_factory.dart' as model;
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe/recipe_owner_fields.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/trash_item.dart';
import 'package:butlery/services/realtime/queued_recipe_conflicts.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

const _me = 'me';
const _malin = 'malin-uid';
const _original = 'malins-recipe';
const _public = 'malins-public-recipe';

Map<String, dynamic> _stored({String createdBy = _me}) => {
  ...RecipeSerialization.toFirestore(
    RecipeFactory.build(id: 'kept', title: 'Gryta', createdBy: createdBy),
  ),
  'rev': 2,
  'invitedFromId': _original,
  'copiedFromUserId': _malin,
  'copiedFromRecipeId': _public,
};

Recipe _kept({String createdBy = _me}) =>
    Recipe.fromMap('kept', _stored(createdBy: createdBy));

void _expectOrigin(Recipe recipe) {
  expect(recipe.core.origin?.invitedFromId, _original);
  expect(recipe.core.origin?.copiedFromUserId, _malin);
  expect(recipe.core.origin?.copiedFromRecipeId, _public);
}

void main() {
  test(
    'the server\'s document is read with all three',
    () => _expectOrigin(_kept()),
  );

  test('an ordinary recipe has none, whatever is under the names', () {
    final plain = _stored()
      ..remove('invitedFromId')
      ..['copiedFromUserId'] = '';
    expect(Recipe.fromMap('kept', plain).core.origin, isNull);
  });

  // BUT-2525: an erasure takes the uid; the recipe's id must not outlive it.
  test('the recipe on the profile is never kept without the person', () {
    final erased = _stored()..remove('copiedFromUserId');
    expect(Recipe.fromMap('kept', erased).core.origin?.toMap(), {
      'invitedFromId': _original,
    });
    expect(_kept().core.origin?.withoutPerson?.toMap(), {
      'invitedFromId': _original,
    });
    expect(RecipeOrigin.copyFrom(null, publicRecipeId: _public), isNull);
    expect(RecipeOrigin.copyFrom('system', publicRecipeId: _public), isNull);
    expect(RecipeOrigin.copyFrom(RecipeOrigin.linkCreator), isNull);
  });

  test('a dish cannot bring an origin with it', () {
    expect(Recipe.fromMenuDish('kept', _stored()).core.origin, isNull);
    final flat = {
      ..._stored()['core'] as Map<String, dynamic>,
      'copiedFromUserId': _malin,
    };
    expect(Recipe.fromMap('kept', flat).core.origin, isNull);
  });

  test('an edit keeps both, and clearing works', () {
    final edited = _kept().copyWith(title: 'Ny');
    _expectOrigin(edited);
    expect(edited.core.copyWith(origin: null).origin, isNull);
  });

  test('both device copies keep them', () {
    for (final json in [
      RecipeSerialization.toCacheJson(_kept()),
      _kept().toDeviceJson(),
    ]) {
      final stored = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
      _expectOrigin(Recipe.fromJson(stored));
      _expectOrigin(Recipe.fromDeviceJson(stored));
    }
  });

  test('no save, backup, dish, export or set-aside version names them', () {
    final kept = _kept();
    final made = <String, Object?>{
      'save': kept.toFirestore(),
      'backup': kept.toJson(),
      'dish': kept.toMenuDish(),
      'members': RecipeOwnerFields.sharedCore(kept.core).toFirestore(),
      'owner fields': RecipeOwnerFields.of(kept.core),
      'simple export': RecipeSerialization.toSimpleExport(kept),
      'compressed': RecipeSerialization.toCompressed(kept),
      'overwritten version': OverwrittenVersion.capture(
        ownerId: _me,
        entity: ConflictEntity.recipeOwn,
        lost: QueuedRecipeConflicts.asResource(kept, _me),
        winner: QueuedRecipeConflicts.asResource(kept, _me),
        at: DateTime(2026, 12, 23),
      ).toFirestore(),
    };

    for (final MapEntry(:key, :value) in made.entries) {
      expect('$value', isNot(contains(_malin)), reason: key);
      expect('$value', isNot(contains(_original)), reason: key);
      expect('$value', isNot(contains(_public)), reason: key);
    }
  });

  group('the trash', () {
    test('keeps both beside the core', () {
      final item = TrashItem.fromRecipe(_kept(), ownerId: _me);

      expect(item.payload['invitedFromId'], _original);
      expect(item.payload['copiedFromUserId'], _malin);
      expect(item.payload['copiedFromRecipeId'], _public);
      _expectOrigin(item.recipe);
    });

    test('holds neither key for an ordinary recipe', () {
      final item = TrashItem.fromRecipe(
        RecipeFactory.build(id: 'r1', createdBy: _me),
        ownerId: _me,
      );
      expect(item.payload.keys, unorderedEquals(['core', 'type']));
    });
  });

  group('content written over the recipe as it is now', () {
    Recipe asShared(Recipe recipe) => Recipe(
      core: recipe.core,
      type: RecipeType.collaborative,
      rev: recipe.rev,
    );
    final setAside = RecipeFactory.build(id: 'kept', createdBy: _me);

    test('keeps the origin the recipe has', () {
      for (final current in [_kept(), asShared(_kept())]) {
        final over = RecipeOwnerFields.coreOver(setAside, current);
        expect(over.title, setAside.title);
        expect(over.origin?.copiedFromUserId, _malin);
        expect(over.origin?.invitedFromId, _original);
      }
    });

    test('does not put back one the recipe has lost', () {
      for (final current in [setAside, asShared(setAside)]) {
        expect(RecipeOwnerFields.coreOver(_kept(), current).origin, isNull);
      }
    });
  });

  group('a new recipe', () {
    RecipeOrigin? origin(Recipe draft, {String? id, String? from}) =>
        model.RecipeFactory.newPersonalFrom(
          draft,
          ownerId: _me,
          id: id,
          copiedFromUserId: from,
        ).core.origin;

    test('under its own id keeps where it came from', () {
      expect(origin(_kept())?.toMap(), {
        'invitedFromId': _original,
        'copiedFromUserId': _malin,
        'copiedFromRecipeId': _public,
      });
    });

    test('under a new id says only what the caller says', () {
      expect(origin(_kept(), id: 'copy'), isNull);
      expect(origin(_kept(), id: 'copy', from: 'anna')?.toMap(), {
        'copiedFromUserId': 'anna',
      });
    });

    test('from someone else\'s draft never carries where they got it', () {
      expect(origin(_kept(createdBy: 'anna')), isNull);
    });

    test('from someone else\'s draft may name that person', () {
      final draft = _kept(createdBy: 'anna')
        ..core.origin = RecipeOrigin.copyFrom('anna');
      expect(origin(draft)?.toMap(), {'copiedFromUserId': 'anna'});
    });

    test('is not said to come from oneself', () {
      final draft = _kept()..core.origin = RecipeOrigin.copyFrom(_me);
      expect(origin(draft), isNull);
    });
  });
}
